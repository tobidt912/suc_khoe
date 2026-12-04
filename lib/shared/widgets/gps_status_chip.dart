import 'package:flutter/material.dart';

import '../../app/theme/app_theme.dart';
import '../../features/activity/tracking/step_tracking_provider.dart';

/// Badge trạng thái theo dõi bước chân realtime (đang đi bộ / đứng yên / đang đi xe / thiếu quyền).
/// Hỗ trợ đầy đủ Light Mode và Dark Mode.
class LiveTrackingBadge extends StatelessWidget {
  const LiveTrackingBadge({
    super.key,
    required this.walkingStatus,
    this.sensorStatus = StepSensorStatus.active,
    this.inVehicle = false,
    this.gpsStatus = GpsStatus.off,
    this.compact = false,
  });

  final WalkingStatus walkingStatus;
  final StepSensorStatus sensorStatus;
  final bool inVehicle;
  final GpsStatus gpsStatus;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final style = _resolveStyle(context, isDark);

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 10 : 12,
        vertical: compact ? 5 : 6,
      ),
      decoration: BoxDecoration(
        color: style.background,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: style.border, width: 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (style.icon != null)
            Icon(style.icon, size: compact ? 14 : 15, color: style.foreground)
          else
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: style.dotColor ?? style.foreground,
                shape: BoxShape.circle,
              ),
            ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              style.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: compact ? 12 : 12.5,
                fontWeight: FontWeight.w700,
                color: style.foreground,
              ),
            ),
          ),
        ],
      ),
    );
  }

  _BadgeVisual _resolveStyle(BuildContext context, bool isDark) {
    if (inVehicle) {
      return _BadgeVisual(
        label: 'Đang đi xe',
        icon: Icons.directions_car_rounded,
        foreground: isDark ? const Color(0xFFFFD54F) : const Color(0xFFB45309),
        background: isDark ? const Color(0xFF332914) : const Color(0xFFFFF8E1),
        border: isDark ? const Color(0xFF6B531B) : const Color(0xFFFFE082),
      );
    }

    if (sensorStatus == StepSensorStatus.permissionDenied) {
      return _BadgeVisual(
        label: compact ? 'Thiếu quyền bước' : 'Cần quyền hoạt động',
        icon: Icons.lock_outline_rounded,
        foreground: isDark ? const Color(0xFFFF8A80) : const Color(0xFFD32F2F),
        background: isDark ? const Color(0xFF3B1A1D) : const Color(0xFFFFF0F0),
        border: isDark ? const Color(0xFF6E2A30) : const Color(0xFFFFCDD2),
      );
    }

    if (sensorStatus == StepSensorStatus.unavailable && !gpsStatus.isTracking) {
      return _BadgeVisual(
        label: compact ? 'Không cảm biến' : 'Không có cảm biến bước',
        icon: Icons.sensors_off_rounded,
        foreground: AppTheme.secondaryTextColor(context),
        background: AppTheme.subtleSurfaceColor(context),
        border: AppTheme.cardBorderColor(context),
      );
    }

    if (walkingStatus == WalkingStatus.walking) {
      return _BadgeVisual(
        label: 'Đang đi bộ',
        dotColor: AppTheme.primaryColor,
        foreground: isDark ? const Color(0xFF69F0AE) : const Color(0xFF008E46),
        background: AppTheme.primaryColor.withValues(
          alpha: isDark ? 0.22 : 0.12,
        ),
        border: AppTheme.primaryColor.withValues(alpha: isDark ? 0.45 : 0.32),
      );
    }

    if (walkingStatus == WalkingStatus.stopped) {
      return _BadgeVisual(
        label: compact ? 'Đứng yên' : 'Đứng yên · Sẵn sàng',
        dotColor: AppTheme.primaryColor.withValues(alpha: 0.75),
        foreground: AppTheme.secondaryTextColor(context),
        background: AppTheme.subtleSurfaceColor(context),
        border: AppTheme.cardBorderColor(context),
      );
    }

    return _BadgeVisual(
      label: gpsStatus.isTracking && sensorStatus == StepSensorStatus.unavailable
          ? 'Đo qua GPS'
          : 'Đang đếm bước',
      dotColor: AppTheme.primaryColor,
      foreground: isDark ? const Color(0xFF69F0AE) : const Color(0xFF008E46),
      background: AppTheme.primaryColor.withValues(
        alpha: isDark ? 0.18 : 0.10,
      ),
      border: AppTheme.primaryColor.withValues(alpha: isDark ? 0.40 : 0.28),
    );
  }
}

