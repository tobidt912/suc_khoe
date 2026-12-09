import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart';

import '../../../core/utils/date_utils.dart';
import '../../../core/utils/user_prefs.dart';
import '../../records/data/health_record.dart';
import '../../records/data/record_repository.dart';
import '../data/daily_activity.dart';
import '../data/step_service.dart';
import 'activity_metrics.dart';
import 'activity_sensors.dart';
import 'gps_noise_filter.dart';
import 'gps_tracker.dart';
import 'step_fusion_engine.dart';

export 'gps_noise_filter.dart' show MotionClass;
export 'gps_tracker.dart' show GpsStatus, GpsStatusX;
export 'step_fusion_engine.dart' show StepSource;

/// Trạng thái cảm biến đếm bước.
enum StepSensorStatus { initializing, active, permissionDenied, unavailable }

/// Trạng thái đi bộ (từ Pedometer.pedestrianStatusStream, bổ sung bằng GPS).
enum WalkingStatus { walking, stopped, unknown }

/// Nguồn sự thật realtime cho bước chân / quãng đường / calo / phút vận động HÔM NAY.
///
/// - Là nơi DUY NHẤT nghe `Pedometer.stepCountStream`, `pedestrianStatusStream` và luồng GPS.
/// - `notifyListeners()` ngay mỗi sự kiện (gộp trong 1 microtask) → UI cập nhật không cần reload.
/// - Là writer DUY NHẤT của steps/distanceKm/activeMinutes/caloriesBurned hôm nay trong Hive:
///   ghi ≤ 1 lần / [persistInterval] hoặc khi lệch ≥ [persistStepDelta] bước, và luôn ghi khi
///   app vào nền, khi đổi ngày, khi dừng. Sau mỗi lần ghi gọi [onPersisted].
/// - Không tự chạy trong constructor: gọi [start] khi giao diện chính đã sẵn sàng.
class StepTrackingProvider extends ChangeNotifier with WidgetsBindingObserver {
  StepTrackingProvider({
    required StepService steps,
    required UserPrefs prefs,
    RecordRepository? records,
    double? Function()? heightCm,
    Future<double?> Function()? weightKgLoader,
    ActivitySensors? sensors,
    GpsTracker? gps,
    DateTime Function()? clock,
    this.persistInterval = const Duration(seconds: 10),
    this.persistStepDelta = 25,
    this.strideSaveInterval = const Duration(seconds: 60),
    Duration? walkingIdleTimeout,
    bool observeLifecycle = true,
  }) : _steps = steps,
       _prefs = prefs,
       _records = records,
       _heightCm = heightCm,
       _weightLoader = weightKgLoader,
       _sensors =
           sensors ??
           PedometerActivitySensors(permission: steps.ensurePermission),
       _gps = gps ?? GpsTracker(),
       _clock = clock ?? DateTime.now,
       walkingIdleTimeout =
           walkingIdleTimeout ??
           ((!kIsWeb && Platform.isIOS)
               ? const Duration(seconds: 7)
               : const Duration(seconds: 5)),
       _observeLifecycle = observeLifecycle;

  final StepService _steps;
  final UserPrefs _prefs;
  final RecordRepository? _records;
  final double? Function()? _heightCm;
  final Future<double?> Function()? _weightLoader;
  final ActivitySensors _sensors;
  final GpsTracker _gps;
  final DateTime Function() _clock;
  final bool _observeLifecycle;

  final Duration persistInterval;
  final int persistStepDelta;
  final Duration strideSaveInterval;

  /// Không có bước mới (và GPS không thấy đi bộ/chạy) trong khoảng này ⇒ tự chuyển "Đứng yên".
  /// Bước chân thật từ cảm biến là tín hiệu ưu tiên: nhiều máy Android phát `'stopped'` từ
  /// `pedestrianStatusStream` rồi KHÔNG phát lại `'walking'` dù bộ đếm bước vẫn tăng.
  final Duration walkingIdleTimeout;

  /// `'stopped'` từ pedestrianStatusStream bị bỏ qua nếu vừa có bước mới trong khoảng này.
  static const Duration _pedestrianStopGrace = Duration(seconds: 2);

