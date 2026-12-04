import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../app/theme/app_theme.dart';
import '../../../shared/widgets/smooth_page_route.dart';
import '../data/gamification_catalog.dart';
import '../data/gamification_models.dart';
import '../domain/gamification_cubit.dart';
import '../domain/gamification_state.dart';
import 'achievements_screen.dart';
import 'challenges_screen.dart';
import 'widgets/gamification_visuals.dart';

/// Bọc quanh `AppShell` để hiển thị `SnackBar` nổi chúc mừng kèm nút "Xem"
/// khi người dùng mở khóa huy chương mới hoặc hoàn thành thử thách mới.
class GamificationUnlockListener extends StatelessWidget {
  const GamificationUnlockListener({
    super.key,
    required this.child,
    this.onOpenAchievements,
    this.onOpenChallenges,
  });

  final Widget child;
  final void Function(BuildContext context)? onOpenAchievements;
  final void Function(BuildContext context)? onOpenChallenges;

  void _showNotification(
    BuildContext context, {
    required List<Achievement> unlockedAchievements,
    required List<ChallengeProgress> completedChallenges,
  }) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    final navigator = Navigator.maybeOf(context);

    final isDark = AppTheme.isDark(context);
    final bgColor = isDark ? const Color(0xFF26262C) : const Color(0xFF191C1E);

    if (unlockedAchievements.isNotEmpty) {
      final first = unlockedAchievements.first;
      final style = MedalTierStyle.of(first.tier);
      final extra = unlockedAchievements.length - 1;
      final subtitle = extra > 0
          ? '${first.title} (+$extra huy chương khác)'
          : '${first.title} · Hạng ${first.tier.label}';

      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 4),
            margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            backgroundColor: bgColor,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(
                color: style.borderColor.withValues(alpha: 0.65),
                width: 1.2,
              ),
            ),
            content: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: style.gradient,
                  ),
                  child: Center(
                    child: FaIcon(
                      gamificationFaIcon(first.iconKey),
                      size: 16,
                      color: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Mở khóa huy chương mới!',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFFFFD54F),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            action: SnackBarAction(
              label: 'Xem',
              textColor: const Color(0xFF69F0AE),
              onPressed: () {
                if (onOpenAchievements != null) {
                  if (context.mounted) onOpenAchievements!(context);
                } else if (navigator != null && navigator.mounted) {
                  navigator.push(buildSmoothRoute(const AchievementsScreen()));
                }
              },
            ),
          ),
        );
      return;
    }

    if (completedChallenges.isNotEmpty) {
      final first = completedChallenges.first;
      final def = findChallengeById(first.challengeId);
      final title = def?.title ?? 'Thử thách mới';
      final extra = completedChallenges.length - 1;
      final subtitle = extra > 0 ? '$title (+$extra thử thách khác)' : title;

      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 4),
            margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            backgroundColor: bgColor,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(
                color: AppTheme.primaryColor.withValues(alpha: 0.65),
                width: 1.2,
              ),
            ),
            content: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    color: AppTheme.primaryColor,
                  ),
                  child: const Center(
                    child: FaIcon(
                      FontAwesomeIcons.flagCheckered,
                      size: 16,
                      color: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Hoàn thành thử thách!',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF69F0AE),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            action: SnackBarAction(
              label: 'Xem',
              textColor: const Color(0xFF69F0AE),
              onPressed: () {
                if (onOpenChallenges != null) {
                  if (context.mounted) onOpenChallenges!(context);
                } else if (navigator != null && navigator.mounted) {
                  navigator.push(buildSmoothRoute(const ChallengesScreen()));
                }
              },
            ),
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final cubit = maybeReadGamificationCubit(context);
    if (cubit == null) return child;

    return BlocListener<GamificationCubit, GamificationState>(
      bloc: cubit,
      listenWhen: (prev, curr) => curr.hasPendingNotifications,
      listener: (context, state) {
        final unlocked = List<Achievement>.from(
          state.newlyUnlockedAchievements,
        );
        final completed = List<ChallengeProgress>.from(
          state.newlyCompletedChallenges,
        );
        cubit.consumeNewlyUnlocked();
        _showNotification(
          context,
          unlockedAchievements: unlocked,
          completedChallenges: completed,
        );
      },
      child: child,
    );
  }
}
