import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../app/theme/app_theme.dart';
import '../../../shared/widgets/common_widgets.dart';
import '../../../shared/widgets/fade_slide_in.dart';
import '../../../shared/widgets/home_nav_button.dart';
import '../../../shared/widgets/smooth_page_route.dart';
import '../data/gamification_models.dart';
import '../domain/gamification_cubit.dart';
import '../domain/gamification_state.dart';
import 'achievements_screen.dart';
import 'widgets/gamification_visuals.dart';

enum _ChallengeFilter { all, daily, weekly, monthly, completed }

extension _ChallengeFilterX on _ChallengeFilter {
  String get label {
    switch (this) {
      case _ChallengeFilter.all:
        return 'Tất cả';
      case _ChallengeFilter.daily:
        return 'Hằng ngày';
      case _ChallengeFilter.weekly:
        return 'Tuần này';
      case _ChallengeFilter.monthly:
        return 'Tháng này';
      case _ChallengeFilter.completed:
        return 'Đã xong';
    }
  }
}

/// Màn hình Thử thách: lọc theo Ngày / Tuần / Tháng / Đã xong, tham gia, theo dõi tiến độ & hoàn thành.
class ChallengesScreen extends StatefulWidget {
  const ChallengesScreen({super.key, this.initialPeriod});

  final ChallengePeriod? initialPeriod;

  @override
  State<ChallengesScreen> createState() => _ChallengesScreenState();
}

class _ChallengesScreenState extends State<ChallengesScreen> {
  late _ChallengeFilter _filter;

  @override
  void initState() {
    super.initState();
    _filter = switch (widget.initialPeriod) {
      ChallengePeriod.daily => _ChallengeFilter.daily,
      ChallengePeriod.weekly => _ChallengeFilter.weekly,
      ChallengePeriod.monthly => _ChallengeFilter.monthly,
      null => _ChallengeFilter.all,
    };
    final cubit = maybeReadGamificationCubit(context);
    if (cubit != null && !cubit.state.hasLoaded) {
      cubit.load();
    }
  }

  List<ChallengeView> _filteredItems(GamificationState state) {
    switch (_filter) {
      case _ChallengeFilter.all:
        final list = List<ChallengeView>.from(state.catalogChallenges)
          ..sort((a, b) => _sortWeight(a).compareTo(_sortWeight(b)));
        return list;
      case _ChallengeFilter.daily:
        return state.catalogChallenges
            .where((c) => c.definition.period == ChallengePeriod.daily)
            .toList();
      case _ChallengeFilter.weekly:
        return state.catalogChallenges
            .where((c) => c.definition.period == ChallengePeriod.weekly)
            .toList();
      case _ChallengeFilter.monthly:
        return state.catalogChallenges
            .where((c) => c.definition.period == ChallengePeriod.monthly)
            .toList();
      case _ChallengeFilter.completed:
        return state.completedHistory;
    }
  }

  int _sortWeight(ChallengeView v) {
    if (v.isActive) return 0;
    if (!v.isJoined) return 1;
    if (v.isCompleted) return 2;
    return 3;
  }

