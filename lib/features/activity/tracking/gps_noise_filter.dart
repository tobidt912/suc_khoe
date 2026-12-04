import 'dart:math' as math;

/// Phân lớp chuyển động suy ra từ tốc độ GPS đã làm mượt.
enum MotionClass { unknown, stationary, walking, running, fast, vehicle }

/// Một mẫu vị trí thô (đã tách khỏi kiểu `Position` của geolocator để test thuần).
class GpsSample {
  const GpsSample({
    required this.lat,
    required this.lng,
    required this.accuracyM,
    required this.time,
    this.speedMps,
  });

  final double lat;
  final double lng;
  final double accuracyM;
  final DateTime time;

  /// Tốc độ do hệ điều hành báo (m/s); null hoặc âm = không có.
  final double? speedMps;
}

/// Một đoạn dịch chuyển THẬT (đã qua lọc nhiễu) giữa 2 mốc neo.
class GpsFilteredDelta {
  const GpsFilteredDelta({
    required this.distanceM,
    required this.dt,
    required this.speedMps,
    required this.motion,
    required this.highQuality,
  });

  final double distanceM;
  final Duration dt;
  final double speedMps;
  final MotionClass motion;

  /// Độ chính xác tốt (≤ 15 m ở cả 2 đầu) và đang đi bộ/chạy → dùng được cho quãng đường & hiệu chỉnh sải chân.
  final bool highQuality;
}

/// Kết quả xử lý 1 mẫu GPS hợp lệ (không bị loại).
class GpsUpdate {
  const GpsUpdate({
    required this.time,
    required this.motion,
    required this.speedMps,
    required this.accuracyM,
    this.delta,
  });

  final DateTime time;
  final MotionClass motion;

  /// Tốc độ đã làm mượt (m/s).
  final double speedMps;
  final double accuracyM;

  /// null = mẫu chỉ là dao động tại chỗ (jitter), chưa đủ dịch chuyển.
  final GpsFilteredDelta? delta;

  bool get inVehicle => motion == MotionClass.vehicle;
}

/// Bộ lọc nhiễu GPS thuần (không phụ thuộc plugin):
/// - loại mẫu `accuracy > maxAccuracyM`, mẫu có thời gian không tăng, toạ độ không hợp lệ;
/// - chống trôi khi đứng yên: chỉ tính dịch chuyển khi `d ≥ max(minMoveM, ½(accA + accS))` so với mốc neo;
/// - loại "nhảy cóc" (tốc độ suy ra > maxSpeedMps);
/// - làm mượt tốc độ EMA, phân lớp chuyển động, nhận diện đi xe có trễ (hysteresis).
class GpsNoiseFilter {
  GpsNoiseFilter({
    this.maxAccuracyM = 25,
    this.calibrationAccuracyM = 15,
    this.minMoveM = 5,
    this.maxSpeedMps = 50,
    this.stationaryMaxMps = 0.4,
    this.walkingMaxMps = 2.5,
    this.runningMaxMps = 4.5,
    this.vehicleSpeedMps = 6.0,
    this.vehicleEnterAfter = const Duration(seconds: 10),
    this.vehicleExitSpeedMps = 2.5,
    this.vehicleExitAfter = const Duration(seconds: 20),
    this.emaAlpha = 0.3,
  });

  final double maxAccuracyM;
  final double calibrationAccuracyM;
  final double minMoveM;
  final double maxSpeedMps;
  final double stationaryMaxMps;
  final double walkingMaxMps;
  final double runningMaxMps;
  final double vehicleSpeedMps;
  final Duration vehicleEnterAfter;
  final double vehicleExitSpeedMps;
  final Duration vehicleExitAfter;
  final double emaAlpha;

  GpsSample? _anchor;
  GpsSample? _last;
  double? _speed;
  bool _inVehicle = false;
  DateTime? _fastSince;
  DateTime? _slowSince;
  MotionClass _motion = MotionClass.unknown;

  MotionClass get motion => _motion;
  bool get inVehicle => _inVehicle;
  double get speedMps => _speed ?? 0;

  void reset() {
    _anchor = null;
    _last = null;
    _speed = null;
    _inVehicle = false;
    _fastSince = null;
    _slowSince = null;
    _motion = MotionClass.unknown;
  }

