import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../app/theme/app_theme.dart';
import '../../../shared/widgets/common_widgets.dart';
import '../../../shared/widgets/fade_slide_in.dart';
import '../../../shared/widgets/home_nav_button.dart';
import '../data/gamification_models.dart';
import '../domain/gamification_cubit.dart';
import '../domain/gamification_state.dart';
import 'widgets/gamification_visuals.dart';

enum _AchievementFilter { all, unlocked, locked, steps, health, nutrition }

extension _AchievementFilterX on _AchievementFilter {
  String get label {
    switch (this) {
      case _AchievementFilter.all:
        return 'Tất cả';
      case _AchievementFilter.unlocked:
        return 'Đã đạt';
      case _AchievementFilter.locked:
        return 'Chưa đạt';
      case _AchievementFilter.steps:
        return 'Bước chân';
      case _AchievementFilter.health:
        return 'Sức khỏe';
      case _AchievementFilter.nutrition:
        return 'Dinh dưỡng';
    }
  }
}

/// Màn hình Thành tựu & Huy chương: tủ huy chương 4 hạng Đồng / Bạc / Vàng / Kim cương.
class AchievementsScreen extends StatefulWidget {
  const AchievementsScreen({super.key});

  @override
  State<AchievementsScreen> createState() => _AchievementsScreenState();
}

class _AchievementsScreenState extends State<AchievementsScreen> {
  _AchievementFilter _filter = _AchievementFilter.all;

  @override
  void initState() {
    super.initState();
    final cubit = maybeReadGamificationCubit(context);
    if (cubit != null && !cubit.state.hasLoaded) {
      cubit.load();
    }
  }

  List<AchievementView> _filteredItems(GamificationState state) {
    Iterable<AchievementView> items = state.achievements;
    switch (_filter) {
      case _AchievementFilter.all:
        break;
      case _AchievementFilter.unlocked:
        items = items.where((a) => a.isUnlocked);
      case _AchievementFilter.locked:
        items = items.where((a) => !a.isUnlocked);
      case _AchievementFilter.steps:
        items = items.where(
          (a) => a.definition.category == AchievementCategory.steps,
        );
      case _AchievementFilter.health:
        items = items.where(
          (a) => a.definition.category == AchievementCategory.health,
        );
      case _AchievementFilter.nutrition:
        items = items.where(
          (a) => a.definition.category == AchievementCategory.nutrition,
        );
    }

    final list = items.toList();
    // Hiệu ứng Goal-Gradient: đã đạt mới nhất lên trước; chưa đạt gần chạm mốc nhất lên đầu.
    list.sort((a, b) {
      if (a.isUnlocked && !b.isUnlocked) return -1;
      if (!a.isUnlocked && b.isUnlocked) return 1;
      if (a.isUnlocked && b.isUnlocked) {
        final atA = a.unlockedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        final atB = b.unlockedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        return atB.compareTo(atA);
      }
      final ratioCmp = b.progressRatio.compareTo(a.progressRatio);
      if (ratioCmp != 0) return ratioCmp;
      return a.definition.tier.index.compareTo(b.definition.tier.index);
    });
    return list;
  }

