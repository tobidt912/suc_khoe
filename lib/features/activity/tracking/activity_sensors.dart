import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart' show MethodChannel;
import 'package:pedometer/pedometer.dart';

/// Ảnh chụp khởi tạo từ CoreMotion (iOS): mốc bước từ lúc khởi động máy & tổng bước hôm nay.
class InitialStepSnapshot {
  const InitialStepSnapshot({required this.sinceBootSteps, this.todaySteps});

  final int sinceBootSteps;
  final int? todaySteps;
}

/// Trừu tượng hóa cảm biến bước chân để [StepTrackingProvider] test được bằng nguồn giả.
abstract class ActivitySensors {
  /// Nền tảng có hỗ trợ plugin cảm biến không (Android/iOS).
  bool get isSupported;

  /// Xin quyền "Hoạt động thể chất" (Android 10+). Không được throw.
  Future<bool> ensurePermission();

  /// Đọc nhanh mốc bước ban đầu + bước hôm nay (trên iOS qua CoreMotion để không bỏ sót
  /// cụm bước đầu tiên khi vừa mở app và đồng bộ bước khi app tắt). Trả null nếu không hỗ trợ.
  Future<InitialStepSnapshot?> queryInitialSteps() async => null;

  /// Bộ đếm bước phần cứng: giá trị CỘNG DỒN từ lúc khởi động máy.
  Stream<int> rawSteps();

  /// 'walking' | 'stopped' | 'unknown'.
  Stream<String> pedestrianStatus();
}

/// Cài đặt thật dùng package `pedometer` + kênh bootstrap CoreMotion trên iOS.
class PedometerActivitySensors implements ActivitySensors {
  PedometerActivitySensors({required Future<bool> Function() permission})
    : _permission = permission;

  final Future<bool> Function() _permission;

  static const MethodChannel _iosBootstrapChannel = MethodChannel(
    'com.hutech.suc_khoe/pedometer_bootstrap',
  );

  /// Trên Android, mỗi lần gọi getter `Pedometer.pedestrianStatusStream` plugin tạo thêm
  /// một listener nền không hủy được ⇒ chỉ gọi MỘT lần cho cả tiến trình.
  static Stream<String>? _sharedPedestrian;

  @override
  bool get isSupported => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  @override
  Future<bool> ensurePermission() async {
    try {
      return await _permission();
    } catch (_) {
      return false;
    }
  }

  @override
  Future<InitialStepSnapshot?> queryInitialSteps() async {
    if (kIsWeb || !Platform.isIOS) return null;
    try {
      final res = await _iosBootstrapChannel
          .invokeMapMethod<String, dynamic>('queryInitialSteps')
          .timeout(const Duration(seconds: 2));
      if (res == null) return null;
      final sinceBoot = (res['sinceBoot'] as num?)?.toInt();
      if (sinceBoot == null || sinceBoot < 0) return null;
      final today = (res['today'] as num?)?.toInt();
      return InitialStepSnapshot(
        sinceBootSteps: sinceBoot,
        todaySteps: (today != null && today >= 0) ? today : null,
      );
    } catch (_) {
      return null;
    }
  }

  @override
  Stream<int> rawSteps() => Pedometer.stepCountStream.map((e) => e.steps);

  @override
  Stream<String> pedestrianStatus() => _sharedPedestrian ??= Pedometer
      .pedestrianStatusStream
      .map((e) => e.status)
      .asBroadcastStream();
}
