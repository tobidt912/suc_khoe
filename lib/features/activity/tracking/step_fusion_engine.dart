import 'dart:math' as math;

import 'gps_noise_filter.dart';

/// Nguồn số bước đang dùng.
enum StepSource { pedometer, gpsEstimate, none }

/// Tham số thuật toán kết hợp Pedometer + GPS.
class FusionConfig {
  const FusionConfig({
    this.maxCadenceStepsPerSec = 4.5,
    this.activeMinuteSteps = 60,
    this.activeMinuteWalking = const Duration(seconds: 30),
    this.gpsClampLow = 0.5,
    this.gpsClampHigh = 1.6,
    this.windowMinDuration = const Duration(seconds: 60),
    this.windowMinSteps = 80,
    this.windowMaxDuration = const Duration(minutes: 5),
    this.windowMinGpsUpdates = 3,
    this.calibrationMinDistanceM = 100,
    this.calibrationMinSteps = 120,
    this.calibrationAlpha = 0.2,
    this.calibrationMaxDeviation = 0.4,
  });

  /// Nhịp bước phi sinh lý (bước/giây) — phần vượt bị loại.
  final double maxCadenceStepsPerSec;

  /// Phút có ≥ số bước này được tính là phút vận động.
  final int activeMinuteSteps;

  /// Hoặc trạng thái "đang đi bộ" kéo dài ≥ thời lượng này trong phút.
  final Duration activeMinuteWalking;

  /// Kẹp quãng đường GPS trong [low, high] × (bước × sải chân).
  final double gpsClampLow;
  final double gpsClampHigh;

  /// Cửa sổ so khớp GPS ↔ bước chân (tránh lệch pha vì GPS báo theo cụm).
  final Duration windowMinDuration;
  final int windowMinSteps;
  final Duration windowMaxDuration;
  final int windowMinGpsUpdates;

  /// Hiệu chỉnh sải chân: cần tích lũy đủ quãng đường & số bước đi bộ chất lượng tốt.
  final double calibrationMinDistanceM;
  final int calibrationMinSteps;

  /// EMA cho các lần hiệu chỉnh sau lần đầu.
  final double calibrationAlpha;

  /// Bỏ mẫu hiệu chỉnh lệch > 40% so với sải chân theo chiều cao.
  final double calibrationMaxDeviation;
}

/// Ảnh chụp trạng thái kết hợp (bất biến) cho UI / lưu trữ.
class FusionState {
  const FusionState({
    required this.steps,
    required this.distanceKm,
    required this.activeMinutes,
    required this.excludedSteps,
    required this.strideM,
    required this.source,
    required this.motion,
    required this.inVehicle,
    required this.lastRaw,
    required this.lastRawAt,
  });

  final int steps;
  final double distanceKm;
  final int activeMinutes;

  /// Số bước bị loại trong phiên (đi xe / nhịp phi sinh lý).
  final int excludedSteps;
  final double strideM;
  final StepSource source;
  final MotionClass motion;
  final bool inVehicle;

  /// Giá trị bộ đếm cảm biến (từ lúc khởi động máy) gần nhất đã xử lý.
  final int? lastRaw;
  final DateTime? lastRawAt;
}

/// Thuật toán kết hợp Pedometer + GPS, THUẦN (không I/O, không timer) để test được.
///
/// - Nguồn bước chính là bộ đếm phần cứng (giá trị cộng dồn từ lúc khởi động máy):
///   engine chỉ cộng phần chênh lệch (delta) giữa 2 lần đọc, nên không double-count.
/// - Bước phát sinh khi đang đi xe (theo GPS) hoặc vượt nhịp sinh lý bị loại.
/// - Quãng đường cộng ngay theo `bước × sải chân` (UI realtime), rồi được hiệu chỉnh
///   theo GPS khi đóng mỗi cửa sổ ≥ 60 s / ≥ 80 bước có GPS chất lượng tốt (kẹp 0.5–1.6×).
/// - Sải chân tự hiệu chỉnh từ các cửa sổ đi bộ GPS tốt (≥ 100 m & ≥ 120 bước).
/// - Không có cảm biến bước: ước tính bước từ quãng đường GPS (đi bộ/chạy, không đi xe).
class StepFusionEngine {
  StepFusionEngine({
    required double strideM,
    double? referenceStrideM,
    bool strideCalibrated = false,
    int initialSteps = 0,
    double initialDistanceKm = 0,
    int initialActiveMinutes = 0,
    int? lastRaw,
    DateTime? lastRawAt,
    int alreadyCountedSinceCursor = 0,
    this.config = const FusionConfig(),
  }) : _stride = strideM,
       _referenceStride = referenceStrideM ?? strideM,
       _strideCalibrated = strideCalibrated,
       _sensorSteps = math.max(0, initialSteps),
       _distanceKm = math.max(0, initialDistanceKm),
       _activeMinutes = math.max(0, initialActiveMinutes),
       _lastRaw = lastRaw,
       _lastRawAt = lastRawAt,
       _alreadyCounted = math.max(0, alreadyCountedSinceCursor);

