import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart' hide Threshold;
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../app/app_dependencies.dart';
import '../../../app/theme/app_theme.dart';
import '../../../core/utils/date_utils.dart';
import '../../../core/utils/units_utils.dart';
import '../../../core/utils/user_prefs.dart';
import '../../../shared/widgets/clean_controls.dart';
import '../../../shared/widgets/common_widgets.dart';
import '../../alerts/data/threshold.dart';
import '../../alerts/data/threshold_service.dart';
import '../data/health_record.dart';
import 'chart_axis_helper.dart';

/// UC03: biểu đồ xu hướng Ngày/Tuần/Tháng, đường ngưỡng kẻ ngang, điểm vượt ngưỡng tô đậm.
class ChartsScreen extends StatefulWidget {
  const ChartsScreen({super.key});

  @override
  State<ChartsScreen> createState() => _ChartsScreenState();
}

class _ChartsScreenState extends State<ChartsScreen> {
  HealthMetricType _type = HealthMetricType.bloodPressure;
  int _days = 7; // 1 = Ngày, 7 = Tuần, 30 = Tháng
  Threshold? _threshold;
  late Stream<List<HealthRecord>> _records;

  static const _red = Color(0xFFDC2626);
  static const _blue = Color(0xFF2563EB);
  static const _amber = Color(0xFFD97706);

  @override
  void initState() {
    super.initState();
    _loadMetric();
  }

  Future<void> _loadMetric() async {
    final deps = context.read<AppDependencies>();
    final type = _type;
    _records = deps.records.watchRecords(type: type);
    final t = await deps.thresholds.getThreshold(type);
    if (mounted && type == _type) setState(() => _threshold = t);
  }

  DateTime get _from =>
      startOfDay(DateTime.now()).subtract(Duration(days: _days - 1));

