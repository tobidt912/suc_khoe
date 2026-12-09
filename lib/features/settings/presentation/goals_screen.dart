import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../app/app_dependencies.dart';
import '../../../app/theme/app_theme.dart';
import '../../../shared/widgets/home_nav_button.dart';

/// Màn hình đặt mục tiêu hằng ngày: Bước chân, Phút vận động, Calo tiêu hao, Calo ăn vào.
class GoalsScreen extends StatefulWidget {
  const GoalsScreen({super.key});

  @override
  State<GoalsScreen> createState() => _GoalsScreenState();
}

class _GoalsScreenState extends State<GoalsScreen> {
  late final TextEditingController _steps;
  late final TextEditingController _minutes;
  late final TextEditingController _burned;
  late final TextEditingController _intake;
  String? _error;

  @override
  void initState() {
    super.initState();
    final prefs = context.read<AppDependencies>().prefs;
    _steps = TextEditingController(text: '${prefs.goalSteps}');
    _minutes = TextEditingController(text: '${prefs.goalActiveMinutes}');
    _burned = TextEditingController(text: '${prefs.goalCaloriesBurned}');
    _intake = TextEditingController(text: '${prefs.goalCaloriesIntake}');
  }

  @override
  void dispose() {
    _steps.dispose();
    _minutes.dispose();
    _burned.dispose();
    _intake.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final steps = int.tryParse(_steps.text.trim());
    final minutes = int.tryParse(_minutes.text.trim());
    final burned = int.tryParse(_burned.text.trim());
    final intake = int.tryParse(_intake.text.trim());

    if (steps == null || steps < 1000 || steps > 50000) {
      setState(() => _error = 'Mục tiêu bước chân phải từ 1.000 đến 50.000 bước');
      return;
    }
    if (minutes == null || minutes < 10 || minutes > 300) {
      setState(() => _error = 'Phút vận động phải từ 10 đến 300 phút');
      return;
    }
    if (burned == null || burned < 100 || burned > 5000) {
      setState(() => _error = 'Calo tiêu hao phải từ 100 đến 5.000 kcal');
      return;
    }
    if (intake == null || intake < 500 || intake > 5000) {
      setState(() => _error = 'Calo ăn vào phải từ 500 đến 5.000 kcal');
      return;
    }

    setState(() => _error = null);
    final prefs = context.read<AppDependencies>().prefs;
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);

    await prefs.setGoalSteps(steps);
    await prefs.setGoalActiveMinutes(minutes);
    await prefs.setGoalCaloriesBurned(burned);
    await prefs.setGoalCaloriesIntake(intake);

    if (!mounted) return;
    messenger.showSnackBar(const SnackBar(content: Text('Đã lưu mục tiêu')));
    navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final textPrimary = AppTheme.primaryTextColor(context);
    final textSecondary = AppTheme.secondaryTextColor(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Mục tiêu'),
        actions: const [HomeActionButton()],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _GoalFieldCard(
              icon: Icons.directions_walk_rounded,
              color: const Color(0xFF00C853),
              title: 'Bước chân mỗi ngày',
              hint: '1.000 – 50.000 bước (mặc định 6.000)',
              unit: 'bước',
              controller: _steps,
              textPrimary: textPrimary,
              textSecondary: textSecondary,
            ),
            _GoalFieldCard(
              icon: Icons.timer_rounded,
              color: const Color(0xFF2979FF),
              title: 'Phút vận động mỗi ngày',
              hint: '10 – 300 phút (mặc định 90)',
              unit: 'phút',
              controller: _minutes,
              textPrimary: textPrimary,
              textSecondary: textSecondary,
            ),
            _GoalFieldCard(
              icon: Icons.local_fire_department_rounded,
              color: const Color(0xFFFF4081),
              title: 'Calo tiêu hao mỗi ngày',
              hint: '100 – 5.000 kcal (mặc định 500)',
              unit: 'kcal',
              controller: _burned,
              textPrimary: textPrimary,
              textSecondary: textSecondary,
            ),
            _GoalFieldCard(
              icon: Icons.restaurant_rounded,
              color: const Color(0xFFFB8C00),
              title: 'Calo ăn vào mỗi ngày',
              hint: '500 – 5.000 kcal (mặc định 1.730)',
              unit: 'kcal',
              controller: _intake,
              textPrimary: textPrimary,
              textSecondary: textSecondary,
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12, bottom: 4),
                child: Text(
                  _error!,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFFD32F2F),
                  ),
                ),
              ),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: _save,
              child: const Text('Lưu'),
            ),
          ],
        ),
      ),
    );
  }
}

class _GoalFieldCard extends StatelessWidget {
  const _GoalFieldCard({
    required this.icon,
    required this.color,
    required this.title,
    required this.hint,
    required this.unit,
    required this.controller,
    required this.textPrimary,
    required this.textSecondary,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String hint;
  final String unit;
  final TextEditingController controller;
  final Color textPrimary;
  final Color textSecondary;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.14),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(icon, color: color, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: textPrimary,
                        ),
                      ),
                      Text(
                        hint,
                        style: TextStyle(fontSize: 14, color: textSecondary),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              keyboardType: TextInputType.number,
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w700,
                color: textPrimary,
              ),
              decoration: InputDecoration(
                suffixText: unit,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