  Future<void> _confirmLeave(ChallengeView item) async {
    final cubit = maybeReadGamificationCubit(context);
    if (cubit == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Rời thử thách?'),
        content: Text(
          'Tiến độ hiện tại của thử thách "${item.definition.title}" sẽ dừng theo dõi. Bạn có thể tham gia lại bất cứ lúc nào.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Hủy'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: AppTheme.dangerColor),
            child: const Text('Rời thử thách'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await cubit.leaveChallenge(item.progress?.id ?? item.definition.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cubit = maybeReadGamificationCubit(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Thử thách'),
        actions: [
          IconButton(
            tooltip: 'Tủ huy chương',
            icon: const FaIcon(
              FontAwesomeIcons.trophy,
              size: 20,
              color: Color(0xFFFFB300),
            ),
            onPressed: () {
              Navigator.push(
                context,
                buildSmoothRoute(const AchievementsScreen()),
              );
            },
          ),
          const HomeActionButton(),
          const SizedBox(width: 4),
        ],
      ),
      body: cubit == null
          ? const EmptyState(
              icon: Icons.flag_rounded,
              message: 'Chưa khởi tạo dữ liệu thử thách',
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
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                    children: [
                      FadeSlideIn(
                        index: 0,
                        child: _ChallengesSummaryBanner(stats: state.stats),
                      ),
                      const SizedBox(height: 14),
                      FadeSlideIn(
                        index: 1,
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              for (final f in _ChallengeFilter.values)
                                Padding(
                                  padding: const EdgeInsets.only(right: 8),
                                  child: ChoiceChip(
                                    label: Text(
                                      f == _ChallengeFilter.completed &&
                                              state.completedHistory.isNotEmpty
                                          ? '${f.label} (${state.completedHistory.length})'
                                          : f.label,
                                    ),
                                    selected: _filter == f,
                                    onSelected: (_) =>
                                        setState(() => _filter = f),
                                    selectedColor: AppTheme.primaryColor
                                        .withValues(
                                          alpha: AppTheme.isDark(context)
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
                                                ? const Color(0xFF69F0AE)
                                                : const Color(0xFF008E46))
                                          : AppTheme.primaryTextColor(context),
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(18),
                                      side: BorderSide(
                                        color: _filter == f
                                            ? AppTheme.primaryColor.withValues(
                                                alpha: 0.55,
                                              )
                                            : AppTheme.cardBorderColor(context),
                                      ),
                                    ),
                                    backgroundColor: AppTheme.cardBg(context),
                                    showCheckmark: false,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      if (items.isEmpty)
                        EmptyState(
                          icon: _filter == _ChallengeFilter.completed
                              ? Icons.emoji_events_outlined
                              : Icons.flag_outlined,
                          message: _filter == _ChallengeFilter.completed
                              ? 'Chưa có thử thách nào hoàn thành.\nHãy tham gia một thử thách hôm nay!'
                              : 'Không có thử thách nào trong mục này',
                        )
                      else
                        for (var i = 0; i < items.length; i++)
                          FadeSlideIn(
                            index: i + 2,
                            child: _ChallengeCard(
                              item: items[i],
                              onJoin: () =>
                                  cubit.joinChallenge(items[i].definition.id),
                              onLeave: () => _confirmLeave(items[i]),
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

class _ChallengesSummaryBanner extends StatelessWidget {
  const _ChallengesSummaryBanner({required this.stats});

  final GamificationStats stats;

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final bg = isDark ? const Color(0xFF18291F) : const Color(0xFFE8F5E9);
    final borderColor = AppTheme.primaryColor.withValues(
      alpha: isDark ? 0.30 : 0.25,
    );
    final primaryText = AppTheme.primaryTextColor(context);
    final secondaryText = AppTheme.secondaryTextColor(context);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: borderColor, width: 1.2),
      ),
      child: Row(
        children: [
          Expanded(
            child: _SummaryStatColumn(
              icon: FontAwesomeIcons.flagCheckered,
              iconColor: const Color(0xFF2979FF),
              value: '${stats.activeChallengesCount}',
              label: 'Đang tham gia',
              valueColor: primaryText,
              labelColor: secondaryText,
            ),
          ),
          _VerticalDividerLine(color: borderColor),
          Expanded(
            child: _SummaryStatColumn(
              icon: FontAwesomeIcons.circleCheck,
              iconColor: AppTheme.primaryColor,
              value: '${stats.completedChallengesCount}',
              label: 'Đã hoàn thành',
              valueColor: primaryText,
              labelColor: secondaryText,
            ),
          ),
          _VerticalDividerLine(color: borderColor),
          Expanded(
            child: _SummaryStatColumn(
              icon: FontAwesomeIcons.fire,
              iconColor: const Color(0xFFFB8C00),
              value: '${stats.currentStreakDays} ngày',
              label: 'Chuỗi mục tiêu',
              valueColor: primaryText,
              labelColor: secondaryText,
            ),
          ),
        ],
      ),
    );
  }
}

class _VerticalDividerLine extends StatelessWidget {
  const _VerticalDividerLine({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(width: 1.2, height: 42, color: color);
  }
}

class _SummaryStatColumn extends StatelessWidget {
  const _SummaryStatColumn({
    required this.icon,
    required this.iconColor,
    required this.value,
    required this.label,
    required this.valueColor,
    required this.labelColor,
  });

  final FaIconData icon;
  final Color iconColor;
  final String value;
  final String label;
  final Color valueColor;
  final Color labelColor;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        FaIcon(icon, size: 17, color: iconColor),
        const SizedBox(height: 6),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w800,
            color: valueColor,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          textAlign: TextAlign.center,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: labelColor,
          ),
        ),
      ],
    );
  }
}

class _ChallengeCard extends StatelessWidget {
  const _ChallengeCard({
    required this.item,
    required this.onJoin,
    required this.onLeave,
  });

  final ChallengeView item;
  final VoidCallback onJoin;
  final VoidCallback onLeave;

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final def = item.definition;
    final accent = item.isCompleted
        ? AppTheme.primaryColor
        : challengeCategoryColor(def.category);
    final primaryText = AppTheme.primaryTextColor(context);
    final secondaryText = AppTheme.secondaryTextColor(context);

    final currentText = formatGamificationValue(
      item.currentValue,
      decimal: def.isDecimalUnit,
    );
    final targetText = formatGamificationValue(
      item.targetValue,
      decimal: def.isDecimalUnit,
    );

    final periodChipText = item.isActive && item.remaining != null
        ? '${def.period.shortLabel} · ${formatRemainingDuration(item.remaining!)}'
        : def.period.label;

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(
        color: AppTheme.cardBg(context),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: item.isCompleted
              ? AppTheme.primaryColor.withValues(alpha: 0.55)
              : AppTheme.cardBorderColor(context),
          width: item.isCompleted ? 1.6 : 1.2,
        ),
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
      child: Stack(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Hàng trên: Icon tròn + Tiêu đề + Chip chu kỳ
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: isDark ? 0.22 : 0.14),
                        shape: BoxShape.circle,
                      ),
                      child: Center(
                        child: FaIcon(
                          gamificationFaIcon(def.iconKey),
                          color: accent,
                          size: 20,
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            def.title,
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              color: primaryText,
                              height: 1.25,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: [
                              _MetaPill(
                                text: periodChipText,
                                bgColor: AppTheme.subtleSurfaceColor(context),
                                textColor: secondaryText,
                              ),
                              _MetaPill(
                                text: '+${def.points} điểm',
                                bgColor: accent.withValues(
                                  alpha: isDark ? 0.22 : 0.12,
                                ),
                                textColor: isDark
                                    ? accent.withValues(alpha: 0.95)
                                    : accent,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  def.description,
                  style: TextStyle(
                    fontSize: 14,
                    color: secondaryText,
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: 14),
                // Thanh tiến độ + số liệu
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: LinearProgressIndicator(
                    value: item.ratio,
                    minHeight: 10,
                    backgroundColor: AppTheme.ringTrackColor(context),
                    valueColor: AlwaysStoppedAnimation<Color>(accent),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '$currentText / $targetText ${def.unit}',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: primaryText,
                        ),
                      ),
                    ),
                    Text(
                      '${item.percent}%',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: accent,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                // Hàng hành động 3 trạng thái rõ ràng
                _ChallengeActionFooter(
                  item: item,
                  onJoin: onJoin,
                  onLeave: onLeave,
                ),
              ],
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

class _ChallengeActionFooter extends StatelessWidget {
  const _ChallengeActionFooter({
    required this.item,
    required this.onJoin,
    required this.onLeave,
  });

  final ChallengeView item;
  final VoidCallback onJoin;
  final VoidCallback onLeave;

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final secondaryText = AppTheme.secondaryTextColor(context);

    if (item.isCompleted) {
      return Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: AppTheme.primaryColor.withValues(
                alpha: isDark ? 0.22 : 0.14,
              ),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.check_circle_rounded,
                  size: 18,
                  color: isDark
                      ? const Color(0xFF69F0AE)
                      : const Color(0xFF008E46),
                ),
                const SizedBox(width: 6),
                Text(
                  'Đã hoàn thành ✓',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: isDark
                        ? const Color(0xFF69F0AE)
                        : const Color(0xFF008E46),
                  ),
                ),
              ],
            ),
          ),
          const Spacer(),
          if (item.completedAt != null)
            Text(
              formatShortVietnameseDate(item.completedAt!),
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: secondaryText,
              ),
            ),
        ],
      );
    }

    if (item.isActive) {
      final blueAccent = isDark
          ? const Color(0xFF64B5F6)
          : const Color(0xFF2979FF);
      return Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            decoration: BoxDecoration(
              color: const Color(0xFF2979FF).withValues(
                alpha: isDark ? 0.22 : 0.12,
              ),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.play_circle_filled_rounded, size: 18, color: blueAccent),
                const SizedBox(width: 6),
                Text(
                  'Đang thực hiện',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: blueAccent,
                  ),
                ),
              ],
            ),
          ),
          const Spacer(),
          TextButton(
            onPressed: onLeave,
            style: TextButton.styleFrom(
              foregroundColor: secondaryText,
              minimumSize: const Size(64, 44),
              padding: const EdgeInsets.symmetric(horizontal: 12),
            ),
            child: const Text(
              'Rời',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      );
    }

    return SizedBox(
      width: double.infinity,
      child: ElevatedButton.icon(
        onPressed: onJoin,
        style: ElevatedButton.styleFrom(
          backgroundColor: AppTheme.primaryColor,
          foregroundColor: Colors.white,
          minimumSize: const Size(double.infinity, 48),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
        ),
        icon: const Icon(Icons.add_task_rounded, size: 20),
        label: Text(item.isFailed ? 'Thử lại' : 'Tham gia'),
      ),
    );
  }
}

class _MetaPill extends StatelessWidget {
  const _MetaPill({
    required this.text,
    required this.bgColor,
    required this.textColor,
  });

  final String text;
  final Color bgColor;
  final Color textColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: textColor,
        ),
      ),
    );
  }
}
