import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/theme/app_theme.dart';
import '../../core/update/apk_in_app_updater.dart';
import '../../core/update/app_update_service.dart';

bool _defaultIsIos() => !kIsWeb && Platform.isIOS;
bool _defaultIsAndroid() => !kIsWeb && Platform.isAndroid;

/// Kết quả người dùng chọn trong hộp thoại cập nhật.
enum UpdateDialogAction { later, skip, update }

/// Mở trình duyệt / trình tải xuống. Cho phép thay thế trong test.
typedef UpdateUrlOpener = Future<bool> Function(Uri uri);

Future<bool> _defaultOpen(Uri uri) =>
    launchUrl(uri, mode: LaunchMode.externalApplication);

/// Hộp thoại báo có bản mới trên GitHub Releases.
///
/// - Trên Android khi có link `.apk` (và không bị ép `openUrl`): tải trực tiếp
///   trong ứng dụng với thanh tiến độ và mở trình cài đặt Android ngay lập tức.
/// - Trên iOS hoặc khi không có file cài đặt: mở liên kết tải trên trình duyệt.
/// - [allowSkip] = true (khi tự kiểm tra lúc mở app) hiện thêm nút "Bỏ qua bản này".
Future<UpdateDialogAction?> showUpdateAvailableDialog(
  BuildContext context, {
  required AppUpdateCheckResult result,
  required AppUpdateService service,
  bool allowSkip = false,
  bool? isIos,
  bool? isAndroid,
  UpdateUrlOpener? openUrl,
  ApkInAppUpdater? apkUpdater,
}) async {
  final latest = result.latest;
  if (latest == null) return null;
  final ios = isIos ?? _defaultIsIos();
  final android = isAndroid ?? (!ios && _defaultIsAndroid());
  final canInAppUpdate =
      android &&
      !ios &&
      latest.apkDownloadUrl != null &&
      (apkUpdater != null || openUrl == null);

  final messenger = ScaffoldMessenger.maybeOf(context);
  var handledInApp = false;

  final action = await showDialog<UpdateDialogAction>(
    context: context,
    barrierDismissible: !canInAppUpdate,
    builder: (ctx) => UpdateAvailableDialog(
      currentVersion: result.currentVersion,
      latest: latest,
      allowSkip: allowSkip,
      isIos: ios,
      useInAppAndroidUpdate: canInAppUpdate,
      apkUpdater: canInAppUpdate ? (apkUpdater ?? ApkInAppUpdater()) : null,
      onInAppHandled: () => handledInApp = true,
    ),
  );
  switch (action) {
    case UpdateDialogAction.skip:
      await service.skipVersion(latest.tagName);
    case UpdateDialogAction.update:
      if (handledInApp) break;
      var ok = false;
      try {
        ok = await (openUrl ?? _defaultOpen)(
          Uri.parse(latest.preferredDownloadUrl(isIos: ios)),
        );
      } catch (_) {
        ok = false;
      }
      if (!ok) {
        messenger?.showSnackBar(
          SnackBar(
            content: Text(
              'Không mở được trình duyệt. Bạn có thể tải thủ công tại: ${latest.htmlUrl}',
            ),
          ),
        );
      }
    case UpdateDialogAction.later:
    case null:
      break;
  }
  return action;
}

enum _InAppPhase { idle, downloading, permissionRequired, launching, error }

class UpdateAvailableDialog extends StatefulWidget {
  const UpdateAvailableDialog({
    super.key,
    required this.currentVersion,
    required this.latest,
    this.allowSkip = false,
    this.isIos,
    this.useInAppAndroidUpdate = false,
    this.apkUpdater,
    this.onInAppHandled,
  });

  final String currentVersion;
  final AppReleaseInfo latest;
  final bool allowSkip;
  final bool? isIos;
  final bool useInAppAndroidUpdate;
  final ApkInAppUpdater? apkUpdater;
  final VoidCallback? onInAppHandled;