  /// Trả về null nếu mẫu bị loại; ngược lại trả [GpsUpdate] (có `delta` khi đã dịch chuyển thật).
  GpsUpdate? accept(GpsSample s) {
    if (!s.lat.isFinite ||
        !s.lng.isFinite ||
        s.lat.abs() > 90 ||
        s.lng.abs() > 180 ||
        (s.lat == 0 && s.lng == 0)) {
      return null;
    }
    if (!s.accuracyM.isFinite ||
        s.accuracyM < 0 ||
        s.accuracyM > maxAccuracyM) {
      return null;
    }
    final last = _last;
    if (last != null && !s.time.isAfter(last.time)) return null;

    final anchor = _anchor;
    if (anchor == null || last == null) {
      _anchor = s;
      _last = s;
      return GpsUpdate(
        time: s.time,
        motion: _motion,
        speedMps: speedMps,
        accuracyM: s.accuracyM,
      );
    }

    // Nhảy cóc: so với mẫu liền trước, chỉ xét khi khoảng cách vượt hẳn sai số đo của 2 mẫu.
    final stepDt = s.time.difference(last.time).inMilliseconds / 1000.0;
    final stepD = distanceMeters(last.lat, last.lng, s.lat, s.lng);
    final stepSpeed = stepDt > 0 ? stepD / stepDt : 0.0;
    if (stepSpeed > maxSpeedMps && stepD > (last.accuracyM + s.accuracyM)) {
      return null;
    }
    _last = s;

    // Tốc độ: ưu tiên tốc độ hệ điều hành báo; nếu không có thì tính so với MỐC NEO
    // (đứng yên → khoảng cách bị chặn bởi sai số, thời gian tăng dần → tốc độ → 0,
    // tránh coi dao động tại chỗ là đang đi).
    final d = distanceMeters(anchor.lat, anchor.lng, s.lat, s.lng);
    final anchorDt = s.time.difference(anchor.time).inMilliseconds / 1000.0;
    final implied = anchorDt > 0 ? d / anchorDt : 0.0;
    final reported = s.speedMps;
    final rawSpeed = (reported != null && reported.isFinite && reported >= 0)
        ? reported
        : implied;
    final prev = _speed;
    _speed = prev == null ? rawSpeed : prev + emaAlpha * (rawSpeed - prev);
    _updateMotion(s.time);

    final threshold = math.max(
      minMoveM,
      0.5 * (anchor.accuracyM + s.accuracyM),
    );
    if (d < threshold) {
      return GpsUpdate(
        time: s.time,
        motion: _motion,
        speedMps: speedMps,
        accuracyM: s.accuracyM,
      );
    }

    final delta = GpsFilteredDelta(
      distanceM: d,
      dt: s.time.difference(anchor.time),
      speedMps: speedMps,
      motion: _motion,
      highQuality:
          anchor.accuracyM <= calibrationAccuracyM &&
          s.accuracyM <= calibrationAccuracyM &&
          (_motion == MotionClass.walking || _motion == MotionClass.running),
    );
    _anchor = s;
    return GpsUpdate(
      time: s.time,
      motion: _motion,
      speedMps: speedMps,
      accuracyM: s.accuracyM,
      delta: delta,
    );
  }

  void _updateMotion(DateTime t) {
    final v = speedMps;
    if (!_inVehicle) {
      if (v > vehicleSpeedMps) {
        _fastSince ??= t;
        if (t.difference(_fastSince!) >= vehicleEnterAfter) {
          _inVehicle = true;
          _slowSince = null;
        }
      } else {
        _fastSince = null;
      }
    } else {
      if (v < vehicleExitSpeedMps) {
        _slowSince ??= t;
        if (t.difference(_slowSince!) >= vehicleExitAfter) {
          _inVehicle = false;
          _fastSince = null;
        }
      } else {
        _slowSince = null;
      }
    }

    if (_inVehicle) {
      _motion = MotionClass.vehicle;
    } else if (v < stationaryMaxMps) {
      _motion = MotionClass.stationary;
    } else if (v <= walkingMaxMps) {
      _motion = MotionClass.walking;
    } else if (v <= runningMaxMps) {
      _motion = MotionClass.running;
    } else {
      _motion = MotionClass.fast;
    }
  }

  /// Khoảng cách Haversine (m).
  static double distanceMeters(
    double lat1,
    double lng1,
    double lat2,
    double lng2,
  ) {
    const r = 6371000.0;
    final dLat = _rad(lat2 - lat1);
    final dLng = _rad(lng2 - lng1);
    final a =
        math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(_rad(lat1)) *
            math.cos(_rad(lat2)) *
            math.sin(dLng / 2) *
            math.sin(dLng / 2);
    return 2 * r * math.atan2(math.sqrt(a), math.sqrt(1 - a));
  }

  static double _rad(double deg) => deg * math.pi / 180.0;
}
