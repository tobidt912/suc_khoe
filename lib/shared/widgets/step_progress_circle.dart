import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../app/theme/app_theme.dart';
import '../../features/activity/tracking/step_tracking_provider.dart';
import 'gps_status_chip.dart';

/// Thẻ "Hôm nay": bên trái 3 dòng chỉ số kèm thanh màu dọc học từ `MediterranesnDietView`
/// (`fitness_app/ui_view/mediterranean_diet_view.dart`), bên phải là vòng hoạt động hình trái tim
/// 3 cung nhiều màu quét dần, bên dưới có dải tóm tắt tiến độ bước chân, quãng đường & calo nạp vào.
///
/// Hỗ trợ cập nhật realtime mượt từ giá trị cũ sang giá trị mới (KHÔNG reset về 0 mỗi nhịp bước)
/// và hiển thị tùy chọn trạng thái theo dõi / chip bật-tắt GPS.
class StepProgressCircle extends StatefulWidget {
  final int steps;
  final int goal;
  final int minutesGoal;
  final double caloriesGoal;
  final double caloriesBurned;
  final double caloriesEaten;
  final int? activeMinutes;
  final String? distanceText;
  final WalkingStatus? walkingStatus;
  final StepSensorStatus? sensorStatus;
  final GpsStatus? gpsStatus;
  final bool gpsEnabled;
  final bool inVehicle;
  final VoidCallback? onToggleGps;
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
    this.activeMinutes,
    this.distanceText,
    this.walkingStatus,
    this.sensorStatus,
    this.gpsStatus,
    this.gpsEnabled = false,
    this.inVehicle = false,
    this.onToggleGps,
    this.onTap,
    this.isLoading = false,
  });

  static const Color _stepsColor = Color(0xFF00C853);
  static const Color _minutesColor = Color(0xFF2979FF);
  static const Color _caloriesColor = Color(0xFFFF4081);

  @override
  State<StepProgressCircle> createState() => _StepProgressCircleState();
}

