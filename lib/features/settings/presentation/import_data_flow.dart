import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../app/app_dependencies.dart';
import '../../../app/theme/app_theme.dart';
import '../../../core/sync/data_import_service.dart';
import '../../../core/utils/date_utils.dart';

/// Luồng "Nhập dữ liệu (JSON)" hoàn chỉnh cho màn Cài đặt:
/// chọn tệp `.json` → kiểm tra kích thước & UTF-8 → xem trước (validate chặt) →
/// [ImportPreviewDialog] chọn Gộp / Ghi đè → nhập → SnackBar tóm tắt.
///
/// Trả về [ImportResult] nếu đã nhập, `null` nếu người dùng hủy hoặc tệp lỗi.
/// [importGamification]: tùy chọn, chuyển khối thử thách/huy chương cho module gamification
/// (mặc định ghi thẳng vào box `meta` theo khóa `gam_challenges_<uid>` / `gam_achievements_<uid>`).
Future<ImportResult?> showImportDataFlow(
  BuildContext context, {
  Future<void> Function(Map<String, dynamic> data, bool replace)?
  importGamification,
}) async {
  final deps = context.read<AppDependencies>();
  final messenger = ScaffoldMessenger.of(context);

  // 1. Chọn tệp
  PlatformFile? file;
  try {
    file = await FilePicker.pickFile(
      dialogTitle: 'Chọn tệp sao lưu (.json)',
      type: FileType.custom,
      allowedExtensions: const ['json'],
    );
  } catch (e) {
    if (context.mounted) {
      await _showImportError(
        context,
        'Không mở được trình chọn tệp',
        ['Vui lòng thử lại. Chi tiết: $e'],
      );
    }
    return null;
  }
  if (file == null || !context.mounted) return null;

  // 2. Kiểm tra kích thước & đọc UTF-8
  String text;
  try {
    final length = await file.length();
    if (length != null && length > SyncDataImport.maxFileBytes) {
      if (context.mounted) {
        await _showImportError(context, 'Tệp quá lớn', [
          'Tệp sao lưu tối đa 10 MB (tệp đã chọn ${_formatBytes(length)}).',
        ]);
      }
      return null;
    }
    final bytes = await file.readAsBytes();
    if (bytes.length > SyncDataImport.maxFileBytes) {
      if (context.mounted) {
        await _showImportError(context, 'Tệp quá lớn', [
          'Tệp sao lưu tối đa 10 MB (tệp đã chọn ${_formatBytes(bytes.length)}).',
        ]);
      }
      return null;
    }
    text = utf8.decode(bytes);
  } on FormatException {
    if (context.mounted) {
      await _showImportError(context, 'Không đọc được tệp', [
        'Tệp không phải văn bản UTF-8. Hãy chọn tệp JSON được xuất từ ứng dụng.',
      ]);
    }
    return null;
  } catch (e) {
    if (context.mounted) {
      await _showImportError(context, 'Không đọc được tệp', ['Chi tiết: $e']);
    }
    return null;
  }
  if (!context.mounted) return null;

  // 3. Xem trước (có vòng chờ cho tệp lớn)
  final preview = await _runWithLoading<ImportPreview>(
    context,
    'Đang kiểm tra tệp…',
    () => deps.sync.previewImportJson(text),
  );
  if (preview == null || !context.mounted) return null;
  if (!preview.isValid) {
    await _showImportError(context, 'Tệp không hợp lệ', [
      for (final e in preview.errors.take(5)) e.toString(),
    ]);
    return null;
  }

  // 4. Hộp thoại xem trước + nhập
  final result = await showDialog<ImportResult>(
    context: context,
    barrierDismissible: false,
    builder: (_) => ImportPreviewDialog(
      fileName: file!.name,
      preview: preview,
      onImport: (mode, includeProfile) => deps.sync.importPersonalData(
        preview: preview,
        mode: mode,
        prefs: deps.prefs,
        recommendationService: deps.recommendations,
        includeProfile: includeProfile,
        metaBox: deps.metaBox,
        importGamification: importGamification,
      ),
    ),
  );
  if (result == null) return null;

  final warn = result.warnings.isEmpty ? '' : '\n${result.warnings.first}';
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        duration: const Duration(seconds: 5),
        content: Text('${result.summary}$warn'),
      ),
    );
  return result;
}

