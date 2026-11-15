import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../app/theme/app_theme.dart';

/// Thẻ "Hôm nay": bên trái 3 dòng chỉ số kèm thanh màu dọc học từ `MediterranesnDietView`
/// (`fitness_app/ui_view/mediterranean_diet_view.dart`), bên phải là vòng hoạt động hình trái tim
/// 3 cung nhiều màu quét dần, bên dưới có dải tóm tắt tiến độ bước chân & calo nạp vào.
/// Giữ tên class [StepProgressCircle] để tương thích import hiện có.
class StepProgressCircle extends StatelessWidget {
  final int steps;
  final int goal;
  final int minutesGoal;
  final double caloriesGoal;
  final double caloriesBurned;
  final double caloriesEaten;
  final VoidCallback? onTap;
  final bool isLoading;

  const StepProgressCircle({
    super.key,
    required this.steps,
    this.goal = 6000,
    this.minutesGoal = 90,
    this.caloriesGoal = 500,
    required this.caloriesBurned,
    required this.caloriesEaten,
    this.onTap,
    this.isLoading = false,
  });

  static const Duration _duration = Duration(milliseconds: 1200);

  static const Color _stepsColor = Color(0xFF00C853);
  static const Color _minutesColor = Color(0xFF2979FF);
  static const Color _caloriesColor = Color(0xFFFF4081);