/// Chip hiển thị trạng thái định vị GPS với 4 nhóm màu rõ ràng cho Light & Dark Mode:
/// 1. Xanh dương: GPS đang bật & đã khóa tín hiệu (`active`).
/// 2. Vàng cam: Đang dò tín hiệu / dịch vụ vị trí tắt / độ chính xác gần đúng.
/// 3. Đỏ: Bị từ chối quyền / lỗi GPS.
/// 4. Xám trung tính: GPS đang tắt hoặc không hỗ trợ.
class GpsStatusChip extends StatelessWidget {
  const GpsStatusChip({
    super.key,
    required this.status,
    this.gpsEnabled = false,
    this.compact = false,
    this.busy = false,
    this.onTap,
  });

  final GpsStatus status;
  final bool gpsEnabled;
  final bool compact;
  final bool busy;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final style = _resolveStyle(context, isDark);

    return Material(
      color: style.background,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: busy ? null : onTap,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: compact ? 36 : 42),
          child: Container(
            padding: EdgeInsets.symmetric(
              horizontal: compact ? 10 : 12,
              vertical: compact ? 6 : 8,
            ),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: style.border, width: 1.2),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (busy)
                  SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: style.foreground,
                    ),
                  )
                else
                  Icon(
                    style.icon,
                    size: compact ? 15 : 17,
                    color: style.foreground,
                  ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    style.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: compact ? 12.5 : 13.5,
                      fontWeight: FontWeight.w700,
                      color: style.foreground,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  _ChipVisual _resolveStyle(BuildContext context, bool isDark) {
    switch (status) {
      // Nhóm 1: Đang hoạt động (xanh dương)
      case GpsStatus.active:
        const accent = Color(0xFF2979FF);
        return _ChipVisual(
          label: 'GPS · Bật',
          icon: Icons.gps_fixed_rounded,
          foreground: isDark
              ? const Color(0xFF64B5F6)
              : const Color(0xFF1565C0),
          background: accent.withValues(alpha: isDark ? 0.22 : 0.12),
          border: accent.withValues(alpha: isDark ? 0.50 : 0.35),
        );

      // Nhóm 2: Đang dò / Dịch vụ tắt / Vị trí gần đúng (vàng cam)
      case GpsStatus.acquiring:
        return _ChipVisual(
          label: 'GPS · Đang dò',
          icon: Icons.gps_not_fixed_rounded,
          foreground: isDark
              ? const Color(0xFFFFD54F)
              : const Color(0xFFB45309),
          background: isDark
              ? const Color(0xFF332914)
              : const Color(0xFFFFF8E1),
          border: isDark ? const Color(0xFF6B531B) : const Color(0xFFFFE082),
        );
      case GpsStatus.serviceDisabled:
        return _ChipVisual(
          label: compact ? 'Bật GPS máy' : 'Dịch vụ GPS tắt',
          icon: Icons.location_off_rounded,
          foreground: isDark
              ? const Color(0xFFFFD54F)
              : const Color(0xFFB45309),
          background: isDark
              ? const Color(0xFF332914)
              : const Color(0xFFFFF8E1),
          border: isDark ? const Color(0xFF6B531B) : const Color(0xFFFFE082),
        );
      case GpsStatus.reducedAccuracy:
        return _ChipVisual(
          label: compact ? 'GPS gần đúng' : 'Cần GPS chính xác',
          icon: Icons.gps_not_fixed_rounded,
          foreground: isDark
              ? const Color(0xFFFFD54F)
              : const Color(0xFFB45309),
          background: isDark
              ? const Color(0xFF332914)
              : const Color(0xFFFFF8E1),
          border: isDark ? const Color(0xFF6B531B) : const Color(0xFFFFE082),
        );

      // Nhóm 3: Thiếu quyền / Từ chối vĩnh viễn / Lỗi (đỏ)
      case GpsStatus.permissionDenied:
        return _ChipVisual(
          label: 'Cấp quyền GPS',
          icon: Icons.location_disabled_rounded,
          foreground: isDark
              ? const Color(0xFFFF8A80)
              : const Color(0xFFD32F2F),
          background: isDark
              ? const Color(0xFF3B1A1D)
              : const Color(0xFFFFF0F0),
          border: isDark ? const Color(0xFF6E2A30) : const Color(0xFFFFCDD2),
        );
      case GpsStatus.permissionDeniedForever:
        return _ChipVisual(
          label: compact ? 'Cài đặt GPS' : 'Mở cài đặt GPS',
          icon: Icons.location_disabled_rounded,
          foreground: isDark
              ? const Color(0xFFFF8A80)
              : const Color(0xFFD32F2F),
          background: isDark
              ? const Color(0xFF3B1A1D)
              : const Color(0xFFFFF0F0),
          border: isDark ? const Color(0xFF6E2A30) : const Color(0xFFFFCDD2),
        );
      case GpsStatus.error:
        return _ChipVisual(
          label: 'GPS · Lỗi',
          icon: Icons.error_outline_rounded,
          foreground: isDark
              ? const Color(0xFFFF8A80)
              : const Color(0xFFD32F2F),
          background: isDark
              ? const Color(0xFF3B1A1D)
              : const Color(0xFFFFF0F0),
          border: isDark ? const Color(0xFF6E2A30) : const Color(0xFFFFCDD2),
        );

      // Nhóm 4: Tắt hoặc không hỗ trợ (trung tính)
      case GpsStatus.unsupported:
        return _ChipVisual(
          label: compact ? 'GPS · K.hỗ trợ' : 'Không hỗ trợ GPS',
          icon: Icons.gps_off_rounded,
          foreground: AppTheme.secondaryTextColor(context),
          background: AppTheme.subtleSurfaceColor(context),
          border: AppTheme.cardBorderColor(context),
        );
      case GpsStatus.off:
        return _ChipVisual(
          label: 'GPS · Tắt',
          icon: Icons.gps_off_rounded,
          foreground: AppTheme.secondaryTextColor(context),
          background: AppTheme.subtleSurfaceColor(context),
          border: AppTheme.cardBorderColor(context),
        );
    }
  }
}

