import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:hive/hive.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// Phản hồi HTTP tối giản (để test có thể giả lập mà không cần mạng).
class ReleaseHttpResponse {
  const ReleaseHttpResponse(this.statusCode, this.body);

  final int statusCode;
  final String body;
}

typedef ReleaseFetcher = Future<ReleaseHttpResponse> Function(Uri uri);
typedef CurrentVersionLoader = Future<String> Function();

/// Thông tin 1 bản phát hành trên GitHub Releases.
class AppReleaseInfo {
  const AppReleaseInfo({
    required this.tagName,
    required this.version,
    required this.name,
    required this.notes,
    required this.htmlUrl,
    this.apkDownloadUrl,
    this.apkSizeBytes,
    this.ipaDownloadUrl,
    this.ipaSizeBytes,
    this.publishedAt,
  });

  /// Tag gốc trên GitHub, vd. `v1.2.0`.
  final String tagName;

  /// Phiên bản đã chuẩn hóa (bỏ tiền tố `v`), vd. `1.2.0`.
  final String version;
  final String name;
  final String notes;

  /// Trang release trên GitHub (dùng khi release không đính kèm gói cài đặt phù hợp).
  final String htmlUrl;
  final String? apkDownloadUrl;
  final int? apkSizeBytes;
  final String? ipaDownloadUrl;
  final int? ipaSizeBytes;
  final DateTime? publishedAt;

  static bool get _isIosPlatform => !kIsWeb && Platform.isIOS;

  String? downloadUrlFor({required bool isIos}) =>
      isIos ? ipaDownloadUrl : apkDownloadUrl;

  int? sizeBytesFor({required bool isIos}) =>
      isIos ? ipaSizeBytes : apkSizeBytes;

  /// Link mở khi bấm "Cập nhật ngay" cho nền tảng chỉ định (mặc định theo máy hiện tại).
  String preferredDownloadUrl({bool? isIos}) =>
      downloadUrlFor(isIos: isIos ?? _isIosPlatform) ?? htmlUrl;

  /// Link mở khi bấm "Cập nhật ngay".
  String get downloadUrl => preferredDownloadUrl();

  /// Đọc JSON của `GET /repos/{owner}/{repo}/releases/latest`.
  /// Trả về null nếu là bản nháp / bản thử nghiệm hoặc thiếu tag.
  static AppReleaseInfo? fromGitHubJson(Map<String, dynamic> json) {
    if (json['draft'] == true || json['prerelease'] == true) return null;
    final tag = (json['tag_name'] as String?)?.trim() ?? '';
    if (tag.isEmpty) return null;
    final htmlUrl = (json['html_url'] as String?)?.trim() ?? '';
    final apkAsset = pickApkAsset(json['assets']);
    final ipaAsset = pickIpaAsset(json['assets']);
    final rawName = (json['name'] as String?)?.trim() ?? '';
    return AppReleaseInfo(
      tagName: tag,
      version: AppUpdateService.normalizeVersion(tag),
      name: rawName.isEmpty ? tag : rawName,
      notes: ((json['body'] as String?) ?? '').trim(),
      htmlUrl: htmlUrl,
      apkDownloadUrl: apkAsset?.$1,
      apkSizeBytes: apkAsset?.$2,
      ipaDownloadUrl: ipaAsset?.$1,
      ipaSizeBytes: ipaAsset?.$2,
      publishedAt: DateTime.tryParse((json['published_at'] as String?) ?? ''),
    );
  }

  /// Chọn file `.apk`: ưu tiên `app-release.apk` (bản universal), rồi bản `arm64`,
  /// sau đó bất kỳ `.apk` nào. Trả về (url, size) hoặc null nếu không có.
  static (String, int?)? pickApkAsset(Object? assets) {
    if (assets is! List) return null;
    final apks = <Map<String, dynamic>>[];
    for (final a in assets) {
      if (a is! Map) continue;
      final m = Map<String, dynamic>.from(a);
      final name = (m['name'] as String?)?.toLowerCase() ?? '';
      final url = m['browser_download_url'] as String?;
      if (name.endsWith('.apk') && url != null && url.isNotEmpty) apks.add(m);
    }
    if (apks.isEmpty) return null;
    Map<String, dynamic>? find(bool Function(String name) test) {
      for (final m in apks) {
        if (test((m['name'] as String).toLowerCase())) return m;
      }
      return null;
    }

    final chosen =
        find((n) => n == 'app-release.apk') ??
        find((n) => n.contains('arm64')) ??
        apks.first;
    return (
      chosen['browser_download_url'] as String,
      (chosen['size'] as num?)?.toInt(),
    );
  }

