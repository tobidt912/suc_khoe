import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../app/theme/app_theme.dart';
import '../../../core/utils/date_utils.dart';
import '../../../core/utils/validators.dart';
import '../../../shared/widgets/home_nav_button.dart';
import '../../../shared/widgets/metric_card.dart';
import '../../../shared/widgets/smooth_page_route.dart';
import '../../scan/presentation/scan_device_screen.dart';
import '../data/health_record.dart';
import '../domain/record_cubit.dart';

/// UC02: nút chính là "Quét thiết bị" (chụp ảnh máy đo). Nhập tay chỉ là dự phòng.
class AddRecordScreen extends StatefulWidget {
  const AddRecordScreen({super.key, this.initialType});

  final HealthMetricType? initialType;

  @override
  State<AddRecordScreen> createState() => _AddRecordScreenState();
}

class _AddRecordScreenState extends State<AddRecordScreen> {
  late HealthMetricType _type =
      widget.initialType ?? HealthMetricType.bloodPressure;
  final _systolic = TextEditingController();
  final _diastolic = TextEditingController();
  final _value = TextEditingController();
  final _note = TextEditingController();
  DateTime _measuredAt = DateTime.now();
  late bool _showManual = widget.initialType != null;
  bool _touched = false;
  bool _saving = false;

  @override
  void dispose() {
    _systolic.dispose();
    _diastolic.dispose();
    _value.dispose();
    _note.dispose();
    super.dispose();
  }

  double? _parseValue() =>
      double.tryParse(_value.text.trim().replaceAll(',', '.'));

  String? get _error {
    if (_type == HealthMetricType.bloodPressure) {
      final s = int.tryParse(_systolic.text.trim());
      final d = int.tryParse(_diastolic.text.trim());
      if (_systolic.text.trim().isNotEmpty && s == null) {
        return 'Tâm thu phải là số nguyên';
      }
      if (_diastolic.text.trim().isNotEmpty && d == null) {
        return 'Tâm trương phải là số nguyên';
      }
      return validateRecord(_type, systolic: s, diastolic: d);
    }
    if (_value.text.trim().isNotEmpty && _parseValue() == null) {
      return 'Giá trị phải là số';
    }
    return validateRecord(_type, value: _parseValue());
  }

  Future<void> _pickDateTime() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _measuredAt,
      firstDate: DateTime(2000),
      lastDate: DateTime.now(),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_measuredAt),
    );
    if (time == null || !mounted) return;
    final picked = DateTime(
      date.year,
      date.month,
      date.day,
      time.hour,
      time.minute,
    );
    setState(
      () => _measuredAt = picked.isAfter(DateTime.now())
          ? DateTime.now()
          : picked,
    );
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _touched = true);
    if (_error != null) return;
    setState(() => _saving = true);
    final cubit = context.read<RecordCubit>();
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final result = await cubit.addRecord(
      type: _type,
      systolic: int.tryParse(_systolic.text.trim()),
      diastolic: int.tryParse(_diastolic.text.trim()),
      value: _parseValue(),
      measuredAt: _measuredAt,
      note: _note.text,
      source: 'manual',
    );
    if (!mounted) return;
    setState(() => _saving = false);
    messenger.showSnackBar(SnackBar(content: Text(result.message)));
    if (result.saved && ModalRoute.of(context)?.isCurrent == true) {
      navigator.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isBp = _type == HealthMetricType.bloodPressure;
    final error = _touched || _hasInput ? _error : null;
    final secondaryText = AppTheme.secondaryTextColor(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Ghi chỉ số'),
        actions: const [HomeActionButton()],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                minimumSize: const Size(double.infinity, 72),
              ),
              onPressed: _saving
                  ? null
                  : () => Navigator.of(context)
                        .push(buildSmoothRoute<void>(const ScanDeviceScreen())),
              icon: const FaIcon(FontAwesomeIcons.camera, size: 26),
              label: const Text(
                'Quét thiết bị',
                style: TextStyle(fontSize: 22),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Chụp ảnh máy đo huyết áp hoặc cân, app tự đọc số cho bạn xác nhận.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 16, color: secondaryText),
            ),
            const SizedBox(height: 24),
            OutlinedButton(
              onPressed: () => setState(() => _showManual = !_showManual),
              child: Text(_showManual ? 'Ẩn nhập tay' : 'Nhập tay (dự phòng)'),
            ),
            if (_showManual) ...[
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: HealthMetricType.values
                    .map(
                      (t) => ChoiceChip(
                        avatar: FaIcon(
                          MetricCard.faIconFor(t),
                          size: 15,
                          color: _type == t
                              ? AppTheme.primaryColor
                              : MetricCard.colorFor(t),
                        ),
                        label: Text(
                          t.label,
                          style: const TextStyle(fontSize: 16),
                        ),
                        selected: _type == t,
                        onSelected: _saving
                            ? null
                            : (_) => setState(() {
                                if (t == _type) return;
                                _type = t;
                                _value.clear();
                                _systolic.clear();
                                _diastolic.clear();
                                _touched = false;
                              }),
                      ),
                    )
                    .toList(),
              ),
              const SizedBox(height: 16),
              if (isBp) ...[
                TextField(
                  controller: _systolic,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Tâm thu (mmHg)',
                  ),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _diastolic,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Tâm trương (mmHg)',
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ] else
                TextField(
                  controller: _value,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: '${_type.label} (${_type.unit})',
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    error,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFFD32F2F),
                    ),
                  ),
                ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _saving ? null : _pickDateTime,
                icon: const Icon(Icons.schedule_rounded),
                label: Text('Đo lúc: ${dateTimeFormat.format(_measuredAt)}'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _note,
                decoration: const InputDecoration(
                  labelText: 'Ghi chú (không bắt buộc)',
                ),
              ),
              const SizedBox(height: 20),
              ElevatedButton(
                onPressed: (_saving || _error != null) ? null : _save,
                child: _saving
                    ? const SizedBox(
                        width: 24,
                        height: 24,
                        child: CircularProgressIndicator(
                          strokeWidth: 3,
                          color: Colors.white,
                        ),
                      )
                    : const Text('Lưu'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  bool get _hasInput =>
      _systolic.text.isNotEmpty ||
      _diastolic.text.isNotEmpty ||
      _value.text.isNotEmpty;
}