  @override
  Widget build(BuildContext context) {
    if (isLoading) {
      return const _TodayCardSkeleton();
    }

    final safeGoal = goal > 0 ? goal : 6000;
    final safeMinGoal = minutesGoal > 0 ? minutesGoal : 90;
    final safeCalGoal = caloriesGoal > 0 ? caloriesGoal : 500.0;

    // DailyActivity không có trường phút vận động riêng nên ước tính từ bước chân (~100 bước/phút).
    final estimatedMinutes = (steps / 100).round();
    final stepProg = (steps / safeGoal).clamp(0.0, 1.0);
    final minProg = (estimatedMinutes / safeMinGoal).clamp(0.0, 1.0);
    final calProg = (caloriesBurned / safeCalGoal).clamp(0.0, 1.0);

    final isDark = AppTheme.isDark(context);
    final secondaryText = AppTheme.secondaryTextColor(context);

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(
        color: AppTheme.cardBg(context),
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: AppTheme.cardBorderColor(context), width: 1.2),
        boxShadow: isDark
            ? const []
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.04),
                  blurRadius: 14,
                  offset: const Offset(0, 5),
                ),
              ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(26),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: TweenAnimationBuilder<double>(
              key: ValueKey<int>(steps * 31 + caloriesBurned.round()),
              tween: Tween<double>(begin: 0, end: 1),
              duration: _duration,
              curve: Curves.easeOutCubic,
              builder: (context, t, _) {
                // 3 cung quét dần so le nhẹ trong tổng ~1200ms
                final t1 = (t / 0.85).clamp(0.0, 1.0);
                final t2 = ((t - 0.08) / 0.85).clamp(0.0, 1.0);
                final t3 = ((t - 0.16) / 0.84).clamp(0.0, 1.0);

                final shownSteps = (steps * t1).round();
                final shownMinutes = (estimatedMinutes * t2).round();
                final shownCalories = (caloriesBurned * t3).round();
                final stepPercent = ((stepProg * t1) * 100).round();

                return Column(
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _ActivityStatRow(
                                label: 'Bước chân',
                                icon: FontAwesomeIcons.personWalking,
                                color: _stepsColor,
                                value: '$shownSteps',
                                unit: '/ $safeGoal bước',
                                isPrimary: true,
                              ),
                              const SizedBox(height: 12),
                              _ActivityStatRow(
                                label: 'Thời gian vận động',
                                icon: FontAwesomeIcons.stopwatch,
                                color: _minutesColor,
                                value: '$shownMinutes',
                                unit: '/ $safeMinGoal phút',
                              ),
                              const SizedBox(height: 12),
                              _ActivityStatRow(
                                label: 'Năng lượng tiêu hao',
                                icon: FontAwesomeIcons.fireFlameCurved,
                                color: _caloriesColor,
                                value: '$shownCalories',
                                unit: '/ ${safeCalGoal.toInt()} kcal',
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        SizedBox(
                          width: 132,
                          height: 132,
                          child: CustomPaint(
                            size: const Size(132, 132),
                            painter: _HeartActivityRingsPainter(
                              outerProgress: stepProg * t1,
                              middleProgress: minProg * t2,
                              innerProgress: calProg * t3,
                              outerColor: _stepsColor,
                              middleColor: _minutesColor,
                              innerColor: _caloriesColor,
                              isDark: isDark,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Container(
                      height: 1.2,
                      decoration: BoxDecoration(
                        color: AppTheme.cardBorderColor(context),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: Row(
                            children: [
                              const FaIcon(
                                FontAwesomeIcons.personWalking,
                                size: 14,
                                color: _stepsColor,
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  'Đạt $stepPercent% mục tiêu bước',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: secondaryText,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Row(
                          children: [
                            const FaIcon(
                              FontAwesomeIcons.utensils,
                              size: 13,
                              color: Color(0xFFFB8C00),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              'Ăn vào: ${caloriesEaten.toInt()} kcal',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: secondaryText,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// Dòng chỉ số kèm thanh màu dọc học từ `MediterranesnDietView`
/// (`fitness_app/ui_view/mediterranean_diet_view.dart`).
class _ActivityStatRow extends StatelessWidget {
  const _ActivityStatRow({
    required this.label,
    required this.icon,
    required this.color,
    required this.value,
    required this.unit,
    this.isPrimary = false,
  });

  final String label;
  final FaIconData icon;
  final Color color;
  final String value;
  final String unit;
  final bool isPrimary;

  @override
  Widget build(BuildContext context) {
    final primaryText = AppTheme.primaryTextColor(context);
    final secondaryText = AppTheme.secondaryTextColor(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          width: 4,
          height: isPrimary ? 44 : 38,
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.85),
            borderRadius: BorderRadius.circular(4),
          ),
        ),
        const SizedBox(width: 10),
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.16),
            shape: BoxShape.circle,
          ),
          child: Center(child: FaIcon(icon, color: color, size: 16)),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: secondaryText,
                ),
              ),
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.end,
                spacing: 4,
                children: [
                  Text(
                    value,
                    style: TextStyle(
                      fontSize: isPrimary ? 26 : 20,
                      fontWeight: FontWeight.w800,
                      color: primaryText,
                      height: 1.15,
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: Text(
                      unit,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: secondaryText,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Khung xám nhạt hiệu ứng shimmer khi dữ liệu hoạt động đang tải (không hiện vòng 0 đứng yên).
class _TodayCardSkeleton extends StatefulWidget {
  const _TodayCardSkeleton();

  @override
  State<_TodayCardSkeleton> createState() => _TodayCardSkeletonState();
}

class _TodayCardSkeletonState extends State<_TodayCardSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final barColor = AppTheme.subtleSurfaceColor(context);
    return FadeTransition(
      opacity: Tween<double>(begin: 0.45, end: 0.9).animate(_controller),
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 6),
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: AppTheme.cardBg(context),
          borderRadius: BorderRadius.circular(26),
          border: Border.all(
            color: AppTheme.cardBorderColor(context),
            width: 1.2,
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _bar(140, 26, barColor),
                  const SizedBox(height: 16),
                  _bar(120, 22, barColor),
                  const SizedBox(height: 16),
                  _bar(110, 22, barColor),
                ],
              ),
            ),
            const SizedBox(width: 16),
            Container(
              width: 120,
              height: 120,
              decoration: BoxDecoration(
                color: barColor,
                shape: BoxShape.circle,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _bar(double w, double h, Color color) => Container(
    width: w,
    height: h,
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(10),
    ),
  );
}

/// Vẽ 3 vòng hoạt động đồng tâm hình trái tim: ngoài (bước chân), giữa (phút), trong (calo).
class _HeartActivityRingsPainter extends CustomPainter {
  final double outerProgress;
  final double middleProgress;
  final double innerProgress;
  final Color outerColor;
  final Color middleColor;
  final Color innerColor;
  final bool isDark;

  _HeartActivityRingsPainter({
    required this.outerProgress,
    required this.middleProgress,
    required this.innerProgress,
    required this.outerColor,
    required this.middleColor,
    required this.innerColor,
    required this.isDark,
  });

  Path _buildHeartPath(Offset center, double scale) {
    final path = Path();
    const steps = 140;
    for (var i = 0; i <= steps; i++) {
      // Bắt đầu từ đỉnh lõm phía trên (t = 0) và đi theo chiều kim đồng hồ
      final t = (i / steps) * 2 * math.pi;
      final sinT = math.sin(t);
      final x = 16 * sinT * sinT * sinT;
      final y =
          -(13 * math.cos(t) -
              5 * math.cos(2 * t) -
              2 * math.cos(3 * t) -
              math.cos(4 * t));
      final pt = Offset(center.dx + x * scale, center.dy + y * scale);
      if (i == 0) {
        path.moveTo(pt.dx, pt.dy);
      } else {
        path.lineTo(pt.dx, pt.dy);
      }
    }
    path.close();
    return path;
  }

  void _drawHeartRing(
    Canvas canvas,
    Offset center,
    double scale,
    double strokeWidth,
    Color color,
    double progress,
  ) {
    final path = _buildHeartPath(center, scale);
    final trackPaint = Paint()
      ..color = color.withValues(alpha: isDark ? 0.24 : 0.16)
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(path, trackPaint);

    if (progress > 0) {
      final metrics = path.computeMetrics().toList();
      if (metrics.isNotEmpty) {
        final metric = metrics.first;
        final extract = metric.extractPath(
          0,
          metric.length * progress.clamp(0.0, 1.0),
        );
        final activePaint = Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round;
        canvas.drawPath(extract, activePaint);
      }
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2 + 4);
    const stroke = 10.5;
    _drawHeartRing(canvas, center, 3.55, stroke, outerColor, outerProgress);
    _drawHeartRing(canvas, center, 2.55, stroke, middleColor, middleProgress);
    _drawHeartRing(canvas, center, 1.55, stroke, innerColor, innerProgress);
  }

  @override
  bool shouldRepaint(covariant _HeartActivityRingsPainter oldDelegate) {
    return oldDelegate.outerProgress != outerProgress ||
        oldDelegate.middleProgress != middleProgress ||
        oldDelegate.innerProgress != innerProgress ||
        oldDelegate.isDark != isDark;
  }
}
