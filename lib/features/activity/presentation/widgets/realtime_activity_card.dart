import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:provider/provider.dart';

import '../../../../app/theme/app_theme.dart';
import '../../../../core/utils/units_utils.dart';
import '../../../../core/utils/user_prefs.dart';
import '../../../../shared/widgets/gps_status_chip.dart';
import '../../tracking/activity_metrics.dart';
import '../../tracking/step_tracking_provider.dart';

/// Thẻ "Hôm nay" realtime cho `ActivityScreen`:
/// - Lắng nghe trực tiếp [StepTrackingProvider] để bước chân, quãng đường, calo tiêu hao,
///   phút vận động và trạng thái đi bộ/GPS nhảy tức thì mà không cần reload.
/// - Có chip bật/tắt định vị GPS 1 chạm và hướng dẫn rõ ràng khi tắt dịch vụ/chặn quyền/đang đi xe.
class RealtimeActivityCard extends StatelessWidget {
  const RealtimeActivityCard({
    super.key,
    required this.prefs,
    required this.caloriesEaten,
  });

  final UserPrefs prefs;
  final double caloriesEaten;

  String _formatInt(int value) {
    final s = value.toString();
    final buf = StringBuffer();
    for (int i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) {
        buf.write('.');
      }
      buf.write(s[i]);
    }
    return buf.toString();
  }

  @override
  Widget build(BuildContext context) {
    final tracking = context.watch<StepTrackingProvider>();
    final isDark = AppTheme.isDark(context);
    final primaryText = AppTheme.primaryTextColor(context);
    final secondaryText = AppTheme.secondaryTextColor(context);
    final subtleBg = AppTheme.subtleSurfaceColor(context);

    final steps = tracking.steps;
    final goalSteps = prefs.goalSteps > 0 ? prefs.goalSteps : 6000;
    final stepProgress = (steps / goalSteps).clamp(0.0, 1.0);
    final stepPercent = (stepProgress * 100).round();

    final effectiveDistanceKm = tracking.distanceKm > 0
        ? tracking.distanceKm
        : ActivityMetrics.distanceKmFromSteps(steps, tracking.strideM);
    final distanceStr = UnitsUtils.formatDistanceKm(effectiveDistanceKm, prefs);
    final effectiveMinutes = tracking.activeMinutes > 0
        ? tracking.activeMinutes
        : ActivityMetrics.fallbackActiveMinutes(steps);
    final caloriesBurned = tracking.caloriesKcal;

    final String distanceSourceTag;
    final Color distanceTagColor;
    if (tracking.gpsStatus == GpsStatus.active) {
      distanceSourceTag = 'GPS';
      distanceTagColor = isDark
          ? const Color(0xFF64B5F6)
          : const Color(0xFF1565C0);
    } else if (tracking.strideCalibrated) {
      distanceSourceTag = 'Hiệu chỉnh';
      distanceTagColor = isDark
          ? const Color(0xFF69F0AE)
          : const Color(0xFF008E46);
    } else {
      distanceSourceTag = 'Sải chân';
      distanceTagColor = secondaryText;
    }

    final showSpeed =
        tracking.gpsStatus == GpsStatus.active &&
        tracking.currentSpeedKmh >= 0.5 &&
        !tracking.inVehicle;
    final minutesSubtext = showSpeed
        ? '${tracking.currentSpeedKmh.toStringAsFixed(1)} km/h'
        : 'Mục tiêu ${prefs.goalActiveMinutes}p';

    final strideCm = (tracking.strideM * 100).round();

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppTheme.cardBg(context),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppTheme.cardBorderColor(context), width: 1.2),
        boxShadow: isDark
            ? const []
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.03),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 1. Hàng trạng thái theo dõi live + nút bật/tắt GPS
          Row(
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: LiveTrackingBadge(
                    walkingStatus: tracking.walkingStatus,
                    sensorStatus: tracking.sensorStatus,
                    inVehicle: tracking.inVehicle,
                    gpsStatus: tracking.gpsStatus,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              GpsStatusChip(
                status: tracking.gpsStatus,
                gpsEnabled: tracking.gpsEnabled,
                onTap: () => handleGpsChipTap(context, tracking),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // 2. Chỉ số bước chân realtime cỡ lớn + phần trăm mục tiêu
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: 54,
                height: 54,
                decoration: BoxDecoration(
                  color: AppTheme.primaryColor.withValues(
                    alpha: isDark ? 0.22 : 0.14,
                  ),
                  shape: BoxShape.circle,
                ),
                child: const Center(
                  child: FaIcon(
                    FontAwesomeIcons.personWalking,
                    color: AppTheme.primaryColor,
                    size: 24,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TweenAnimationBuilder<double>(
                      tween: Tween<double>(end: steps.toDouble()),
                      duration: const Duration(milliseconds: 350),
                      curve: Curves.easeOutCubic,
                      builder: (context, animatedSteps, _) => Wrap(
                        crossAxisAlignment: WrapCrossAlignment.end,
                        spacing: 6,
                        children: [
                          Text(
                            _formatInt(animatedSteps.round()),
                            style: TextStyle(
                              fontSize: 32,
                              fontWeight: FontWeight.w800,
                              color: primaryText,
                              height: 1.1,
                              letterSpacing: -0.5,
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.only(bottom: 3),
                            child: Text(
                              '/ ${_formatInt(goalSteps)} bước',
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w600,
                                color: secondaryText,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: TweenAnimationBuilder<double>(
                        tween: Tween<double>(end: stepProgress),
                        duration: const Duration(milliseconds: 350),
                        curve: Curves.easeOutCubic,
                        builder: (context, prog, _) => LinearProgressIndicator(
                          value: prog,
                          minHeight: 8,
                          backgroundColor: AppTheme.ringTrackColor(context),
                          valueColor: const AlwaysStoppedAnimation<Color>(
                            AppTheme.primaryColor,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: AppTheme.primaryColor.withValues(
                    alpha: isDark ? 0.22 : 0.12,
                  ),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(
                  '$stepPercent%',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: isDark
                        ? const Color(0xFF69F0AE)
                        : const Color(0xFF008E46),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // 3. Dải 3 chỉ số chi tiết: Quãng đường / Calo tiêu hao / Phút vận động
          Row(
            children: [
              Expanded(
                child: _MetricMiniTile(
                  icon: FontAwesomeIcons.route,
                  iconColor: const Color(0xFF2979FF),
                  value: distanceStr,
                  label: 'Quãng đường',
                  subLabel: distanceSourceTag,
                  subLabelColor: distanceTagColor,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _MetricMiniTile(
                  icon: FontAwesomeIcons.fireFlameCurved,
                  iconColor: const Color(0xFFFF4081),
                  value: '${caloriesBurned.round()} kcal',
                  label: 'Tiêu hao',
                  subLabel: 'Mục tiêu ${prefs.goalCaloriesBurned}',
                  subLabelColor: secondaryText,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _MetricMiniTile(
                  icon: FontAwesomeIcons.stopwatch,
                  iconColor: const Color(0xFF00C853),
                  value: '$effectiveMinutes phút',
                  label: 'Vận động',
                  subLabel: minutesSubtext,
                  subLabelColor: showSpeed
                      ? (isDark
                            ? const Color(0xFF64B5F6)
                            : const Color(0xFF1565C0))
                      : secondaryText,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // 4. Dải tóm tắt Calo ăn vào + chiều dài sải chân hiện dùng
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: subtleBg,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                const FaIcon(
                  FontAwesomeIcons.utensils,
                  size: 14,
                  color: Color(0xFFFB8C00),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Calo ăn vào: ${_formatInt(caloriesEaten.round())} / ${_formatInt(prefs.goalCaloriesIntake)} kcal',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: primaryText,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  'Sải $strideCm cm',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: secondaryText,
                  ),
                ),
              ],
            ),
          ),

          // 5. Banner ngữ cảnh (đi xe / dịch vụ GPS tắt / thiếu quyền / không có cảm biến)
          ..._buildContextBanners(context, tracking, isDark),
        ],
      ),
    );
  }

  List<Widget> _buildContextBanners(
    BuildContext context,
    StepTrackingProvider tracking,
    bool isDark,
  ) {
    final banners = <Widget>[];

    if (tracking.inVehicle) {
      final speedText = tracking.currentSpeedKmh >= 1
          ? ' (${tracking.currentSpeedKmh.toStringAsFixed(0)} km/h)'
          : '';
      banners.add(
        _SoftBanner(
          icon: Icons.directions_car_rounded,
          message:
              'Đang di chuyển nhanh$speedText — tạm ngừng cộng bước do rung lắc xe.',
          isWarning: true,
          isDark: isDark,
        ),
      );
    }

    if (tracking.gpsStatus == GpsStatus.serviceDisabled) {
      banners.add(
        _SoftBanner(
          icon: Icons.location_off_rounded,
          message:
              'Dịch vụ Vị trí trên máy đang tắt. Bật GPS để đo quãng đường chính xác hơn.',
          isWarning: true,
          isDark: isDark,
          actionLabel: 'Bật GPS',
          onAction: () => tracking.openLocationSettings(),
        ),
      );
    } else if (tracking.gpsStatus == GpsStatus.permissionDeniedForever ||
        tracking.gpsStatus == GpsStatus.reducedAccuracy) {
      banners.add(
        _SoftBanner(
          icon: Icons.location_disabled_rounded,
          message: tracking.gpsStatus == GpsStatus.reducedAccuracy
              ? 'Ứng dụng mới có quyền Vị trí gần đúng. Hãy bật Vị trí chính xác trong Cài đặt.'
              : 'Quyền Vị trí đang bị tắt trong Cài đặt ứng dụng.',
          isDanger: tracking.gpsStatus == GpsStatus.permissionDeniedForever,
          isWarning: tracking.gpsStatus == GpsStatus.reducedAccuracy,
          isDark: isDark,
          actionLabel: 'Cài đặt',
          onAction: () => tracking.openAppSettings(),
        ),
      );
    }

    if (tracking.sensorStatus == StepSensorStatus.permissionDenied) {
      banners.add(
        _SoftBanner(
          icon: Icons.directions_walk_rounded,
          message:
              'Cần cấp quyền "Hoạt động thể chất" để tự động đếm bước chân.',
          isDanger: true,
          isDark: isDark,
          actionLabel: 'Cài đặt',
          onAction: () => tracking.openAppSettings(),
        ),
      );
    } else if (tracking.sensorStatus == StepSensorStatus.unavailable &&
        tracking.steps == 0 &&
        !tracking.gpsStatus.isTracking) {
      banners.add(
        _SoftBanner(
          icon: Icons.info_outline_rounded,
          message:
              'Thiết bị không có cảm biến đếm bước. Bạn có thể bật GPS khi đi bộ ngoài trời để ước tính bước chân.',
          isDark: isDark,
        ),
      );
    }

    return banners;
  }
}

class _MetricMiniTile extends StatelessWidget {
  const _MetricMiniTile({
    required this.icon,
    required this.iconColor,
    required this.value,
    required this.label,
    required this.subLabel,
    required this.subLabelColor,
  });

  final FaIconData icon;
  final Color iconColor;
  final String value;
  final String label;
  final String subLabel;
  final Color subLabelColor;

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final primaryText = AppTheme.primaryTextColor(context);
    final secondaryText = AppTheme.secondaryTextColor(context);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
      decoration: BoxDecoration(
        color: AppTheme.subtleSurfaceColor(context),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  color: iconColor.withValues(alpha: isDark ? 0.22 : 0.14),
                  shape: BoxShape.circle,
                ),
                child: Center(child: FaIcon(icon, size: 11, color: iconColor)),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: secondaryText,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 15.5,
              fontWeight: FontWeight.w800,
              color: primaryText,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            subLabel,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: subLabelColor,
            ),
          ),
        ],
      ),
    );
  }
}

class _SoftBanner extends StatelessWidget {
  const _SoftBanner({
    required this.icon,
    required this.message,
    required this.isDark,
    this.isWarning = false,
    this.isDanger = false,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String message;
  final bool isDark;
  final bool isWarning;
  final bool isDanger;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final Color bg;
    final Color border;
    final Color fg;

    if (isDanger) {
      bg = isDark ? const Color(0xFF3B1A1D) : const Color(0xFFFFF0F0);
      border = isDark ? const Color(0xFF6E2A30) : const Color(0xFFFFCDD2);
      fg = isDark ? const Color(0xFFFF8A80) : const Color(0xFFD32F2F);
    } else if (isWarning) {
      bg = isDark ? const Color(0xFF332914) : const Color(0xFFFFF8E1);
      border = isDark ? const Color(0xFF6B531B) : const Color(0xFFFFE082);
      fg = isDark ? const Color(0xFFFFD54F) : const Color(0xFFB45309);
    } else {
      bg = AppTheme.subtleSurfaceColor(context);
      border = AppTheme.cardBorderColor(context);
      fg = AppTheme.secondaryTextColor(context);
    }

    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: border, width: 1),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Icon(icon, size: 18, color: fg),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                height: 1.35,
                color: fg,
              ),
            ),
          ),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(width: 8),
            TextButton(
              onPressed: onAction,
              style: TextButton.styleFrom(
                foregroundColor: fg,
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                minimumSize: const Size(0, 36),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(
                actionLabel!,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
