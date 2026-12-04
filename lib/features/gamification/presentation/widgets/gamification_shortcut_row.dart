import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../../app/theme/app_theme.dart';
import '../../../../shared/widgets/smooth_page_route.dart';
import '../../data/gamification_models.dart';
import '../../domain/gamification_cubit.dart';
import '../../domain/gamification_state.dart';
import '../achievements_screen.dart';
import '../challenges_screen.dart';
import 'gamification_visuals.dart';

/// Dải 2 thẻ gọn (Thử thách & Huy chương) dùng cho `DashboardScreen` và `ActivityScreen`.
class GamificationShortcutRow extends StatelessWidget {
  const GamificationShortcutRow({
    super.key,
    this.onChallengesTap,
    this.onAchievementsTap,
    this.overrideState,
  });

  final VoidCallback? onChallengesTap;
  final VoidCallback? onAchievementsTap;
  final GamificationState? overrideState;

  @override
  Widget build(BuildContext context) {
    if (overrideState != null) {
      return _ShortcutRowBody(
        state: overrideState!,
        onChallengesTap: onChallengesTap,
        onAchievementsTap: onAchievementsTap,
      );
    }
    final cubit = maybeReadGamificationCubit(context);
    if (cubit == null) {
      return _ShortcutRowBody(
        state: const GamificationState(),
        onChallengesTap: onChallengesTap,
        onAchievementsTap: onAchievementsTap,
      );
    }
    return BlocBuilder<GamificationCubit, GamificationState>(
      bloc: cubit,
      builder: (context, state) => _ShortcutRowBody(
        state: state,
        onChallengesTap: onChallengesTap,
        onAchievementsTap: onAchievementsTap,
      ),
    );
  }
}

class _ShortcutRowBody extends StatelessWidget {
  const _ShortcutRowBody({
    required this.state,
    this.onChallengesTap,
    this.onAchievementsTap,
  });

  final GamificationState state;
  final VoidCallback? onChallengesTap;
  final VoidCallback? onAchievementsTap;