Future<T?> _runWithLoading<T>(
  BuildContext context,
  String message,
  Future<T> Function() task,
) async {
  final navigator = Navigator.of(context, rootNavigator: true);
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    useRootNavigator: true,
    builder: (ctx) => PopScope(
      canPop: false,
      child: AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        content: Row(
          children: [
            const SizedBox(
              width: 28,
              height: 28,
              child: CircularProgressIndicator(strokeWidth: 3),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Text(message, style: const TextStyle(fontSize: 16)),
            ),
          ],
        ),
      ),
    ),
  );
  var closed = false;
  void close() {
    if (closed) return;
    closed = true;
    navigator.pop();
  }

  try {
    final result = await task();
    close();
    return result;
  } catch (e) {
    close();
    if (context.mounted) {
      await _showImportError(context, 'Không kiểm tra được tệp', ['Chi tiết: $e']);
    }
    return null;
  }
}

Future<void> _showImportError(
  BuildContext context,
  String title,
  List<String> lines,
) {
  final isDark = AppTheme.isDark(context);
  final danger = isDark ? const Color(0xFFFF8A80) : const Color(0xFFD32F2F);
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      icon: Icon(Icons.error_outline_rounded, color: danger, size: 36),
      title: Text(title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final l in lines)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(l, style: const TextStyle(fontSize: 15)),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Đóng'),
        ),
      ],
    ),
  );
}