  /// Chọn file `.ipa` cho iOS: ưu tiên `suc_khoe-ios-unsigned.ipa`, rồi tên có `ios`,
  /// sau đó bất kỳ `.ipa` nào. Trả về (url, size) hoặc null nếu không có.
  static (String, int?)? pickIpaAsset(Object? assets) {
    if (assets is! List) return null;
    final ipas = <Map<String, dynamic>>[];
    for (final a in assets) {
      if (a is! Map) continue;
      final m = Map<String, dynamic>.from(a);
      final name = (m['name'] as String?)?.toLowerCase() ?? '';
      final url = m['browser_download_url'] as String?;
      if (name.endsWith('.ipa') && url != null && url.isNotEmpty) ipas.add(m);
    }
    if (ipas.isEmpty) return null;
    Map<String, dynamic>? find(bool Function(String name) test) {
      for (final m in ipas) {
        if (test((m['name'] as String).toLowerCase())) return m;
      }
      return null;
    }

    final chosen =
        find((n) => n == 'suc_khoe-ios-unsigned.ipa') ??
        find((n) => n.contains('ios')) ??
        ipas.first;
    return (
      chosen['browser_download_url'] as String,
      (chosen['size'] as num?)?.toInt(),
    );
  }
}

enum AppUpdateStatus { updateAvailable, upToDate, noRelease, error }

class AppUpdateCheckResult {
  const AppUpdateCheckResult({
    required this.currentVersion,
    required this.status,
    this.latest,
    this.errorMessage,
  });

  /// Phiên bản đang cài, vd. `1.1.0+2`.
  final String currentVersion;
  final AppUpdateStatus status;
  final AppReleaseInfo? latest;
  final String? errorMessage;

  bool get hasUpdate => status == AppUpdateStatus.updateAvailable;
}

/// Tự kiểm tra bản mới qua GitHub Releases của repo công khai.
///
/// - Không cần đăng nhập / token: gọi API công khai `releases/latest`.
/// - Lưu trạng thái nhẹ trong box `meta`: lần kiểm tra gần nhất và tag người dùng đã bỏ qua.
/// - Không bao giờ throw ra ngoài: lỗi mạng trả về [AppUpdateStatus.error].
class AppUpdateService {
  AppUpdateService({
    required Box<dynamic> metaBox,
    ReleaseFetcher? fetcher,
    CurrentVersionLoader? currentVersionLoader,
    DateTime Function()? clock,
    this.owner = 'tobidt912',
    this.repo = 'suc_khoe',
    this.timeout = const Duration(seconds: 8),
  }) : _meta = metaBox,
       _fetcher = fetcher,
       _versionLoader = currentVersionLoader,
       _clock = clock ?? DateTime.now;

  final Box<dynamic> _meta;
  final ReleaseFetcher? _fetcher;
  final CurrentVersionLoader? _versionLoader;
  final DateTime Function() _clock;
  final String owner;
  final String repo;
  final Duration timeout;

  static const String keyLastCheckMs = 'pref_updateLastCheckMs';
  static const String keySkippedTag = 'pref_updateSkippedTag';

  Uri get latestReleaseUri =>
      Uri.https('api.github.com', '/repos/$owner/$repo/releases/latest');

  /// Trang danh sách release (dùng cho link "xem tất cả").
  String get releasesPageUrl => 'https://github.com/$owner/$repo/releases';

  // ---------------------------------------------------------------------------
  // So sánh phiên bản
  // ---------------------------------------------------------------------------

  /// Bỏ tiền tố `v`/`V` và khoảng trắng: `v1.2.0` → `1.2.0`, `1.2.0+3` giữ nguyên.
  static String normalizeVersion(String v) {
    var s = v.trim();
    if (s.startsWith('v') || s.startsWith('V')) s = s.substring(1);
    return s;
  }

