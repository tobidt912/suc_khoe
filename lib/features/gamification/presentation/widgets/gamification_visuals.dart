import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../../app/theme/app_theme.dart';
import '../../data/gamification_models.dart';
import '../../domain/gamification_cubit.dart';

/// Bảng màu kim loại cho 4 hạng huy chương (hỗ trợ chuẩn cả Light & Dark Mode).
class MedalTierStyle {
  const MedalTierStyle({
    required this.gradientStart,
    required this.gradientEnd,
    required this.borderColor,
    required this.labelLight,
    required this.labelDark,
  });

  final Color gradientStart;
  final Color gradientEnd;
  final Color borderColor;
  final Color labelLight;
  final Color labelDark;

  Color labelColor(BuildContext context) =>
      AppTheme.isDark(context) ? labelDark : labelLight;

  Color chipBg(BuildContext context) =>
      borderColor.withValues(alpha: AppTheme.isDark(context) ? 0.22 : 0.14);

  LinearGradient get gradient => LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [gradientStart, gradientEnd],
  );

  static MedalTierStyle of(MedalTier tier) {
    switch (tier) {
      case MedalTier.bronze:
        return const MedalTierStyle(
          gradientStart: Color(0xFFE09153),
          gradientEnd: Color(0xFFB8652B),
          borderColor: Color(0xFFCD7F32),
          labelLight: Color(0xFF8D491B),
          labelDark: Color(0xFFF0B07B),
        );
      case MedalTier.silver:
        return const MedalTierStyle(
          gradientStart: Color(0xFFCFD8DC),
          gradientEnd: Color(0xFF78909C),
          borderColor: Color(0xFF90A4AE),
          labelLight: Color(0xFF455A64),
          labelDark: Color(0xFFCFD8DC),
        );
      case MedalTier.gold:
        return const MedalTierStyle(
          gradientStart: Color(0xFFFFD54F),
          gradientEnd: Color(0xFFF59E0B),
          borderColor: Color(0xFFFFB300),
          labelLight: Color(0xFFB45309),
          labelDark: Color(0xFFFFE082),
        );
      case MedalTier.diamond:
        return const MedalTierStyle(
          gradientStart: Color(0xFF40C4FF),
          gradientEnd: Color(0xFF0091EA),
          borderColor: Color(0xFF29B6F6),
          labelLight: Color(0xFF0277BD),
          labelDark: Color(0xFF80D8FF),
        );
    }
  }
}

/// Màu chủ đạo theo nhóm thử thách.
Color challengeCategoryColor(ChallengeCategory category) {
  switch (category) {
    case ChallengeCategory.steps:
      return const Color(0xFF00C853);
    case ChallengeCategory.distance:
      return const Color(0xFF2979FF);
    case ChallengeCategory.nutrition:
      return const Color(0xFFFB8C00);
    case ChallengeCategory.health:
      return const Color(0xFFE53935);
  }
}

/// Ánh xạ `iconKey` sang biểu tượng `FontAwesomeIcons`.
FaIconData gamificationFaIcon(String iconKey) {
  switch (iconKey) {
    case 'shoePrints':
      return FontAwesomeIcons.shoePrints;
    case 'personWalking':
      return FontAwesomeIcons.personWalking;
    case 'personRunning':
      return FontAwesomeIcons.personRunning;
    case 'route':
      return FontAwesomeIcons.route;
    case 'road':
      return FontAwesomeIcons.road;
    case 'fire':
      return FontAwesomeIcons.fire;
    case 'utensils':
      return FontAwesomeIcons.utensils;
    case 'bowlFood':
      return FontAwesomeIcons.bowlFood;
    case 'heartPulse':
      return FontAwesomeIcons.heartPulse;
    case 'stethoscope':
      return FontAwesomeIcons.stethoscope;
    case 'trophy':
      return FontAwesomeIcons.trophy;
    case 'medal':
      return FontAwesomeIcons.medal;
    case 'crown':
      return FontAwesomeIcons.crown;
    case 'star':
      return FontAwesomeIcons.star;
    case 'bolt':
      return FontAwesomeIcons.bolt;
    case 'flagCheckered':
      return FontAwesomeIcons.flagCheckered;
    case 'calendarCheck':
      return FontAwesomeIcons.calendarCheck;
    case 'award':
      return FontAwesomeIcons.award;
    case 'gem':
      return FontAwesomeIcons.gem;
    default:
      return FontAwesomeIcons.trophy;
  }
}

/// Định dạng số kiểu Việt Nam (dấu chấm ngăn nghìn, dấu phẩy thập phân) không phụ thuộc locale init.
String formatGamificationValue(double value, {bool decimal = false}) {
  if (!value.isFinite) return '0';
  if (decimal) {
    final rounded = value.toStringAsFixed(value >= 100 ? 0 : 1);
    final parts = rounded.split('.');
    final intPart = _groupThousands(parts[0]);
    if (parts.length == 2 && parts[1] != '0') {
      return '$intPart,${parts[1]}';
    }
    return intPart;
  }
  return _groupThousands(value.round().toString());
}