  static const String defaultNotes =
      'Bản cập nhật sửa lỗi và cải thiện độ ổn định. Dữ liệu của bạn được giữ nguyên khi cài đè.';

  static String formatBytes(int bytes) {
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    if (bytes >= 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
    return '$bytes B';
  }

  @override
  State<UpdateAvailableDialog> createState() => _UpdateAvailableDialogState();
}

class _UpdateAvailableDialogState extends State<UpdateAvailableDialog>
    with WidgetsBindingObserver {
  _InAppPhase _phase = _InAppPhase.idle;
  ApkDownloadProgress? _progress;
  ApkDownloadCancelToken? _cancelToken;
  String? _downloadedApkPath;
  String? _errorMessage;
  bool _waitingPermissionResume = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cancelToken?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        _waitingPermissionResume &&
        _phase == _InAppPhase.permissionRequired &&
        _downloadedApkPath != null) {
      _waitingPermissionResume = false;
      unawaited(_tryInstallDownloaded(autoFromResume: true));
    }
  }

  Future<void> _startInAppUpdate() async {
    final updater = widget.apkUpdater;
    final apkUrl = widget.latest.apkDownloadUrl;
    if (updater == null || apkUrl == null) {
      Navigator.pop(context, UpdateDialogAction.update);
      return;
    }

    // Nếu đã tải xong file từ lần bấm trước, mở trình cài đặt luôn.
    final cachedPath = _downloadedApkPath;
    if (cachedPath != null && File(cachedPath).existsSync()) {
      await _tryInstallDownloaded();
      return;
    }

    final token = ApkDownloadCancelToken();
    _cancelToken = token;
    setState(() {
      _phase = _InAppPhase.downloading;
      _errorMessage = null;
      _progress = ApkDownloadProgress(
        receivedBytes: 0,
        totalBytes: widget.latest.apkSizeBytes,
      );
    });

    try {
      final path = await updater.downloadApk(
        url: Uri.parse(apkUrl),
        versionTag: widget.latest.tagName,
        expectedBytes: widget.latest.apkSizeBytes,
        cancelToken: token,
        onProgress: (p) {
          if (!mounted || token.isCancelled) return;
          setState(() => _progress = p);
        },
      );
      if (!mounted || token.isCancelled) return;
      _downloadedApkPath = path;
      await _tryInstallDownloaded();
    } on ApkDownloadCancelledException {
      if (!mounted) return;
      setState(() {
        _phase = _InAppPhase.idle;
        _progress = null;
      });
    } on TimeoutException {
      if (!mounted) return;
      setState(() {
        _phase = _InAppPhase.error;
        _errorMessage =
            'Hết thời gian chờ tải xuống. Kiểm tra kết nối mạng rồi thử lại.';
      });
    } on SocketException {
      if (!mounted) return;
      setState(() {
        _phase = _InAppPhase.error;
        _errorMessage =
            'Mất kết nối mạng trong lúc tải. Vui lòng thử lại hoặc mở trình duyệt.';
      });
    } on HttpException catch (e) {
      if (!mounted) return;
      setState(() {
        _phase = _InAppPhase.error;
        _errorMessage = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _phase = _InAppPhase.error;
        _errorMessage =
            'Không tải được file cập nhật. Bạn có thể thử lại hoặc mở trình duyệt.';
      });
    } finally {
      if (_cancelToken == token) {
        _cancelToken = null;
      }
    }
  }

  Future<void> _tryInstallDownloaded({bool autoFromResume = false}) async {
    final updater = widget.apkUpdater;
    final path = _downloadedApkPath;
    if (updater == null || path == null) return;

    try {
      final canInstall = await updater.canRequestPackageInstalls();
      if (!mounted) return;
      if (!canInstall) {
        setState(() {
          _phase = _InAppPhase.permissionRequired;
          _errorMessage = autoFromResume
              ? 'Quyền cài đặt vẫn chưa được bật. Hãy bật công tắc cho Sức Khỏe Tại Nhà.'
              : null;
        });
        return;
      }

      setState(() {
        _phase = _InAppPhase.launching;
        _errorMessage = null;
      });

      final launched = await updater.installApk(path);
      if (!mounted) return;
      if (launched) {
        widget.onInAppHandled?.call();
        Navigator.pop(context, UpdateDialogAction.update);
      } else {
        setState(() {
          _phase = _InAppPhase.error;
          _errorMessage =
              'Không mở được trình cài đặt Android. Bạn có thể thử lại hoặc tải qua trình duyệt.';
        });
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _phase = _InAppPhase.error;
        _errorMessage =
            'Không mở được trình cài đặt Android. Bạn có thể thử lại hoặc tải qua trình duyệt.';
      });
    }
  }

  Future<void> _openPermissionSettings() async {
    final updater = widget.apkUpdater;
    if (updater == null) return;
    _waitingPermissionResume = true;
    try {
      await updater.openInstallPermissionSettings();
    } catch (_) {
      _waitingPermissionResume = false;
      if (!mounted) return;
      setState(() {
        _errorMessage =
            'Không mở được trang cấp quyền. Hãy vào Cài đặt → Ứng dụng → Sức Khỏe Tại Nhà → Cài ứng dụng không xác định.';
      });
    }
  }

  void _cancelDownload() {
    _cancelToken?.cancel();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final primaryText = AppTheme.primaryTextColor(context);
    final secondaryText = AppTheme.secondaryTextColor(context);
    final notes = widget.latest.notes.isEmpty
        ? UpdateAvailableDialog.defaultNotes
        : widget.latest.notes;
    final ios = widget.isIos ?? _defaultIsIos();
    final packageLabel = ios ? 'IPA' : 'APK';
    final packageUrl = widget.latest.downloadUrlFor(isIos: ios);
    final size = widget.latest.sizeBytesFor(isIos: ios);
    final isBusy =
        _phase == _InAppPhase.downloading || _phase == _InAppPhase.launching;

    return PopScope(
      canPop: !isBusy,
      child: AlertDialog(
        backgroundColor: AppTheme.cardBg(context),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        titlePadding: const EdgeInsets.fromLTRB(24, 24, 24, 8),
        contentPadding: const EdgeInsets.fromLTRB(24, 8, 24, 8),
        actionsPadding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
        title: Row(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: AppTheme.primaryColor.withValues(
                  alpha: isDark ? 0.22 : 0.12,
                ),
                shape: BoxShape.circle,
              ),
              child: Icon(
                _phase == _InAppPhase.permissionRequired
                    ? Icons.verified_user_rounded
                    : Icons.system_update_rounded,
                color: AppTheme.primaryColor,
                size: 26,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                _titleForPhase(),
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: primaryText,
                ),
              ),
            ),
          ],
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 380),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _VersionPill(
                    label: AppUpdateService.displayVersion(
                      widget.currentVersion,
                    ),
                    color: secondaryText,
                    background: AppTheme.subtleSurfaceColor(context),
                  ),
                  Icon(
                    Icons.arrow_forward_rounded,
                    size: 18,
                    color: secondaryText,
                  ),
                  _VersionPill(
                    label: AppUpdateService.displayVersion(
                      widget.latest.version,
                    ),
                    color: AppTheme.primaryColor,
                    background: AppTheme.primaryColor.withValues(
                      alpha: isDark ? 0.22 : 0.12,
                    ),
                  ),
                  if (size != null && size > 0)
                    Text(
                      '$packageLabel · ${UpdateAvailableDialog.formatBytes(size)}',
                      style: TextStyle(fontSize: 14, color: secondaryText),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              if (_phase == _InAppPhase.idle) ...[
                Text(
                  widget.latest.name,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: primaryText,
                  ),
                ),
                const SizedBox(height: 8),
                Flexible(
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppTheme.subtleSurfaceColor(context),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: SingleChildScrollView(
                      child: Text(
                        notes,
                        style: TextStyle(
                          fontSize: 15,
                          height: 1.4,
                          color: primaryText,
                        ),
                      ),
                    ),
                  ),
                ),
                if (packageUrl == null) ...[
                  const SizedBox(height: 10),
                  Text(
                    'Bản này chưa đính kèm file $packageLabel, app sẽ mở trang phát hành trên GitHub.',
                    style: TextStyle(fontSize: 13, color: secondaryText),
                  ),
                ] else if (ios) ...[
                  const SizedBox(height: 10),
                  Text(
                    'Tải file IPA rồi cài lại qua Sideloadly / SideStore để cập nhật.',
                    style: TextStyle(fontSize: 13, color: secondaryText),
                  ),
                ] else if (widget.useInAppAndroidUpdate) ...[
                  const SizedBox(height: 10),
                  Text(
                    'Tải và cài trực tiếp ngay trong ứng dụng, toàn bộ dữ liệu được giữ nguyên.',
                    style: TextStyle(fontSize: 13, color: secondaryText),
                  ),
                ],
              ] else if (_phase == _InAppPhase.downloading ||
                  _phase == _InAppPhase.launching) ...[
                Flexible(
                  child: SingleChildScrollView(
                    child: _buildDownloadingBody(
                      context,
                      primaryText,
                      secondaryText,
                    ),
                  ),
                ),
              ] else if (_phase == _InAppPhase.permissionRequired) ...[
                Flexible(
                  child: SingleChildScrollView(
                    child: _buildPermissionBody(
                      context,
                      primaryText,
                      secondaryText,
                    ),
                  ),
                ),
              ] else if (_phase == _InAppPhase.error) ...[
                Flexible(
                  child: SingleChildScrollView(
                    child: _buildErrorBody(context, primaryText),
                  ),
                ),
              ],
            ],
          ),
        ),
        actions: _buildActions(context, secondaryText),
      ),
    );
  }

  String _titleForPhase() {
    switch (_phase) {
      case _InAppPhase.idle:
        return 'Có bản cập nhật mới';
      case _InAppPhase.downloading:
        return 'Đang tải bản cập nhật';
      case _InAppPhase.permissionRequired:
        return 'Cấp quyền cài đặt';
      case _InAppPhase.launching:
        return 'Đang mở trình cài đặt';
      case _InAppPhase.error:
        return 'Cập nhật chưa thành công';
    }
  }

  Widget _buildDownloadingBody(
    BuildContext context,
    Color primaryText,
    Color secondaryText,
  ) {
    final progress = _progress;
    final fraction = _phase == _InAppPhase.launching
        ? 1.0
        : progress?.fraction;
    final pctText = fraction != null ? '${(fraction * 100).round()}%' : '...';
    final received = progress?.receivedBytes ?? 0;
    final total = progress?.totalBytes;
    final bytesText = total != null && total > 0
        ? '${UpdateAvailableDialog.formatBytes(received)} / ${UpdateAvailableDialog.formatBytes(total)}'
        : UpdateAvailableDialog.formatBytes(received);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.subtleSurfaceColor(context),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _phase == _InAppPhase.launching
                      ? 'Đã tải xong, đang mở hộp thoại cài đặt Android...'
                      : 'Đang tải gói cài đặt APK...',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: primaryText,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                pctText,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: AppTheme.primaryColor,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: fraction,
              minHeight: 8,
              backgroundColor: AppTheme.primaryColor.withValues(alpha: 0.14),
              valueColor: const AlwaysStoppedAnimation<Color>(
                AppTheme.primaryColor,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            bytesText,
            style: TextStyle(fontSize: 13, color: secondaryText),
          ),
        ],
      ),
    );
  }

  Widget _buildPermissionBody(
    BuildContext context,
    Color primaryText,
    Color secondaryText,
  ) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.subtleSurfaceColor(context),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.check_circle_rounded,
                color: AppTheme.primaryColor,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Đã tải xong bản cập nhật',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: primaryText,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Bật quyền "Cho phép từ nguồn này" cho Sức Khỏe Tại Nhà (chỉ cần 1 lần). Khi quay lại, app sẽ tự mở cài đặt.',
            style: TextStyle(fontSize: 14, height: 1.4, color: primaryText),
          ),
          if (_errorMessage != null) ...[
            const SizedBox(height: 8),
            Text(
              _errorMessage!,
              style: const TextStyle(
                fontSize: 13,
                color: AppTheme.dangerColor,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildErrorBody(BuildContext context, Color primaryText) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.dangerColor.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.error_outline_rounded,
            color: AppTheme.dangerColor,
            size: 22,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              _errorMessage ?? 'Đã xảy ra lỗi khi tải bản cập nhật.',
              style: TextStyle(fontSize: 14, height: 1.4, color: primaryText),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildActions(BuildContext context, Color secondaryText) {
    switch (_phase) {
      case _InAppPhase.idle:
        return [
          if (widget.allowSkip)
            TextButton(
              onPressed: () => Navigator.pop(context, UpdateDialogAction.skip),
              style: TextButton.styleFrom(foregroundColor: secondaryText),
              child: const Text('Bỏ qua bản này'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(context, UpdateDialogAction.later),
            child: const Text('Để sau'),
          ),
          FilledButton.icon(
            onPressed: widget.useInAppAndroidUpdate
                ? _startInAppUpdate
                : () => Navigator.pop(context, UpdateDialogAction.update),
            style: FilledButton.styleFrom(
              backgroundColor: AppTheme.primaryColor,
              foregroundColor: Colors.white,
              minimumSize: const Size(0, 44),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(22),
              ),
            ),
            icon: const Icon(Icons.download_rounded, size: 20),
            label: const Text(
              'Cập nhật ngay',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ];

      case _InAppPhase.downloading:
        return [
          TextButton(
            onPressed: _cancelDownload,
            style: TextButton.styleFrom(foregroundColor: secondaryText),
            child: const Text('Hủy tải'),
          ),
        ];

      case _InAppPhase.launching:
        return const [];

      case _InAppPhase.permissionRequired:
        return [
          TextButton(
            onPressed: () => Navigator.pop(context, UpdateDialogAction.later),
            style: TextButton.styleFrom(foregroundColor: secondaryText),
            child: const Text('Để sau'),
          ),
          TextButton(
            onPressed: _tryInstallDownloaded,
            child: const Text('Cài đặt ngay'),
          ),
          FilledButton.icon(
            onPressed: _openPermissionSettings,
            style: FilledButton.styleFrom(
              backgroundColor: AppTheme.primaryColor,
              foregroundColor: Colors.white,
              minimumSize: const Size(0, 44),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(22),
              ),
            ),
            icon: const Icon(Icons.settings_rounded, size: 18),
            label: const Text(
              'Mở cài đặt quyền',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ];

      case _InAppPhase.error:
        return [
          TextButton(
            onPressed: () => Navigator.pop(context, UpdateDialogAction.later),
            style: TextButton.styleFrom(foregroundColor: secondaryText),
            child: const Text('Để sau'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, UpdateDialogAction.update),
            child: const Text('Mở trình duyệt'),
          ),
          FilledButton.icon(
            onPressed: _startInAppUpdate,
            style: FilledButton.styleFrom(
              backgroundColor: AppTheme.primaryColor,
              foregroundColor: Colors.white,
              minimumSize: const Size(0, 44),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(22),
              ),
            ),
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: const Text(
              'Thử lại',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ];
    }
  }
}

class _VersionPill extends StatelessWidget {
  const _VersionPill({
    required this.label,
    required this.color,
    required this.background,
  });

  final String label;
  final Color color;
  final Color background;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w800,
          color: color,
        ),
      ),
    );
  }
}