  /// `1.1.0+2` → `v1.1.0` (để hiển thị gọn).
  static String displayVersion(String v) {
    final core = normalizeVersion(v).split('+').first;
    return core.isEmpty ? v : 'v$core';
  }

  /// So sánh 2 phiên bản dạng `MAJOR.MINOR.PATCH[-pre][+build]`, chấp nhận tiền tố `v`.
  /// Trả về < 0 nếu a cũ hơn b, 0 nếu bằng, > 0 nếu a mới hơn.
  /// - So từng số: `1.10.0 > 1.2.0`, `1.1.1 > 1.1.0`, thiếu phần coi là 0 (`1.2 == 1.2.0`).
  /// - Bản có hậu tố `-beta` cũ hơn bản chính thức cùng số.
  /// - Số build (`+3`) chỉ được so khi CẢ HAI cùng có (tag `v1.1.0` == app `1.1.0+2`).
  static int compareVersions(String a, String b) {
    final pa = _ParsedVersion.parse(a);
    final pb = _ParsedVersion.parse(b);
    final len = pa.parts.length > pb.parts.length
        ? pa.parts.length
        : pb.parts.length;
    for (var i = 0; i < len; i++) {
      final x = i < pa.parts.length ? pa.parts[i] : 0;
      final y = i < pb.parts.length ? pb.parts[i] : 0;
      if (x != y) return x < y ? -1 : 1;
    }
    if (pa.preRelease != pb.preRelease) {
      if (pa.preRelease == null) return 1;
      if (pb.preRelease == null) return -1;
      return pa.preRelease!.compareTo(pb.preRelease!).sign;
    }
    final ba = pa.build;
    final bb = pb.build;
    if (ba != null && bb != null && ba != bb) return ba < bb ? -1 : 1;
    return 0;
  }

  // ---------------------------------------------------------------------------
  // Trạng thái lưu trong meta
  // ---------------------------------------------------------------------------

  String? get skippedTag {
    final v = _meta.get(keySkippedTag);
    return v is String && v.isNotEmpty ? v : null;
  }

  DateTime? get lastCheckAt {
    final v = _meta.get(keyLastCheckMs);
    return v is int ? DateTime.fromMillisecondsSinceEpoch(v) : null;
  }

  Future<void> skipVersion(String tagName) => _meta.put(keySkippedTag, tagName);

  Future<void> clearSkippedVersion() => _meta.delete(keySkippedTag);

  /// Phiên bản đang cài, vd. `1.1.0+2` (không throw; lỗi → `0.0.0`).
  Future<String> getCurrentVersionLabel() async {
    try {
      final loader = _versionLoader;
      if (loader != null) return await loader();
      final info = await PackageInfo.fromPlatform();
      final build = info.buildNumber.trim();
      return build.isEmpty ? info.version : '${info.version}+$build';
    } catch (_) {
      return '0.0.0';
    }
  }

  // ---------------------------------------------------------------------------
  // Kiểm tra
  // ---------------------------------------------------------------------------

  /// Kiểm tra ngay (nút "Kiểm tra cập nhật" trong Cài đặt).
  /// [force] = true: vẫn báo bản mới kể cả khi người dùng từng bấm "Bỏ qua bản này".
  /// Không bao giờ throw.
  Future<AppUpdateCheckResult> checkForUpdate({bool force = true}) async {
    final current = await getCurrentVersionLabel();
    try {
      final res = await _fetch(latestReleaseUri).timeout(timeout);
      if (res.statusCode == 404) {
        await _markChecked();
        return AppUpdateCheckResult(
          currentVersion: current,
          status: AppUpdateStatus.noRelease,
        );
      }
      if (res.statusCode == 403 || res.statusCode == 429) {
        return AppUpdateCheckResult(
          currentVersion: current,
          status: AppUpdateStatus.error,
          errorMessage: 'GitHub đang giới hạn số lần kiểm tra. Vui lòng thử lại sau ít phút.',
        );
      }
      if (res.statusCode != 200) {
        return AppUpdateCheckResult(
          currentVersion: current,
          status: AppUpdateStatus.error,
          errorMessage: 'Máy chủ GitHub trả lỗi ${res.statusCode}.',
        );
      }
      final decoded = jsonDecode(res.body);
      final latest = decoded is Map<String, dynamic>
          ? AppReleaseInfo.fromGitHubJson(decoded)
          : null;
      await _markChecked();
      if (latest == null) {
        return AppUpdateCheckResult(
          currentVersion: current,
          status: AppUpdateStatus.noRelease,
        );
      }
      final newer = compareVersions(latest.version, current) > 0;
      final skipped = !force && skippedTag == latest.tagName;
      return AppUpdateCheckResult(
        currentVersion: current,
        latest: latest,
        status: newer && !skipped
            ? AppUpdateStatus.updateAvailable
            : AppUpdateStatus.upToDate,
      );
    } on TimeoutException {
      return _error(
        current,
        'Hết thời gian chờ GitHub. Kiểm tra mạng rồi thử lại.',
      );
    } on SocketException {
      return _error(
        current,
        'Không kết nối được GitHub. Kiểm tra mạng rồi thử lại.',
      );
    } on HttpException {
      return _error(
        current,
        'Không kết nối được GitHub. Kiểm tra mạng rồi thử lại.',
      );
    } on FormatException {
      return _error(current, 'Dữ liệu trả về từ GitHub không hợp lệ.');
    } catch (_) {
      return _error(current, 'Không kiểm tra được bản cập nhật.');
    }
  }

