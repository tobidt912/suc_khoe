import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../app/app_dependencies.dart';
import '../../../app/theme/app_theme.dart';
import '../../../core/utils/date_utils.dart';
import '../../../shared/widgets/common_widgets.dart';
import '../../../shared/widgets/fade_slide_in.dart';
import '../../gamification/gamification.dart';
import '../../nutrition/nutrition.dart';
import '../data/daily_activity.dart';
import '../domain/activity_cubit.dart';
import '../tracking/step_tracking_provider.dart';
import 'widgets/realtime_activity_card.dart';

/// UC07: bước chân + calo theo ngày/tuần, đề xuất món ăn, thử thách & ghi bữa ăn.
class ActivityScreen extends StatelessWidget {
  const ActivityScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final prefs = context.read<AppDependencies>().prefs;
    return ValueListenableBuilder(
      valueListenable: prefs.listenable,
      builder: (context, box, child) {
        return BlocConsumer<ActivityCubit, ActivityState>(
          listener: (context, state) {
            if (state is ActivityError) {
              ScaffoldMessenger.of(context)
                ..hideCurrentSnackBar()
                ..showSnackBar(SnackBar(content: Text(state.message)));
            }
          },
          builder: (context, state) {
            if (state is ActivityLoading || state is ActivityInitial) {
              return const Center(child: CircularProgressIndicator());
            }
            if (state is ActivityError) {
              return ErrorState(
                message: state.message,
                onRetry: () => context.read<ActivityCubit>().loadToday(),
              );
            }
            final s = state as ActivityLoaded;
            final a = s.todayActivity;
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: FadeSlideIn.stagger([
                const SectionTitle('Hôm nay'),
                RealtimeActivityCard(
                  prefs: prefs,
                  caloriesEaten: a.caloriesEaten,
                ),
                const ActivityGamificationBanner(),
                const SectionTitle('Bước chân 7 ngày'),
                _StepsChart(week: s.weekActivities),
                const SectionTitle('Calo 7 ngày'),
                _CaloriesChart(week: s.weekActivities),
                const MealSuggestionSection(),
                SectionTitle(
                  'Bữa ăn hôm nay',
                  trailing: TextButton.icon(
                    onPressed: () => _showAddMeal(context),
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('Thêm', style: TextStyle(fontSize: 17)),
                  ),
                ),
                if (s.todayMeals.isEmpty)
                  const Card(
                    child: Padding(
                      padding: EdgeInsets.all(16),
                      child: Text(
                        'Chưa có dữ liệu',
                        style: TextStyle(fontSize: 18),
                      ),
                    ),
                  )
                else
                  ...s.todayMeals.map(
                    (m) => Card(
                      child: ListTile(
                        title: Text(
                          m.name,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        subtitle: Text(
                          'Bữa ${m.mealType}',
                          style: const TextStyle(fontSize: 15),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '${m.calories.toStringAsFixed(0)} kcal',
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            IconButton(
                              tooltip: 'Xóa bữa ăn',
                              visualDensity: VisualDensity.compact,
                              icon: Icon(
                                Icons.delete_outline_rounded,
                                size: 20,
                                color: AppTheme.secondaryTextColor(context),
                              ),
                              onPressed: () async {
                                await context
                                    .read<ActivityCubit>()
                                    .deleteMeal(m.id);
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context)
                                    ..hideCurrentSnackBar()
                                    ..showSnackBar(
                                      SnackBar(
                                        behavior: SnackBarBehavior.floating,
                                        content: Text('Đã xóa "${m.name}"'),
                                      ),
                                    );
                                }
                              },
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ]),
            );
          },
        );
      },
    );
  }

  void _showAddMeal(BuildContext context) => showAddMealSheet(context);
}

Widget _dayLabel(double value, TitleMeta meta, List<DateTime> days) {
  final i = value.toInt();
  if (i < 0 || i >= days.length) return const SizedBox.shrink();
  return SideTitleWidget(
    meta: meta,
    child: Text(
      shortDateFormat.format(days[i]),
      style: const TextStyle(fontSize: 12),
    ),
  );
}

class _StepsChart extends StatelessWidget {
  const _StepsChart({required this.week});

  final List<DailyActivity> week;

  @override
  Widget build(BuildContext context) {
    final liveSteps = context.select<StepTrackingProvider, int>((p) => p.steps);
    final now = DateTime.now();
    final effectiveWeek = [
      for (final e in week)
        isSameDay(e.date, now) ? e.copyWith(steps: liveSteps) : e,
    ];
    final days = effectiveWeek.map<DateTime>((e) => e.date).toList();
    final hasData = effectiveWeek.any((e) => e.steps > 0);
    if (!hasData) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Text('Chưa có dữ liệu', style: TextStyle(fontSize: 18)),
        ),
      );
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 16, 16, 8),
        child: SizedBox(
          height: 200,
          child: BarChart(
            duration: const Duration(milliseconds: 350),
            curve: Curves.easeOutCubic,
            BarChartData(
              barGroups: [
                for (var i = 0; i < effectiveWeek.length; i++)
                  BarChartGroupData(
                    x: i,
                    barRods: [
                      BarChartRodData(
                        toY: effectiveWeek[i].steps.toDouble(),
                        color: const Color(0xFF00C853),
                        width: 18,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ],
                  ),
              ],
              titlesData: FlTitlesData(
                topTitles: const AxisTitles(
                  sideTitles: SideTitles(showTitles: false),
                ),
                rightTitles: const AxisTitles(
                  sideTitles: SideTitles(showTitles: false),
                ),
                leftTitles: const AxisTitles(
                  sideTitles: SideTitles(showTitles: true, reservedSize: 44),
                ),
                bottomTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    getTitlesWidget: (v, m) => _dayLabel(v, m, days),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CaloriesChart extends StatelessWidget {
  const _CaloriesChart({required this.week});

  final List<DailyActivity> week;

  @override
  Widget build(BuildContext context) {
    final liveBurned = context.select<StepTrackingProvider, double>(
      (p) => p.caloriesKcal,
    );
    final now = DateTime.now();
    final effectiveWeek = [
      for (final e in week)
        isSameDay(e.date, now) ? e.copyWith(caloriesBurned: liveBurned) : e,
    ];
    final days = effectiveWeek.map<DateTime>((e) => e.date).toList();
    final hasData = effectiveWeek.any(
      (e) => e.caloriesEaten > 0 || e.caloriesBurned > 0,
    );
    if (!hasData) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Text('Chưa có dữ liệu', style: TextStyle(fontSize: 18)),
        ),
      );
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 16, 16, 8),
        child: Column(
          children: [
            SizedBox(
              height: 200,
              child: BarChart(
                duration: const Duration(milliseconds: 350),
                curve: Curves.easeOutCubic,
                BarChartData(
                  barGroups: [
                    for (var i = 0; i < effectiveWeek.length; i++)
                      BarChartGroupData(
                        x: i,
                        barsSpace: 2,
                        barRods: [
                          BarChartRodData(
                            toY: effectiveWeek[i].caloriesEaten,
                            color: const Color(0xFFF57C00),
                            width: 9,
                          ),
                          BarChartRodData(
                            toY: effectiveWeek[i].caloriesBurned,
                            color: const Color(0xFF2979FF),
                            width: 9,
                          ),
                        ],
                      ),
                  ],
                  titlesData: FlTitlesData(
                    topTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    rightTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    leftTitles: const AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 44,
                      ),
                    ),
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        getTitlesWidget: (v, m) => _dayLabel(v, m, days),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            const Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.square_rounded, color: Color(0xFFF57C00), size: 16),
                Text(' Ăn vào   ', style: TextStyle(fontSize: 14)),
                Icon(Icons.square_rounded, color: Color(0xFF2979FF), size: 16),
                Text(' Tiêu hao (ước tính)', style: TextStyle(fontSize: 14)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
