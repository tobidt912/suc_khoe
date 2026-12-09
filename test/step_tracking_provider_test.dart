import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:suc_khoe/core/utils/user_prefs.dart';
import 'package:suc_khoe/features/activity/data/daily_activity.dart';
import 'package:suc_khoe/features/activity/data/meal_log.dart';
import 'package:suc_khoe/features/activity/data/meal_service.dart';
import 'package:suc_khoe/features/activity/data/step_service.dart';
import 'package:suc_khoe/features/activity/domain/activity_cubit.dart';
import 'package:suc_khoe/features/activity/tracking/activity_sensors.dart';
import 'package:suc_khoe/features/activity/tracking/gps_noise_filter.dart';
import 'package:suc_khoe/features/activity/tracking/gps_tracker.dart';
import 'package:suc_khoe/features/activity/tracking/step_tracking_provider.dart';
import 'package:suc_khoe/features/auth/data/auth_service.dart';

class FakeSensors implements ActivitySensors {
  FakeSensors({
    this.supported = true,
    this.permission = true,
    this.initialSnapshot,
  });

  final bool supported;
  final bool permission;
  final InitialStepSnapshot? initialSnapshot;
  final raw = StreamController<int>.broadcast();
  final pedestrian = StreamController<String>.broadcast();

  @override
  bool get isSupported => supported;

  @override
  Future<bool> ensurePermission() async => permission;

  @override
  Future<InitialStepSnapshot?> queryInitialSteps() async => initialSnapshot;

  @override
  Stream<int> rawSteps() => raw.stream;

  @override
  Stream<String> pedestrianStatus() => pedestrian.stream;
}

class FakeGps extends GpsTracker {
  GpsStatus next = GpsStatus.acquiring;
  int startCalls = 0;

  @override
  Future<GpsStatus> start({bool requestPermission = true}) async {
    startCalls++;
    return debugSetStatus(next);
  }

  @override
  Future<void> stop({bool keepStatus = false}) async {
    if (!keepStatus) debugSetStatus(GpsStatus.off);
  }
}

