import 'package:flutter/material.dart' hide Threshold;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../app/app_dependencies.dart';
import '../../../app/theme/app_theme.dart';
import '../../../shared/widgets/home_nav_button.dart';
import '../../../shared/widgets/metric_card.dart';
import '../../alerts/data/threshold.dart';
import '../../alerts/data/threshold_service.dart';
import '../../records/data/health_record.dart';

/// Màn hình cấu hình Ngưỡng cảnh báo riêng biệt (tách khỏi màn Cài đặt chính).
class ThresholdsScreen extends StatefulWidget {
  const ThresholdsScreen({super.key});

  @override
  State<ThresholdsScreen> createState() => _ThresholdsScreenState();
}

class _ThresholdsScreenState extends State<ThresholdsScreen> {
  List<Threshold>? _thresholds;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final deps = context.read<AppDependencies>();
    final list = await deps.thresholds.getAllThresholds();
    if (!mounted) return;
    setState(() => _thresholds = list);
  }

  @override
  Widget build(BuildContext context) {
    final deps = context.read<AppDependencies>();
    final thresholds = _thresholds;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Ngưỡng cảnh báo'),
        actions: const [HomeActionButton()],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppTheme.subtleSurfaceColor(context),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(
                children: [
                  const FaIcon(
                    FontAwesomeIcons.circleInfo,
                    color: Color(0xFF00C853),
                    size: 20,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Vượt ngưỡng sẽ tạo cảnh báo ở tab Cảnh báo. Cân nặng không tạo cảnh báo.',
                      style: TextStyle(
                        fontSize: 16,
                        color: AppTheme.primaryTextColor(context),
                        height: 1.35,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            if (thresholds == null)
              const Padding(
                padding: EdgeInsets.all(32),
                child: Center(child: CircularProgressIndicator()),
              )
            else
              ...thresholds.map(
                (t) => _ThresholdCard(
                  key: ValueKey(t.id),
                  threshold: t,
                  onSave: (nt) async {
                    await deps.thresholds.saveThreshold(nt);
                    await _load();
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ThresholdCard extends StatefulWidget {
  const _ThresholdCard({
    super.key,
    required this.threshold,
    required this.onSave,
  });

  final Threshold threshold;
  final Future<void> Function(Threshold) onSave;

  @override
  State<_ThresholdCard> createState() => _ThresholdCardState();
}

class _ThresholdCardState extends State<_ThresholdCard> {
  late final TextEditingController _min;
  late final TextEditingController _max;
  late final TextEditingController _disabledPlaceholder;
  late bool _enabled;
  String? _error;

  @override
  void initState() {
    super.initState();
    _enabled = widget.threshold.enabled;
    _min = TextEditingController(
      text: widget.threshold.min == 0 && !widget.threshold.enabled
          ? ''
          : _fmt(widget.threshold.min),
    );
    _max = TextEditingController(
      text: widget.threshold.max == 0 && !widget.threshold.enabled
          ? ''
          : _fmt(widget.threshold.max),
    );
    _disabledPlaceholder = TextEditingController(text: '—');
  }

  @override
  void dispose() {
    _min.dispose();
    _max.dispose();
    _disabledPlaceholder.dispose();
    super.dispose();
  }

  String _fmt(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

  Future<void> _save() async {
    final min = double.tryParse(_min.text.trim().replaceAll(',', '.'));
    final max = double.tryParse(_max.text.trim().replaceAll(',', '.'));
    if (min == null || max == null) {
      setState(() => _error = 'Vui lòng nhập số hợp lệ');
      return;
    }
    if (min >= max) {
      setState(() => _error = 'Ngưỡng thấp phải nhỏ hơn ngưỡng cao');
      return;
    }
    setState(() => _error = null);
    final messenger = ScaffoldMessenger.of(context);
    await widget.onSave(
      widget.threshold.copyWith(min: min, max: max, enabled: _enabled),
    );
    messenger.showSnackBar(const SnackBar(content: Text('Đã lưu ngưỡng')));
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.threshold.type;
    final isBp = t == HealthMetricType.bloodPressure;
    final isWeight = t == HealthMetricType.weight;
    final secondaryColor = AppTheme.secondaryTextColor(context);
    final accent = MetricCard.colorFor(t);
    final isDark = AppTheme.isDark(context);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: isDark ? 0.20 : 0.14),
                    shape: BoxShape.circle,
                  ),
                  child: Center(
                    child: FaIcon(
                      MetricCard.faIconFor(t),
                      color: accent,
                      size: 19,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    isBp ? 'Huyết áp (tâm thu)' : t.label,
                    style: TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.primaryTextColor(context),
                    ),
                  ),
                ),
                Switch(
                  value: _enabled,
                  activeThumbColor: const Color(0xFF00C853),
                  onChanged: isWeight
                      ? null
                      : (v) async {
                          setState(() {
                            _enabled = v;
                            _error = null;
                          });
                          if (!v) {
                            await widget.onSave(
                              widget.threshold.copyWith(enabled: false),
                            );
                          }
                        },
                ),
              ],
            ),
            if (isBp)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  'Tâm trương dùng ngưỡng cố định ${ThresholdService.diastolicMin.toStringAsFixed(0)}–${ThresholdService.diastolicMax.toStringAsFixed(0)} mmHg.',
                  style: TextStyle(fontSize: 14, color: secondaryColor),
                ),
              ),
            if (isWeight)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  'Cân nặng chỉ dùng để tính BMI, không tạo cảnh báo.',
                  style: TextStyle(fontSize: 14, color: secondaryColor),
                ),
              ),
            const SizedBox(height: 10),
            Opacity(
              opacity: _enabled ? 1.0 : 0.5,
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _enabled ? _min : _disabledPlaceholder,
                      enabled: _enabled,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: 'Thấp nhất (${t.unit})',
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _enabled ? _max : _disabledPlaceholder,
                      enabled: _enabled,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: 'Cao nhất (${t.unit})',
                      ),
                    ),
                  ),
                ],
              ),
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
            const SizedBox(height: 12),
            Opacity(
              opacity: _enabled ? 1.0 : 0.45,
              child: OutlinedButton(
                onPressed: _enabled ? _save : null,
                child: const Text('Lưu ngưỡng'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
