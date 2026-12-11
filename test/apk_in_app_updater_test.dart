import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:suc_khoe/app/theme/app_theme.dart';
import 'package:suc_khoe/core/update/apk_in_app_updater.dart';
import 'package:suc_khoe/core/update/app_update_service.dart';
import 'package:suc_khoe/shared/widgets/update_available_dialog.dart';

class _PassthroughHttpOverrides extends HttpOverrides {}

class _FakeBridge implements ApkInstallerBridge {
  _FakeBridge(this.dirPath);

  final String dirPath;
  bool canInstall = true;
  int openSettingsCalls = 0;
  final List<String> installedPaths = <String>[];

  @override
  Future<String> getUpdateDir() async => dirPath;

  @override
  Future<bool> canRequestPackageInstalls() async => canInstall;

  @override
  Future<bool> openInstallPermissionSettings() async {
    openSettingsCalls++;
    return true;
  }

  @override
  Future<bool> installApk(String filePath) async {
    installedPaths.add(filePath);
    return true;
  }
}

class _FakeUiApkUpdater extends ApkInAppUpdater {
  _FakeUiApkUpdater({this.canInstall = true});

  bool canInstall;
  int downloadCalls = 0;
  int openSettingsCalls = 0;
  final List<String> installedPaths = <String>[];
  Completer<String>? pendingDownload;
  void Function(ApkDownloadProgress)? lastOnProgress;
  ApkDownloadCancelToken? lastCancelToken;
  Object? downloadError;

  @override
  Future<bool> canRequestPackageInstalls() async => canInstall;

  @override
  Future<bool> openInstallPermissionSettings() async {
    openSettingsCalls++;
    return true;
  }

  @override
  Future<bool> installApk(String filePath) async {
    installedPaths.add(filePath);
    return true;
  }

  @override
  Future<String> downloadApk({
    required Uri url,
    required String versionTag,
    int? expectedBytes,
    void Function(ApkDownloadProgress progress)? onProgress,
    ApkDownloadCancelToken? cancelToken,
  }) async {
    downloadCalls++;
    lastOnProgress = onProgress;
    lastCancelToken = cancelToken;
    if (downloadError != null) {
      throw downloadError!;
    }
    final completer = Completer<String>();
    pendingDownload = completer;
    cancelToken?.addListener(() {
      if (!completer.isCompleted) {
        completer.completeError(const ApkDownloadCancelledException());
      }
    });
    return completer.future;
  }
}

