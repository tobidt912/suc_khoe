import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:provider/provider.dart';
import 'package:suc_khoe/app/theme/app_theme.dart';
import 'package:suc_khoe/core/utils/units_utils.dart';
import 'package:suc_khoe/core/utils/user_prefs.dart';
import 'package:suc_khoe/features/activity/data/daily_activity.dart';
import 'package:suc_khoe/features/activity/data/meal_log.dart';
import 'package:suc_khoe/features/activity/data/meal_service.dart';
import 'package:suc_khoe/features/activity/data/step_service.dart';
import 'package:suc_khoe/features/activity/presentation/widgets/realtime_activity_card.dart';
import 'package:suc_khoe/features/activity/tracking/activity_sensors.dart';
import 'package:suc_khoe/features/activity/tracking/gps_tracker.dart';
import 'package:suc_khoe/features/activity/tracking/step_tracking_provider.dart';
import 'package:suc_khoe/features/auth/data/auth_service.dart';
import 'package:suc_khoe/shared/widgets/gps_status_chip.dart';
import 'package:suc_khoe/shared/widgets/step_progress_circle.dart';

class _FakeSensors implements ActivitySensors {
  final raw = StreamController<int>.broadcast();
  final pedestrian = StreamController<String>.broadcast();

  @override
  bool get isSupported => true;

  @override
  Future<bool> ensurePermission() async => true;

  @override
  Future<InitialStepSnapshot?> queryInitialSteps() async => null;

  @override
  Stream<int> rawSteps() => raw.stream;

  @override
  Stream<String> pedestrianStatus() => pedestrian.stream;
}

class _FakeGps extends GpsTracker {
  GpsStatus next = GpsStatus.active;
  int locationSettingsCalls = 0;
  int appSettingsCalls = 0;

  @override
  Future<GpsStatus> start({bool requestPermission = true}) async =>
      debugSetStatus(next);

  @override
  Future<void> stop({bool keepStatus = false}) async {
    if (!keepStatus) debugSetStatus(GpsStatus.off);
  }

  @override
  Future<bool> openLocationSettings() async {
    locationSettingsCalls++;
    return true;
  }

  @override
  Future<bool> openAppSettings() async {
    appSettingsCalls++;
    return true;
  }
}