  @override
  Widget build(BuildContext context) {
    final stats = state.stats;
    final featured = state.featuredChallenge;
    final challengeSubtitle = stats.activeChallengesCount > 0
        ? '${stats.activeChallengesCount} đang tham gia'
        : 'Khám phá thử thách';
    final totalMedals = stats.totalAchievementsCount > 0
        ? stats.totalAchievementsCount
        : state.achievements.length;
    final medalSubtitle = totalMedals > 0
        ? '${stats.unlockedAchievementsCount}/$totalMedals đã mở'
        : 'Xem tủ huy chương';

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(
            child: _ShortcutCard(
              accentColor: const Color(0xFF2979FF),
              icon: FontAwesomeIcons.flagCheckered,
              title: 'Thử thách',
              subtitle: challengeSubtitle,
              bottom: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: featured?.ratio ?? 0.0,
                  minHeight: 6,
                  backgroundColor: AppTheme.ringTrackColor(context),
                  valueColor: const AlwaysStoppedAnimation<Color>(
                    Color(0xFF2979FF),
                  ),
                ),
              ),
              onTap:
                  onChallengesTap ??
                  () => Navigator.push(
                    context,
                    buildSmoothRoute(const ChallengesScreen()),
                  ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _ShortcutCard(
              accentColor: const Color(0xFFFFB300),
              icon: FontAwesomeIcons.medal,
              title: 'Huy chương',
              subtitle: medalSubtitle,
              bottom: Row(
                children: [
                  for (final tier in MedalTier.values) ...[
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: stats.countForTier(tier) > 0
                            ? MedalTierStyle.of(tier).borderColor
                            : AppTheme.ringTrackColor(context),
                      ),
                    ),
                    const SizedBox(width: 6),
                  ],
                  const Spacer(),
                  if (stats.currentStreakDays > 0)
                    Text(
                      '${stats.currentStreakDays}d',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.secondaryTextColor(context),
                      ),
                    ),
                ],
              ),
              onTap:
                  onAchievementsTap ??
                  () => Navigator.push(
                    context,
                    buildSmoothRoute(const AchievementsScreen()),
                  ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ShortcutCard extends StatelessWidget {
  const _ShortcutCard({
    required this.accentColor,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.bottom,
    required this.onTap,
  });

  final Color accentColor;
  final FaIconData icon;
  final String title;
  final String subtitle;
  final Widget bottom;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final primaryText = AppTheme.primaryTextColor(context);
    final secondaryText = AppTheme.secondaryTextColor(context);

    return Container(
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
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: accentColor.withValues(
                          alpha: isDark ? 0.22 : 0.14,
                        ),
                        shape: BoxShape.circle,
                      ),
                      child: Center(
                        child: FaIcon(icon, size: 16, color: accentColor),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: primaryText,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: secondaryText,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                bottom,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Banner gọn hiện thử thách vận động ưu tiên + 2 nút nhanh Thử thách & Huy chương cho `ActivityScreen`.
class ActivityGamificationBanner extends StatelessWidget {
  const ActivityGamificationBanner({
    super.key,
    this.onChallengesTap,
    this.onAchievementsTap,
    this.overrideState,
  });

  final VoidCallback? onChallengesTap;
  final VoidCallback? onAchievementsTap;
  final GamificationState? overrideState;

  @override
  Widget build(BuildContext context) {
    if (overrideState != null) {
      return _ActivityBannerBody(
        state: overrideState!,
        onChallengesTap: onChallengesTap,
        onAchievementsTap: onAchievementsTap,
      );
    }
    final cubit = maybeReadGamificationCubit(context);
    if (cubit == null) {
      return _ActivityBannerBody(
        state: const GamificationState(),
        onChallengesTap: onChallengesTap,
        onAchievementsTap: onAchievementsTap,
      );
    }
    return BlocBuilder<GamificationCubit, GamificationState>(
      bloc: cubit,
      builder: (context, state) => _ActivityBannerBody(
        state: state,
        onChallengesTap: onChallengesTap,
        onAchievementsTap: onAchievementsTap,
      ),
    );
  }
}

class _ActivityBannerBody extends StatelessWidget {
  const _ActivityBannerBody({
    required this.state,
    this.onChallengesTap,
    this.onAchievementsTap,
  });

  final GamificationState state;
  final VoidCallback? onChallengesTap;
  final VoidCallback? onAchievementsTap;

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final primaryText = AppTheme.primaryTextColor(context);
    final secondaryText = AppTheme.secondaryTextColor(context);
    final featured = state.featuredActivityChallenge;

    void openChallenges() {
      if (onChallengesTap != null) {
        onChallengesTap!();
      } else {
        Navigator.push(context, buildSmoothRoute(const ChallengesScreen()));
      }
    }

    void openAchievements() {
      if (onAchievementsTap != null) {
        onAchievementsTap!();
      } else {
        Navigator.push(context, buildSmoothRoute(const AchievementsScreen()));
      }
    }

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      padding: const EdgeInsets.all(16),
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (featured != null) ...[
            Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: challengeCategoryColor(
                      featured.definition.category,
                    ).withValues(alpha: isDark ? 0.22 : 0.14),
                    shape: BoxShape.circle,
                  ),
                  child: Center(
                    child: FaIcon(
                      gamificationFaIcon(featured.definition.iconKey),
                      size: 17,
                      color: challengeCategoryColor(
                        featured.definition.category,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        featured.definition.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: primaryText,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${formatGamificationValue(featured.currentValue, decimal: featured.definition.isDecimalUnit)} / ${formatGamificationValue(featured.targetValue, decimal: featured.definition.isDecimalUnit)} ${featured.definition.unit}',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: secondaryText,
                        ),
                      ),
                    ],
                  ),
                ),
                Text(
                  '${featured.percent}%',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: challengeCategoryColor(featured.definition.category),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: featured.ratio,
                minHeight: 8,
                backgroundColor: AppTheme.ringTrackColor(context),
                valueColor: AlwaysStoppedAnimation<Color>(
                  challengeCategoryColor(featured.definition.category),
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
          Row(
            children: [
              Expanded(
                child: _QuickBannerPill(
                  icon: FontAwesomeIcons.flagCheckered,
                  color: const Color(0xFF2979FF),
                  label: 'Thử thách',
                  onTap: openChallenges,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _QuickBannerPill(
                  icon: FontAwesomeIcons.medal,
                  color: const Color(0xFFFFB300),
                  label:
                      'Huy chương (${state.stats.unlockedAchievementsCount})',
                  onTap: openAchievements,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _QuickBannerPill extends StatelessWidget {
  const _QuickBannerPill({
    required this.icon,
    required this.color,
    required this.label,
    required this.onTap,
  });

  final FaIconData icon;
  final Color color;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    return Material(
      color: color.withValues(alpha: isDark ? 0.20 : 0.12),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                FaIcon(icon, size: 15, color: color),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.primaryTextColor(context),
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
}
