import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:suc_khoe/app/theme/app_theme.dart';
import 'package:suc_khoe/core/update/app_update_service.dart';
import 'package:suc_khoe/shared/widgets/update_available_dialog.dart';

Map<String, dynamic> releaseJson({
  String tag = 'v1.2.0',
  bool draft = false,
  bool prerelease = false,
  List<Map<String, dynamic>> assets = const [],
  String body = 'Sửa lỗi đếm bước.',
}) => {
  'tag_name': tag,
  'name': 'Bản $tag',
  'body': body,
  'draft': draft,
  'prerelease': prerelease,
  'html_url': 'https://github.com/tobidt912/suc_khoe/releases/tag/$tag',
  'published_at': '2026-12-06T10:00:00Z',
  'assets': assets,
};

Map<String, dynamic> asset(String name, {int size = 1000}) => {
  'name': name,
  'size': size,
  'browser_download_url':
      'https://github.com/tobidt912/suc_khoe/releases/download/v1.2.0/$name',
};

void main() {
  group('compareVersions', () {
    test('so đúng từng phần số và tiền tố v', () {
      expect(AppUpdateService.compareVersions('1.10.0', '1.2.0'), 1);
      expect(AppUpdateService.compareVersions('1.1.1', '1.1.0'), 1);
      expect(AppUpdateService.compareVersions('v1.2.0', '1.2.0'), 0);
      expect(AppUpdateService.compareVersions('1.2', '1.2.0'), 0);
      expect(AppUpdateService.compareVersions('1.1.0', 'v1.2.0'), -1);
      expect(AppUpdateService.compareVersions('2.0.0', '1.99.99'), 1);
    });

    test(
      'số build chỉ so khi cả hai cùng có; bản -beta cũ hơn bản chính thức',
      () {
        expect(AppUpdateService.compareVersions('v1.1.0', '1.1.0+2'), 0);
        expect(AppUpdateService.compareVersions('1.2.0+3', '1.2.0+2'), 1);
        expect(AppUpdateService.compareVersions('1.2.0-beta', '1.2.0'), -1);
        expect(AppUpdateService.compareVersions('1.2.0', '1.1.9+99'), 1);
      },
    );

    test('displayVersion gọn cho giao diện', () {
      expect(AppUpdateService.displayVersion('1.1.0+2'), 'v1.1.0');
      expect(AppUpdateService.displayVersion('v1.2.0'), 'v1.2.0');
    });
  });

  group('AppReleaseInfo.fromGitHubJson', () {
    test('ưu tiên app-release.apk, rồi arm64, rồi bất kỳ .apk', () {
      final a = AppReleaseInfo.fromGitHubJson(
        releaseJson(
          assets: [
            asset('app-arm64-v8a-release.apk'),
            asset('app-release.apk', size: 52428800),
            asset('checksums.txt'),
          ],
        ),
      )!;
      expect(a.apkDownloadUrl, endsWith('/app-release.apk'));
      expect(a.apkSizeBytes, 52428800);
      expect(a.version, '1.2.0');
      expect(a.publishedAt, DateTime.utc(2026, 12, 6, 10));

      final b = AppReleaseInfo.fromGitHubJson(
        releaseJson(
          assets: [
            asset('app-armeabi-v7a-release.apk'),
            asset('app-arm64-v8a-release.apk'),
          ],
        ),
      )!;
      expect(b.apkDownloadUrl, endsWith('/app-arm64-v8a-release.apk'));

      final c = AppReleaseInfo.fromGitHubJson(
        releaseJson(assets: [asset('suc_khoe.APK')]),
      )!;
      expect(c.apkDownloadUrl, endsWith('/suc_khoe.APK'));
    });

    test('không có .apk → mở trang release (htmlUrl)', () {
      final r = AppReleaseInfo.fromGitHubJson(
        releaseJson(assets: [asset('notes.zip')]),
      )!;
      expect(r.apkDownloadUrl, isNull);
      expect(r.ipaDownloadUrl, isNull);
      expect(r.downloadUrl, r.htmlUrl);
      expect(r.preferredDownloadUrl(isIos: true), r.htmlUrl);
    });

    test('ưu tiên suc_khoe-ios-unsigned.ipa, rồi tên có ios, rồi bất kỳ .ipa', () {
      final a = AppReleaseInfo.fromGitHubJson(
        releaseJson(
          assets: [
            asset('app-release.apk', size: 52428800),
            asset('Runner-ios.ipa', size: 30000000),
            asset('suc_khoe-ios-unsigned.ipa', size: 41943040),
          ],
        ),
      )!;
      expect(a.ipaDownloadUrl, endsWith('/suc_khoe-ios-unsigned.ipa'));
      expect(a.ipaSizeBytes, 41943040);
      expect(
        a.preferredDownloadUrl(isIos: true),
        endsWith('/suc_khoe-ios-unsigned.ipa'),
      );
      expect(
        a.preferredDownloadUrl(isIos: false),
        endsWith('/app-release.apk'),
      );

      final b = AppReleaseInfo.fromGitHubJson(
        releaseJson(
          assets: [asset('demo.ipa'), asset('suc_khoe_ios.IPA')],
        ),
      )!;
      expect(b.ipaDownloadUrl, endsWith('/suc_khoe_ios.IPA'));
    });

    test('bỏ qua bản nháp / bản thử nghiệm / thiếu tag', () {
      expect(AppReleaseInfo.fromGitHubJson(releaseJson(draft: true)), isNull);
      expect(
        AppReleaseInfo.fromGitHubJson(releaseJson(prerelease: true)),
        isNull,
      );
      expect(AppReleaseInfo.fromGitHubJson(releaseJson(tag: '')), isNull);
    });
  });

  group('AppUpdateService (Hive meta)', () {
    late Directory tempDir;
    late Box<dynamic> meta;
    late DateTime now;
    late int calls;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('suc_khoe_update_');
      Hive.init(tempDir.path);
      meta = await Hive.openBox<dynamic>('meta_update');
      now = DateTime(2026, 12, 6, 9);
      calls = 0;
    });

    tearDown(() async {
      await Hive.close();
      try {
        await tempDir.delete(recursive: true);
      } catch (_) {}
    });

    AppUpdateService make(
      Future<ReleaseHttpResponse> Function(Uri uri) fetcher, {
      String current = '1.1.0+2',
    }) => AppUpdateService(
      metaBox: meta,
      fetcher: (uri) {
        calls++;
        return fetcher(uri);
      },
      currentVersionLoader: () async => current,
      clock: () => now,
    );

    Future<ReleaseHttpResponse> ok(Map<String, dynamic> json) async =>
        ReleaseHttpResponse(200, jsonEncode(json));

    test('gọi đúng API releases/latest của repo', () async {
      Uri? called;
      final s = make((uri) async {
        called = uri;
        return ReleaseHttpResponse(200, jsonEncode(releaseJson()));
      });
      await s.checkForUpdate();
      expect(
        called.toString(),
        'https://api.github.com/repos/tobidt912/suc_khoe/releases/latest',
      );
    });

    test('có bản mới / đang mới nhất / chưa có release / lỗi mạng', () async {
      var r = await make((_) => ok(releaseJson(tag: 'v1.2.0')))
          .checkForUpdate();
      expect(r.status, AppUpdateStatus.updateAvailable);
      expect(r.hasUpdate, isTrue);
      expect(r.latest!.tagName, 'v1.2.0');

      r = await make((_) => ok(releaseJson(tag: 'v1.1.0'))).checkForUpdate();
      expect(r.status, AppUpdateStatus.upToDate);

      r = await make(
        (_) async => const ReleaseHttpResponse(404, '{"message":"Not Found"}'),
      ).checkForUpdate();
      expect(r.status, AppUpdateStatus.noRelease);

      r = await make((_) async => throw const SocketException('offline'))
          .checkForUpdate();
      expect(r.status, AppUpdateStatus.error);
      expect(r.errorMessage, contains('mạng'));

      r = await make(
        (_) async => const ReleaseHttpResponse(200, 'không phải json'),
      ).checkForUpdate();
      expect(r.status, AppUpdateStatus.error);

      r = await make((_) async => const ReleaseHttpResponse(403, '{}'))
          .checkForUpdate();
      expect(r.status, AppUpdateStatus.error);
    });

    test('checkSilentlyIfDue: tối đa 1 lần / 6 giờ', () async {
      final s = make((_) => ok(releaseJson(tag: 'v1.2.0')));
      final first = await s.checkSilentlyIfDue();
      expect(first?.hasUpdate, isTrue);
      expect(calls, 1);
      expect(s.lastCheckAt, now);

      now = now.add(const Duration(hours: 2));
      expect(await s.checkSilentlyIfDue(), isNull);
      expect(calls, 1); // chưa tới hạn → không gọi mạng

      now = now.add(const Duration(hours: 5));
      expect((await s.checkSilentlyIfDue())?.hasUpdate, isTrue);
      expect(calls, 2);
    });

    test(
      'checkSilentlyIfDue: lỗi mạng không throw, không tính là đã kiểm tra',
      () async {
        final s = make((_) async => throw const SocketException('offline'));
        expect(await s.checkSilentlyIfDue(), isNull);
        expect(s.lastCheckAt, isNull);
      },
    );

    test(
      'skipVersion: kiểm tra ngầm bỏ qua đúng tag đó, kiểm tra tay vẫn báo',
      () async {
        final s = make((_) => ok(releaseJson(tag: 'v1.2.0')));
        await s.skipVersion('v1.2.0');
        expect(s.skippedTag, 'v1.2.0');
        expect(await s.checkSilentlyIfDue(), isNull);
        expect((await s.checkForUpdate(force: true)).hasUpdate, isTrue);

        // Bản mới hơn bản đã bỏ qua vẫn được báo.
        now = now.add(const Duration(hours: 7));
        final s2 = make((_) => ok(releaseJson(tag: 'v1.3.0')));
        expect((await s2.checkSilentlyIfDue())?.latest?.tagName, 'v1.3.0');

        await s.clearSkippedVersion();
        expect(s.skippedTag, isNull);
      },
    );
  });

  group('UpdateAvailableDialog (Light & Dark)', () {
    const release = AppReleaseInfo(
      tagName: 'v1.2.0',
      version: '1.2.0',
      name: 'Bản v1.2.0',
      notes: 'Sửa lỗi đếm bước khi đứng lại.',
      htmlUrl: 'https://github.com/tobidt912/suc_khoe/releases/tag/v1.2.0',
      apkDownloadUrl: 'https://github.com/tobidt912/suc_khoe/releases/download/v1.2.0/app-release.apk',
      apkSizeBytes: 52428800,
      ipaDownloadUrl: 'https://github.com/tobidt912/suc_khoe/releases/download/v1.2.0/suc_khoe-ios-unsigned.ipa',
      ipaSizeBytes: 41943040,
    );
    const result = AppUpdateCheckResult(
      currentVersion: '1.1.0+2',
      status: AppUpdateStatus.updateAvailable,
      latest: release,
    );

    late Directory tempDir;
    late Box<dynamic> meta;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('suc_khoe_update_ui_');
      Hive.init(tempDir.path);
      // Box trong bộ nhớ: ghi Hive không đụng file nên chạy được trong FakeAsync của testWidgets.
      meta = await Hive.openBox<dynamic>(
        'meta_update_ui',
        bytes: Uint8List(0),
      );
    });

    tearDown(() async {
      await Hive.close();
      try {
        await tempDir.delete(recursive: true);
      } catch (_) {}
    });

    Future<void> pumpHost(
      WidgetTester tester, {
      required ThemeData theme,
      required AppUpdateService service,
      required bool allowSkip,
      bool? isIos,
      required List<Uri> opened,
      List<UpdateDialogAction?>? actions,
    }) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: ElevatedButton(
                  onPressed: () async {
                    final a = await showUpdateAvailableDialog(
                      context,
                      result: result,
                      service: service,
                      allowSkip: allowSkip,
                      isIos: isIos,
                      openUrl: (uri) async {
                        opened.add(uri);
                        return true;
                      },
                    );
                    actions?.add(a);
                  },
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    for (final dark in [false, true]) {
      testWidgets(
        'hiển thị phiên bản, dung lượng, ghi chú; "Cập nhật ngay" mở link APK (${dark ? 'Dark' : 'Light'})',
        (tester) async {
          final opened = <Uri>[];
          final service = AppUpdateService(metaBox: meta);
          await pumpHost(
            tester,
            theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
            service: service,
            allowSkip: false,
            opened: opened,
          );
          expect(find.text('Có bản cập nhật mới'), findsOneWidget);
          expect(find.text('v1.1.0'), findsOneWidget);
          expect(find.text('v1.2.0'), findsOneWidget);
          expect(find.text('APK · 50.0 MB'), findsOneWidget);
          expect(find.text('Sửa lỗi đếm bước khi đứng lại.'), findsOneWidget);
          expect(find.text('Bỏ qua bản này'), findsNothing);
          expect(tester.takeException(), isNull);

          await tester.tap(find.text('Cập nhật ngay'));
          await tester.pumpAndSettle();
          expect(opened.single.toString(), release.apkDownloadUrl);
          expect(find.text('Có bản cập nhật mới'), findsNothing);
        },
      );
    }

    testWidgets('allowSkip: "Bỏ qua bản này" lưu tag vào meta', (tester) async {
      final opened = <Uri>[];
      final actions = <UpdateDialogAction?>[];
      final service = AppUpdateService(metaBox: meta);
      await pumpHost(
        tester,
        theme: AppTheme.lightTheme,
        service: service,
        allowSkip: true,
        opened: opened,
        actions: actions,
      );
      expect(find.text('Bỏ qua bản này'), findsOneWidget);
      await tester.tap(find.text('Bỏ qua bản này'));
      await tester.pumpAndSettle();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
      expect(service.skippedTag, 'v1.2.0');
      expect(opened, isEmpty);
    });

    testWidgets('iOS: hiển thị dung lượng IPA và mở link IPA', (tester) async {
      final opened = <Uri>[];
      final service = AppUpdateService(metaBox: meta);
      await pumpHost(
        tester,
        theme: AppTheme.lightTheme,
        service: service,
        allowSkip: false,
        isIos: true,
        opened: opened,
      );
      expect(find.text('IPA · 40.0 MB'), findsOneWidget);
      expect(find.textContaining('Sideloadly'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('Cập nhật ngay'));
      await tester.pumpAndSettle();
      expect(opened.single.toString(), release.ipaDownloadUrl);
    });
  });
}