  /// Gọi sau mỗi lần ghi Hive cho NGÀY HÔM NAY (app nối vào
  /// `ActivityCubit.applyLiveToday` và `GamificationCubit.onLiveActivity`).
  void Function(DailyActivity today)? onPersisted;

  late StepFusionEngine _engine = _newEngine(null, null);
  DateTime _day = startOfDay(DateTime.now());
  String _uid = '';

  StepSensorStatus _sensorStatus = StepSensorStatus.initializing;
  WalkingStatus _walkingStatus = WalkingStatus.unknown;
  GpsStatus _gpsStatus = GpsStatus.off;
  double? _weightKg;
  DailyActivity? _lastPersisted;

  bool _started = false;
  bool _disposed = false;
  bool _observing = false;
  bool _notifyScheduled = false;
  bool _dirty = false;
  bool _pedestrianListening = false;

  StreamSubscription<int>? _rawSub;
  StreamSubscription<String>? _pedSub;
  StreamSubscription<GpsUpdate>? _gpsUpdSub;
  StreamSubscription<GpsStatus>? _gpsStatusSub;
  Timer? _persistTimer;
  Timer? _tickTimer;
  Timer? _sensorProbeTimer;
  Timer? _walkingIdleTimer;

  /// Thời điểm gần nhất cảm biến báo bước mới hợp lệ (không tính lúc đang đi xe).
  DateTime? _lastStepAt;

  DateTime _lastPersistAt = DateTime.fromMillisecondsSinceEpoch(0);
  int _lastPersistedSteps = 0;
  double? _pendingStride;
  DateTime _lastStrideSaveAt = DateTime.fromMillisecondsSinceEpoch(0);
  Future<void> _persistChain = Future<void>.value();

  // ---------------------------------------------------------------------------
  // State (getter)
  // ---------------------------------------------------------------------------

  int get steps => _engine.steps;
  double get distanceKm => _engine.distanceKm;
  double get caloriesKcal => ActivityMetrics.caloriesKcal(
    steps: _engine.steps,
    distanceKm: _engine.distanceKm,
    weightKg: _weightKg,
  );
  int get activeMinutes => _engine.activeMinutes;
  int get excludedSteps => _engine.excludedSteps;

  WalkingStatus get walkingStatus {
    if (_engine.inVehicle) return WalkingStatus.stopped;
    // Vừa có bước chân thật ⇒ luôn "Đang đi bộ" (GPS đứng yên trong nhà không ghi đè được).
    if (_hasRecentStep(_clock(), walkingIdleTimeout)) {
      return WalkingStatus.walking;
    }
    if (_walkingStatus != WalkingStatus.unknown) return _walkingStatus;
    if (_gpsStatus.isTracking) {
      final m = _engine.motion;
      if (m == MotionClass.walking || m == MotionClass.running) {
        return WalkingStatus.walking;
      }
      if (m == MotionClass.stationary) return WalkingStatus.stopped;
    }
    return WalkingStatus.unknown;
  }

  StepSensorStatus get sensorStatus => _sensorStatus;
  GpsStatus get gpsStatus => _gpsStatus;

  /// Người dùng đã bật GPS trong app (pref), có thể chưa chạy được vì quyền/dịch vụ.
  bool get gpsEnabled => _prefs.gpsTrackingEnabled;
  bool get inVehicle => _engine.inVehicle;
  MotionClass get motion => _engine.motion;

  double get currentSpeedKmh {
    if (!_gpsStatus.isTracking) return 0;
    final u = _gps.lastUpdate;
    return u == null ? 0 : u.speedMps * 3.6;
  }

  double get strideM => _engine.strideM;
  bool get strideCalibrated => _engine.strideCalibrated;
  StepSource get stepSource => _engine.source;
  double? get weightKg => _weightKg;
  DateTime get day => _day;
  bool get isStarted => _started;
  DailyActivity? get lastPersisted => _lastPersisted;

