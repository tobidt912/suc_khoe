import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart' hide Threshold;
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../app/app_dependencies.dart';
import '../../../app/theme/app_theme.dart';
import '../../../core/utils/date_utils.dart';
import '../../../core/utils/units_utils.dart';
import '../../../core/utils/user_prefs.dart';
import '../../../shared/widgets/common_widgets.dart';
import '../../alerts/data/threshold.dart';
import '../../alerts/data/threshold_service.dart';
import '../data/health_record.dart';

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

  static const _red = Color(0xFFD32F2F);
  static const _teal = Color(0xFF00C853);
  static const _blue = Color(0xFF2979FF);

  @override
  void initState() {
    super.initState();
    _loadThreshold();
  }

  Future<void> _loadThreshold() async {
    final t = await context.read<AppDependencies>().thresholds.getThreshold(
      _type,
    );
    if (mounted) setState(() => _threshold = t);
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
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
              child: Row(
                children: HealthMetricType.values
                    .map(
                      (t) => Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(
                            t.label,
                            style: const TextStyle(fontSize: 16),
                          ),
                          selected: _type == t,
                          onSelected: (_) {
                            setState(() {
                              _type = t;
                              _threshold = null;
                            });
                            _loadThreshold();
                          },
                        ),
                      ),
                    )
                    .toList(),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: SegmentedButton<int>(
                segments: const [
                  ButtonSegment(value: 1, label: Text('Ngày')),
                  ButtonSegment(value: 7, label: Text('Tuần')),
                  ButtonSegment(value: 30, label: Text('Tháng')),
                ],
                selected: {_days},
                onSelectionChanged: (s) => setState(() => _days = s.first),
              ),
            ),
            Expanded(
              child: StreamBuilder<List<HealthRecord>>(
                stream: deps.records.watchRecords(type: _type),
                builder: (context, snapshot) {
                  if (!snapshot.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  final from = _from;
                  final records =
                      snapshot.data!
                          .where((r) => !r.measuredAt.isBefore(from))
                          .toList()
                        ..sort((a, b) => a.measuredAt.compareTo(b.measuredAt));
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
    final isBp = _type == HealthMetricType.bloodPressure;
    final x0 = from.millisecondsSinceEpoch.toDouble();
    double x(HealthRecord r) =>
        (r.measuredAt.millisecondsSinceEpoch - x0) / 3600000.0; // giờ
    final maxX = _days * 24.0;
    final secondaryText = AppTheme.secondaryTextColor(context);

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
        barWidth: 3,
        dotData: FlDotData(
          show: true,
          getDotPainter: (spot, percent, bar, index) {
            final r = rs[index];
            final isBad = bad(r);
            return FlDotCirclePainter(
              radius: isBad ? 7 : 4,
              color: isBad ? _red : color,
              strokeWidth: isBad ? 2 : 0,
              strokeColor: Colors.white,
            );
          },
        ),
      );
    }

    final bars = <LineChartBarData>[
      line(
        records,
        _main,
        (r) => _outOfRange(r),
        isBp ? _red.withValues(alpha: 0.85) : _teal,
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
      lines.add(
        HorizontalLine(
          y: t.max,
          color: _red,
          strokeWidth: 2,
          dashArray: [6, 4],
          label: HorizontalLineLabel(
            show: true,
            alignment: Alignment.topRight,
            labelResolver: (_) => 'Ngưỡng cao ${t.max}',
          ),
        ),
      );
      lines.add(
        HorizontalLine(
          y: t.min,
          color: Colors.orange,
          strokeWidth: 2,
          dashArray: [6, 4],
          label: HorizontalLineLabel(
            show: true,
            alignment: Alignment.bottomRight,
            labelResolver: (_) => 'Ngưỡng thấp ${t.min}',
          ),
        ),
      );
    }

    final allY = <double>[
      ...records.map(_main),
      if (isBp) ...records.map((r) => (r.diastolic ?? 0).toDouble()),
      if (t != null && t.enabled) ...[t.min, t.max],
    ];
    final minY = (allY.reduce(math.min) - 10)
        .floorToDouble()
        .clamp(0, double.infinity)
        .toDouble();
    final maxY = (allY.reduce(math.max) + 10).ceilToDouble();

    final highest = records.reduce((a, b) => _main(a) >= _main(b) ? a : b);
    final lowest = records.reduce((a, b) => _main(a) <= _main(b) ? a : b);
    String fmt(HealthRecord r) => UnitsUtils.formatRecordDisplay(r, prefs);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        SizedBox(
          height: 300,
          child: LineChart(
            duration: const Duration(milliseconds: 800),
            curve: Curves.easeOutCubic,
            LineChartData(
              minX: 0,
              maxX: maxX,
              minY: minY,
              maxY: maxY,
              lineBarsData: bars,
              extraLinesData: ExtraLinesData(horizontalLines: lines),
              gridData: const FlGridData(show: true),
              borderData: FlBorderData(
                show: true,
                border: Border.all(color: AppTheme.cardBorderColor(context)),
              ),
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
                    reservedSize: 32,
                    interval: _days == 1 ? 6 : (_days == 7 ? 24 : 24 * 7),
                    getTitlesWidget: (value, meta) {
                      final d = from.add(
                        Duration(minutes: (value * 60).round()),
                      );
                      final text = _days == 1
                          ? '${d.hour}h'
                          : shortDateFormat.format(d);
                      return SideTitleWidget(
                        meta: meta,
                        child: Text(text, style: const TextStyle(fontSize: 13)),
                      );
                    },
                  ),
                ),
              ),
              lineTouchData: LineTouchData(
                touchTooltipData: LineTouchTooltipData(
                  getTooltipItems: (spots) => spots.map((s) {
                    final r = records[s.spotIndex];
                    return LineTooltipItem(
                      '${fmt(r)}\n${dateTimeFormat.format(r.measuredAt)}',
                      const TextStyle(
                        color: Colors.white,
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
        if (isBp)
          Text(
            'Đường đỏ: tâm thu • Đường xanh: tâm trương • Chấm đỏ lớn: vượt ngưỡng',
            style: TextStyle(fontSize: 14, color: secondaryText),
          )
        else
          Text(
            'Chấm đỏ lớn: vượt ngưỡng. Chạm vào điểm để xem chi tiết.',
            style: TextStyle(fontSize: 14, color: secondaryText),
          ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Cao nhất: ${fmt(highest)}',
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Thấp nhất: ${fmt(lowest)}',
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Số lần đo: ${records.length}',
                  style: const TextStyle(fontSize: 16),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