String _formatBytes(int bytes) {
  if (bytes >= 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  if (bytes >= 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
  return '$bytes B';
}

/// Hộp thoại xem trước dữ liệu nhập: thống kê theo mục, cảnh báo, chọn Gộp / Ghi đè.
/// Tự thực hiện nhập qua [onImport] (hiện spinner, khóa nút) và `pop` với [ImportResult].
class ImportPreviewDialog extends StatefulWidget {
  const ImportPreviewDialog({
    super.key,
    required this.fileName,
    required this.preview,
    required this.onImport,
  });

  final String fileName;
  final ImportPreview preview;
  final Future<ImportResult> Function(ImportMode mode, bool includeProfile)
  onImport;

  @override
  State<ImportPreviewDialog> createState() => _ImportPreviewDialogState();
}

class _ImportPreviewDialogState extends State<ImportPreviewDialog> {
  static const Color _green = Color(0xFF00C853);
  static const Color _blue = Color(0xFF2979FF);

  ImportMode _mode = ImportMode.merge;
  bool _includeProfile = true;
  bool _busy = false;
  bool _showAllWarnings = false;
  String? _error;

  ImportPreview get _p => widget.preview;

  Future<void> _confirm() async {
    if (_busy) return;
    if (_mode == ImportMode.replace) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          title: const Text('Xác nhận ghi đè'),
          content: const Text(
            'Toàn bộ dữ liệu hiện tại của tài khoản này sẽ bị thay bằng bản sao lưu. '
            'Thao tác không thể hoàn tác. Bạn chắc chắn?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Hủy'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: TextButton.styleFrom(
                foregroundColor: const Color(0xFFD32F2F),
              ),
              child: const Text(
                'Ghi đè',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await widget.onImport(
        _mode,
        _p.hasProfile && _includeProfile,
      );
      if (mounted) Navigator.of(context).pop(result);
    } on DataImportException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Không thể nhập dữ liệu: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final primaryText = AppTheme.primaryTextColor(context);
    final secondaryText = AppTheme.secondaryTextColor(context);
    final danger = isDark ? const Color(0xFFFF8A80) : const Color(0xFFD32F2F);
    final isReplace = _mode == ImportMode.replace;

    return PopScope(
      canPop: !_busy,
      child: AlertDialog(
        backgroundColor: AppTheme.cardBg(context),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
        contentPadding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
        title: _Header(
          fileName: widget.fileName,
          exportedAt: _p.exportedAt,
          schemaVersion: _p.schemaVersion,
        ),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_p.isDifferentAccount) ...[
                  _InfoBanner(
                    icon: Icons.switch_account_rounded,
                    color: _blue,
                    text:
                        'Tệp thuộc tài khoản khác${_p.sourceEmail == null ? '' : ' (${_p.sourceEmail})'}. '
                        'Dữ liệu sẽ được gán cho tài khoản đang đăng nhập.',
                  ),
                  const SizedBox(height: 10),
                ],
                _StatsBox(preview: _p),
                if (_p.warnings.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  _WarningsBox(
                    warnings: _p.warnings,
                    invalidCount: _p.invalidItemCount,
                    expanded: _showAllWarnings,
                    onToggle: () =>
                        setState(() => _showAllWarnings = !_showAllWarnings),
                  ),
                ],
                const SizedBox(height: 14),
                Text(
                  'Chọn cách nhập',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: primaryText,
                  ),
                ),
                const SizedBox(height: 8),
                _ModeCard(
                  selected: !isReplace,
                  accent: _green,
                  icon: Icons.merge_type_rounded,
                  title: 'Gộp với dữ liệu hiện có (mặc định)',
                  subtitle:
                      'Giữ dữ liệu cũ, chỉ thêm bản ghi chưa có (tránh trùng ID).',
                  onTap: _busy
                      ? null
                      : () => setState(() => _mode = ImportMode.merge),
                ),
                const SizedBox(height: 8),
                _ModeCard(
                  selected: isReplace,
                  accent: const Color(0xFFFF5252),
                  icon: Icons.restore_rounded,
                  title: 'Ghi đè toàn bộ dữ liệu',
                  subtitle:
                      'Xóa dữ liệu hiện tại trên máy và thay bằng bản sao lưu này.',
                  onTap: _busy
                      ? null
                      : () => setState(() => _mode = ImportMode.replace),
                ),
                AnimatedSize(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  child: isReplace
                      ? Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: _DangerBanner(isDark: isDark),
                        )
                      : const SizedBox(width: double.infinity),
                ),
                if (_p.hasProfile) ...[
                  const SizedBox(height: 6),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    activeColor: _green,
                    value: _includeProfile,
                    onChanged: _busy
                        ? null
                        : (v) => setState(() => _includeProfile = v ?? true),
                    title: Text(
                      'Nhập cả hồ sơ & mục tiêu',
                      style: TextStyle(fontSize: 15, color: primaryText),
                    ),
                    subtitle: Text(
                      isReplace
                          ? 'Thay chiều cao, giới tính, đơn vị đo và mục tiêu bằng giá trị trong tệp'
                          : 'Chỉ điền các mục hồ sơ còn trống trên máy',
                      style: TextStyle(fontSize: 13, color: secondaryText),
                    ),
                  ),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _error!,
                    style: TextStyle(
                      color: danger,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        actionsPadding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
        actions: [
          TextButton(
            onPressed: _busy ? null : () => Navigator.of(context).pop(),
            style: TextButton.styleFrom(minimumSize: const Size(64, 48)),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: _busy ? null : _confirm,
            style: FilledButton.styleFrom(
              backgroundColor: isReplace ? const Color(0xFFD32F2F) : _green,
              foregroundColor: Colors.white,
              disabledBackgroundColor:
                  (isReplace ? const Color(0xFFD32F2F) : _green).withValues(
                    alpha: 0.5,
                  ),
              disabledForegroundColor: Colors.white,
              minimumSize: const Size(140, 48),
              shape: const StadiumBorder(),
            ),
            child: _busy
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.4,
                      color: Colors.white,
                    ),
                  )
                : Text(
                    isReplace ? 'Ghi đè & Nhập' : 'Xác nhận gộp',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
          ),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.fileName,
    required this.exportedAt,
    required this.schemaVersion,
  });

  final String fileName;
  final DateTime? exportedAt;
  final int schemaVersion;

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    const blue = Color(0xFF2979FF);
    final secondaryText = AppTheme.secondaryTextColor(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 46,
          height: 46,
          decoration: BoxDecoration(
            color: blue.withValues(alpha: isDark ? 0.22 : 0.12),
            shape: BoxShape.circle,
          ),
          child: Icon(
            Icons.restore_page_rounded,
            color: isDark ? const Color(0xFF64B5F6) : blue,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Xem trước dữ liệu nhập',
                style: TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                  color: AppTheme.primaryTextColor(context),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                fileName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13, color: secondaryText),
              ),
              Text(
                exportedAt == null
                    ? 'Không rõ thời điểm xuất · định dạng v$schemaVersion'
                    : 'Xuất lúc ${dateTimeFormat.format(exportedAt!.toLocal())} · định dạng v$schemaVersion',
                style: TextStyle(fontSize: 13, color: secondaryText),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _StatsBox extends StatelessWidget {
  const _StatsBox({required this.preview});

  final ImportPreview preview;

  @override
  Widget build(BuildContext context) {
    final p = preview;
    final thresholds = p.stats(ImportSections.thresholds);
    final alerts = p.stats(ImportSections.alerts);
    final recs = p.stats(ImportSections.recommendations);
    final gam = p.stats(ImportSections.gamification);

    String detail(List<ImportSectionStats> list) {
      var add = 0, upd = 0, dup = 0, bad = 0;
      for (final s in list) {
        add += s.toAdd;
        upd += s.toUpdate;
        dup += s.duplicates;
        bad += s.invalid;
      }
      return [
        'mới $add',
        if (upd > 0) 'cập nhật $upd',
        'trùng $dup',
        if (bad > 0) 'lỗi $bad',
      ].join(' · ');
    }

    final rows = <Widget>[
      _StatRow(
        icon: Icons.monitor_heart_rounded,
        color: const Color(0xFFE53935),
        label: 'Chỉ số sức khỏe',
        value: '${p.stats(ImportSections.healthRecords).valid} bản ghi',
        detail: detail([p.stats(ImportSections.healthRecords)]),
      ),
      _StatRow(
        icon: Icons.restaurant_rounded,
        color: const Color(0xFFFB8C00),
        label: 'Bữa ăn',
        value: '${p.stats(ImportSections.meals).valid} bản ghi',
        detail: detail([p.stats(ImportSections.meals)]),
      ),
      _StatRow(
        icon: Icons.directions_walk_rounded,
        color: const Color(0xFF00C853),
        label: 'Hoạt động ngày',
        value: '${p.stats(ImportSections.dailyActivities).valid} ngày',
        detail: detail([p.stats(ImportSections.dailyActivities)]),
      ),
      _StatRow(
        icon: Icons.tune_rounded,
        color: const Color(0xFFFF5252),
        label: 'Ngưỡng & Cảnh báo',
        value: '${thresholds.valid + alerts.valid} mục',
        detail: detail([thresholds, alerts]),
      ),
      if (recs.total > 0)
        _StatRow(
          icon: Icons.lightbulb_rounded,
          color: const Color(0xFFFFB300),
          label: 'Đề xuất',
          value: '${recs.valid} mục',
          detail: detail([recs]),
        ),
      if (p.hasGamification)
        _StatRow(
          icon: Icons.emoji_events_rounded,
          color: const Color(0xFFFFB300),
          label: 'Thử thách & Huy chương',
          value: '${gam.valid} mục',
        ),
      _StatRow(
        icon: Icons.person_rounded,
        color: const Color(0xFF2979FF),
        label: 'Hồ sơ & Mục tiêu',
        value: p.hasProfile ? 'Có' : 'Không',
      ),
    ];

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.subtleSurfaceColor(context),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) const SizedBox(height: 10),
            rows[i],
          ],
        ],
      ),
    );
  }
}