  @override
  Widget build(BuildContext context) {
    final deps = context.read<AppDependencies>();
    final prefs = deps.prefs;
    return ValueListenableBuilder(
      valueListenable: prefs.listenable,
      builder: (context, box, child) {
        return Column(
          children: [
            const SizedBox(height: 10),
            CleanFilterBar<HealthMetricType>(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              options: [
                for (final t in HealthMetricType.values)
                  CleanOption(value: t, label: t.label),
              ],
              selected: _type,
              onSelected: (t) {
                if (_type == t) return;
                setState(() {
                  _type = t;
                  _threshold = null;
                });
                _loadMetric();
              },
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
              child: CleanSegmentedControl<int>(
                options: const [
                  CleanOption(value: 1, label: 'Ngày'),
                  CleanOption(value: 7, label: 'Tuần'),
                  CleanOption(value: 30, label: 'Tháng'),
                ],
                selected: _days,
                onSelected: (d) => setState(() => _days = d),
              ),
            ),
            Expanded(
              child: StreamBuilder<List<HealthRecord>>(
                key: ValueKey(_type),
                stream: _records,
                builder: (context, snapshot) {
                  if (!snapshot.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  final from = _from;
                  final records = snapshot.data!
                      .takeWhile((r) => !r.measuredAt.isBefore(from))
                      .toList()
                      .reversed
                      .toList();
                  if (records.isEmpty) {
                    return const EmptyState(icon: Icons.show_chart_rounded);
                  }
                  return _buildChart(records, from, prefs);
                },
              ),
            ),
          ],
        );
      },
    );
  }

  /// Giá trị dùng để vẽ/so ngưỡng (huyết áp: tâm thu).
  double _main(HealthRecord r) => _type == HealthMetricType.bloodPressure
      ? (r.systolic ?? 0).toDouble()
      : (r.value ?? 0);

  bool _outOfRange(HealthRecord r, {bool diastolic = false}) {
    final t = _threshold;
    if (t == null || !t.enabled) return false;
    if (diastolic) {
      final d = (r.diastolic ?? 0).toDouble();
      return d > ThresholdService.diastolicMax ||
          d < ThresholdService.diastolicMin;
    }
    final v = _main(r);
    return v > t.max || v < t.min;
  }

  Widget _buildChart(
    List<HealthRecord> records,
    DateTime from,
    UserPrefs prefs,
  ) {
    final isDark = AppTheme.isDark(context);
    final isBp = _type == HealthMetricType.bloodPressure;
    // Chỉ đổi đơn vị ở phần vẽ. Cảnh báo vẫn so với ngưỡng gốc trong Hive.
    double display(double value) => switch (_type) {
      HealthMetricType.temperature => UnitsUtils.convertTemp(
        value,
        prefs.tempUnit,
      ),
      HealthMetricType.weight => UnitsUtils.convertWeight(
        value,
        prefs.weightUnit,
      ),
      _ => value,
    };
    double displayValue(HealthRecord r) => display(_main(r));
    final x0 = from.millisecondsSinceEpoch.toDouble();
    final xAxis = ChartAxisHelper.computeTimeXAxis(_days);
    double x(HealthRecord r) =>
        ((r.measuredAt.millisecondsSinceEpoch - x0) / 3600000.0).clamp(
          0.0,
          xAxis.maxX,
        );

    final primaryText = AppTheme.primaryTextColor(context);
    final secondaryText = AppTheme.secondaryTextColor(context);
    final borderColor = AppTheme.cardBorderColor(context);
    final linePrimary = AppTheme.primaryColor;

    LineChartBarData line(
      List<HealthRecord> rs,
      double Function(HealthRecord) y,
      bool Function(HealthRecord) bad,
      Color color,
    ) {
      return LineChartBarData(
        spots: rs.map((r) => FlSpot(x(r), y(r))).toList(),
        isCurved: false,
        color: color,
        barWidth: 2.5,
        dotData: FlDotData(
          show: true,
          getDotPainter: (spot, percent, bar, index) {
            final r = rs[index];
            final isBad = bad(r);
            return FlDotCirclePainter(
              radius: isBad ? 6 : 4,
              color: isBad ? _red : color,
              strokeWidth: 2,
              strokeColor: AppTheme.cardBg(context),
            );
          },
        ),
      );
    }

    final bars = <LineChartBarData>[
      line(
        records,
        displayValue,
        (r) => _outOfRange(r),
        isBp ? _red.withValues(alpha: 0.9) : linePrimary,
      ),
      if (isBp)
        line(
          records,
          (r) => (r.diastolic ?? 0).toDouble(),
          (r) => _outOfRange(r, diastolic: true),
          _blue,
        ),
    ];

    final lines = <HorizontalLine>[];
    final t = _threshold;
    if (t != null && t.enabled) {
      final highColor = isDark ? const Color(0xFFF87171) : _red;
      final lowColor = isDark ? const Color(0xFFFBBF24) : _amber;
      lines.add(
        HorizontalLine(
          y: display(t.max),
          color: highColor.withValues(alpha: 0.75),
          strokeWidth: 1.4,
          dashArray: const [5, 4],
          label: HorizontalLineLabel(
            show: true,
            alignment: Alignment.topRight,
            padding: const EdgeInsets.only(right: 4, bottom: 2),
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: highColor,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
            labelResolver: (_) =>
                'Cao ${ChartAxisHelper.formatNumber(display(t.max))}',
          ),
        ),
      );
      lines.add(
        HorizontalLine(
          y: display(t.min),
          color: lowColor.withValues(alpha: 0.8),
          strokeWidth: 1.4,
          dashArray: const [5, 4],
          label: HorizontalLineLabel(
            show: true,
            alignment: Alignment.bottomRight,
            padding: const EdgeInsets.only(right: 4, top: 2),
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: lowColor,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
            labelResolver: (_) =>
                'Thấp ${ChartAxisHelper.formatNumber(display(t.min))}',
          ),
        ),
      );
    }

    final allY = <double>[
      ...records.map(displayValue),
      if (isBp) ...records.map((r) => (r.diastolic ?? 0).toDouble()),
      if (t != null && t.enabled) ...[display(t.min), display(t.max)],
    ];
    final yAxis = ChartAxisHelper.computeNiceYAxis(allY, targetTicks: 5);

    final highest = records.reduce((a, b) => _main(a) >= _main(b) ? a : b);
    final lowest = records.reduce((a, b) => _main(a) <= _main(b) ? a : b);
    String fmt(HealthRecord r) => UnitsUtils.formatRecordDisplay(r, prefs);

    final axisLabelStyle = TextStyle(
      fontSize: 11.5,
      fontWeight: FontWeight.w500,
      color: secondaryText,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    final bottomPad = MediaQuery.paddingOf(context).bottom;
    return ListView(
      padding: EdgeInsets.fromLTRB(12, 10, 12, bottomPad + 88),
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(12, 18, 16, 14),
          decoration: BoxDecoration(
            color: AppTheme.cardBg(context),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: borderColor, width: 1),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height: 270,
                child: LineChart(
                  duration: const Duration(milliseconds: 500),
                  curve: Curves.easeOutCubic,
                  LineChartData(
                    minX: 0,
                    maxX: xAxis.maxX,
                    minY: yAxis.minY,
                    maxY: yAxis.maxY,
                    lineBarsData: bars,
                    extraLinesData: ExtraLinesData(horizontalLines: lines),
                    gridData: FlGridData(
                      show: true,
                      drawVerticalLine: false,
                      horizontalInterval: yAxis.interval,
                      getDrawingHorizontalLine: (_) => FlLine(
                        color: borderColor.withValues(
                          alpha: isDark ? 0.55 : 0.75,
                        ),
                        strokeWidth: 0.8,
                      ),
                    ),
                    borderData: FlBorderData(
                      show: true,
                      border: Border(
                        bottom: BorderSide(color: borderColor, width: 1),
                      ),
                    ),
                    titlesData: FlTitlesData(
                      topTitles: const AxisTitles(
                        sideTitles: SideTitles(showTitles: false),
                      ),
                      rightTitles: const AxisTitles(
                        sideTitles: SideTitles(showTitles: false),
                      ),
                      leftTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          reservedSize: 42,
                          interval: yAxis.interval,
                          getTitlesWidget: (value, meta) {
                            if (!ChartAxisHelper.shouldShowTick(
                              value: value,
                              min: yAxis.minY,
                              max: yAxis.maxY,
                              interval: yAxis.interval,
                            )) {
                              return const SizedBox.shrink();
                            }
                            return SideTitleWidget(
                              meta: meta,
                              space: 6,
                              child: Text(
                                ChartAxisHelper.formatNumber(value),
                                maxLines: 1,
                                softWrap: false,
                                style: axisLabelStyle,
                              ),
                            );
                          },
                        ),
                      ),
                      bottomTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          reservedSize: 28,
                          interval: xAxis.interval,
                          getTitlesWidget: (value, meta) {
                            if (!ChartAxisHelper.shouldShowTick(
                              value: value,
                              min: 0,
                              max: xAxis.maxX,
                              interval: xAxis.interval,
                            )) {
                              return const SizedBox.shrink();
                            }
                            final text = ChartAxisHelper.formatTimeLabel(
                              value: value,
                              from: from,
                              days: _days,
                              maxX: xAxis.maxX,
                            );
                            return SideTitleWidget(
                              meta: meta,
                              space: 6,
                              fitInside: SideTitleFitInsideData.fromTitleMeta(
                                meta,
                                distanceFromEdge: 4,
                              ),
                              child: Text(
                                text,
                                maxLines: 1,
                                softWrap: false,
                                style: axisLabelStyle,
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                    lineTouchData: LineTouchData(
                      touchTooltipData: LineTouchTooltipData(
                        getTooltipColor: (_) => isDark
                            ? const Color(0xFF262B36)
                            : const Color(0xFF111827),
                        tooltipBorderRadius: BorderRadius.circular(10),
                        getTooltipItems: (spots) => spots.map((s) {
                          final r = records[s.spotIndex];
                          return LineTooltipItem(
                            '${fmt(r)}\n${dateTimeFormat.format(r.measuredAt)}',
                            const TextStyle(
                              color: Colors.white,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 14,
                runSpacing: 6,
                children: [
                  if (isBp) ...[
                    _LegendItem(
                      color: _red,
                      label: 'Tâm thu',
                      textColor: secondaryText,
                    ),
                    _LegendItem(
                      color: _blue,
                      label: 'Tâm trương',
                      textColor: secondaryText,
                    ),
                  ] else
                    _LegendItem(
                      color: linePrimary,
                      label:
                          '${_type.label} (${UnitsUtils.metricUnitLabel(_type, prefs)})',
                      textColor: secondaryText,
                    ),
                  _LegendItem(
                    color: _red,
                    label: 'Vượt ngưỡng',
                    textColor: secondaryText,
                    largeDot: true,
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _ChartStatTile(
                label: 'Cao nhất',
                value: fmt(highest),
                primaryText: primaryText,
                secondaryText: secondaryText,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _ChartStatTile(
                label: 'Thấp nhất',
                value: fmt(lowest),
                primaryText: primaryText,
                secondaryText: secondaryText,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _ChartStatTile(
                label: 'Lần đo',
                value: '${records.length}',
                primaryText: primaryText,
                secondaryText: secondaryText,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _LegendItem extends StatelessWidget {
  const _LegendItem({
    required this.color,
    required this.label,
    required this.textColor,
    this.largeDot = false,
  });

  final Color color;
  final String label;
  final Color textColor;
  final bool largeDot;

  @override
  Widget build(BuildContext context) {
    final size = largeDot ? 9.0 : 7.0;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: size,
          height: size,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w500,
            color: textColor,
          ),
        ),
      ],
    );
  }
}

class _ChartStatTile extends StatelessWidget {
  const _ChartStatTile({
    required this.label,
    required this.value,
    required this.primaryText,
    required this.secondaryText,
  });

  final String label;
  final String value;
  final Color primaryText;
  final Color secondaryText;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      decoration: BoxDecoration(
        color: AppTheme.cardBg(context),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.cardBorderColor(context), width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: secondaryText,
            ),
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              maxLines: 1,
              style: TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w700,
                color: primaryText,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