  void _openDetailSheet(AchievementView item) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => _MedalDetailSheet(item: item),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cubit = maybeReadGamificationCubit(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Thành tựu & Huy chương'),
        actions: const [HomeActionButton()],
      ),
      body: cubit == null
          ? const EmptyState(
              icon: Icons.emoji_events_outlined,
              message: 'Chưa khởi tạo tủ huy chương',
            )
          : BlocBuilder<GamificationCubit, GamificationState>(
              bloc: cubit,
              builder: (context, state) {
                if (state.isLoading && !state.hasLoaded) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (state.errorMessage != null && !state.hasLoaded) {
                  return ErrorState(
                    message: state.errorMessage!,
                    onRetry: () => cubit.load(),
                  );
                }

                final items = _filteredItems(state);
                return RefreshIndicator(
                  color: AppTheme.primaryColor,
                  onRefresh: () => cubit.recompute(immediate: true),
                  child: CustomScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    slivers: [
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                        sliver: SliverToBoxAdapter(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              FadeSlideIn(
                                index: 0,
                                child: _TrophyCabinetHeroCard(
                                  stats: state.stats,
                                ),
                              ),
                              const SizedBox(height: 14),
                              FadeSlideIn(
                                index: 1,
                                child: SingleChildScrollView(
                                  scrollDirection: Axis.horizontal,
                                  child: Row(
                                    children: [
                                      for (final f
                                          in _AchievementFilter.values)
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            right: 8,
                                          ),
                                          child: ChoiceChip(
                                            label: Text(f.label),
                                            selected: _filter == f,
                                            onSelected: (_) =>
                                                setState(() => _filter = f),
                                            selectedColor: AppTheme.primaryColor
                                                .withValues(
                                                  alpha: AppTheme.isDark(
                                                    context,
                                                  )
                                                      ? 0.28
                                                      : 0.16,
                                                ),
                                            labelStyle: TextStyle(
                                              fontSize: 14,
                                              fontWeight: _filter == f
                                                  ? FontWeight.w800
                                                  : FontWeight.w600,
                                              color: _filter == f
                                                  ? (AppTheme.isDark(context)
                                                        ? const Color(
                                                            0xFF69F0AE,
                                                          )
                                                        : const Color(
                                                            0xFF008E46,
                                                          ))
                                                  : AppTheme.primaryTextColor(
                                                      context,
                                                    ),
                                            ),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(18),
                                              side: BorderSide(
                                                color: _filter == f
                                                    ? AppTheme.primaryColor
                                                          .withValues(
                                                            alpha: 0.55,
                                                          )
                                                    : AppTheme.cardBorderColor(
                                                        context,
                                                      ),
                                              ),
                                            ),
                                            backgroundColor: AppTheme.cardBg(
                                              context,
                                            ),
                                            showCheckmark: false,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (items.isEmpty)
                        SliverFillRemaining(
                          hasScrollBody: false,
                          child: EmptyState(
                            icon: Icons.emoji_events_outlined,
                            message: _filter == _AchievementFilter.unlocked
                                ? 'Chưa có huy chương nào được mở khóa.\nHãy bắt đầu vận động hôm nay!'
                                : 'Không có huy chương nào trong mục này',
                          ),
                        )
                      else
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
                          sliver: SliverGrid(
                            gridDelegate:
                                const SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: 2,
                                  crossAxisSpacing: 12,
                                  mainAxisSpacing: 12,
                                  mainAxisExtent: 236,
                                ),
                            delegate: SliverChildBuilderDelegate((ctx, i) {
                              final item = items[i];
                              return FadeSlideIn(
                                index: (i % 6) + 2,
                                child: _MedalGridTile(
                                  item: item,
                                  onTap: () => _openDetailSheet(item),
                                ),
                              );
                            }, childCount: items.length),
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
    );
  }
}

class _TrophyCabinetHeroCard extends StatelessWidget {
  const _TrophyCabinetHeroCard({required this.stats});

  final GamificationStats stats;

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final primaryText = AppTheme.primaryTextColor(context);
    final secondaryText = AppTheme.secondaryTextColor(context);

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppTheme.cardBg(context),
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: AppTheme.cardBorderColor(context), width: 1.2),
        boxShadow: isDark
            ? const []
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.035),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
      ),
      child: Row(
        children: [
          SizedBox(
            width: 72,
            height: 72,
            child: Stack(
              alignment: Alignment.center,
              children: [
                SizedBox(
                  width: 72,
                  height: 72,
                  child: CircularProgressIndicator(
                    value: stats.achievementCompletionRatio,
                    strokeWidth: 7,
                    strokeCap: StrokeCap.round,
                    backgroundColor: AppTheme.ringTrackColor(context),
                    valueColor: const AlwaysStoppedAnimation<Color>(
                      Color(0xFFFFB300),
                    ),
                  ),
                ),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '${stats.unlockedAchievementsCount}/${stats.totalAchievementsCount}',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: primaryText,
                      ),
                    ),
                    Text(
                      '${stats.achievementCompletionPercent}%',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: secondaryText,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const FaIcon(
                      FontAwesomeIcons.trophy,
                      size: 16,
                      color: Color(0xFFFFB300),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Tủ huy chương',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: primaryText,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '${formatGamificationValue(stats.totalPoints.toDouble())} điểm thành tích · Chuỗi ${stats.currentStreakDays} ngày',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: secondaryText,
                  ),
                ),
                const SizedBox(height: 10),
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
        ],
      ),
    );
  }
}

class _MedalGridTile extends StatelessWidget {
  const _MedalGridTile({required this.item, required this.onTap});

  final AchievementView item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final def = item.definition;
    final style = MedalTierStyle.of(def.tier);
    final primaryText = AppTheme.primaryTextColor(context);
    final secondaryText = AppTheme.secondaryTextColor(context);

    final curText = formatGamificationValue(
      item.currentValue,
      decimal: def.isDecimalUnit,
    );
    final targetText = formatGamificationValue(
      def.threshold,
      decimal: def.isDecimalUnit,
    );

    return Container(
      decoration: BoxDecoration(
        color: AppTheme.cardBg(context),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: item.isUnlocked
              ? style.borderColor.withValues(alpha: 0.55)
              : AppTheme.cardBorderColor(context),
          width: item.isUnlocked ? 1.5 : 1.2,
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
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 16, 12, 14),
            child: Column(
              children: [
                MedalBadge(
                  tier: def.tier,
                  iconKey: def.iconKey,
                  unlocked: item.isUnlocked,
                  size: 66,
                ),
                const SizedBox(height: 10),
                MedalTierChip(
                  tier: def.tier,
                  muted: !item.isUnlocked,
                  compact: true,
                ),
                const SizedBox(height: 8),
                Text(
                  def.title,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: item.isUnlocked ? primaryText : secondaryText,
                    height: 1.2,
                  ),
                ),
                const Spacer(),
                if (item.isUnlocked)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.verified_rounded,
                        size: 14,
                        color: style.labelColor(context),
                      ),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          item.unlockedAt != null
                              ? formatShortVietnameseDate(item.unlockedAt!)
                              : 'Đã mở khóa',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: secondaryText,
                          ),
                        ),
                      ),
                    ],
                  )
                else ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: item.progressRatio,
                      minHeight: 6,
                      backgroundColor: AppTheme.ringTrackColor(context),
                      valueColor: AlwaysStoppedAnimation<Color>(
                        style.borderColor.withValues(alpha: 0.8),
                      ),
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    '$curText / $targetText ${def.unit}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: secondaryText,
                    ),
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

