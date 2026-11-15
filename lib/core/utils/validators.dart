import '../../features/records/data/health_record.dart';

/// Kiểm tra giá trị đo trước khi lưu. Trả về thông báo lỗi tiếng Việt, hoặc null nếu hợp lệ.
String? validateRecord(
  HealthMetricType type, {
  int? systolic,
  int? diastolic,
  double? value,
}) {
  switch (type) {
    case HealthMetricType.bloodPressure:
      if (systolic == null || diastolic == null) {
        return 'Vui lòng nhập đủ huyết áp tâm thu và tâm trương';
      }
      if (systolic < 50 || systolic > 250) {
        return 'Tâm thu phải từ 50 đến 250 mmHg';
      }
      if (diastolic < 30 || diastolic > 180) {
        return 'Tâm trương phải từ 30 đến 180 mmHg';
      }
      if (systolic <= diastolic) {
        return 'Tâm thu phải lớn hơn tâm trương';
      }
      return null;
    case HealthMetricType.heartRate:
      return _range(value, 30, 220, 'Nhịp tim', 'bpm');
    case HealthMetricType.bloodGlucose:
      return _range(value, 20, 600, 'Đường huyết', 'mg/dL');
    case HealthMetricType.temperature:
      return _range(value, 30, 45, 'Nhiệt độ', '°C');
    case HealthMetricType.weight:
      return _range(value, 1, 300, 'Cân nặng', 'kg');
  }
}

String? _range(double? v, double min, double max, String name, String unit) {
  if (v == null) return 'Vui lòng nhập $name';
  if (v.isNaN || v < min || v > max) {
    return '$name phải từ ${_fmt(min)} đến ${_fmt(max)} $unit';
  }
  return null;
}

String _fmt(double v) =>
    v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();