void main() {
  group('UnitsUtils distance formatting', () {
    late Directory tempDir;
    late Box<dynamic> meta;
    late UserPrefs prefs;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('suc_khoe_units_');
      Hive.init(tempDir.path);
      meta = await Hive.openBox<dynamic>('meta_units');
      prefs = UserPrefs(metaBox: meta);
    });

    tearDown(() async {
      await Hive.close();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('formatDistanceKm hỗ trợ cả km và dặm (mi)', () async {
      expect(UnitsUtils.formatDistanceKm(2.5, prefs), '2.50 km');
      await prefs.setDistanceUnit('mi');
      expect(UnitsUtils.formatDistanceKm(1.0, prefs), '0.62 dặm');
    });

    test(
      'formatDistanceFromSteps ưu tiên sải chân hiệu chỉnh, sau đó chiều cao/giới tính',
      () async {
        // Mặc định chưa có chiều cao hay sải hiệu chỉnh -> 0.75 m/bước
        expect(UnitsUtils.formatDistanceFromSteps(1000, prefs), '0.75 km');

        // Có chiều cao 180 cm, Nam -> 1.8 * 0.415 = 0.747 m/bước
        await prefs.setGender('Nam');
        expect(
          UnitsUtils.formatDistanceFromSteps(1000, prefs, heightCm: 180),
          '0.75 km',
        );

        // Có sải chân hiệu chỉnh GPS 0.82 m/bước -> ưu tiên 0.82
        await prefs.setCalibratedStrideM(0.82);
        expect(
          UnitsUtils.formatDistanceFromSteps(1000, prefs, heightCm: 160),
          '0.82 km',
        );
      },
    );
  });

  group('StepProgressCircle realtime animation', () {
    testWidgets(
      'cập nhật bước chân realtime KHÔNG reset số bước về 0 giữa chừng',
      (tester) async {
        final stepsNotifier = ValueNotifier<int>(1000);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(
              body: SizedBox(
                width: 360,
                child: ValueListenableBuilder<int>(
                  valueListenable: stepsNotifier,
                  builder: (context, steps, _) => StepProgressCircle(
                    steps: steps,
                    goal: 6000,
                    caloriesBurned: steps * 0.04,
                    caloriesEaten: 450,
                    distanceText: '0.75 km',
                    walkingStatus: WalkingStatus.walking,
                    gpsStatus: GpsStatus.active,
                    gpsEnabled: true,
                  ),
                ),
              ),
            ),
          ),
        );

        // Hoàn tất animation mở đầu 0 -> 1000
        await tester.pumpAndSettle();
        expect(find.text('1000'), findsOneWidget);
        expect(find.text('GPS · Bật'), findsOneWidget);
        expect(find.text('Đang đi bộ'), findsOneWidget);

        // Nhảy realtime 1000 -> 1100
        stepsNotifier.value = 1100;
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));

        // Đảm bảo giữa chừng số hiển thị KHÔNG bao giờ tụt về 0
        expect(find.text('0'), findsNothing);

        // Chờ animation 350ms kết thúc -> đạt đúng 1100
        await tester.pumpAndSettle();
        expect(find.text('1100'), findsOneWidget);
        stepsNotifier.dispose();
      },
    );

    testWidgets('hiển thị gọn đẹp ở cả Dark Mode trên màn hình rộng 360dp', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(
            body: SizedBox(
              width: 360,
              child: StepProgressCircle(
                steps: 4250,
                goal: 6000,
                activeMinutes: 42,
                caloriesBurned: 195,
                caloriesEaten: 1120,
                distanceText: '3.18 km',
                walkingStatus: WalkingStatus.stopped,
                gpsStatus: GpsStatus.acquiring,
                gpsEnabled: true,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('4250'), findsOneWidget);
      expect(find.text('GPS · Đang dò'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('GpsStatusChip & RealtimeActivityCard', () {
    late Directory tempDir;
    late Box<dynamic> meta;
    late Box<DailyActivity> actBox;
    late Box<MealLog> mealBox;
    late AuthService auth;
    late MealService meals;
    late StepService stepSvc;
    late UserPrefs prefs;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('suc_khoe_ui_');
      Hive.init(tempDir.path);
      if (!Hive.isAdapterRegistered(3)) {
        Hive.registerAdapter(DailyActivityAdapter());
      }
      if (!Hive.isAdapterRegistered(4)) {
        Hive.registerAdapter(MealLogAdapter());
      }
      meta = await Hive.openBox<dynamic>('meta_ui_test');
      actBox = await Hive.openBox<DailyActivity>('act_ui_test');
      mealBox = await Hive.openBox<MealLog>('meal_ui_test');
      auth = AuthService(metaBox: meta, isFirebaseConfigured: false);
      meals = MealService(box: mealBox, auth: auth);
      stepSvc = StepService(
        activities: actBox,
        meta: meta,
        auth: auth,
        meals: meals,
      );
      prefs = UserPrefs(metaBox: meta);
    });

    tearDown(() async {
      await Hive.close();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    testWidgets('GpsStatusChip hiển thị đầy đủ trạng thái & gọi onTap', (
      tester,
    ) async {
      var tapped = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: Column(
              children: [
                GpsStatusChip(
                  status: GpsStatus.off,
                  onTap: () => tapped++,
                ),
                const GpsStatusChip(status: GpsStatus.active, gpsEnabled: true),
                const GpsStatusChip(status: GpsStatus.serviceDisabled),
                const GpsStatusChip(status: GpsStatus.permissionDeniedForever),
              ],
            ),
          ),
        ),
      );

      expect(find.text('GPS · Tắt'), findsOneWidget);
      expect(find.text('GPS · Bật'), findsOneWidget);
      expect(find.text('Dịch vụ GPS tắt'), findsOneWidget);
      expect(find.text('Mở cài đặt GPS'), findsOneWidget);

      await tester.tap(find.text('GPS · Tắt'));
      expect(tapped, 1);
    });

    testWidgets(
      'RealtimeActivityCard tự nhảy số bước & bật/tắt GPS từ StepTrackingProvider',
      (tester) async {
        final sensors = _FakeSensors();
        final gps = _FakeGps();
        var clock = DateTime(2026, 6, 1, 9, 0);

        final provider = StepTrackingProvider(
          steps: stepSvc,
          prefs: prefs,
          sensors: sensors,
          gps: gps,
          clock: () => clock,
          observeLifecycle: false,
        );

        try {
          await tester.runAsync(() => provider.start());

          await tester.pumpWidget(
            ChangeNotifierProvider<StepTrackingProvider>.value(
              value: provider,
              child: MaterialApp(
                theme: AppTheme.lightTheme,
                home: Scaffold(
                  body: SingleChildScrollView(
                    child: SizedBox(
                      width: 360,
                      child: RealtimeActivityCard(
                        prefs: prefs,
                        caloriesEaten: 620,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('GPS · Tắt'), findsOneWidget);

          // Giả lập bước chân realtime từ cảm biến: 100 -> 145 (+45 bước trong 15 giây)
          await tester.runAsync(() async {
            sensors.raw.add(100);
            await Future<void>.delayed(Duration.zero);
            clock = clock.add(const Duration(seconds: 15));
            sensors.raw.add(145);
            await Future<void>.delayed(const Duration(milliseconds: 30));
          });
          await tester.pumpAndSettle();

          expect(find.text('45'), findsOneWidget);

          // Bật GPS qua StepTrackingProvider và xác nhận UI đổi sang "GPS · Bật"
          await tester.runAsync(() => provider.setGpsEnabled(true));
          await tester.pumpAndSettle();

          expect(find.text('GPS · Bật'), findsOneWidget);
          expect(tester.takeException(), isNull);
        } finally {
          await tester.runAsync(() async {
            await provider.stop();
            provider.dispose();
            await sensors.raw.close();
            await sensors.pedestrian.close();
          });
        }
      },
    );
  });
}