class _MedalDetailSheet extends StatelessWidget {
  const _MedalDetailSheet({required this.item});

  final AchievementView item;

  @override
  Widget build(BuildContext context) {
    final def = item.definition;
    final style = MedalTierStyle.of(def.tier);
    final primaryText = AppTheme.primaryTextColor(context);
    final secondaryText = AppTheme.secondaryTextColor(context);
    final isDark = AppTheme.isDark(context);

    final curText = formatGamificationValue(
      item.displayedValue,
      decimal: def.isDecimalUnit,
    );
    final targetText = formatGamificationValue(
      def.threshold,
      decimal: def.isDecimalUnit,
    );

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 6, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            MedalBadge(
              tier: def.tier,
              iconKey: def.iconKey,
              unlocked: item.isUnlocked,
              size: 88,
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              alignment: WrapAlignment.center,
              children: [
                MedalTierChip(tier: def.tier, muted: !item.isUnlocked),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: AppTheme.subtleSurfaceColor(context),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    '+${def.tier.points} điểm',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: secondaryText,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              def.title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 21,
                fontWeight: FontWeight.w800,
                color: primaryText,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              def.description,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 15,
                color: secondaryText,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 18),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppTheme.subtleSurfaceColor(context),
                borderRadius: BorderRadius.circular(18),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        item.isUnlocked ? 'Trạng thái' : 'Tiến độ hiện tại',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: secondaryText,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        '${item.progressPercent}%',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: item.isUnlocked
                              ? (isDark
                                    ? const Color(0xFF69F0AE)
                                    : const Color(0xFF008E46))
                              : style.labelColor(context),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: LinearProgressIndicator(
                      value: item.progressRatio,
                      minHeight: 10,
                      backgroundColor: AppTheme.ringTrackColor(context),
                      valueColor: AlwaysStoppedAnimation<Color>(
                        item.isUnlocked
                            ? AppTheme.primaryColor
                            : style.borderColor,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    '$curText / $targetText ${def.unit}',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: primaryText,
                    ),
                  ),
                  const SizedBox(height: 4),
                  if (item.isUnlocked && item.unlockedAt != null)
                    Text(
                      'Mở khóa ngày ${formatShortVietnameseDate(item.unlockedAt!)}',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: secondaryText,
                      ),
                    )
                  else if (def.actionHint != null)
                    Text(
                      def.actionHint!,
                      style: TextStyle(
                        fontSize: 13,
                        color: secondaryText,
                        height: 1.35,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () => Navigator.pop(context),
                style: ElevatedButton.styleFrom(
                  minimumSize: const Size(double.infinity, 50),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(22),
                  ),
                ),
                child: Text(item.isUnlocked ? 'Tuyệt vời!' : 'Đã hiểu'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