void main() {
  group('ApkInAppUpdater (HTTP streaming)', () {
    late Directory tempDir;
    late HttpServer server;
    late _FakeBridge bridge;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('suc_khoe_apk_dl_');
      bridge = _FakeBridge(tempDir.path);
    });

    tearDown(() async {
      try {
        await server.close(force: true);
      } catch (_) {}
      try {
        await tempDir.delete(recursive: true);
      } catch (_) {}
    });

    HttpClient realHttpClient() => HttpOverrides.runWithHttpOverrides(
      HttpClient.new,
      _PassthroughHttpOverrides(),
    );

    test('tải APK theo luồng, qua redirect 302, báo tiến độ và dọn bản cũ', () async {
      final staleApk = File('${tempDir.path}${Platform.pathSeparator}suc_khoe-v1.0.0.apk');
      await staleApk.writeAsBytes(const [1, 2, 3]);

      final payload = Uint8List.fromList(List<int>.generate(200 * 1024, (i) => i % 251));
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        if (req.uri.path == '/redirect.apk') {
          req.response.statusCode = HttpStatus.found;
          req.response.headers.set(
            HttpHeaders.locationHeader,
            'http://127.0.0.1:${server.port}/app-release.apk',
          );
          await req.response.close();
          return;
        }
        req.response.statusCode = HttpStatus.ok;
        req.response.contentLength = payload.length;
        const chunkSize = 32 * 1024;
        for (var i = 0; i < payload.length; i += chunkSize) {
          final end = (i + chunkSize > payload.length) ? payload.length : i + chunkSize;
          req.response.add(payload.sublist(i, end));
          await req.response.flush();
        }
        await req.response.close();
      });

      final updater = ApkInAppUpdater(
        bridge: bridge,
        httpClientFactory: realHttpClient,
      );
      final progressEvents = <ApkDownloadProgress>[];
      final outPath = await updater.downloadApk(
        url: Uri.parse('http://127.0.0.1:${server.port}/redirect.apk'),
        versionTag: 'v1.3.0',
        onProgress: progressEvents.add,
      );

      final downloaded = File(outPath);
      expect(await downloaded.exists(), isTrue);
      expect(await downloaded.readAsBytes(), payload);
      expect(await staleApk.exists(), isFalse);
      expect(progressEvents.isNotEmpty, isTrue);
      expect(progressEvents.first.receivedBytes, 0);
      expect(progressEvents.last.receivedBytes, payload.length);
      expect(progressEvents.last.fraction, 1.0);
    });

    test('hủy tải giữa chừng ném ApkDownloadCancelledException và xóa file .part', () async {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final hold = Completer<void>();
      server.listen((req) async {
        req.response.statusCode = HttpStatus.ok;
        req.response.contentLength = 1024 * 1024;
        req.response.add(Uint8List(16 * 1024));
        await req.response.flush();
        await hold.future.timeout(const Duration(seconds: 2), onTimeout: () {});
        try {
          await req.response.close();
        } catch (_) {}
      });

      final updater = ApkInAppUpdater(
        bridge: bridge,
        httpClientFactory: realHttpClient,
      );
      final token = ApkDownloadCancelToken();
      final future = updater.downloadApk(
        url: Uri.parse('http://127.0.0.1:${server.port}/slow.apk'),
        versionTag: 'v1.3.0',
        cancelToken: token,
        onProgress: (p) {
          if (p.receivedBytes > 0) {
            token.cancel();
          }
        },
      );

      // Bảo đảm hủy sau tối đa 150ms nếu chunk đầu chưa chạm ngưỡng báo tiến độ.
      Timer(const Duration(milliseconds: 150), token.cancel);
      await expectLater(future, throwsA(isA<ApkDownloadCancelledException>()));
      hold.complete();

      final remaining = tempDir.listSync();
      expect(remaining, isEmpty);
    });

    test('mã lỗi HTTP != 200 ném HttpException', () async {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        req.response.statusCode = HttpStatus.notFound;
        await req.response.close();
      });

      final updater = ApkInAppUpdater(
        bridge: bridge,
        httpClientFactory: realHttpClient,
      );
      await expectLater(
        updater.downloadApk(
          url: Uri.parse('http://127.0.0.1:${server.port}/missing.apk'),
          versionTag: 'v1.3.0',
        ),
        throwsA(isA<HttpException>()),
      );
    });
  });

  group('UpdateAvailableDialog (Android In-App Updater UI)', () {
    const release = AppReleaseInfo(
      tagName: 'v1.3.0',
      version: '1.3.0',
      name: 'Bản v1.3.0',
      notes: 'Cập nhật logo mới và tự động cài APK.',
      htmlUrl: 'https://github.com/tobidt912/suc_khoe/releases/tag/v1.3.0',
      apkDownloadUrl:
          'https://github.com/tobidt912/suc_khoe/releases/download/v1.3.0/app-release.apk',
      apkSizeBytes: 50 * 1024 * 1024,
    );
    const result = AppUpdateCheckResult(
      currentVersion: '1.2.0+4',
      status: AppUpdateStatus.updateAvailable,
      latest: release,
    );

    late Directory tempDir;
    late Box<dynamic> meta;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('suc_khoe_inapp_ui_');
      Hive.init(tempDir.path);
      meta = await Hive.openBox<dynamic>(
        'meta_inapp_ui',
        bytes: Uint8List(0),
      );
    });

    tearDown(() async {
      await Hive.close();
      try {
        await tempDir.delete(recursive: true);
      } catch (_) {}
    });

    Future<void> pumpDialog(
      WidgetTester tester, {
      required _FakeUiApkUpdater updater,
      required List<Uri> browserOpened,
    }) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      final service = AppUpdateService(metaBox: meta);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () {
                  showUpdateAvailableDialog(
                    context,
                    result: result,
                    service: service,
                    isIos: false,
                    isAndroid: true,
                    apkUpdater: updater,
                    openUrl: (uri) async {
                      browserOpened.add(uri);
                      return true;
                    },
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    testWidgets('tải trong app -> hiển thị % -> tự mở cài đặt khi đã có quyền', (
      tester,
    ) async {
      final updater = _FakeUiApkUpdater(canInstall: true);
      final browserOpened = <Uri>[];
      await pumpDialog(tester, updater: updater, browserOpened: browserOpened);

      await tester.tap(find.text('Cập nhật ngay'));
      await tester.pump();

      expect(find.text('Đang tải bản cập nhật'), findsOneWidget);
      expect(find.text('Hủy tải'), findsOneWidget);

      updater.lastOnProgress?.call(
        const ApkDownloadProgress(
          receivedBytes: 25 * 1024 * 1024,
          totalBytes: 50 * 1024 * 1024,
        ),
      );
      await tester.pump();
      expect(find.text('50%'), findsOneWidget);

      updater.pendingDownload!.complete('/cache/updates/suc_khoe-v1.3.0.apk');
      await tester.pumpAndSettle();

      expect(updater.installedPaths, ['/cache/updates/suc_khoe-v1.3.0.apk']);
      expect(browserOpened, isEmpty);
      expect(find.text('Đang tải bản cập nhật'), findsNothing);
    });

    testWidgets(
      'chưa có quyền cài đặt -> hiện hướng dẫn -> tự cài khi quay lại app sau khi bật quyền',
      (tester) async {
        final updater = _FakeUiApkUpdater(canInstall: false);
        final browserOpened = <Uri>[];
        await pumpDialog(tester, updater: updater, browserOpened: browserOpened);

        await tester.tap(find.text('Cập nhật ngay'));
        await tester.pump();
        updater.pendingDownload!.complete('/cache/updates/suc_khoe-v1.3.0.apk');
        await tester.pumpAndSettle();

        expect(find.text('Cấp quyền cài đặt'), findsOneWidget);
        expect(find.text('Mở cài đặt quyền'), findsOneWidget);
        expect(updater.installedPaths, isEmpty);

        await tester.tap(find.text('Mở cài đặt quyền'));
        await tester.pump();
        expect(updater.openSettingsCalls, 1);

        // Giả lập người dùng bật quyền rồi quay lại app.
        updater.canInstall = true;
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await tester.pumpAndSettle();

        expect(updater.downloadCalls, 1); // Không tải lại APK!
        expect(updater.installedPaths, ['/cache/updates/suc_khoe-v1.3.0.apk']);
        expect(browserOpened, isEmpty);
      },
    );

    testWidgets('hủy tải quay về màn hình ban đầu của dialog', (tester) async {
      final updater = _FakeUiApkUpdater(canInstall: true);
      final browserOpened = <Uri>[];
      await pumpDialog(tester, updater: updater, browserOpened: browserOpened);

      await tester.tap(find.text('Cập nhật ngay'));
      await tester.pump();
      expect(find.text('Hủy tải'), findsOneWidget);

      await tester.tap(find.text('Hủy tải'));
      await tester.pumpAndSettle();

      expect(find.text('Có bản cập nhật mới'), findsOneWidget);
      expect(updater.installedPaths, isEmpty);
    });

    testWidgets('lỗi tải hiện nút Thử lại và Mở trình duyệt (fallback)', (
      tester,
    ) async {
      final updater = _FakeUiApkUpdater(canInstall: true)
        ..downloadError = const SocketException('offline');
      final browserOpened = <Uri>[];
      await pumpDialog(tester, updater: updater, browserOpened: browserOpened);

      await tester.tap(find.text('Cập nhật ngay'));
      await tester.pumpAndSettle();

      expect(find.text('Cập nhật chưa thành công'), findsOneWidget);
      expect(find.text('Thử lại'), findsOneWidget);
      expect(find.text('Mở trình duyệt'), findsOneWidget);

      await tester.tap(find.text('Mở trình duyệt'));
      await tester.pumpAndSettle();

      expect(browserOpened.single.toString(), release.apkDownloadUrl);
    });
  });
}