  final FusionConfig config;

  double _stride;
  double _referenceStride;
  bool _strideCalibrated;
  double? _pendingCalibratedStride;

  int _sensorSteps;
  double _gpsEstSteps = 0;
  int _excluded = 0;
  double _distanceKm;
  int _activeMinutes;

  int? _lastRaw;
  DateTime? _lastRawAt;
  int _alreadyCounted;

  /// null = chưa biết; true = đã nhận dữ liệu cảm biến; false = không có / bị từ chối.
  bool? _sensorAvailable;

  MotionClass _motion = MotionClass.unknown;
  bool _inVehicle = false;

  // Cửa sổ so khớp GPS ↔ bước.
  DateTime? _winStart;
  int _winSteps = 0;
  double _winStepDistM = 0;
  double _winGpsDistM = 0;
  int _winGpsUpdates = 0;
  bool _winBroken = false;
  bool _winAllWalking = true;

  // Tích lũy hiệu chỉnh sải chân qua nhiều cửa sổ liên tiếp.
  double _calDistM = 0;
  int _calSteps = 0;

  // Phút vận động.
  int? _minuteKey;
  int _minuteSteps = 0;
  bool _minuteCounted = false;
  DateTime? _walkingSince;

  // ---------------------------------------------------------------------------
  // Getters
  // ---------------------------------------------------------------------------

  int get steps => _sensorSteps + _gpsEstSteps.floor();
  double get distanceKm => _distanceKm;
  int get activeMinutes => _activeMinutes;
  int get excludedSteps => _excluded;
  double get strideM => _stride;
  bool get strideCalibrated => _strideCalibrated;
  bool get inVehicle => _inVehicle;
  MotionClass get motion => _motion;
  bool? get sensorAvailable => _sensorAvailable;
  int? get lastRaw => _lastRaw;
  DateTime? get lastRawAt => _lastRawAt;

  StepSource get source {
    if (_sensorAvailable == true) return StepSource.pedometer;
    if (_sensorAvailable == false && _gpsEstSteps > 0) {
      return StepSource.gpsEstimate;
    }
    if (_sensorAvailable == null) return StepSource.pedometer;
    return StepSource.none;
  }

  FusionState get state => FusionState(
    steps: steps,
    distanceKm: _distanceKm,
    activeMinutes: _activeMinutes,
    excludedSteps: _excluded,
    strideM: _stride,
    source: source,
    motion: _motion,
    inVehicle: _inVehicle,
    lastRaw: _lastRaw,
    lastRawAt: _lastRawAt,
  );

  /// Trả sải chân mới hiệu chỉnh (một lần), null nếu không có gì mới.
  double? takeCalibratedStride() {
    final v = _pendingCalibratedStride;
    _pendingCalibratedStride = null;
    return v;
  }

  // ---------------------------------------------------------------------------
  // Inputs
  // ---------------------------------------------------------------------------

  void setSensorAvailable(bool available) {
    _sensorAvailable = available;
  }

  /// Đặt mốc cảm biến phần cứng ban đầu (ví dụ đọc từ CoreMotion trước khi có bước đầu tiên)
  /// để cụm bước đầu tiên sau khi mở app được cộng ngay lập tức thay vì bị dùng làm mốc.
  void seedBaseline(int raw, DateTime t) {
    if (raw < 0) return;
    _sensorAvailable = true;
    if (_lastRaw == null) {
      _lastRaw = raw;
      _lastRawAt = t;
      _alreadyCounted = 0;
    }
  }

  void updateStride(
    double strideM, {
    double? referenceStrideM,
    bool? calibrated,
  }) {
    if (strideM.isFinite && strideM > 0) _stride = strideM;
    if (referenceStrideM != null &&
        referenceStrideM.isFinite &&
        referenceStrideM > 0) {
      _referenceStride = referenceStrideM;
    }
    if (calibrated != null) _strideCalibrated = calibrated;
  }