/// Xử lý thống nhất khi người dùng nhấn vào [GpsStatusChip] (trên Dashboard hoặc Vận động):
/// - Nếu dịch vụ GPS đang tắt -> mở cài đặt Vị trí hệ thống.
/// - Nếu bị từ chối vĩnh viễn hoặc chỉ cấp vị trí gần đúng -> mở cài đặt ứng dụng.
/// - Nếu đang chạy GPS -> tắt GPS.
/// - Ngược lại -> bật GPS (xin quyền nếu cần) và thông báo ngắn gọn bằng SnackBar.
Future<void> handleGpsChipTap(
  BuildContext context,
  StepTrackingProvider tracking,
) async {
  final messenger = ScaffoldMessenger.maybeOf(context);

  void showToast(String message) {
    if (messenger == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
          content: Text(message),
        ),
      );
  }

  switch (tracking.gpsStatus) {
    case GpsStatus.unsupported:
      showToast('Thiết bị này không hỗ trợ định vị GPS.');
      return;
    case GpsStatus.serviceDisabled:
      await tracking.openLocationSettings();
      showToast('Hãy bật dịch vụ Vị trí (GPS) trên thiết bị.');
      return;
    case GpsStatus.permissionDeniedForever:
      await tracking.openAppSettings();
      showToast('Hãy cấp quyền Vị trí cho ứng dụng trong Cài đặt.');
      return;
    case GpsStatus.reducedAccuracy:
      await tracking.openAppSettings();
      showToast(
        'Hãy bật quyền Vị trí chính xác trong Cài đặt để đo quãng đường chuẩn hơn.',
      );
      return;
    case GpsStatus.active:
    case GpsStatus.acquiring:
      await tracking.setGpsEnabled(false);
      showToast('Đã tắt định vị GPS (vẫn đếm bước bằng cảm biến).');
      return;
    case GpsStatus.off:
    case GpsStatus.permissionDenied:
    case GpsStatus.error:
      final ok = await tracking.setGpsEnabled(true);
      if (ok) {
        showToast('Đã bật định vị GPS để đo quãng đường chính xác hơn.');
        return;
      }
      switch (tracking.gpsStatus) {
        case GpsStatus.serviceDisabled:
          showToast('Vị trí thiết bị đang tắt — hãy chạm lại để mở Cài đặt.');
          break;
        case GpsStatus.permissionDenied:
          showToast('Chưa cấp quyền Vị trí nên tiếp tục đếm bằng cảm biến.');
          break;
        case GpsStatus.permissionDeniedForever:
          showToast('Quyền Vị trí bị chặn — chạm lại để mở Cài đặt ứng dụng.');
          break;
        case GpsStatus.reducedAccuracy:
          showToast('Cần quyền Vị trí chính xác để đo quãng đường bằng GPS.');
          break;
        case GpsStatus.unsupported:
          showToast('Thiết bị không hỗ trợ định vị GPS.');
          break;
        default:
          showToast('Không thể bật GPS lúc này.');
          break;
      }
  }
}

class _BadgeVisual {
  const _BadgeVisual({
    required this.label,
    required this.foreground,
    required this.background,
    required this.border,
    this.icon,
    this.dotColor,
  });

  final String label;
  final Color foreground;
  final Color background;
  final Color border;
  final IconData? icon;
  final Color? dotColor;
}

class _ChipVisual {
  const _ChipVisual({
    required this.label,
    required this.icon,
    required this.foreground,
    required this.background,
    required this.border,
  });

  final String label;
  final IconData icon;
  final Color foreground;
  final Color background;
  final Color border;
}