class _StatRow extends StatelessWidget {
  const _StatRow({
    required this.icon,
    required this.color,
    required this.label,
    required this.value,
    this.detail,
  });

  final IconData icon;
  final Color color;
  final String label;
  final String value;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final primaryText = AppTheme.primaryTextColor(context);
    final secondaryText = AppTheme.secondaryTextColor(context);
    return Row(
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: color.withValues(alpha: AppTheme.isDark(context) ? 0.22 : 0.14),
            shape: BoxShape.circle,
          ),
          child: Icon(icon, size: 18, color: color),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: primaryText,
                ),
              ),
              if (detail != null)
                Text(
                  detail!,
                  style: TextStyle(fontSize: 12.5, color: secondaryText),
                ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Text(
          value,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w800,
            color: primaryText,
          ),
        ),
      ],
    );
  }
}

class _WarningsBox extends StatelessWidget {
  const _WarningsBox({
    required this.warnings,
    required this.invalidCount,
    required this.expanded,
    required this.onToggle,
  });

  final List<ImportIssue> warnings;
  final int invalidCount;
  final bool expanded;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final accent = isDark ? const Color(0xFFFFD54F) : const Color(0xFFB26A00);
    final bg = isDark ? const Color(0xFF332914) : const Color(0xFFFFF8E1);
    final shown = expanded ? warnings : warnings.take(3).toList();
    final title = invalidCount > 0
        ? '${warnings.length} lưu ý · $invalidCount mục lỗi sẽ bị bỏ qua'
        : '${warnings.length} lưu ý';
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.info_outline_rounded, size: 18, color: accent),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: accent,
                    fontSize: 14,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          for (final w in shown)
            Padding(
              padding: const EdgeInsets.only(bottom: 3),
              child: Text(
                '• $w',
                style: TextStyle(
                  fontSize: 13,
                  color: AppTheme.primaryTextColor(context),
                ),
              ),
            ),
          if (warnings.length > 3)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: onToggle,
                style: TextButton.styleFrom(
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(0, 36),
                  foregroundColor: accent,
                ),
                child: Text(expanded ? 'Thu gọn' : 'Xem tất cả'),
              ),
            ),
        ],
      ),
    );
  }
}