  /// Giá trị cộng dồn của cảm biến (bước từ lúc khởi động máy).
  FusionState onRawSteps(int raw, DateTime t) {
    if (raw < 0) return state;
    _sensorAvailable = true;
    final last = _lastRaw;
    final lastAt = _lastRawAt;
    _lastRaw = raw;
    _lastRawAt = t;
    if (last == null) {
      // Lần đọc đầu tiên (trong ngày/phiên chưa có mốc): chỉ đặt mốc.
      _alreadyCounted = 0;
      return state;
    }
    // raw < last ⇒ máy vừa khởi động lại, bộ đếm về 0.
    var delta = raw >= last ? raw - last : raw;
    if (_alreadyCounted > 0) {
      // Bù phần bước đã được cộng vào số đã lưu sau thời điểm lưu mốc (tránh đếm lặp).
      final used = math.min(_alreadyCounted, delta);
      delta -= used;
      _alreadyCounted = 0;
    }
    if (delta <= 0) return state;

    if (_inVehicle) {
      _excluded += delta;
      _breakWindow();
      return state;
    }

    var accepted = delta;
    if (lastAt != null) {
      final dtSec = math.max(1.0, t.difference(lastAt).inMilliseconds / 1000.0);
      final maxAllowed = (dtSec * config.maxCadenceStepsPerSec).ceil();
      if (accepted > maxAllowed) {
        _excluded += accepted - maxAllowed;
        accepted = maxAllowed;
      }
    }
    _applyAcceptedSteps(accepted, t);
    _maybeCloseWindow(t);
    return state;
  }

  FusionState onGpsUpdate(GpsUpdate u) {
    _motion = u.motion;
    _inVehicle = u.inVehicle;
    if (_inVehicle) _breakWindow();

    final d = u.delta;
    if (d != null) {
      final moving =
          d.motion == MotionClass.walking || d.motion == MotionClass.running;
      if (_sensorAvailable == false) {
        // Không có cảm biến bước: ước tính bước từ GPS.
        if (!_inVehicle && moving && _stride > 0) {
          final before = _gpsEstSteps.floor();
          _gpsEstSteps += d.distanceM / _stride;
          _distanceKm += d.distanceM / 1000.0;
          final added = _gpsEstSteps.floor() - before;
          if (added > 0) _accountMinute(added, u.time);
        }
        return state;
      }
      if (!_inVehicle) {
        _winStart ??= u.time;
        _winGpsDistM += d.distanceM;
        _winGpsUpdates++;
        if (!d.highQuality) _winBroken = true;
        if (d.motion != MotionClass.walking) _winAllWalking = false;
      }
    }
    _maybeCloseWindow(u.time);
    return state;
  }

  /// GPS tắt / mất tín hiệu: bỏ cờ đi xe, hủy cửa sổ đang so khớp.
  FusionState onGpsStopped() {
    _inVehicle = false;
    _motion = MotionClass.unknown;
    _breakWindow();
    return state;
  }

  /// 'walking' | 'stopped' | 'unknown' (Pedometer.pedestrianStatusStream).
  FusionState onPedestrianStatus(String status, DateTime t) {
    _rollMinute(t);
    if (status == 'walking') {
      _walkingSince ??= t;
      _checkMinuteActive(t);
    } else {
      _checkMinuteActive(t);
      _walkingSince = null;
    }
    return state;
  }

  /// Nạp lại số liệu đã lưu (sau import / remote / đổi tài khoản).
  /// [keepHigherLive] = true → giữ giá trị lớn hơn giữa số đang chạy và số đã lưu.
  void loadStored({
    required int steps,
    required double distanceKm,
    required int activeMinutes,
    bool keepHigherLive = true,
  }) {
    final frac = _gpsEstSteps - _gpsEstSteps.floor();
    final live = this.steps;
    final target = keepHigherLive ? math.max(live, steps) : math.max(0, steps);
    _sensorSteps = target;
    _gpsEstSteps = frac;
    _distanceKm = keepHigherLive
        ? math.max(_distanceKm, distanceKm)
        : math.max(0, distanceKm);
    _activeMinutes = keepHigherLive
        ? math.max(_activeMinutes, activeMinutes)
        : math.max(0, activeMinutes);
    _alreadyCounted = 0;
    _breakWindow();
  }

