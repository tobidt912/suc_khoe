import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:pedometer/pedometer.dart';

/// Trừu tượng hóa cảm biến bước chân để [StepTrackingProvider] test được bằng nguồn giả.
abstract class ActivitySensors {
  /// Nền tảng có hỗ trợ plugin cảm biến không (Android/iOS).
  bool get isSupported;

  /// Xin quyền "Hoạt động thể chất" (Android 10+). Không được throw.
  Future<bool> ensurePermission();

  /// Bộ đếm bước phần cứng: giá trị CỘNG DỒN từ lúc khởi động máy.
  Stream<int> rawSteps();

  /// 'walking' | 'stopped' | 'unknown'.
  Stream<String> pedestrianStatus();
}

/// Cài đặt thật dùng package `pedometer`.
class PedometerActivitySensors implements ActivitySensors {
  PedometerActivitySensors({required Future<bool> Function() permission})
    : _permission = permission;

  final Future<bool> Function() _permission;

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
  Stream<int> rawSteps() => Pedometer.stepCountStream.map((e) => e.steps);

  @override
  Stream<String> pedestrianStatus() => _sharedPedestrian ??= Pedometer
      .pedestrianStatusStream
      .map((e) => e.status)
      .asBroadcastStream();
}