String _groupThousands(String digits) {
  final negative = digits.startsWith('-');
  final raw = negative ? digits.substring(1) : digits;
  final buf = StringBuffer();
  for (var i = 0; i < raw.length; i++) {
    final remaining = raw.length - i;
    if (i > 0 && remaining % 3 == 0) {
      buf.write('.');
    }
    buf.write(raw[i]);
  }
  return negative ? '-${buf.toString()}' : buf.toString();
}

/// Định dạng thời gian còn lại ngắn gọn ("Còn 14 giờ", "Còn 5 ngày").
String formatRemainingDuration(Duration remaining) {
  if (remaining <= Duration.zero) return 'Sắp kết thúc';
  if (remaining.inDays >= 1) {
    final days = remaining.inDays + (remaining.inHours % 24 >= 12 ? 1 : 0);
    return 'Còn $days ngày';
  }
  if (remaining.inHours >= 1) {
    return 'Còn ${remaining.inHours} giờ';
  }
  final mins = remaining.inMinutes.clamp(1, 59);
  return 'Còn $mins phút';
}

/// Định dạng ngày `dd/MM/yyyy`.
String formatShortVietnameseDate(DateTime dt) {
  final d = dt.day.toString().padLeft(2, '0');
  final m = dt.month.toString().padLeft(2, '0');
  return '$d/$m/${dt.year}';
}

/// Đọc an toàn [GamificationCubit] nếu đã đăng ký trên widget tree; trả null nếu chưa.
GamificationCubit? maybeReadGamificationCubit(BuildContext context) {
  try {
    return BlocProvider.of<GamificationCubit>(context, listen: false);
  } catch (_) {
    return null;
  }
}

/// Huy hiệu tròn kim loại hiển thị một thành tựu (trạng thái Đã mở khóa & Chưa mở khóa).
class MedalBadge extends StatelessWidget {
  const MedalBadge({
    super.key,
    required this.tier,
    required this.iconKey,
    required this.unlocked,
    this.size = 66,
    this.showLockIndicator = true,
  });

  final MedalTier tier;
  final String iconKey;
  final bool unlocked;
  final double size;
  final bool showLockIndicator;

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final style = MedalTierStyle.of(tier);
    final iconSize = size * 0.40;

    if (unlocked) {
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: style.gradient,
          border: Border.all(
            color: Colors.white.withValues(alpha: isDark ? 0.28 : 0.65),
            width: 2.2,
          ),
          boxShadow: isDark
              ? const []
              : [
                  BoxShadow(
                    color: style.borderColor.withValues(alpha: 0.32),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
        ),
        child: Center(
          child: FaIcon(
            gamificationFaIcon(iconKey),
            color: Colors.white,
            size: iconSize,
          ),
        ),
      );
    }

    final lockBadgeSize = (size * 0.34).clamp(18.0, 26.0);
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppTheme.subtleSurfaceColor(context),
              border: Border.all(
                color: AppTheme.cardBorderColor(context),
                width: 1.4,
              ),
            ),
            child: Center(
              child: FaIcon(
                gamificationFaIcon(iconKey),
                color: AppTheme.secondaryTextColor(
                  context,
                ).withValues(alpha: 0.45),
                size: iconSize,
              ),
            ),
          ),
          if (showLockIndicator)
            Positioned(
              right: -1,
              bottom: -1,
              child: Container(
                width: lockBadgeSize,
                height: lockBadgeSize,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppTheme.cardBg(context),
                  border: Border.all(
                    color: AppTheme.cardBorderColor(context),
                    width: 1.2,
                  ),
                ),
                child: Icon(
                  Icons.lock_rounded,
                  size: lockBadgeSize * 0.58,
                  color: AppTheme.secondaryTextColor(context),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Chip hiển thị tên hạng huy chương (Đồng / Bạc / Vàng / Kim cương).
class MedalTierChip extends StatelessWidget {
  const MedalTierChip({
    super.key,
    required this.tier,
    this.count,
    this.muted = false,
    this.compact = false,
  });

  final MedalTier tier;
  final int? count;
  final bool muted;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final style = MedalTierStyle.of(tier);
    final bg = muted
        ? AppTheme.subtleSurfaceColor(context)
        : style.chipBg(context);
    final fg = muted
        ? AppTheme.secondaryTextColor(context)
        : style.labelColor(context);
    final text = count == null ? tier.label : '${tier.label} · $count';

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 8 : 10,
        vertical: compact ? 3 : 4,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: compact ? 6 : 7,
            height: compact ? 6 : 7,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: muted
                  ? AppTheme.secondaryTextColor(context).withValues(alpha: 0.45)
                  : style.borderColor,
            ),
          ),
          const SizedBox(width: 5),
          Text(
            text,
            style: TextStyle(
              fontSize: compact ? 11.5 : 12,
              fontWeight: FontWeight.w700,
              color: fg,
            ),
          ),
        ],
      ),
    );
  }
}
