import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:image_picker/image_picker.dart';

import '../../../app/app_dependencies.dart';
import '../../../app/theme/app_theme.dart';
import '../../../core/utils/validators.dart';
import '../../../shared/widgets/home_nav_button.dart';
import '../../records/data/health_record.dart';
import '../../records/domain/record_cubit.dart';
import '../data/device_ocr_service.dart';

/// UC02: chụp ảnh máy đo -> OCR -> HIỆN số cho người dùng xác nhận/sửa -> mới lưu.
class ScanDeviceScreen extends StatefulWidget {
  const ScanDeviceScreen({super.key});

  @override
  State<ScanDeviceScreen> createState() => _ScanDeviceScreenState();
}

class _ScanDeviceScreenState extends State<ScanDeviceScreen> {
  HealthMetricType _type = HealthMetricType.bloodPressure;
  XFile? _image;
  OcrResult? _result;
  bool _busy = false;
  bool _saving = false;
  String? _message;
  bool get _locked => _busy || _saving;
  final _systolic = TextEditingController();
  final _diastolic = TextEditingController();
  final _heartRate = TextEditingController();
  final _weight = TextEditingController();

  static bool get _supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  @override
  void dispose() {
    _systolic.dispose();
    _diastolic.dispose();
    _heartRate.dispose();
    _weight.dispose();
    super.dispose();
  }

  void _setReading(XFile? image, OcrResult? reading) {
    _image = image;
    _result = reading;
    _systolic.text = reading?.systolic?.toString() ?? '';
    _diastolic.text = reading?.diastolic?.toString() ?? '';
    _heartRate.text = reading?.heartRate?.toString() ?? '';
    _weight.text = reading?.weight?.toString() ?? '';
    _message = null;
  }

