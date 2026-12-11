import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

/// Tiến độ tải gói cập nhật APK trong ứng dụng.
class ApkDownloadProgress {
  const ApkDownloadProgress({
    required this.receivedBytes,
    this.totalBytes,
  });

  final int receivedBytes;
  final int? totalBytes;

  /// Tỷ lệ `0.0..1.0`, hoặc `null` nếu máy chủ không báo tổng dung lượng.
  double? get fraction {
    final total = totalBytes;
    if (total == null || total <= 0) return null;
    return (receivedBytes / total).clamp(0.0, 1.0);
  }
}

/// Ngoại lệ đánh dấu người dùng chủ động hủy tải APK.
class ApkDownloadCancelledException implements Exception {
  const ApkDownloadCancelledException();

  @override
  String toString() => 'ApkDownloadCancelledException';
}

/// Token hủy tải gói APK đang chạy.
class ApkDownloadCancelToken {
  bool _cancelled = false;
  final List<void Function()> _listeners = <void Function()>[];

  bool get isCancelled => _cancelled;

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    for (final cb in List<void Function()>.from(_listeners)) {
      try {
        cb();
      } catch (_) {}
    }
    _listeners.clear();
  }

  void addListener(void Function() listener) {
    if (_cancelled) {
      listener();
      return;
    }
    _listeners.add(listener);
  }

  void removeListener(void Function() listener) {
    _listeners.remove(listener);
  }
}

/// Cầu nối native Android cho thư mục cache cập nhật, quyền cài đặt và mở PackageInstaller.
abstract class ApkInstallerBridge {
  Future<String> getUpdateDir();

  Future<bool> canRequestPackageInstalls();

  Future<bool> openInstallPermissionSettings();

  Future<bool> installApk(String filePath);
}

class MethodChannelApkInstallerBridge implements ApkInstallerBridge {
  const MethodChannelApkInstallerBridge([
    this._channel = const MethodChannel('com.hutech.suc_khoe/apk_installer'),
  ]);

  final MethodChannel _channel;

  @override
  Future<String> getUpdateDir() async {
    final path = await _channel.invokeMethod<String>('getUpdateDir');
    if (path == null || path.isEmpty) {
      throw const FileSystemException('Không lấy được thư mục tải cập nhật.');
    }
    return path;
  }

  @override
  Future<bool> canRequestPackageInstalls() async {
    final allowed = await _channel.invokeMethod<bool>(
      'canRequestPackageInstalls',
    );
    return allowed ?? false;
  }

  @override
  Future<bool> openInstallPermissionSettings() async {
    final opened = await _channel.invokeMethod<bool>(
      'openInstallPermissionSettings',
    );
    return opened ?? false;
  }

  @override
  Future<bool> installApk(String filePath) async {
    final ok = await _channel.invokeMethod<bool>('installApk', {
      'path': filePath,
    });
    return ok ?? false;
  }
}

/// Tải file `.apk` theo luồng trực tiếp trong app và mở trình cài đặt Android.
class ApkInAppUpdater {
  ApkInAppUpdater({
    ApkInstallerBridge? bridge,
    HttpClient Function()? httpClientFactory,
    this.connectTimeout = const Duration(seconds: 20),
  }) : _bridge = bridge ?? const MethodChannelApkInstallerBridge(),
       _httpClientFactory = httpClientFactory ?? HttpClient.new;

  final ApkInstallerBridge _bridge;
  final HttpClient Function() _httpClientFactory;
  final Duration connectTimeout;

  static String sanitizeTag(String tag) {
    final clean = tag.trim().replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    return clean.isEmpty ? 'latest' : clean;
  }

  Future<bool> canRequestPackageInstalls() =>
      _bridge.canRequestPackageInstalls();

  Future<bool> openInstallPermissionSettings() =>
      _bridge.openInstallPermissionSettings();

  Future<bool> installApk(String filePath) => _bridge.installApk(filePath);

