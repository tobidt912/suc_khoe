import 'package:flutter/material.dart';

import '../../app/theme/app_theme.dart';

/// Trạng thái trống dùng chung (ghi rõ "Chưa có dữ liệu", không bịa số liệu).
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    this.message = 'Chưa có dữ liệu',
    this.icon = Icons.inbox_rounded,
  });

  final String message;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final secondaryText = AppTheme.secondaryTextColor(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 64, color: secondaryText),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 18, color: secondaryText),
            ),
          ],
        ),
      ),
    );
  }
}

/// Khung thông báo lỗi có nút thử lại.
class ErrorState extends StatelessWidget {
  const ErrorState({super.key, required this.message, this.onRetry});

  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final primaryText = AppTheme.primaryTextColor(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.error_outline_rounded,
              size: 56,
              color: Color(0xFFD32F2F),
            ),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 18, color: primaryText),
            ),
            if (onRetry != null) ...[
              const SizedBox(height: 16),
              ElevatedButton(onPressed: onRetry, child: const Text('Thử lại')),
            ],
          ],
        ),
      ),
    );
  }
}

/// Tiêu đề mục học từ mẫu `TitleView` (fitness_app/ui_view/title_view.dart):
/// bên trái tiêu đề đậm, bên phải tuỳ chọn nút chữ + mũi tên (`actionText` / `onActionTap`)
/// hoặc widget `trailing` tuỳ chỉnh.
class SectionTitle extends StatelessWidget {
  const SectionTitle(
    this.text, {
    super.key,
    this.trailing,
    this.actionText,
    this.onActionTap,
  });

  final String text;
  final Widget? trailing;
  final String? actionText;
  final VoidCallback? onActionTap;

  @override
  Widget build(BuildContext context) {
    final accent = AppTheme.accentTextColor(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 16, 2, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 17.5,
                fontWeight: FontWeight.w700,
                color: AppTheme.primaryTextColor(context),
                letterSpacing: -0.1,
              ),
            ),
          ),
          if (trailing != null)
            trailing!
          else if (actionText != null && onActionTap != null)
            InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: onActionTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      actionText!,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: accent,
                      ),
                    ),
                    const SizedBox(width: 3),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: accent,
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