class _ModeCard extends StatelessWidget {
  const _ModeCard({
    required this.selected,
    required this.accent,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final bool selected;
  final Color accent;
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final border = selected ? accent : AppTheme.cardBorderColor(context);
    final bg = selected
        ? accent.withValues(alpha: isDark ? 0.14 : 0.08)
        : AppTheme.cardBg(context);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          constraints: const BoxConstraints(minHeight: 56),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: border, width: selected ? 1.8 : 1.2),
          ),
          child: Row(
            children: [
              Icon(
                selected
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_off_rounded,
                color: selected ? accent : AppTheme.secondaryTextColor(context),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(icon, size: 18, color: accent),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            title,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.primaryTextColor(context),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 13,
                        color: AppTheme.secondaryTextColor(context),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DangerBanner extends StatelessWidget {
  const _DangerBanner({required this.isDark});

  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final bg = isDark ? const Color(0xFF3B1A1D) : const Color(0xFFFFF0F0);
    final fg = isDark ? const Color(0xFFFF8A80) : const Color(0xFFD32F2F);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.warning_amber_rounded, color: fg),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Dữ liệu hiện tại của tài khoản này (chỉ số, bữa ăn, hoạt động, ngưỡng, '
              'cảnh báo, đề xuất) sẽ bị thay thế bằng bản sao lưu, kể cả trên đám mây '
              'khi đồng bộ. Không thể hoàn tác.',
              style: TextStyle(
                color: fg,
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _InfoBanner extends StatelessWidget {
  const _InfoBanner({
    required this.icon,
    required this.color,
    required this.text,
  });

  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: isDark ? 0.22 : 0.10),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: isDark ? const Color(0xFF64B5F6) : color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 13.5,
                color: AppTheme.primaryTextColor(context),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