  Future<void> _scan(bool fromCamera) async {
    if (_locked) return;
    final ocr = context.read<AppDependencies>().ocr;
    FocusScope.of(context).unfocus();
    setState(() => _busy = true);
    XFile? image;
    try {
      image = await ocr.pickImage(fromCamera: fromCamera);
      if (!mounted || image == null) return;
      setState(() => _setReading(image, null));
      final result = await ocr.parseDevicePhoto(image, _type);
      if (!mounted) return;
      setState(() => _setReading(image, result));
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _setReading(image, const OcrResult(confidence: 0, rawText: ''));
        _message = 'Không thể quét ảnh. Hãy thử lại hoặc nhập tay.';
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String get _instruction {
    final reading = _result!;
    if (!reading.hasValue) {
      return 'Nhập số bên dưới hoặc chụp lại ảnh rõ hơn.';
    }
    if (_type == HealthMetricType.bloodPressure &&
        (reading.systolic == null || reading.diastolic == null)) {
      return 'Đã đọc được một phần. Hãy đối chiếu với ảnh và bổ sung số còn thiếu.';
    }
    return 'Hãy đối chiếu với ảnh và sửa số nếu cần trước khi lưu.';
  }

  String? get _error {
    if (_type == HealthMetricType.bloodPressure) {
      final pressureError = validateRecord(
        _type,
        systolic: int.tryParse(_systolic.text.trim()),
        diastolic: int.tryParse(_diastolic.text.trim()),
      );
      if (pressureError != null || _heartRate.text.trim().isEmpty) {
        return pressureError;
      }
      final pulse = int.tryParse(_heartRate.text.trim());
      if (pulse == null) return 'Nhịp tim phải là số nguyên';
      return validateRecord(
        HealthMetricType.heartRate,
        value: pulse.toDouble(),
      );
    }
    return validateRecord(
      _type,
      value: double.tryParse(_weight.text.trim().replaceAll(',', '.')),
    );
  }

  Future<void> _confirm() async {
    if (_locked || _result == null || _error != null) return;
    final cubit = context.read<RecordCubit>();
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final isBp = _type == HealthMetricType.bloodPressure;
    final systolic = isBp ? int.tryParse(_systolic.text.trim()) : null;
    final diastolic = isBp ? int.tryParse(_diastolic.text.trim()) : null;
    final pulse = isBp ? int.tryParse(_heartRate.text.trim()) : null;
    final weight = isBp
        ? null
        : double.tryParse(_weight.text.trim().replaceAll(',', '.'));
    final reading = _result!;
    final fromPhoto = isBp
        ? reading.systolic == systolic && reading.diastolic == diastolic
        : reading.weight == weight;
    setState(() => _saving = true);
    final result = await cubit.addRecord(
      type: _type,
      systolic: systolic,
      diastolic: diastolic,
      pulse: pulse,
      pulseSource: reading.heartRate == pulse ? 'ocr' : 'manual',
      value: weight,
      measuredAt: DateTime.now(),
      source: fromPhoto ? 'ocr' : 'manual',
    );
    if (!mounted) return;
    setState(() => _saving = false);
    messenger.showSnackBar(SnackBar(content: Text(result.message)));
    if (result.saved && ModalRoute.of(context)?.isCurrent == true) {
      navigator.pop();
    }
  }

  Widget _numberField(
    TextEditingController c,
    String label, {
    bool decimal = false,
  }) {
    return TextField(
      controller: c,
      enabled: !_locked,
      keyboardType: TextInputType.numberWithOptions(decimal: decimal),
      style: const TextStyle(fontSize: 32, fontWeight: FontWeight.bold),
      decoration: InputDecoration(labelText: label),
      onChanged: (_) => setState(() {}),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isBp = _type == HealthMetricType.bloodPressure;
    final error = _result == null ? null : _error;
    final isDark = AppTheme.isDark(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Quét thiết bị'),
        actions: const [HomeActionButton()],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (!_supported)
              Card(
                color: isDark
                    ? const Color(0xFF3E2C18)
                    : const Color(0xFFFFF3E0),
                child: const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text(
                    'Quét ảnh chỉ chạy trên điện thoại Android hoặc iOS. Hãy dùng "Nhập tay (dự phòng)".',
                    style: TextStyle(fontSize: 17),
                  ),
                ),
              ),
            Container(
              padding: const EdgeInsets.all(14),
              margin: const EdgeInsets.only(bottom: 14),
              decoration: BoxDecoration(
                color: isDark
                    ? const Color(0xFF16302B)
                    : const Color(0xFFE8F5E9),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: AppTheme.primaryColor.withValues(alpha: 0.35),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.center_focus_strong_rounded,
                    color: AppTheme.primaryColor,
                    size: 24,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      isBp
                          ? 'Chụp thẳng mặt máy đo, đủ sáng, để màn hình lấp đầy khung hình, tránh bóng phản chiếu.'
                          : 'Chụp thẳng vùng hiển thị số trên cân (hỗ trợ cả cân LED mặt kính trắng), tránh đèn rọi chói trực tiếp.',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.primaryTextColor(context),
                        height: 1.35,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Wrap(
              spacing: 8,
              children:
                  [HealthMetricType.bloodPressure, HealthMetricType.weight]
                      .map(
                        (t) => ChoiceChip(
                          label: Text(
                            t == HealthMetricType.bloodPressure
                                ? 'Máy huyết áp'
                                : 'Cân',
                            style: const TextStyle(fontSize: 17),
                          ),
                          selected: _type == t,
                          onSelected: _locked
                              ? null
                              : (_) {
                                  if (t == _type) return;
                                  setState(() {
                                    _type = t;
                                    _setReading(null, null);
                                  });
                                },
                        ),
                      )
                      .toList(),
            ),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: (_locked || !_supported) ? null : () => _scan(true),
              icon: const Icon(Icons.camera_alt_rounded),
              label: const Text('Chụp ảnh'),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: (_locked || !_supported) ? null : () => _scan(false),
              icon: const Icon(Icons.photo_library_rounded),
              label: const Text('Chọn từ thư viện'),
            ),
            if (_busy)
              Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  children: [
                    const CircularProgressIndicator(),
                    const SizedBox(height: 12),
                    Text(
                      'Đang nhận diện số trên ảnh...',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.secondaryTextColor(context),
                      ),
                    ),
                  ],
                ),
              ),
            if (_image != null) ...[
              const SizedBox(height: 16),
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.file(
                  File(_image!.path),
                  height: 220,
                  cacheWidth: 900,
                  fit: BoxFit.contain,
                  errorBuilder: (context, error, stack) =>
                      const Text('Không thể hiển thị ảnh.'),
                ),
              ),
            ],
            if (_message != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  _message!,
                  style: const TextStyle(
                    fontSize: 17,
                    color: Color(0xFFD32F2F),
                  ),
                ),
              ),
            if (_result != null && !_busy) ...[
              const SizedBox(height: 16),
              Text(_instruction, style: const TextStyle(fontSize: 17)),
              const SizedBox(height: 12),
              if (isBp) ...[
                _numberField(_systolic, 'Tâm thu (mmHg)'),
                const SizedBox(height: 12),
                _numberField(_diastolic, 'Tâm trương (mmHg)'),
                const SizedBox(height: 12),
                _numberField(_heartRate, 'Nhịp tim (bpm), nếu có'),
              ] else
                _numberField(_weight, 'Cân nặng (kg)', decimal: true),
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
              const SizedBox(height: 20),
              ElevatedButton(
                onPressed: error == null && !_locked ? _confirm : null,
                child: Text(_saving ? 'Đang lưu…' : 'Xác nhận & Lưu'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
