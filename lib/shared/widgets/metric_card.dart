import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../app/theme/app_theme.dart';
import '../../features/records/data/health_record.dart';

/// Trạng thái cảnh báo hiển thị trên thẻ chỉ số.
enum MetricAlertStatus { none, earlyLow, earlyHigh, critical }

class MetricCard extends StatelessWidget {
  final HealthMetricType type;
  final HealthRecord? latestRecord;
  final bool isWarning;
  final MetricAlertStatus alertStatus;
  final VoidCallback? onTap;
  final VoidCallback? onRecordTap;
  final String? customValueText;
  final String? customUnitText;
  final String? subtitleText;

  const MetricCard({
    super.key,
    required this.type,
    this.latestRecord,
    this.isWarning = false,
    this.alertStatus = MetricAlertStatus.none,
    this.onTap,
    this.onRecordTap,
    this.customValueText,
    this.customUnitText,
    this.subtitleText,
  });

  static FaIconData faIconFor(HealthMetricType t) {
    switch (t) {
      case HealthMetricType.bloodPressure:
        return FontAwesomeIcons.stethoscope;
      case HealthMetricType.heartRate:
        return FontAwesomeIcons.heartPulse;
      case HealthMetricType.bloodGlucose:
        return FontAwesomeIcons.droplet;
      case HealthMetricType.temperature:
        return FontAwesomeIcons.thermometer;
      case HealthMetricType.weight:
        return FontAwesomeIcons.weightScale;
    }
  }

  static Color colorFor(HealthMetricType t, {bool isWarning = false}) {
    if (isWarning) return AppTheme.dangerColor;
    switch (t) {
      case HealthMetricType.bloodPressure:
        return const Color(0xFFDC2626);
      case HealthMetricType.heartRate:
        return const Color(0xFFE11D48);
      case HealthMetricType.bloodGlucose:
        return const Color(0xFF0284C7);
      case HealthMetricType.temperature:
        return const Color(0xFFD97706);
      case HealthMetricType.weight:
        return const Color(0xFF059669);
    }
  }

  MetricAlertStatus get _effectiveAlertStatus =>
      isWarning ? MetricAlertStatus.critical : alertStatus;

