import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../../app/theme/app_theme.dart';
import '../../../../shared/widgets/smooth_page_route.dart';
import '../../data/gamification_models.dart';
import '../../domain/gamification_cubit.dart';
import '../../domain/gamification_state.dart';
import '../achievements_screen.dart';
import 'gamification_visuals.dart';

/// Thẻ tóm tắt "Huy chương của tôi" đặt trên `ProfileScreen` (ngay dưới thẻ Avatar).
class ProfileAchievementsCard extends StatelessWidget {
  const ProfileAchievementsCard({
    super.key,
    this.onTap,
    this.overrideState,
  });

  final VoidCallback? onTap;
  final GamificationState? overrideState;

  @override
  Widget build(BuildContext context) {
    if (overrideState != null) {
      return _ProfileAchievementsBody(state: overrideState!, onTap: onTap);
    }
    final cubit = maybeReadGamificationCubit(context);
    if (cubit == null) {
      return _ProfileAchievementsBody(
        state: const GamificationState(),
        onTap: onTap,
      );
    }
    return BlocBuilder<GamificationCubit, GamificationState>(
      bloc: cubit,
      builder: (context, state) =>
          _ProfileAchievementsBody(state: state, onTap: onTap),
    );
  }
}

class _ProfileAchievementsBody extends StatelessWidget {
  const _ProfileAchievementsBody({required this.state, this.onTap});

  final GamificationState state;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final primaryText = AppTheme.primaryTextColor(context);
    final secondaryText = AppTheme.secondaryTextColor(context);
    final stats = state.stats;
    final recent = state.recentUnlockedAchievements.take(4).toList();
    final total = stats.totalAchievementsCount > 0
        ? stats.totalAchievementsCount
        : state.achievements.length;

    void handleTap() {
      if (onTap != null) {
        onTap!();
      } else {
        Navigator.push(context, buildSmoothRoute(const AchievementsScreen()));
      }
    }

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(
        color: AppTheme.cardBg(context),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppTheme.cardBorderColor(context), width: 1.2),
        boxShadow: isDark
            ? const []
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.03),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: handleTap,
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFB300).withValues(
                          alpha: isDark ? 0.22 : 0.15,
                        ),
                        shape: BoxShape.circle,
                      ),
                      child: const Center(
                        child: FaIcon(
                          FontAwesomeIcons.trophy,
                          size: 16,
                          color: Color(0xFFFFB300),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Huy chương của tôi',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: primaryText,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: AppTheme.primaryColor.withValues(
                          alpha: isDark ? 0.22 : 0.14,
                        ),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Text(
                        '${stats.unlockedAchievementsCount}/$total',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: isDark
                              ? const Color(0xFF69F0AE)
                              : const Color(0xFF008E46),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(Icons.chevron_right_rounded, color: secondaryText),
                  ],
                ),
                const SizedBox(height: 14),
                if (recent.isNotEmpty) ...[
                  Row(
                    children: [
                      for (var i = 0; i < recent.length; i++) ...[
                        Expanded(
                          child: Column(
                            children: [
                              MedalBadge(
                                tier: recent[i].definition.tier,
                                iconKey: recent[i].definition.iconKey,
                                unlocked: true,
                                size: 44,
                                showLockIndicator: false,
                              ),
                              const SizedBox(height: 6),
                              Text(
                                recent[i].definition.title,
                                textAlign: TextAlign.center,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: primaryText,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (i != recent.length - 1) const SizedBox(width: 8),
                      ],
                    ],
                  ),
                ] else
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: AppTheme.subtleSurfaceColor(context),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Text(
                      'Đi bộ hôm nay hoặc ghi chỉ số đầu tiên để mở khóa huy chương!',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: secondaryText,
                        height: 1.35,
                      ),
                    ),
                  ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final tier in MedalTier.values)
                      MedalTierChip(
                        tier: tier,
                        count: stats.countForTier(tier),
                        muted: stats.countForTier(tier) == 0,
                        compact: true,
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