  /// Sang ngày mới: số liệu về 0, GIỮ mốc cảm biến để bước sau nửa đêm thuộc ngày mới.
  void resetForNewDay() {
    _sensorSteps = 0;
    _gpsEstSteps = 0;
    _excluded = 0;
    _distanceKm = 0;
    _activeMinutes = 0;
    _alreadyCounted = 0;
    _minuteKey = null;
    _minuteSteps = 0;
    _minuteCounted = false;
    _breakWindow();
  }

  // ---------------------------------------------------------------------------
  // Internals
  // ---------------------------------------------------------------------------

  void _applyAcceptedSteps(int n, DateTime t) {
    if (n <= 0) return;
    _sensorSteps += n;
    final dM = n * _stride;
    _distanceKm += dM / 1000.0;
    _winStart ??= t;
    _winSteps += n;
    _winStepDistM += dM;
    _accountMinute(n, t);
  }

  void _maybeCloseWindow(DateTime t) {
    final start = _winStart;
    if (start == null) return;
    final age = t.difference(start);
    if (age < config.windowMinDuration || _winSteps < config.windowMinSteps) {
      if (age > config.windowMaxDuration) _breakWindow();
      return;
    }
    final good =
        !_winBroken &&
        _winGpsUpdates >= config.windowMinGpsUpdates &&
        _winGpsDistM > 0 &&
        _winStepDistM > 0;
    if (good) {
      final corrected = _winGpsDistM
          .clamp(
            config.gpsClampLow * _winStepDistM,
            config.gpsClampHigh * _winStepDistM,
          )
          .toDouble();
      _distanceKm = math.max(
        0,
        _distanceKm + (corrected - _winStepDistM) / 1000.0,
      );
      if (_winAllWalking) {
        _calDistM += _winGpsDistM;
        _calSteps += _winSteps;
        _maybeCalibrate();
      } else {
        _calDistM = 0;
        _calSteps = 0;
      }
    } else {
      _calDistM = 0;
      _calSteps = 0;
    }
    _resetWindow();
  }

  void _maybeCalibrate() {
    if (_calDistM < config.calibrationMinDistanceM ||
        _calSteps < config.calibrationMinSteps) {
      return;
    }
    final obs = _calDistM / _calSteps;
    _calDistM = 0;
    _calSteps = 0;
    if (!obs.isFinite || obs < 0.40 || obs > 1.20) return;
    final ref = _referenceStride;
    if (ref > 0 && (obs - ref).abs() / ref > config.calibrationMaxDeviation) {
      return;
    }
    // Lần đầu: trộn 50/50 với sải chân theo chiều cao (giảm rủi ro một mẫu nhiễu);
    // các lần sau: EMA α = 0.2.
    final alpha = _strideCalibrated ? config.calibrationAlpha : 0.5;
    final next = (_stride + alpha * (obs - _stride))
        .clamp(0.40, 1.20)
        .toDouble();
    _stride = next;
    _strideCalibrated = true;
    _pendingCalibratedStride = next;
  }

  void _breakWindow() {
    _calDistM = 0;
    _calSteps = 0;
    _resetWindow();
  }

  void _resetWindow() {
    _winStart = null;
    _winSteps = 0;
    _winStepDistM = 0;
    _winGpsDistM = 0;
    _winGpsUpdates = 0;
    _winBroken = false;
    _winAllWalking = true;
  }

  void _rollMinute(DateTime t) {
    final key = t.millisecondsSinceEpoch ~/ 60000;
    if (_minuteKey != key) {
      _minuteKey = key;
      _minuteSteps = 0;
      _minuteCounted = false;
    }
  }

  void _accountMinute(int n, DateTime t) {
    _rollMinute(t);
    _minuteSteps += n;
    _checkMinuteActive(t);
  }

  void _checkMinuteActive(DateTime t) {
    if (_minuteCounted || _inVehicle) return;
    if (_minuteSteps >= config.activeMinuteSteps) {
      _activeMinutes++;
      _minuteCounted = true;
      return;
    }
    final since = _walkingSince;
    final key = _minuteKey;
    if (since != null && key != null) {
      final minuteStart = DateTime.fromMillisecondsSinceEpoch(key * 60000);
      final from = since.isAfter(minuteStart) ? since : minuteStart;
      if (t.difference(from) >= config.activeMinuteWalking) {
        _activeMinutes++;
        _minuteCounted = true;
      }
    }
  }
}