  /// Tải file APK về thư mục cache `updates/` của app, báo tiến độ liên tục.
  Future<String> downloadApk({
    required Uri url,
    required String versionTag,
    int? expectedBytes,
    void Function(ApkDownloadProgress progress)? onProgress,
    ApkDownloadCancelToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled == true) {
      throw const ApkDownloadCancelledException();
    }

    final updateDirPath = await _bridge.getUpdateDir();
    final updateDir = Directory(updateDirPath);
    if (!await updateDir.exists()) {
      await updateDir.create(recursive: true);
    }

    final safeTag = sanitizeTag(versionTag);
    final finalName = 'suc_khoe-$safeTag.apk';
    final finalFile = File('${updateDir.path}${Platform.pathSeparator}$finalName');
    final partFile = File('${finalFile.path}.part');

    await _cleanupOldFiles(updateDir, keepNames: {finalName});
    await _safeDelete(partFile);

    final client = _httpClientFactory()..connectionTimeout = connectTimeout;
    void abortClient() {
      client.close(force: true);
    }

    cancelToken?.addListener(abortClient);
    IOSink? sink;
    try {
      final request = await client.getUrl(url).timeout(connectTimeout);
      request.followRedirects = true;
      request.maxRedirects = 8;
      request.headers.set(HttpHeaders.userAgentHeader, 'suc_khoe-app');

      final response = await request.close().timeout(connectTimeout);
      if (cancelToken?.isCancelled == true) {
        throw const ApkDownloadCancelledException();
      }
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException(
          'Máy chủ tải xuống trả mã lỗi ${response.statusCode}.',
          uri: url,
        );
      }

      final contentLength = response.contentLength;
      final totalBytes = contentLength > 0
          ? contentLength
          : (expectedBytes != null && expectedBytes > 0 ? expectedBytes : null);

      onProgress?.call(
        ApkDownloadProgress(receivedBytes: 0, totalBytes: totalBytes),
      );

      sink = partFile.openWrite();
      var received = 0;
      var lastReportedBytes = 0;
      var lastReportMs = DateTime.now().millisecondsSinceEpoch;

      await for (final chunk in response) {
        if (cancelToken?.isCancelled == true) {
          throw const ApkDownloadCancelledException();
        }
        sink.add(chunk);
        received += chunk.length;

        final nowMs = DateTime.now().millisecondsSinceEpoch;
        if (received - lastReportedBytes >= 65536 ||
            nowMs - lastReportMs >= 80) {
          lastReportedBytes = received;
          lastReportMs = nowMs;
          onProgress?.call(
            ApkDownloadProgress(
              receivedBytes: received,
              totalBytes: totalBytes,
            ),
          );
        }
      }

      if (cancelToken?.isCancelled == true) {
        throw const ApkDownloadCancelledException();
      }

      await sink.flush();
      await sink.close();
      sink = null;

      if (received <= 0) {
        throw const FileSystemException('File APK tải về rỗng.');
      }

      await _safeDelete(finalFile);
      await partFile.rename(finalFile.path);

      onProgress?.call(
        ApkDownloadProgress(
          receivedBytes: received,
          totalBytes: totalBytes ?? received,
        ),
      );
      return finalFile.path;
    } catch (e) {
      if (sink != null) {
        try {
          await sink.close();
        } catch (_) {}
      }
      await _safeDelete(partFile);
      if (cancelToken?.isCancelled == true) {
        throw const ApkDownloadCancelledException();
      }
      rethrow;
    } finally {
      cancelToken?.removeListener(abortClient);
      client.close(force: true);
    }
  }

  Future<void> _cleanupOldFiles(
    Directory dir, {
    required Set<String> keepNames,
  }) async {
    try {
      await for (final entity in dir.list()) {
        if (entity is! File) continue;
        final name = entity.uri.pathSegments.isNotEmpty
            ? entity.uri.pathSegments.last
            : '';
        if (!keepNames.contains(name) &&
            (name.endsWith('.apk') || name.endsWith('.part'))) {
          await _safeDelete(entity);
        }
      }
    } catch (_) {}
  }

  Future<void> _safeDelete(File file) async {
    try {
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {}
  }
}
