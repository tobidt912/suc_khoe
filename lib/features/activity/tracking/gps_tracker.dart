import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import 'gps_noise_filter.dart';

/// Trạng thái định vị hiển thị cho người dùng.
enum GpsStatus {
  /// Người dùng chưa bật / đã tắt GPS trong app.
  off,

  /// Nền tảng không hỗ trợ (web, desktop, môi trường test).
  unsupported,

  /// Dịch vụ vị trí của máy đang tắt.
  serviceDisabled,
  permissionDenied,
  permissionDeniedForever,

  /// Người dùng chỉ cấp vị trí "gần đúng" (Android 12+/iOS 14+) — không đủ để đo quãng đường.
  reducedAccuracy,

  /// Đã đăng ký luồng vị trí, đang chờ mẫu đầu tiên đạt chuẩn.
  acquiring,

  /// Đang nhận vị trí đạt chuẩn.
  active,

  /// Lỗi plugin/không xác định — app vẫn chạy chế độ chỉ đếm bước.
  error,
}

extension GpsStatusX on GpsStatus {
  bool get isTracking =>
      this == GpsStatus.acquiring || this == GpsStatus.active;
}

/// Bọc `geolocator`: kiểm tra dịch vụ + quyền, đăng ký luồng vị trí foreground,
/// lọc nhiễu bằng [GpsNoiseFilter] và phát [GpsUpdate]. KHÔNG BAO GIỜ throw ra ngoài.
class GpsTracker {
  GpsTracker({GpsNoiseFilter? filter}) : filter = filter ?? GpsNoiseFilter();

  final GpsNoiseFilter filter;

  final StreamController<GpsStatus> _statusCtrl =
      StreamController<GpsStatus>.broadcast();
  final StreamController<GpsUpdate> _updatesCtrl =
      StreamController<GpsUpdate>.broadcast();

  StreamSubscription<Position>? _posSub;
  StreamSubscription<ServiceStatus>? _svcSub;
  GpsStatus _status = GpsStatus.off;
  bool _wanted = false;
  bool _disposed = false;
  Future<GpsStatus>? _starting;
  GpsUpdate? _lastUpdate;

  GpsStatus get status => _status;
  Stream<GpsStatus> get statusStream => _statusCtrl.stream;
  Stream<GpsUpdate> get updates => _updatesCtrl.stream;
  GpsUpdate? get lastUpdate => _lastUpdate;
  bool get isRunning => _posSub != null;

  static bool get isPlatformSupported =>
      !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  /// Bắt đầu theo dõi. [requestPermission] = false khi tự khởi động lại (mở app / resume)
  /// để không bật hộp thoại xin quyền bất ngờ.
  Future<GpsStatus> start({bool requestPermission = true}) {
    if (_disposed) return Future.value(_status);
    _wanted = true;
    final pending = _starting;
    if (pending != null) return pending;
    final f = _doStart(requestPermission).whenComplete(() => _starting = null);
    _starting = f;
    return f;
  }