  /// Kiểm tra ngầm khi mở app: tối đa 1 lần mỗi [cooldown], bỏ qua bản người dùng
  /// đã chọn "Bỏ qua". Chỉ trả về kết quả khi THẬT SỰ có bản mới cần báo; còn lại null.
  /// Không bao giờ throw.
  Future<AppUpdateCheckResult?> checkSilentlyIfDue({
    Duration cooldown = const Duration(hours: 6),
  }) async {
    try {
      final last = lastCheckAt;
      if (last != null) {
        final elapsed = _clock().difference(last);
        // elapsed âm (đổi giờ máy) cũng coi như đến hạn.
        if (!elapsed.isNegative && elapsed < cooldown) return null;
      }
      final result = await checkForUpdate(force: false);
      return result.hasUpdate ? result : null;
    } catch (_) {
      return null;
    }
  }

  AppUpdateCheckResult _error(String current, String message) =>
      AppUpdateCheckResult(
        currentVersion: current,
        status: AppUpdateStatus.error,
        errorMessage: message,
      );

  Future<void> _markChecked() async {
    try {
      await _meta.put(keyLastCheckMs, _clock().millisecondsSinceEpoch);
    } catch (_) {}
  }

  Future<ReleaseHttpResponse> _fetch(Uri uri) {
    final f = _fetcher;
    if (f != null) return f(uri);
    return _defaultFetch(uri);
  }

  Future<ReleaseHttpResponse> _defaultFetch(Uri uri) async {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final req = await client.getUrl(uri);
      req.headers.set(HttpHeaders.acceptHeader, 'application/vnd.github+json');
      req.headers.set(HttpHeaders.userAgentHeader, 'suc_khoe-app');
      req.headers.set('X-GitHub-Api-Version', '2022-11-28');
      final res = await req.close();
      final body = await res.transform(utf8.decoder).join();
      return ReleaseHttpResponse(res.statusCode, body);
    } finally {
      client.close(force: true);
    }
  }
}

class _ParsedVersion {
  const _ParsedVersion(this.parts, this.preRelease, this.build);

  final List<int> parts;
  final String? preRelease;
  final int? build;

  static _ParsedVersion parse(String raw) {
    var s = AppUpdateService.normalizeVersion(raw);
    int? build;
    final plus = s.indexOf('+');
    if (plus >= 0) {
      build = int.tryParse(_leadingDigits(s.substring(plus + 1)));
      s = s.substring(0, plus);
    }
    String? pre;
    final dash = s.indexOf('-');
    if (dash >= 0) {
      pre = s.substring(dash + 1);
      s = s.substring(0, dash);
    }
    final parts = s
        .split('.')
        .map((p) => int.tryParse(_leadingDigits(p)) ?? 0)
        .toList();
    return _ParsedVersion(
      parts,
      pre == null || pre.isEmpty ? null : pre,
      build,
    );
  }

  static String _leadingDigits(String s) {
    final m = RegExp(r'^\d+').firstMatch(s.trim());
    return m?.group(0) ?? '';
  }
}
