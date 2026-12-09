import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/theme/app_theme.dart';
import '../../core/update/app_update_service.dart';

bool _defaultIsIos() => !kIsWeb && Platform.isIOS;

/// Kết quả người dùng chọn trong hộp thoại cập nhật.
enum UpdateDialogAction { later, skip, update }

/// Mở trình duyệt / trình tải xuống. Cho phép thay thế trong test.
typedef UpdateUrlOpener = Future<bool> Function(Uri uri);

Future<bool> _defaultOpen(Uri uri) =>
    launchUrl(uri, mode: LaunchMode.externalApplication);

/// Hộp thoại báo có bản mới trên GitHub Releases.
/// [allowSkip] = true (khi tự kiểm tra lúc mở app) hiện thêm nút "Bỏ qua bản này".
Future<UpdateDialogAction?> showUpdateAvailableDialog(
  BuildContext context, {
  required AppUpdateCheckResult result,
  required AppUpdateService service,
  bool allowSkip = false,
  bool? isIos,
  UpdateUrlOpener? openUrl,
}) async {
  final latest = result.latest;
  if (latest == null) return null;
  final ios = isIos ?? _defaultIsIos();
  final messenger = ScaffoldMessenger.maybeOf(context);
  final action = await showDialog<UpdateDialogAction>(
    context: context,
    builder: (ctx) => UpdateAvailableDialog(
      currentVersion: result.currentVersion,
      latest: latest,
      allowSkip: allowSkip,
      isIos: ios,
    ),
  );
  switch (action) {
    case UpdateDialogAction.skip:
      await service.skipVersion(latest.tagName);
    case UpdateDialogAction.update:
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

class UpdateAvailableDialog extends StatelessWidget {
  const UpdateAvailableDialog({
    super.key,
    required this.currentVersion,
    required this.latest,
    this.allowSkip = false,
    this.isIos,
  });

  final String currentVersion;
  final AppReleaseInfo latest;
  final bool allowSkip;
  final bool? isIos;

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
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final primaryText = AppTheme.primaryTextColor(context);
    final secondaryText = AppTheme.secondaryTextColor(context);
    final notes = latest.notes.isEmpty ? defaultNotes : latest.notes;
    final ios = isIos ?? _defaultIsIos();
    final packageLabel = ios ? 'IPA' : 'APK';
    final packageUrl = latest.downloadUrlFor(isIos: ios);
    final size = latest.sizeBytesFor(isIos: ios);

    return AlertDialog(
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
            child: const Icon(
              Icons.system_update_rounded,
              color: AppTheme.primaryColor,
              size: 26,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              'Có bản cập nhật mới',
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
        constraints: const BoxConstraints(maxHeight: 360),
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
                  label: AppUpdateService.displayVersion(currentVersion),
                  color: secondaryText,
                  background: AppTheme.subtleSurfaceColor(context),
                ),
                Icon(
                  Icons.arrow_forward_rounded,
                  size: 18,
                  color: secondaryText,
                ),
                _VersionPill(
                  label: AppUpdateService.displayVersion(latest.version),
                  color: AppTheme.primaryColor,
                  background: AppTheme.primaryColor.withValues(
                    alpha: isDark ? 0.22 : 0.12,
                  ),
                ),
                if (size != null && size > 0)
                  Text(
                    '$packageLabel · ${formatBytes(size)}',
                    style: TextStyle(fontSize: 14, color: secondaryText),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            Text(
              latest.name,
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
            ],
          ],
        ),
      ),
      actions: [
        if (allowSkip)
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
          onPressed: () => Navigator.pop(context, UpdateDialogAction.update),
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
      ],
    );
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