  Future<GpsStatus> _doStart(bool requestPermission) async {
    if (!isPlatformSupported) return _set(GpsStatus.unsupported);
    try {
      _listenServiceStatus();
      if (!await Geolocator.isLocationServiceEnabled()) {
        return _set(GpsStatus.serviceDisabled);
      }
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied && requestPermission) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.deniedForever) {
        return _set(GpsStatus.permissionDeniedForever);
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.unableToDetermine) {
        return _set(GpsStatus.permissionDenied);
      }
      if (!_wanted || _disposed) return _set(GpsStatus.off);
      try {
        final acc = await Geolocator.getLocationAccuracy();
        if (acc == LocationAccuracyStatus.reduced) {
          await _cancelPosition();
          return _set(GpsStatus.reducedAccuracy);
        }
      } catch (_) {
        // Một số máy/phiên bản không hỗ trợ truy vấn độ chính xác: coi như chính xác.
      }
      if (_posSub == null) {
        filter.reset();
        _posSub = Geolocator.getPositionStream(locationSettings: _settings())
            .listen(_onPosition, onError: _onPositionError);
      }
      return _set(
        _status == GpsStatus.active ? GpsStatus.active : GpsStatus.acquiring,
      );
    } catch (e) {
      await _cancelPosition();
      return _set(_statusForError(e));
    }
  }

  /// Dừng hẳn (người dùng tắt GPS hoặc app vào nền).
  /// [keepStatus] = true: giữ nguyên trạng thái hiện tại (vd. lý do từ chối quyền) thay vì `off`.
  Future<void> stop({bool keepStatus = false}) async {
    _wanted = false;
    await _cancelPosition();
    await _svcSub?.cancel();
    _svcSub = null;
    filter.reset();
    _lastUpdate = null;
    if (!keepStatus) _set(GpsStatus.off);
  }

  Future<bool> openLocationSettings() async {
    try {
      return await Geolocator.openLocationSettings();
    } catch (_) {
      return false;
    }
  }

  Future<bool> openAppSettings() async {
    try {
      return await Geolocator.openAppSettings();
    } catch (_) {
      return false;
    }
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _wanted = false;
    _posSub?.cancel();
    _posSub = null;
    _svcSub?.cancel();
    _svcSub = null;
    _statusCtrl.close();
    _updatesCtrl.close();
  }

  /// Đưa một mẫu vào bộ lọc (dùng nội bộ và trong test).
  @visibleForTesting
  void handleSample(GpsSample s) {
    if (_disposed) return;
    final u = filter.accept(s);
    if (u == null) return;
    _lastUpdate = u;
    if (_status == GpsStatus.acquiring) _set(GpsStatus.active);
    if (!_updatesCtrl.isClosed) _updatesCtrl.add(u);
  }

  /// Cho phép test/giả lập đặt trạng thái.
  @visibleForTesting
  GpsStatus debugSetStatus(GpsStatus s) => _set(s);

  // ---------------------------------------------------------------------------

  LocationSettings _settings() {
    if (Platform.isAndroid) {
      return AndroidSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 0,
        intervalDuration: const Duration(seconds: 3),
      );
    }
    return const LocationSettings(
      accuracy: LocationAccuracy.high,
      distanceFilter: 0,
    );
  }

  void _onPosition(Position p) {
    final speedOk =
        p.speed.isFinite &&
        p.speed >= 0 &&
        (p.speed > 0 || p.speedAccuracy > 0);
    handleSample(
      GpsSample(
        lat: p.latitude,
        lng: p.longitude,
        accuracyM: p.accuracy,
        // Dùng giờ nhận thay vì p.timestamp (một số máy trả mốc cũ/lệch múi giờ).
        time: DateTime.now(),
        speedMps: speedOk ? p.speed : null,
      ),
    );
  }

  void _onPositionError(Object e) {
    _posSub?.cancel();
    _posSub = null;
    filter.reset();
    _lastUpdate = null;
    _set(_statusForError(e));
  }

  GpsStatus _statusForError(Object e) {
    if (e is LocationServiceDisabledException) return GpsStatus.serviceDisabled;
    if (e is PermissionDeniedException) return GpsStatus.permissionDenied;
    return GpsStatus.error;
  }

  void _listenServiceStatus() {
    if (_svcSub != null) return;
    try {
      _svcSub = Geolocator.getServiceStatusStream().listen(
        (s) async {
          if (!_wanted || _disposed) return;
          if (s == ServiceStatus.disabled) {
            await _cancelPosition();
            filter.reset();
            _lastUpdate = null;
            _set(GpsStatus.serviceDisabled);
          } else if (_posSub == null) {
            await start(requestPermission: false);
          }
        },
        onError: (Object _) {},
        cancelOnError: false,
      );
    } catch (_) {
      _svcSub = null; // Nền tảng không hỗ trợ luồng trạng thái dịch vụ.
    }
  }

  Future<void> _cancelPosition() async {
    final s = _posSub;
    _posSub = null;
    try {
      await s?.cancel();
    } catch (_) {}
  }

  GpsStatus _set(GpsStatus s) {
    _status = s;
    if (!_statusCtrl.isClosed) _statusCtrl.add(s);
    return s;
  }
}