  @override
  Widget build(BuildContext context) {
    final status = _effectiveAlertStatus;
    final hasCritical = status == MetricAlertStatus.critical;
    final hasEarly =
        status == MetricAlertStatus.earlyHigh ||
        status == MetricAlertStatus.earlyLow;
    final isDark = AppTheme.isDark(context);

    const criticalAccent = Color(0xFFDC2626);
    const earlyAccent = Color(0xFFD97706);
    final accent = hasCritical
        ? criticalAccent
        : (hasEarly ? earlyAccent : colorFor(type));
    final warningTextColor = hasCritical
        ? (isDark ? const Color(0xFFF87171) : criticalAccent)
        : (isDark ? const Color(0xFFFBBF24) : const Color(0xFFB45309));
    final warningText = switch (status) {
      MetricAlertStatus.critical => 'Vượt ngưỡng an toàn',
      MetricAlertStatus.earlyHigh => 'Gần ngưỡng trên',
      MetricAlertStatus.earlyLow => 'Gần ngưỡng dưới',
      MetricAlertStatus.none => '',
    };

    final hasData = latestRecord != null;
    final valueText =
        customValueText ??
        (hasData
            ? (type == HealthMetricType.bloodPressure
                  ? type.displayValue(latestRecord!)
                  : (latestRecord!.value != null
                        ? (latestRecord!.value ==
                                      latestRecord!.value!.roundToDouble() &&
                                  type != HealthMetricType.temperature &&
                                  type != HealthMetricType.weight
                              ? latestRecord!.value!.toStringAsFixed(0)
                              : latestRecord!.value!.toStringAsFixed(1))
                        : '-'))
            : 'Chưa có dữ liệu');
    final unitText = customUnitText ?? type.unit;

    final primaryText = AppTheme.primaryTextColor(context);
    final secondaryText = AppTheme.secondaryTextColor(context);
    final hasSubtitle = subtitleText != null && subtitleText!.isNotEmpty;

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 5),
      decoration: BoxDecoration(
        color: AppTheme.cardBg(context),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: hasCritical
              ? warningTextColor.withValues(alpha: 0.75)
              : (hasEarly
                    ? warningTextColor.withValues(alpha: 0.7)
                    : AppTheme.cardBorderColor(context)),
          width: (hasCritical || hasEarly) ? 1.5 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap ?? onRecordTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: isDark ? 0.16 : 0.10),
                        borderRadius: BorderRadius.circular(13),
                      ),
                      child: Center(
                        child: FaIcon(faIconFor(type), color: accent, size: 19),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            type.label,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: secondaryText,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.baseline,
                            textBaseline: TextBaseline.alphabetic,
                            children: [
                              Flexible(
                                child: _CountUpText(
                                  key: ValueKey<String>(
                                    '$valueText-$unitText',
                                  ),
                                  text: valueText,
                                  animate: hasData,
                                  style: TextStyle(
                                    fontSize: hasData ? 24 : 15,
                                    fontWeight: hasData
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                    color: hasData
                                        ? (hasCritical || hasEarly
                                              ? warningTextColor
                                              : primaryText)
                                        : secondaryText,
                                    letterSpacing: -0.2,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ),
                              if (hasData) ...[
                                const SizedBox(width: 5),
                                Text(
                                  unitText,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: secondaryText,
                                  ),
                                ),
                              ],
                            ],
                          ),
                          if (hasData && (hasCritical || hasEarly)) ...[
                            const SizedBox(height: 3),
                            Row(
                              children: [
                                FaIcon(
                                  FontAwesomeIcons.triangleExclamation,
                                  size: 12,
                                  color: warningTextColor,
                                ),
                                const SizedBox(width: 5),
                                Flexible(
                                  child: Text(
                                    warningText,
                                    maxLines: 2,
                                    softWrap: true,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                      color: warningTextColor,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (onRecordTap != null)
                      _PillActionButton(label: 'Ghi', onPressed: onRecordTap!)
                    else if (onTap != null)
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 22,
                        color: secondaryText,
                      ),
                  ],
                ),
                if (hasSubtitle) ...[
                  const SizedBox(height: 10),
                  Divider(height: 1, color: AppTheme.cardBorderColor(context)),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: subtitleText!.startsWith('BMI')
                              ? AppTheme.primaryColor.withValues(
                                  alpha: isDark ? 0.18 : 0.10,
                                )
                              : AppTheme.subtleSurfaceColor(context),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              subtitleText!.startsWith('BMI')
                                  ? Icons.analytics_outlined
                                  : Icons.straighten_rounded,
                              size: 14,
                              color: subtitleText!.startsWith('BMI')
                                  ? AppTheme.accentTextColor(context)
                                  : secondaryText,
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                subtitleText!,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: subtitleText!.startsWith('BMI')
                                      ? AppTheme.accentTextColor(context)
                                      : secondaryText,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PillActionButton extends StatelessWidget {
  const _PillActionButton({required this.label, required this.onPressed});

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final bg = AppTheme.subtleSurfaceColor(context);
    final textColor = AppTheme.primaryTextColor(context);
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onPressed,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 54, minHeight: 38),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: textColor,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Hiển thị chuỗi số đo, đếm lên từ 0 tới giá trị thật (giữ nguyên số chữ số thập phân).
class _CountUpText extends StatelessWidget {
  const _CountUpText({
    super.key,
    required this.text,
    required this.style,
    required this.animate,
  });

  final String text;
  final TextStyle style;
  final bool animate;

  static final RegExp _number = RegExp(r'\d+(\.\d+)?');

  String _scaled(double f) => text.replaceAllMapped(_number, (m) {
    final s = m[0]!;
    final dec = s.contains('.') ? s.length - s.indexOf('.') - 1 : 0;
    return (double.parse(s) * f).toStringAsFixed(dec);
  });

  @override
  Widget build(BuildContext context) {
    if (!animate) return Text(text, style: style);
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: const Duration(milliseconds: 550),
      curve: Curves.easeOutCubic,
      builder: (context, f, _) => Text(_scaled(f), style: style),
    );
  }
}
