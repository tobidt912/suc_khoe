import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../app/app_dependencies.dart';
import '../../../app/theme/app_theme.dart';
import '../../../core/constants/foods.dart';
import '../../../core/utils/date_utils.dart';
import '../../../core/utils/units_utils.dart';
import '../../../shared/widgets/common_widgets.dart';
import '../../../shared/widgets/fade_slide_in.dart';
import '../data/daily_activity.dart';
import '../domain/activity_cubit.dart';

/// UC07: bước chân + calo theo ngày/tuần, ghi bữa ăn.
class ActivityScreen extends StatelessWidget {
  const ActivityScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final prefs = context.read<AppDependencies>().prefs;
    return ValueListenableBuilder(
      valueListenable: prefs.listenable,
      builder: (context, box, child) {
        final secondaryText = AppTheme.secondaryTextColor(context);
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
            final distStr = UnitsUtils.formatDistanceFromSteps(a.steps, prefs);
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: FadeSlideIn.stagger([
                const SectionTitle('Hôm nay'),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(
                              Icons.directions_walk_rounded,
                              size: 44,
                              color: Color(0xFF00C853),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                '${a.steps} / ${prefs.goalSteps} bước',
                                style: const TextStyle(
                                  fontSize: 30,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Quãng đường ước tính: $distStr',
                          style: const TextStyle(fontSize: 17),
                        ),
                        Text(
                          'Calo tiêu hao (ước tính từ số bước): ${a.caloriesBurned.toStringAsFixed(0)} / ${prefs.goalCaloriesBurned} kcal',
                          style: const TextStyle(fontSize: 17),
                        ),
                        Text(
                          'Calo ăn vào: ${a.caloriesEaten.toStringAsFixed(0)} / ${prefs.goalCaloriesIntake} kcal',
                          style: const TextStyle(fontSize: 17),
                        ),
                        if (a.steps == 0)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(
                              'Chưa có dữ liệu bước chân. Cần cấp quyền "Hoạt động thể chất" và điện thoại có cảm biến đếm bước. Số bước tính từ lần mở app đầu tiên trong ngày.',
                              style: TextStyle(
                                fontSize: 14,
                                color: secondaryText,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SectionTitle('Bước chân 7 ngày'),
                _StepsChart(week: s.weekActivities),
                const SectionTitle('Calo 7 ngày'),
                _CaloriesChart(week: s.weekActivities),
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
                        trailing: Text(
                          '${m.calories.toStringAsFixed(0)} kcal',
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                          ),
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

/// Mở sheet ghi bữa ăn từ bất kỳ màn hình nào (Dashboard hoặc Vận động).
void showAddMealSheet(BuildContext context) {
  final cubit = context.read<ActivityCubit>();
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: AppTheme.cardBg(context),
    builder: (ctx) => _AddMealSheet(cubit: cubit),
  );
}

class _AddMealSheet extends StatefulWidget {
  const _AddMealSheet({required this.cubit});

  final ActivityCubit cubit;

  @override
  State<_AddMealSheet> createState() => _AddMealSheetState();
}

class _AddMealSheetState extends State<_AddMealSheet> {
  String _mealType = 'sáng';
  final _name = TextEditingController();
  final _calories = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _calories.dispose();
    super.dispose();
  }

  Future<void> _save(String name, double? calories) async {
    if (name.trim().isEmpty) {
      setState(() => _error = 'Vui lòng nhập tên món');
      return;
    }
    if (calories == null || calories < 0 || calories > 5000) {
      setState(() => _error = 'Calo phải là số từ 0 đến 5000');
      return;
    }
    final navigator = Navigator.of(context);
    await widget.cubit.addMeal(
      mealType: _mealType,
      name: name,
      calories: calories,
    );
    navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final chipBg = AppTheme.subtleSurfaceColor(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        0,
        16,
        MediaQuery.of(context).viewInsets.bottom + 16,
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Ghi bữa ăn', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: kMealTypes
                  .map(
                    (t) => ChoiceChip(
                      label: Text(t, style: const TextStyle(fontSize: 16)),
                      selected: _mealType == t,
                      onSelected: (_) => setState(() => _mealType = t),
                    ),
                  )
                  .toList(),
            ),
            const SizedBox(height: 12),
            const Text(
              'Chọn món có sẵn (calo ước tính):',
              style: TextStyle(fontSize: 16),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: kFoodItems
                  .map(
                    (f) => ActionChip(
                      label: Text(
                        '${f.name} • ${f.calories.toStringAsFixed(0)} kcal',
                        style: const TextStyle(fontSize: 15),
                      ),
                      backgroundColor: chipBg,
                      side: const BorderSide(
                        color: Color(0xFF00C853),
                        width: 1,
                      ),
                      onPressed: () => _save(f.name, f.calories),
                    ),
                  )
                  .toList(),
            ),
            const Divider(height: 32),
            const Text(
              'Hoặc nhập món tự chọn:',
              style: TextStyle(fontSize: 16),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _name,
              decoration: const InputDecoration(labelText: 'Tên món'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _calories,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(labelText: 'Calo (kcal)'),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  _error!,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFFD32F2F),
                  ),
                ),
              ),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: () => _save(
                _name.text,
                double.tryParse(_calories.text.trim().replaceAll(',', '.')),
              ),
              child: const Text('Lưu bữa ăn'),
            ),
          ],
        ),
      ),
    );
  }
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
    final days = week.map<DateTime>((e) => e.date).toList();
    final hasData = week.any((e) => e.steps > 0);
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
            duration: const Duration(milliseconds: 800),
            curve: Curves.easeOutCubic,
            BarChartData(
              barGroups: [
                for (var i = 0; i < week.length; i++)
                  BarChartGroupData(
                    x: i,
                    barRods: [
                      BarChartRodData(
                        toY: week[i].steps.toDouble(),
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
    final days = week.map<DateTime>((e) => e.date).toList();
    final hasData = week.any(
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
                duration: const Duration(milliseconds: 800),
                curve: Curves.easeOutCubic,
                BarChartData(
                  barGroups: [
                    for (var i = 0; i < week.length; i++)
                      BarChartGroupData(
                        x: i,
                        barsSpace: 2,
                        barRods: [
                          BarChartRodData(
                            toY: week[i].caloriesEaten,
                            color: const Color(0xFFF57C00),
                            width: 9,
                          ),
                          BarChartRodData(
                            toY: week[i].caloriesBurned,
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