  /// Ảnh chụp dạng [DailyActivity] (chưa chắc đã ghi Hive) — tiện cho UI/kiểm thử.
  DailyActivity get liveToday {
    final base = _lastPersisted;
    final now = _clock();
    return DailyActivity(
      id: DailyActivity.buildId(_uid, _day),
      userId: _uid,
      date: _day,
      steps: steps,
      caloriesBurned: caloriesKcal,
      caloriesEaten: base != null && isSameDay(base.date, _day)
          ? base.caloriesEaten
          : 0,
      updatedAt: now,
      distanceKm: distanceKm,
      activeMinutes: activeMinutes,
    );
  }

  // ---------------------------------------------------------------------------
  // Điều khiển
  // ---------------------------------------------------------------------------

  /// Bắt đầu theo dõi (idempotent). An toàn trên emulator / máy không cảm biến / test.
  Future<void> start() async {
    if (_started || _disposed) return;
    _started = true;
    if (_observeLifecycle && !_observing) {
      try {
        WidgetsBinding.instance.addObserver(this);
        _observing = true;
      } catch (_) {}
    }
    await _loadFromStore(keepHigherLive: false, initial: true);
    if (_disposed) return;
    _gpsUpdSub ??= _gps.updates.listen(_onGpsUpdate);
    _gpsStatusSub ??= _gps.statusStream.listen(_onGpsStatus);
    _tickTimer ??= Timer.periodic(
      const Duration(seconds: 30),
      (_) => _onTick(),
    );
    await _startSensors();
    if (_disposed) return;
    if (_prefs.gpsTrackingEnabled) {
      await _gps.start(requestPermission: false);
    }
    _scheduleNotify();
  }

  /// Dừng theo dõi (không đổi tùy chọn GPS), ghi lại số liệu.
  Future<void> stop() async {
    if (!_started) return;
    _started = false;
    await _rawSub?.cancel();
    _rawSub = null;
    await _pedSub?.cancel();
    _pedSub = null;
    _pedestrianListening = false;
    _sensorProbeTimer?.cancel();
    _sensorProbeTimer = null;
    _tickTimer?.cancel();
    _tickTimer = null;
    _resetWalking();
    await _gps.stop();
    _engine.onGpsStopped();
    await flush(writeCursor: true);
    if (_observing) {
      try {
        WidgetsBinding.instance.removeObserver(this);
      } catch (_) {}
      _observing = false;
    }
    _scheduleNotify();
  }

  /// Bật/tắt GPS. Trả về true nếu GPS thực sự đang chạy (đang dò hoặc đã khóa tín hiệu).
  Future<bool> setGpsEnabled(bool enabled) async {
    if (_disposed) return false;
    if (!enabled) {
      await _prefs.setGpsTrackingEnabled(false);
      await _gps.stop();
      _engine.onGpsStopped();
      _gpsStatus = GpsStatus.off;
      _scheduleNotify();
      return false;
    }
    final st = await _gps.start(requestPermission: true);
    final ok = st.isTracking;
    // Dịch vụ vị trí tắt: vẫn giữ lựa chọn bật để tự chạy khi người dùng bật lại vị trí.
    await _prefs.setGpsTrackingEnabled(ok || st == GpsStatus.serviceDisabled);
    if (!ok && st != GpsStatus.serviceDisabled) {
      await _gps.stop(keepStatus: true);
      _gpsStatus = st; // giữ lý do (từ chối quyền / gần đúng…) để UI hiển thị
    }
    _scheduleNotify();
    return ok;
  }

  Future<bool> openLocationSettings() => _gps.openLocationSettings();
  Future<bool> openAppSettings() => _gps.openAppSettings();

  /// Đọc lại Hive (sau import / dữ liệu remote / đổi tài khoản / đổi hồ sơ).
  /// [keepHigherLive] = true: giữ số lớn hơn giữa số đang chạy và số đã lưu.
  /// Truyền false khi nhập dữ liệu chế độ Ghi đè.
  Future<void> reloadFromStore({bool keepHigherLive = true}) async {
    if (_disposed) return;
    await _persistChain;
    await _loadFromStore(keepHigherLive: keepHigherLive, initial: false);
    if (_disposed) return;
    // Kéo làm mới cũng là cơ hội nối lại cảm biến bị ngắt và tính lại trạng thái đi/đứng.
    _restartSensorsIfNeeded();
    _evaluateWalkingIdle(_clock());
    final stored = _steps.storedFor(_day);
    if (stored == null || stored.steps != steps) {
      _dirty = true;
      await _persistNow();
    }
    _scheduleNotify();
  }