Future<void> settle([int rounds = 5]) async {
  for (var i = 0; i < rounds; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  late Directory tempDir;
  late Box<dynamic> meta;
  late Box<DailyActivity> activities;
  late Box<MealLog> mealsBox;
  late AuthService auth;
  late MealService meals;
  late StepService steps;
  late UserPrefs prefs;
  late DateTime fakeNow;
  void advance(Duration d) => fakeNow = fakeNow.add(d);

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('suc_khoe_steps_');
    Hive.init(tempDir.path);
    if (!Hive.isAdapterRegistered(3)) {
      Hive.registerAdapter(DailyActivityAdapter());
    }
    if (!Hive.isAdapterRegistered(4)) Hive.registerAdapter(MealLogAdapter());
    meta = await Hive.openBox<dynamic>('meta_t1');
    activities = await Hive.openBox<DailyActivity>('activities_t1');
    mealsBox = await Hive.openBox<MealLog>('meals_t1');
    auth = AuthService(metaBox: meta, isFirebaseConfigured: false);
    meals = MealService(box: mealsBox, auth: auth);
    steps = StepService(
      activities: activities,
      meta: meta,
      auth: auth,
      meals: meals,
    );
    prefs = UserPrefs(metaBox: meta);
    final n = DateTime.now();
    fakeNow = DateTime(n.year, n.month, n.day, 10);
  });

  tearDown(() async {
    await Hive.close();
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  StepTrackingProvider make({
    FakeSensors? sensors,
    FakeGps? gps,
    double? height,
    double? weight,
  }) => StepTrackingProvider(
    steps: steps,
    prefs: prefs,
    heightCm: () => height,
    weightKgLoader: () async => weight,
    sensors: sensors ?? FakeSensors(),
    gps: gps ?? FakeGps(),
    clock: () => fakeNow,
    observeLifecycle: false,
  );

  test('cập nhật realtime (notifyListeners) và ghi Hive khi lệch ≥ 25 bước, gọi onPersisted', () async {
    final sensors = FakeSensors();
    final p = make(sensors: sensors, height: 170, weight: 60);
    final persisted = <DailyActivity>[];
    p.onPersisted = persisted.add;
    var notifications = 0;
    p.addListener(() => notifications++);

    await p.start();
    sensors.raw.add(5000); // mốc
    await settle();
    advance(const Duration(seconds: 10));
    sensors.raw.add(5010);
    await settle();
    expect(p.steps, 10);
    expect(p.sensorStatus, StepSensorStatus.active);
    expect(notifications, greaterThan(0));
    expect(p.distanceKm, closeTo(10 * 0.7038 / 1000, 1e-9));

    advance(const Duration(seconds: 10));
    sensors.raw.add(5030);
    await settle();
    await p.flush();
    final stored = steps.storedToday()!;
    expect(stored.steps, 30);
    expect(stored.distanceKm, closeTo(30 * 0.7038 / 1000, 1e-9));
    expect(stored.caloriesBurned, closeTo(0.5 * 60 * 30 * 0.7038 / 1000, 1e-9));
    expect(persisted, isNotEmpty);
    expect(persisted.last.steps, 30);
    p.dispose();
  });

  test('không có cảm biến (emulator) → unavailable, bật GPS → ước tính bước từ GPS', () async {
    final gps = FakeGps();
    final p = make(sensors: FakeSensors(supported: false), gps: gps);
    await p.start();
    expect(p.sensorStatus, StepSensorStatus.unavailable);

    final ok = await p.setGpsEnabled(true);
    expect(ok, isTrue);
    expect(prefs.gpsTrackingEnabled, isTrue);
    await settle();
    expect(p.gpsStatus, GpsStatus.acquiring);

    final t0 = DateTime.now();
    for (var s = 0; s <= 60; s += 3) {
      gps.handleSample(
        GpsSample(
          lat: 10.7769 + (1.3 * s) / 111195.0,
          lng: 106.7009,
          accuracyM: 8,
          time: t0.add(Duration(seconds: s)),
          speedMps: 1.3,
        ),
      );
    }
    await settle();
    expect(p.gpsStatus, GpsStatus.active);
    expect(p.steps, greaterThan(50));
    expect(p.stepSource, StepSource.gpsEstimate);
    expect(p.distanceKm, greaterThan(0.05));

    await p.setGpsEnabled(false);
    await settle();
    expect(prefs.gpsTrackingEnabled, isFalse);
    expect(p.gpsStatus, GpsStatus.off);
    p.dispose();
  });

  test('từ chối quyền vị trí → trả false, giữ lý do, không bật pref', () async {
    final gps = FakeGps()..next = GpsStatus.permissionDenied;
    final p = make(gps: gps);
    await p.start();
    final ok = await p.setGpsEnabled(true);
    await settle();
    expect(ok, isFalse);
    expect(p.gpsStatus, GpsStatus.permissionDenied);
    expect(prefs.gpsTrackingEnabled, isFalse);
    p.dispose();
  });

  test(
    'từ chối quyền hoạt động thể chất → permissionDenied, không crash',
    () async {
      final p = make(sensors: FakeSensors(permission: false));
      await p.start();
      expect(p.sensorStatus, StepSensorStatus.permissionDenied);
      expect(p.steps, 0);
      p.dispose();
    },
  );

  test('luồng cảm biến lỗi → unavailable', () async {
    final sensors = FakeSensors();
    final p = make(sensors: sensors);
    await p.start();
    sensors.raw.addError(Exception('StepCount not available'));
    await settle();
    expect(p.sensorStatus, StepSensorStatus.unavailable);
    p.dispose();
  });

  test(
    'dừng rồi mở lại: cộng bước offline từ mốc, không đếm lặp sau khi app chết',
    () async {
      final s1 = FakeSensors();
      final p1 = make(sensors: s1);
      await p1.start();
      s1.raw.add(1000);
      await settle();
      advance(const Duration(seconds: 60));
      s1.raw.add(1100);
      await settle();
      expect(p1.steps, 100);
      await p1.stop(); // ghi Hive + mốc (raw 1100, net 100)
      p1.dispose();
      expect(steps.storedToday()!.steps, 100);
      expect(steps.readCursor()!.net, 100);

      // Mở lại: trong lúc tắt app đi thêm 50 bước.
      final s2 = FakeSensors();
      final p2 = make(sensors: s2);
      await p2.start();
      expect(p2.steps, 100);
      advance(const Duration(minutes: 10));
      s2.raw.add(1150);
      await settle();
      expect(p2.steps, 150);
      // Ghi Hive (không ghi mốc), rồi "app chết".
      advance(const Duration(minutes: 1));
      s2.raw.add(1160);
      await settle();
      await p2.flush();
      expect(steps.storedToday()!.steps, 160);
      p2.dispose(); // dispose ghi nốt cả mốc, nên mô phỏng chết đột ngột bằng cách đặt lại mốc cũ:
      await settle(20);
      await steps.writeCursor(
        StepCursor(
          raw: 1100,
          at: fakeNow,
          dayKey: DailyActivity.dateKey(DateTime.now()),
          userId: steps.userId,
          net: 100,
        ),
      );
      expect(steps.storedToday()!.steps, 160);

      final s3 = FakeSensors();
      final p3 = make(sensors: s3);
      await p3.start();
      advance(const Duration(minutes: 10));
      s3.raw.add(1200); // 100 bước cảm biến kể từ mốc; 60 đã được lưu → +40
      await settle();
      expect(p3.steps, 200);
      p3.dispose();
    },
  );

  test('reloadFromStore: giữ số lớn hơn mặc định; keepHigherLive=false lấy số đã lưu', () async {
    final sensors = FakeSensors();
    final p = make(sensors: sensors);
    await p.start();
    sensors.raw.add(0);
    await settle();
    advance(const Duration(seconds: 30));
    sensors.raw.add(40);
    await settle();
    await p.flush();

    final id = DailyActivity.buildId(steps.userId, DateTime.now());
    await activities.put(id, activities.get(id)!.copyWith(steps: 500));
    await p.reloadFromStore();
    expect(p.steps, 500);

    await activities.put(id, activities.get(id)!.copyWith(steps: 120));
    await p.reloadFromStore();
    expect(p.steps, 500); // giữ số đang chạy lớn hơn
    expect(steps.storedToday()!.steps, 500);

    await activities.put(id, activities.get(id)!.copyWith(steps: 120));
    await p.reloadFromStore(keepHigherLive: false);
    expect(p.steps, 120);
    p.dispose();
  });

  test('ActivityCubit.applyLiveToday cập nhật thẻ hôm nay + cột hôm nay của tuần, không gọi onDataChanged', () async {
    final cubit = ActivityCubit(steps, meals);
    var changed = 0;
    await cubit.loadToday();
    cubit.onDataChanged = () async => changed++;
    final live = steps.storedToday()!.copyWith(
      steps: 4321,
      distanceKm: 3.1,
      activeMinutes: 25,
    );
    cubit.applyLiveToday(live);
    final s = cubit.state as ActivityLoaded;
    expect(s.todayActivity.steps, 4321);
    expect(s.weekActivities.last.steps, 4321);
    expect(s.weekActivities.length, 7);
    expect(changed, 0);
    await cubit.close();
  });

  test('StepService.updateToday giữ calo/quãng đường/phút do provider ghi khi không truyền', () async {
    await steps.updateToday(
      steps: 1000,
      distanceKm: 0.7,
      activeMinutes: 9,
      caloriesBurned: 21,
    );
    final a = await steps.updateToday();
    expect(a.steps, 1000);
    expect(a.distanceKm, 0.7);
    expect(a.activeMinutes, 9);
    expect(a.caloriesBurned, 21);
  });

  group('Trạng thái đi bộ (lỗi kẹt "Đứng yên" trên máy thật)', () {
    const idle = Duration(milliseconds: 300);

    StepTrackingProvider makeIdle(FakeSensors sensors, {FakeGps? gps}) =>
        StepTrackingProvider(
          steps: steps,
          prefs: prefs,
          heightCm: () => 170,
          weightKgLoader: () async => 60,
          sensors: sensors,
          gps: gps ?? FakeGps(),
          clock: () => fakeNow,
          observeLifecycle: false,
          walkingIdleTimeout: idle,
        );

    test('đi → đứng (stopped) → đi tiếp CHỈ với rawSteps tăng → lập tức "walking", '
        'rồi hết bước → tự "stopped"', () async {
      final sensors = FakeSensors();
      final p = makeIdle(sensors);
      await p.start();

      sensors.raw.add(1000); // mốc
      await settle();
      advance(const Duration(milliseconds: 100));
      sensors.raw.add(1002);
      await settle();
      expect(p.walkingStatus, WalkingStatus.walking);

      // Dừng lại: TYPE_STEP_DETECTOR báo 'stopped' (không còn bước gần đây).
      advance(const Duration(seconds: 3));
      sensors.pedestrian.add('stopped');
      await settle();
      expect(p.walkingStatus, WalkingStatus.stopped);

      // Đi tiếp: máy KHÔNG phát lại 'walking', chỉ bộ đếm bước tăng.
      advance(const Duration(milliseconds: 100));
      sensors.raw.add(1004);
      await settle();
      expect(p.walkingStatus, WalkingStatus.walking);

      // 'stopped' nhiễu ngay sau một bước thật → bị bỏ qua.
      advance(const Duration(milliseconds: 100));
      sensors.pedestrian.add('stopped');
      await settle();
      expect(p.walkingStatus, WalkingStatus.walking);

      advance(const Duration(milliseconds: 100));
      sensors.raw.add(1006);
      await settle();
      expect(p.walkingStatus, WalkingStatus.walking);
      expect(p.steps, 6);

      // Không còn bước: hết walkingIdleTimeout → tự chuyển đứng yên và báo UI.
      var notified = 0;
      p.addListener(() => notified++);
      advance(const Duration(seconds: 1));
      await Future<void>.delayed(idle * 2);
      await settle();
      expect(p.walkingStatus, WalkingStatus.stopped);
      expect(notified, greaterThan(0));

      // Đi lại lần nữa → hồi phục ngay, không cần reload.
      advance(const Duration(milliseconds: 100));
      sensors.raw.add(1008);
      await settle();
      expect(p.walkingStatus, WalkingStatus.walking);
      expect(p.steps, 8);
      p.dispose();
    });

    test('GPS trong nhà trả stationary khi rawSteps tăng đều → vẫn "walking", không kẹt "Đứng yên"', () async {
      final sensors = FakeSensors();
      final gps = FakeGps();
      final p = makeIdle(sensors, gps: gps);
      await p.start();
      expect(await p.setGpsEnabled(true), isTrue);
      await settle();

      sensors.raw.add(2000); // mốc
      await settle();
      final t0 = DateTime.now();
      var raw = 2000;
      for (var i = 1; i <= 12; i++) {
        advance(const Duration(milliseconds: 150));
        raw += 1;
        sensors.raw.add(raw);
        // Toạ độ gần như đứng yên (sai số GPS > quãng đi ngắn trong nhà).
        gps.handleSample(
          GpsSample(
            lat: 10.7769 + (i.isEven ? 0.000005 : 0),
            lng: 106.7009,
            accuracyM: 12,
            time: t0.add(Duration(seconds: i * 3)),
            speedMps: 0.1,
          ),
        );
        await settle();
        expect(p.walkingStatus, WalkingStatus.walking, reason: 'bước $i');
      }
      expect(p.motion, isNot(MotionClass.walking));
      expect(p.steps, 12);

      // Ngừng bước: GPS đứng yên không giữ trạng thái đi bộ → tự "stopped".
      advance(const Duration(seconds: 1));
      await Future<void>.delayed(idle * 2);
      await settle();
      expect(p.walkingStatus, WalkingStatus.stopped);
      p.dispose();
    });

    test(
      'iOS bootstrap: đặt mốc từ CoreMotion + bước hôm nay -> cụm bước đầu tiên cộng ngay và chuyển "walking"',
      () async {
        final sensors = FakeSensors(
          initialSnapshot: const InitialStepSnapshot(
            sinceBootSteps: 5000,
            todaySteps: 120,
          ),
        );
        final p = makeIdle(sensors);
        await p.start();
        await settle();

        expect(p.steps, 120);
        expect(p.sensorStatus, StepSensorStatus.active);

        // Cụm bước đầu tiên sau khi mở app KHÔNG bị nuốt làm mốc mà cộng thẳng +8 bước.
        advance(const Duration(seconds: 3));
        sensors.raw.add(5008);
        await settle();
        expect(p.steps, 128);
        expect(p.walkingStatus, WalkingStatus.walking);
        p.dispose();
      },
    );

    test(
      'pedestrianStatus lắng nghe ngay khi start (trước cả rawSteps) -> nhận "walking" tức thì',
      () async {
        final sensors = FakeSensors();
        final p = makeIdle(sensors);
        await p.start();

        sensors.pedestrian.add('walking');
        await settle();
        expect(p.walkingStatus, WalkingStatus.walking);
        p.dispose();
      },
    );
  });
}
