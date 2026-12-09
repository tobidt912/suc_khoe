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
  String? _message;
  final _systolic = TextEditingController();
  final _diastolic = TextEditingController();
  final _heartRate = TextEditingController();
  final _weight = TextEditingController();

  static bool get _supported =>
      !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  @override
  void dispose() {
    _systolic.dispose();
    _diastolic.dispose();
    _heartRate.dispose();
    _weight.dispose();
    super.dispose();
  }

  Future<void> _scan(bool fromCamera) async {
    final ocr = context.read<AppDependencies>().ocr;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final image = await ocr.pickImage(fromCamera: fromCamera);
      if (image == null) {
        setState(() => _busy = false);
        return;
      }
      final result = await ocr.parseDevicePhoto(image, _type);
      if (!mounted) return;
      setState(() {
        _image = image;
        _result = result;
        _systolic.text = result.systolic?.toString() ?? '';
        _diastolic.text = result.diastolic?.toString() ?? '';
        _heartRate.text = result.heartRate?.toString() ?? '';
        _weight.text = result.weight?.toString() ?? '';
        _message = result.hasValue
            ? null
            : 'Không đọc được số trên ảnh. Hãy tự nhập số bên dưới hoặc chụp lại rõ hơn.';
        _busy = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _message = 'Không thể quét ảnh. Hãy thử lại hoặc nhập tay.';
      });
    }
  }

  String? get _error {
    if (_type == HealthMetricType.bloodPressure) {
      return validateRecord(
        _type,
        systolic: int.tryParse(_systolic.text.trim()),
        diastolic: int.tryParse(_diastolic.text.trim()),
      );
    }
    return validateRecord(
      _type,
      value: double.tryParse(_weight.text.trim().replaceAll(',', '.')),
    );
  }

  Future<void> _confirm() async {
    final cubit = context.read<RecordCubit>();
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    // Nếu OCR không đọc được gì và người dùng tự gõ số thì ghi nhận là nhập tay (không gán nhãn OCR sai).
    final source = (_result?.hasValue ?? false) ? 'ocr' : 'manual';
    final isBp = _type == HealthMetricType.bloodPressure;
    final now = DateTime.now();

    await cubit.addRecord(
      type: _type,
      systolic: isBp ? int.tryParse(_systolic.text.trim()) : null,
      diastolic: isBp ? int.tryParse(_diastolic.text.trim()) : null,
      value: isBp
          ? null
          : double.tryParse(_weight.text.trim().replaceAll(',', '.')),
      measuredAt: now,
      source: source,
    );
    if (!mounted) return;
    var state = cubit.state;
    if (state is RecordError) {
      messenger.showSnackBar(SnackBar(content: Text(state.message)));
      return;
    }
    // Nhịp tim đọc kèm từ máy huyết áp: lưu thành bản ghi riêng nếu hợp lệ.
    final pulse = int.tryParse(_heartRate.text.trim());
    if (isBp &&
        pulse != null &&
        validateRecord(HealthMetricType.heartRate, value: pulse.toDouble()) ==
            null) {
      await cubit.addRecord(
        type: HealthMetricType.heartRate,
        value: pulse.toDouble(),
        measuredAt: now,
        source: source,
      );
      if (!mounted) return;
      state = cubit.state;
    }
    messenger.showSnackBar(const SnackBar(content: Text('Đã lưu chỉ số')));
    navigator.pop();
  }

  Widget _numberField(
    TextEditingController c,
    String label, {
    bool decimal = false,
  }) {
    return TextField(
      controller: c,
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
                          onSelected: (_) => setState(() {
                            _type = t;
                            _image = null;
                            _result = null;
                            _message = null;
                          }),
                        ),
                      )
                      .toList(),
            ),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: (_busy || !_supported) ? null : () => _scan(true),
              icon: const Icon(Icons.camera_alt_rounded),
              label: const Text('Chụp ảnh'),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: (_busy || !_supported) ? null : () => _scan(false),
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
                  fit: BoxFit.cover,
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
            if (_result != null) ...[
              const SizedBox(height: 16),
              Text(
                _result!.hasValue
                    ? 'Số đọc được (độ tin cậy ${(_result!.confidence * 100).round()}%). Hãy kiểm tra, sửa nếu sai rồi bấm xác nhận:'
                    : 'Nhập số thủ công bên dưới rồi bấm xác nhận:',
                style: const TextStyle(fontSize: 17),
              ),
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
                onPressed: error == null ? _confirm : null,
                child: const Text('Xác nhận & Lưu'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