  /// Ghi Hive ngay (nếu có thay đổi) và chờ hoàn tất.
  Future<void> flush({bool writeCursor = false}) async {
    if (_dirty || writeCursor) {
      await _persistNow(writeCursor: writeCursor);
    } else {
      await _persistChain;
    }
  }

  // ---------------------------------------------------------------------------
  // Vòng đời
  // ---------------------------------------------------------------------------

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_disposed || !_started) return;
    switch (state) {
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        unawaited(flush(writeCursor: true));
        if (_gps.isRunning || _gpsStatus.isTracking) {
          unawaited(_gps.stop());
          _engine.onGpsStopped();
        }
      case AppLifecycleState.resumed:
        final now = _clock();
        _checkDay(now);
        // Cảm biến bước bị ngắt khi app ở nền / lỗi tạm thời ⇒ thử nối lại.
        _restartSensorsIfNeeded();
        // Đồng bộ lại bước đã đi trong lúc app chạy nền trên iOS (CoreMotion).
        unawaited(_bootstrapInitialSteps());
        // Timer có thể không chạy khi app bị treo ở nền ⇒ tính lại trạng thái đứng yên ngay.
        _evaluateWalkingIdle(now);
        if (_prefs.gpsTrackingEnabled && !_gps.isRunning) {
          unawaited(_gps.start(requestPermission: false));
        }
        _scheduleNotify();
      case AppLifecycleState.inactive:
        // Hộp thoại xin quyền cũng gây inactive → không dừng GPS ở đây.
        break;
    }
  }

  @override
  void dispose() {
    if (_disposed) return;
    if (_started && _dirty) {
      // Ghi nốt (không chờ) trước khi hủy.
      unawaited(_persistNow(writeCursor: true));
    }
    _disposed = true;
    _started = false;
    _rawSub?.cancel();
    _pedSub?.cancel();
    _gpsUpdSub?.cancel();
    _gpsStatusSub?.cancel();
    _persistTimer?.cancel();
    _tickTimer?.cancel();
    _sensorProbeTimer?.cancel();
    _walkingIdleTimer?.cancel();
    _walkingIdleTimer = null;
    if (_observing) {
      try {
        WidgetsBinding.instance.removeObserver(this);
      } catch (_) {}
      _observing = false;
    }
    _gps.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // Nội bộ
  // ---------------------------------------------------------------------------

  StepFusionEngine _newEngine(DailyActivity? stored, StepCursor? cursor) {
    final strides = _currentStrides();
    var alreadyCounted = 0;
    int? lastRaw;
    DateTime? lastRawAt;
    if (cursor != null) {
      lastRaw = cursor.raw;
      lastRawAt = cursor.at;
      alreadyCounted = (stored?.steps ?? 0) - cursor.net;
      if (alreadyCounted < 0) alreadyCounted = 0;
    }
    return StepFusionEngine(
      strideM: strides.$1,
      referenceStrideM: strides.$2,
      strideCalibrated: strides.$3,
      initialSteps: stored?.steps ?? 0,
      initialDistanceKm: stored?.distanceKm ?? 0,
      initialActiveMinutes: stored?.activeMinutes ?? 0,
      lastRaw: lastRaw,
      lastRawAt: lastRawAt,
      alreadyCountedSinceCursor: alreadyCounted,
    );
  }

  /// (sải chân hiệu dụng, sải chân theo chiều cao, đã hiệu chỉnh?)
  (double, double, bool) _currentStrides() {
    double? h;
    try {
      h = _heightCm?.call();
    } catch (_) {}
    final gender = _prefs.gender;
    final calibrated = _prefs.calibratedStrideM;
    final reference = ActivityMetrics.strideFromHeight(
      heightCm: h,
      gender: gender,
    );
    final effective = ActivityMetrics.effectiveStride(
      heightCm: h,
      gender: gender,
      calibratedStrideM: calibrated,
    );
    return (
      effective,
      reference,
      ActivityMetrics.isValidCalibratedStride(calibrated),
    );
  }

  Future<void> _loadFromStore({
    required bool keepHigherLive,
    required bool initial,
  }) async {
    final now = _clock();
    final uidChanged = _uid != _steps.userId;
    _uid = _steps.userId;
    _day = startOfDay(now);
    final stored = _steps.storedFor(now);
    if (initial) {
      final c = _steps.readCursor();
      final cursor =
          (c != null &&
              c.dayKey == DailyActivity.dateKey(now) &&
              c.userId == _uid)
          ? c
          : null;
      final prevRaw = _engine.lastRaw;
      final prevRawAt = _engine.lastRawAt;
      _engine = _newEngine(stored, cursor);
      if (cursor == null && prevRaw != null) {
        // Giữ mốc cảm biến của phiên hiện tại (nếu có).
        _engine = StepFusionEngine(
          strideM: _engine.strideM,
          referenceStrideM: _currentStrides().$2,
          strideCalibrated: _engine.strideCalibrated,
          initialSteps: stored?.steps ?? 0,
          initialDistanceKm: stored?.distanceKm ?? 0,
          initialActiveMinutes: stored?.activeMinutes ?? 0,
          lastRaw: prevRaw,
          lastRawAt: prevRawAt,
        );
      }
    } else {
      final strides = _currentStrides();
      _engine.updateStride(
        strides.$1,
        referenceStrideM: strides.$2,
        calibrated: strides.$3,
      );
      _engine.loadStored(
        steps: stored?.steps ?? 0,
        distanceKm: stored?.distanceKm ?? 0,
        activeMinutes: stored?.activeMinutes ?? 0,
        // Đổi tài khoản: luôn lấy số của tài khoản mới.
        keepHigherLive: keepHigherLive && !uidChanged,
      );
    }
    _lastPersisted = stored;
    _lastPersistedSteps = stored?.steps ?? 0;
    await _loadWeight();
  }

  Future<void> _loadWeight() async {
    try {
      final loader = _weightLoader;
      if (loader != null) {
        _weightKg = await loader();
        return;
      }
      final repo = _records;
      if (repo != null) {
        final list = await repo.getRecords(type: HealthMetricType.weight);
        _weightKg = list.isEmpty ? null : list.first.value;
      }
    } catch (_) {
      // Giữ cân nặng cũ nếu lỗi đọc.
    }
  }

  Future<void> _startSensors() async {
    if (!_sensors.isSupported) {
      _sensorStatus = StepSensorStatus.unavailable;
      _engine.setSensorAvailable(false);
      _scheduleNotify();
      return;
    }
    bool granted;
    try {
      granted = await _sensors.ensurePermission();
    } catch (_) {
      granted = false;
    }
    if (_disposed || !_started) return;
    if (!granted) {
      _sensorStatus = StepSensorStatus.permissionDenied;
      _engine.setSensorAvailable(false);
      _scheduleNotify();
      return;
    }
    // Trên iOS, đọc nhanh mốc CoreMotion + bước hôm nay trước khi nghe stream
    // để không bỏ sót cụm bước đầu tiên và cập nhật tức thì bước đi khi app đóng.
    await _bootstrapInitialSteps();
    if (_disposed || !_started) return;
    try {
      _rawSub = _sensors.rawSteps().listen(
        _onRaw,
        onError: (Object _) => _onSensorError(),
        cancelOnError: true,
      );
      // Nghe ngay trạng thái đi bộ/đứng yên (CMPedometerEvent trên iOS báo 'walking'
      // nhanh hơn nhiều so với luồng đếm bước); nếu máy không có cảm biến sẽ tự hủy ở _onSensorError.
      _listenPedestrian();
      // Không lỗi sau 2 giây ⇒ coi như cảm biến hoạt động & sẵn sàng ở trạng thái đứng yên.
      _sensorProbeTimer?.cancel();
      _sensorProbeTimer = Timer(const Duration(seconds: 2), () {
        if (_rawSub != null && _sensorStatus == StepSensorStatus.initializing) {
          _sensorStatus = StepSensorStatus.active;
          if (_walkingStatus == WalkingStatus.unknown) {
            _walkingStatus = WalkingStatus.stopped;
          }
          _scheduleNotify();
        }
      });
    } catch (_) {
      _onSensorError();
    }
  }

  Future<void> _bootstrapInitialSteps() async {
    if (_disposed || !_started) return;
    InitialStepSnapshot? snap;
    try {
      snap = await _sensors.queryInitialSteps();
    } catch (_) {
      return;
    }
    if (snap == null || _disposed || !_started) return;
    final now = _clock();
    _checkDay(now);
    final beforeSteps = _engine.steps;
    final hadBaseline = _engine.lastRaw != null;
    if (!hadBaseline) {
      _engine.seedBaseline(snap.sinceBootSteps, now);
    } else if (snap.sinceBootSteps > _engine.lastRaw!) {
      _engine.onRawSteps(snap.sinceBootSteps, now);
    }
    final today = snap.todaySteps;
    if (today != null && today > _engine.steps) {
      _engine.loadStored(
        steps: today,
        distanceKm: ActivityMetrics.distanceKmFromSteps(today, _engine.strideM),
        activeMinutes: ActivityMetrics.fallbackActiveMinutes(today),
        keepHigherLive: true,
      );
    }
    if (_sensorStatus == StepSensorStatus.initializing) {
      _sensorStatus = StepSensorStatus.active;
    }
    if (_engine.steps != beforeSteps) {
      _afterChange(now);
    } else {
      _scheduleNotify();
    }
  }

  void _onSensorError() {
    _rawSub?.cancel();
    _rawSub = null;
    _pedSub?.cancel();
    _pedSub = null;
    _pedestrianListening = false;
    _sensorStatus = StepSensorStatus.unavailable;
    _engine.setSensorAvailable(false);
    _scheduleNotify();
  }

  void _listenPedestrian() {
    if (_pedestrianListening || _disposed) return;
    _pedestrianListening = true;
    try {
      _pedSub = _sensors.pedestrianStatus().listen((status) {
        final now = _clock();
        _checkDay(now);
        switch (status) {
          case 'walking':
            _markWalking(now);
          case 'stopped':
            // TYPE_STEP_DETECTOR hay báo 'stopped' nhiễu / trễ: nếu vừa có bước thật thì bỏ qua,
            // timer rảnh (walkingIdleTimeout) sẽ tự chuyển đứng yên khi hết bước.
            if (_hasRecentStep(now, _pedestrianStopGrace)) break;
            _setStopped(now);
          default:
            if (_hasRecentStep(now, walkingIdleTimeout)) break;
            _engine.onPedestrianStatus(status, now);
            _walkingStatus = WalkingStatus.unknown;
        }
        _afterChange(now);
      }, onError: (Object _) {});
    } catch (_) {}
  }

  void _onRaw(int raw) {
    if (_disposed) return;
    final now = _clock();
    _checkDay(now);
    final before = _engine.steps;
    _engine.onRawSteps(raw, now);
    final added = _engine.steps - before;
    if (_sensorStatus != StepSensorStatus.active) {
      _sensorStatus = StepSensorStatus.active;
    }
    // Bước chân thật là tín hiệu ưu tiên: luôn kéo trạng thái về "Đang đi bộ"
    // kể cả khi pedestrianStatusStream đã kẹt ở 'stopped'.
    if (added > 0 && !_engine.inVehicle) {
      _lastStepAt = now;
      _markWalking(now);
    }
    // Chỉ nghe trạng thái đi bộ khi chắc chắn máy có cảm biến bước (tránh lỗi trên emulator).
    _listenPedestrian();
    _afterChange(now);
  }

  void _onGpsUpdate(GpsUpdate u) {
    if (_disposed) return;
    final now = _clock();
    _checkDay(now);
    _engine.onGpsUpdate(u);
    final moving =
        u.motion == MotionClass.walking || u.motion == MotionClass.running;
    if (!u.inVehicle && u.delta != null && moving) {
      _markWalking(now);
    }
    // GPS 'stationary' (đi chậm / trong nhà) KHÔNG ghi đè trạng thái đi bộ:
    // chỉ timer rảnh (không còn bước thật) mới chuyển sang đứng yên.
    _afterChange(now);
  }

  // ---------------------------------------------------------------------------
  // Trạng thái đi bộ / đứng yên
  // ---------------------------------------------------------------------------

  bool _hasRecentStep(DateTime now, Duration window) {
    final last = _lastStepAt;
    return last != null && now.difference(last) < window;
  }

  bool get _gpsSeesMovement =>
      _gpsStatus.isTracking &&
      !_engine.inVehicle &&
      (_engine.motion == MotionClass.walking ||
          _engine.motion == MotionClass.running);

  /// Chuyển "Đang đi bộ", đồng bộ engine (để phút vận động vẫn tính đúng khi
  /// pedestrianStatusStream không hoạt động) và hẹn giờ tự chuyển đứng yên.
  void _markWalking(DateTime now) {
    _engine.onPedestrianStatus('walking', now);
    _walkingStatus = WalkingStatus.walking;
    _restartWalkingIdleTimer();
  }

  void _setStopped(DateTime now) {
    _walkingIdleTimer?.cancel();
    _walkingIdleTimer = null;
    _engine.onPedestrianStatus('stopped', now);
    _walkingStatus = WalkingStatus.stopped;
  }

  void _restartWalkingIdleTimer() {
    _walkingIdleTimer?.cancel();
    if (_disposed) return;
    _walkingIdleTimer = Timer(walkingIdleTimeout, _onWalkingIdleTimer);
  }

  void _onWalkingIdleTimer() {
    _walkingIdleTimer = null;
    if (_disposed || !_started) return;
    _evaluateWalkingIdle(_clock());
  }

  /// Đang "đi bộ" mà đã quá [walkingIdleTimeout] không có bước mới và GPS không thấy
  /// di chuyển ⇒ "Đứng yên". Nếu vẫn còn bước gần đây / GPS đang đi ⇒ hẹn lại.
  void _evaluateWalkingIdle(DateTime now) {
    if (_walkingStatus != WalkingStatus.walking) return;
    if (_hasRecentStep(now, walkingIdleTimeout) || _gpsSeesMovement) {
      _restartWalkingIdleTimer();
      return;
    }
    _setStopped(now);
    _scheduleNotify();
  }

  void _resetWalking() {
    _walkingIdleTimer?.cancel();
    _walkingIdleTimer = null;
    _lastStepAt = null;
    _walkingStatus = WalkingStatus.unknown;
  }

  /// Nối lại luồng bước chân nếu đã bị ngắt (không thử lại khi người dùng từ chối quyền).
  void _restartSensorsIfNeeded() {
    if (!_started || _disposed || _rawSub != null) return;
    if (_sensorStatus == StepSensorStatus.permissionDenied) return;
    if (!_sensors.isSupported) return;
    unawaited(_startSensors());
  }

  void _onGpsStatus(GpsStatus s) {
    if (_disposed) return;
    _gpsStatus = s;
    if (!s.isTracking) _engine.onGpsStopped();
    _scheduleNotify();
  }

  void _afterChange(DateTime now) {
    final stride = _engine.takeCalibratedStride();
    if (stride != null) _pendingStride = stride;
    _dirty = true;
    _scheduleNotify();
    _maybePersist(now);
  }

  void _maybePersist(DateTime now) {
    if ((_engine.steps - _lastPersistedSteps).abs() >= persistStepDelta) {
      unawaited(_persistNow());
      return;
    }
    if (_persistTimer != null) return;
    final elapsed = now.difference(_lastPersistAt);
    final wait = elapsed >= persistInterval
        ? Duration.zero
        : persistInterval - elapsed;
    _persistTimer = Timer(wait, () {
      _persistTimer = null;
      if (_dirty && !_disposed) unawaited(_persistNow());
    });
  }

  void _onTick() {
    if (_disposed) return;
    final now = _clock();
    _checkDay(now);
    if (_dirty && now.difference(_lastPersistAt) >= persistInterval) {
      unawaited(_persistNow());
    }
  }

  /// Phát hiện sang ngày mới: ghi số liệu ngày cũ, rồi bắt đầu ngày mới từ 0.
  void _checkDay(DateTime now) {
    if (isSameDay(now, _day)) return;
    _persistTimer?.cancel();
    _persistTimer = null;
    final oldSnap = _snapshot(writeCursor: false);
    _dirty = false;
    _persistChain = _persistChain
        .then((_) => _write(oldSnap))
        .catchError((Object _) {});
    _day = startOfDay(now);
    _engine.resetForNewDay();
    // Mốc "bước gần nhất" thuộc ngày cũ; trạng thái đi bộ vẫn do timer rảnh quyết định.
    _lastStepAt = null;
    final storedNew = _steps.storedFor(now, userId: _uid);
    if (storedNew != null) {
      _engine.loadStored(
        steps: storedNew.steps,
        distanceKm: storedNew.distanceKm,
        activeMinutes: storedNew.activeMinutes,
      );
    }
    _lastPersistedSteps = storedNew?.steps ?? 0;
    _dirty = true;
    _scheduleNotify();
  }

  _PersistSnapshot _snapshot({required bool writeCursor}) => _PersistSnapshot(
    day: _day,
    userId: _uid,
    steps: _engine.steps,
    distanceKm: _engine.distanceKm,
    activeMinutes: _engine.activeMinutes,
    caloriesKcal: caloriesKcal,
    lastRaw: _engine.lastRaw,
    lastRawAt: _engine.lastRawAt,
    writeCursor: writeCursor,
  );

  Future<void> _persistNow({bool writeCursor = false}) {
    _persistTimer?.cancel();
    _persistTimer = null;
    final snap = _snapshot(writeCursor: writeCursor);
    _dirty = false;
    _lastPersistedSteps = snap.steps;
    _lastPersistAt = _clock();
    _persistChain = _persistChain
        .then((_) => _write(snap))
        .catchError((Object _) {});
    return _persistChain;
  }

  Future<void> _write(_PersistSnapshot s) async {
    if (s.userId.isEmpty) return; // chưa đăng nhập: không ghi
    final a = await _steps.saveDay(
      s.day,
      userId: s.userId,
      steps: s.steps,
      distanceKm: s.distanceKm,
      activeMinutes: s.activeMinutes,
      caloriesBurned: s.caloriesKcal,
    );
    final raw = s.lastRaw;
    if (s.writeCursor && raw != null) {
      await _steps.writeCursor(
        StepCursor(
          raw: raw,
          at: s.lastRawAt ?? _clock(),
          dayKey: DailyActivity.dateKey(s.day),
          userId: s.userId,
          net: s.steps,
        ),
      );
    }
    final stride = _pendingStride;
    final now = _clock();
    if (stride != null &&
        (s.writeCursor ||
            now.difference(_lastStrideSaveAt) >= strideSaveInterval)) {
      _pendingStride = null;
      _lastStrideSaveAt = now;
      await _prefs.setCalibratedStrideM(stride);
    }
    if (_disposed) return;
    if (isSameDay(s.day, _day) && s.userId == _uid) {
      _lastPersisted = a;
      try {
        onPersisted?.call(a);
      } catch (_) {}
    }
  }

  void _scheduleNotify() {
    if (_notifyScheduled || _disposed) return;
    _notifyScheduled = true;
    scheduleMicrotask(() {
      _notifyScheduled = false;
      if (!_disposed) notifyListeners();
    });
  }
}

class _PersistSnapshot {
  const _PersistSnapshot({
    required this.day,
    required this.userId,
    required this.steps,
    required this.distanceKm,
    required this.activeMinutes,
    required this.caloriesKcal,
    required this.lastRaw,
    required this.lastRawAt,
    required this.writeCursor,
  });

  final DateTime day;
  final String userId;
  final int steps;
  final double distanceKm;
  final int activeMinutes;
  final double caloriesKcal;
  final int? lastRaw;
  final DateTime? lastRawAt;
  final bool writeCursor;
}