class _StepProgressCircleState extends State<StepProgressCircle>
    with SingleTickerProviderStateMixin {
  static const Duration _initialDuration = Duration(milliseconds: 950);
  static const Duration _liveUpdateDuration = Duration(milliseconds: 350);

  late final AnimationController _controller;
  bool _isInitialSweep = true;

  double _fromSteps = 0;
  double _toSteps = 0;
  double _fromMinutes = 0;
  double _toMinutes = 0;
  double _fromCalories = 0;
  double _toCalories = 0;
  double _fromStepProg = 0;
  double _toStepProg = 0;
  double _fromMinProg = 0;
  double _toMinProg = 0;
  double _fromCalProg = 0;
  double _toCalProg = 0;

  int _safeGoal(StepProgressCircle w) => w.goal > 0 ? w.goal : 6000;
  int _safeMinGoal(StepProgressCircle w) =>
      w.minutesGoal > 0 ? w.minutesGoal : 90;
  double _safeCalGoal(StepProgressCircle w) =>
      w.caloriesGoal > 0 ? w.caloriesGoal : 500.0;

  int _effectiveMinutes(StepProgressCircle w) =>
      w.activeMinutes ?? (w.steps / 100).round();

  double _ringFactor(double curvedT, int ringIndex) {
    if (!_isInitialSweep) return curvedT;
    switch (ringIndex) {
      case 0:
        return (curvedT / 0.85).clamp(0.0, 1.0);
      case 1:
        return ((curvedT - 0.08) / 0.85).clamp(0.0, 1.0);
      default:
        return ((curvedT - 0.16) / 0.84).clamp(0.0, 1.0);
    }
  }

  void _setTargetsFromWidget(StepProgressCircle w, {required bool resetFrom}) {
    final safeGoal = _safeGoal(w);
    final safeMinGoal = _safeMinGoal(w);
    final safeCalGoal = _safeCalGoal(w);
    final mins = _effectiveMinutes(w);

    final nextSteps = math.max(0, w.steps).toDouble();
    final nextMinutes = math.max(0, mins).toDouble();
    final nextCalories = w.caloriesBurned.isFinite && w.caloriesBurned > 0
        ? w.caloriesBurned
        : 0.0;
    final nextStepProg = (nextSteps / safeGoal).clamp(0.0, 1.0);
    final nextMinProg = (nextMinutes / safeMinGoal).clamp(0.0, 1.0);
    final nextCalProg = (nextCalories / safeCalGoal).clamp(0.0, 1.0);

    if (resetFrom) {
      _fromSteps = 0;
      _fromMinutes = 0;
      _fromCalories = 0;
      _fromStepProg = 0;
      _fromMinProg = 0;
      _fromCalProg = 0;
    } else {
      final curved = Curves.easeOutCubic.transform(_controller.value);
      final t1 = _ringFactor(curved, 0);
      final t2 = _ringFactor(curved, 1);
      final t3 = _ringFactor(curved, 2);
      _fromSteps = lerpDouble(_fromSteps, _toSteps, t1) ?? nextSteps;
      _fromMinutes = lerpDouble(_fromMinutes, _toMinutes, t2) ?? nextMinutes;
      _fromCalories = lerpDouble(_fromCalories, _toCalories, t3) ?? nextCalories;
      _fromStepProg =
          lerpDouble(_fromStepProg, _toStepProg, t1) ?? nextStepProg;
      _fromMinProg = lerpDouble(_fromMinProg, _toMinProg, t2) ?? nextMinProg;
      _fromCalProg = lerpDouble(_fromCalProg, _toCalProg, t3) ?? nextCalProg;
    }

    _toSteps = nextSteps;
    _toMinutes = nextMinutes;
    _toCalories = nextCalories;
    _toStepProg = nextStepProg;
    _toMinProg = nextMinProg;
    _toCalProg = nextCalProg;
  }

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: _initialDuration);
    _setTargetsFromWidget(widget, resetFrom: true);
    if (!widget.isLoading) {
      _controller.forward(from: 0);
    }
  }

  @override
  void didUpdateWidget(covariant StepProgressCircle oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.isLoading && !widget.isLoading) {
      _isInitialSweep = true;
      _setTargetsFromWidget(widget, resetFrom: true);
      _controller.duration = _initialDuration;
      _controller.forward(from: 0);
      return;
    }

    if (widget.isLoading) return;

    final safeGoal = _safeGoal(widget);
    final safeMinGoal = _safeMinGoal(widget);
    final safeCalGoal = _safeCalGoal(widget);
    final nextSteps = math.max(0, widget.steps).toDouble();
    final nextMinutes = math.max(0, _effectiveMinutes(widget)).toDouble();
    final nextCalories =
        widget.caloriesBurned.isFinite && widget.caloriesBurned > 0
        ? widget.caloriesBurned
        : 0.0;
    final nextStepProg = (nextSteps / safeGoal).clamp(0.0, 1.0);
    final nextMinProg = (nextMinutes / safeMinGoal).clamp(0.0, 1.0);
    final nextCalProg = (nextCalories / safeCalGoal).clamp(0.0, 1.0);

    final changed =
        nextSteps != _toSteps ||
        nextMinutes != _toMinutes ||
        (nextCalories - _toCalories).abs() > 0.05 ||
        (nextStepProg - _toStepProg).abs() > 0.0005 ||
        (nextMinProg - _toMinProg).abs() > 0.0005 ||
        (nextCalProg - _toCalProg).abs() > 0.0005;

    if (changed) {
      // Giữ nguyên giá trị đang hiển thị làm mốc bắt đầu mới → không bao giờ giật về 0.
      _setTargetsFromWidget(widget, resetFrom: false);
      _isInitialSweep = false;
      _controller.duration = _liveUpdateDuration;
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.isLoading) {
      return const _TodayCardSkeleton();
    }

    final safeGoal = _safeGoal(widget);
    final safeMinGoal = _safeMinGoal(widget);
    final safeCalGoal = _safeCalGoal(widget);

    final isDark = AppTheme.isDark(context);
    final secondaryText = AppTheme.secondaryTextColor(context);
    final showStatusHeader =
        widget.walkingStatus != null || widget.gpsStatus != null;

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
          onTap: widget.onTap,
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: AnimatedBuilder(
              animation: _controller,
              builder: (context, _) {
                final curved = Curves.easeOutCubic.transform(_controller.value);
                final t1 = _ringFactor(curved, 0);
                final t2 = _ringFactor(curved, 1);
                final t3 = _ringFactor(curved, 2);

                final shownSteps =
                    (lerpDouble(_fromSteps, _toSteps, t1) ?? _toSteps).round();
                final shownMinutes =
                    (lerpDouble(_fromMinutes, _toMinutes, t2) ?? _toMinutes)
                        .round();
                final shownCalories =
                    (lerpDouble(_fromCalories, _toCalories, t3) ?? _toCalories)
                        .round();
                final curStepProg =
                    lerpDouble(_fromStepProg, _toStepProg, t1) ?? _toStepProg;
                final curMinProg =
                    lerpDouble(_fromMinProg, _toMinProg, t2) ?? _toMinProg;
                final curCalProg =
                    lerpDouble(_fromCalProg, _toCalProg, t3) ?? _toCalProg;
                final stepPercent = (curStepProg * 100).round();

                final footerLeftText =
                    (widget.distanceText != null &&
                        widget.distanceText!.isNotEmpty)
                    ? 'Đạt $stepPercent% · ${widget.distanceText}'
                    : 'Đạt $stepPercent% mục tiêu bước';

                return Column(
                  children: [
                    if (showStatusHeader) ...[
                      Row(
                        children: [
                          Expanded(
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: LiveTrackingBadge(
                                walkingStatus:
                                    widget.walkingStatus ??
                                    WalkingStatus.unknown,
                                sensorStatus:
                                    widget.sensorStatus ??
                                    StepSensorStatus.active,
                                inVehicle: widget.inVehicle,
                                gpsStatus: widget.gpsStatus ?? GpsStatus.off,
                                compact: true,
                              ),
                            ),
                          ),
                          if (widget.gpsStatus != null) ...[
                            const SizedBox(width: 8),
                            GpsStatusChip(
                              status: widget.gpsStatus!,
                              gpsEnabled: widget.gpsEnabled,
                              compact: true,
                              onTap: widget.onToggleGps,
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 14),
                    ],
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
                                color: StepProgressCircle._stepsColor,
                                value: '$shownSteps',
                                unit: '/ $safeGoal bước',
                                isPrimary: true,
                              ),
                              const SizedBox(height: 12),
                              _ActivityStatRow(
                                label: 'Thời gian vận động',
                                icon: FontAwesomeIcons.stopwatch,
                                color: StepProgressCircle._minutesColor,
                                value: '$shownMinutes',
                                unit: '/ $safeMinGoal phút',
                              ),
                              const SizedBox(height: 12),
                              _ActivityStatRow(
                                label: 'Năng lượng tiêu hao',
                                icon: FontAwesomeIcons.fireFlameCurved,
                                color: StepProgressCircle._caloriesColor,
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
                              outerProgress: curStepProg,
                              middleProgress: curMinProg,
                              innerProgress: curCalProg,
                              outerColor: StepProgressCircle._stepsColor,
                              middleColor: StepProgressCircle._minutesColor,
                              innerColor: StepProgressCircle._caloriesColor,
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
                                color: StepProgressCircle._stepsColor,
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  footerLeftText,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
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
                        const SizedBox(width: 8),
                        Flexible(
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              const FaIcon(
                                FontAwesomeIcons.utensils,
                                size: 13,
                                color: Color(0xFFFB8C00),
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  'Ăn vào: ${widget.caloriesEaten.toInt()} kcal',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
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
