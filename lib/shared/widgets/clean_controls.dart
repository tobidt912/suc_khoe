import 'package:flutter/material.dart';

import '../../app/theme/app_theme.dart';

/// Mục lựa chọn dùng cho [CleanFilterBar] và [CleanSegmentedControl].
class CleanOption<T> {
  const CleanOption({required this.value, required this.label});

  final T value;
  final String label;
}

/// Hàng pill lọc tối giản (cuộn ngang, không dấu tick thừa, đồng bộ Light & Dark Mode).
class CleanFilterBar<T> extends StatelessWidget {
  const CleanFilterBar({
    super.key,
    required this.options,
    required this.selected,
    required this.onSelected,
    this.padding = const EdgeInsets.symmetric(horizontal: 16),
  });

  final List<CleanOption<T>> options;
  final T selected;
  final ValueChanged<T> onSelected;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final activeBg = isDark ? AppTheme.primaryColor : AppTheme.textPrimary;
    final activeFg = isDark ? const Color(0xFF0A1410) : Colors.white;
    final idleBg = AppTheme.cardBg(context);
    final idleBorder = AppTheme.cardBorderColor(context);
    final idleFg = AppTheme.secondaryTextColor(context);

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      physics: const BouncingScrollPhysics(),
      padding: padding,
      child: Row(
        children: [
          for (var i = 0; i < options.length; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            _FilterPill(
              label: options[i].label,
              selected: options[i].value == selected,
              activeBg: activeBg,
              activeFg: activeFg,
              idleBg: idleBg,
              idleBorder: idleBorder,
              idleFg: idleFg,
              onTap: () => onSelected(options[i].value),
            ),
          ],
        ],
      ),
    );
  }
}

class _FilterPill extends StatelessWidget {
  const _FilterPill({
    required this.label,
    required this.selected,
    required this.activeBg,
    required this.activeFg,
    required this.idleBg,
    required this.idleBorder,
    required this.idleFg,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final Color activeBg;
  final Color activeFg;
  final Color idleBg;
  final Color idleBorder;
  final Color idleFg;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? activeBg : idleBg,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOut,
          constraints: const BoxConstraints(minHeight: 38),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected ? activeBg : idleBorder,
              width: 1,
            ),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            maxLines: 1,
            style: TextStyle(
              fontSize: 14,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
              color: selected ? activeFg : idleFg,
            ),
          ),
        ),
      ),
    );
  }
}

/// Thanh chuyển đoạn gọn kiểu iOS (không viền thô, không dấu tick làm lệch chữ).
class CleanSegmentedControl<T> extends StatelessWidget {
  const CleanSegmentedControl({
    super.key,
    required this.options,
    required this.selected,
    required this.onSelected,
    this.compact = false,
  });

  final List<CleanOption<T>> options;
  final T selected;
  final ValueChanged<T> onSelected;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final trackBg = AppTheme.subtleSurfaceColor(context);
    final activeBg = AppTheme.cardBg(context);
    final primaryText = AppTheme.primaryTextColor(context);
    final secondaryText = AppTheme.secondaryTextColor(context);
    final border = AppTheme.cardBorderColor(context);

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: trackBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: border.withValues(alpha: 0.7), width: 1),
      ),
      child: Row(
        children: [
          for (final opt in options)
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  if (opt.value != selected) onSelected(opt.value);
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  curve: Curves.easeOut,
                  constraints: BoxConstraints(minHeight: compact ? 34 : 38),
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  decoration: BoxDecoration(
                    color: opt.value == selected
                        ? activeBg
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(9),
                    boxShadow: (opt.value == selected && !isDark)
                        ? [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.06),
                              blurRadius: 6,
                              offset: const Offset(0, 1),
                            ),
                          ]
                        : const [],
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    opt.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: compact ? 13 : 14,
                      fontWeight: opt.value == selected
                          ? FontWeight.w700
                          : FontWeight.w500,
                      color: opt.value == selected
                          ? primaryText
                          : secondaryText,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
