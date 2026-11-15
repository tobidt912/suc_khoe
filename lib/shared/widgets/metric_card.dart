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

  /// Icon y tế chuyên biệt từ Font Awesome (phân biệt rõ Huyết áp = ống nghe,
  /// Nhịp tim = nhịp mạch điện tâm đồ, Đường huyết = giọt máu, Nhiệt độ = nhiệt kế,
  /// Cân nặng = cân sức khỏe).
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
    if (isWarning) return const Color(0xFFFF5252);
    switch (t) {
      case HealthMetricType.bloodPressure:
        return const Color(0xFFE53935);
      case HealthMetricType.heartRate:
        return const Color(0xFFE91E63);
      case HealthMetricType.bloodGlucose:
        return const Color(0xFF0288D1);
      case HealthMetricType.temperature:
        return const Color(0xFFFB8C00);
      case HealthMetricType.weight:
        return const Color(0xFF007A5A);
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

    const criticalAccent = Color(0xFFFF5252);
    const earlyAccent = Color(0xFFF59E0B);
    final accent = hasCritical
        ? criticalAccent
        : (hasEarly ? earlyAccent : colorFor(type));
    final warningTextColor = hasCritical
        ? (isDark ? const Color(0xFFFF8A80) : const Color(0xFFD32F2F))
        : (isDark ? const Color(0xFFFFD54F) : const Color(0xFFB45309));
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
      margin: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(
        color: AppTheme.cardBg(context),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: hasCritical
              ? criticalAccent
              : (hasEarly
                    ? (isDark ? const Color(0xFFFFCA28) : earlyAccent)
                    : AppTheme.cardBorderColor(context)),
          width: (hasCritical || hasEarly) ? 2 : 1.2,
        ),
        boxShadow: isDark
            ? const []
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.025),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(24),
              onTap: onTap ?? onRecordTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 16,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 52,
                          height: 52,
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: isDark ? 0.20 : 0.14),
                            shape: BoxShape.circle,
                          ),
                          child: Center(
                            child: FaIcon(
                              faIconFor(type),
                              color: accent,
                              size: 24,
                            ),
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                type.label,
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                  color: secondaryText,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.baseline,
                                textBaseline: TextBaseline.alphabetic,
                                children: [
                                  _CountUpText(
                                    key: ValueKey<String>('$valueText-$unitText'),
                                    text: valueText,
                                    animate: hasData,
                                    style: TextStyle(
                                      fontSize: hasData ? 28 : 17,
                                      fontWeight: hasData
                                          ? FontWeight.w800
                                          : FontWeight.w500,
                                      color: hasData
                                          ? (hasCritical
                                                ? criticalAccent
                                                : (hasEarly
                                                      ? warningTextColor
                                                      : primaryText))
                                          : secondaryText,
                                      letterSpacing: -0.5,
                                    ),
                                  ),
                                  if (hasData) ...[
                                    const SizedBox(width: 6),
                                    Text(
                                      unitText,
                                      style: TextStyle(
                                        fontSize: 14,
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
                                      size: 14,
                                      color: warningTextColor,
                                    ),
                                    const SizedBox(width: 6),
                                    Flexible(
                                      child: Text(
                                        warningText,
                                        maxLines: 2,
                                        softWrap: true,
                                        style: TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w700,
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
                        if (!hasData && onRecordTap != null)
                          _PillActionButton(
                            label: 'Ghi',
                            onPressed: onRecordTap!,
                          )
                        else if (hasData && onRecordTap != null)
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _PillActionButton(
                                label: 'Ghi',
                                onPressed: onRecordTap!,
                              ),
                              const SizedBox(width: 4),
                              Icon(
                                Icons.chevron_right_rounded,
                                size: 26,
                                color: secondaryText,
                              ),
                            ],
                          )
                        else if (onTap != null)
                          Icon(
                            Icons.chevron_right_rounded,
                            size: 28,
                            color: secondaryText,
                          ),
                      ],
                    ),
                    // Dải thông tin phụ (BMI / gợi ý chiều cao) học từ `BodyMeasurementView`
                    // (`fitness_app/ui_view/body_measurement.dart`): đường kẻ mảnh ngăn cách + dải chỉ số.
                    if (hasSubtitle) ...[
                      const SizedBox(height: 12),
                      Container(
                        height: 1.2,
                        decoration: BoxDecoration(
                          color: AppTheme.cardBorderColor(context),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      const SizedBox(height: 10),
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
                                      alpha: isDark ? 0.22 : 0.12,
                                    )
                                  : AppTheme.subtleSurfaceColor(context),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  subtitleText!.startsWith('BMI')
                                      ? Icons.analytics_outlined
                                      : Icons.straighten_rounded,
                                  size: 16,
                                  color: subtitleText!.startsWith('BMI')
                                      ? AppTheme.primaryColor
                                      : secondaryText,
                                ),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    subtitleText!,
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                      color: subtitleText!.startsWith('BMI')
                                          ? AppTheme.primaryColor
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
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: 6,
            child: ColoredBox(color: accent),
          ),
        ],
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
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onPressed,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 64, minHeight: 48),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 16,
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
      duration: const Duration(milliseconds: 700),
      curve: Curves.easeOutCubic,
      builder: (context, f, _) => Text(_scaled(f), style: style),
    );
  }
}
