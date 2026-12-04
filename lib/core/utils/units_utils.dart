import '../../features/activity/tracking/activity_metrics.dart';
import '../../features/records/data/health_record.dart';
import 'user_prefs.dart';

/// Chuyển đổi đơn vị đo ở bước hiển thị (dữ liệu gốc trong Hive/Firestore luôn giữ kg, km, °C).
class UnitsUtils {
  static const double _kgToLb = 2.2046226218;
  static const double _kmToMi = 0.621371;

  static double convertWeight(double kg, String unit) =>
      unit == 'lb' ? kg * _kgToLb : kg;

  static String weightUnitLabel(String unit) => unit == 'lb' ? 'lb' : 'kg';

  static String formatWeightValue(double kg, String unit) =>
      convertWeight(kg, unit).toStringAsFixed(1);

  static String formatWeight(double kg, String unit) =>
      '${formatWeightValue(kg, unit)} ${weightUnitLabel(unit)}';

  static double convertTemp(double c, String unit) =>
      unit == 'F' ? (c * 9 / 5) + 32 : c;

  static String tempUnitLabel(String unit) => unit == 'F' ? '°F' : '°C';

  static String formatTempValue(double c, String unit) =>
      convertTemp(c, unit).toStringAsFixed(1);

  static String formatTemp(double c, String unit) =>
      '${formatTempValue(c, unit)} ${tempUnitLabel(unit)}';

  static double convertDistance(double km, String unit) =>
      unit == 'mi' ? km * _kmToMi : km;

  static String distanceUnitLabel(String unit) => unit == 'mi' ? 'dặm' : 'km';

  static String formatDistance(double km, String unit) =>
      '${convertDistance(km, unit).toStringAsFixed(2)} ${distanceUnitLabel(unit)}';

  /// Định dạng quãng đường thực (km) sang đơn vị hiển thị người dùng đã chọn (`km` hoặc `dặm`).
  static String formatDistanceKm(double km, UserPrefs prefs) {
    final safeKm = (km.isFinite && km > 0) ? km : 0.0;
    return formatDistance(safeKm, prefs.distanceUnit);
  }

  /// Ước tính quãng đường từ bước chân, ưu tiên sải chân hiệu chỉnh GPS (`prefs.calibratedStrideM`),
  /// sau đó tính từ chiều cao/giới tính (fallback 0.75 m/bước) theo đơn vị đã chọn.
  static String formatDistanceFromSteps(
    int steps,
    UserPrefs prefs, {
    double? heightCm,
  }) {
    final strideM = ActivityMetrics.effectiveStride(
      heightCm: heightCm,
      gender: prefs.gender,
      calibratedStrideM: prefs.calibratedStrideM,
    );
    final km = ActivityMetrics.distanceKmFromSteps(steps, strideM);
    return formatDistanceKm(km, prefs);
  }

  /// Trả về chuỗi số đo đã quy đổi (không kèm đơn vị) để dùng cho hiệu ứng đếm số trên thẻ chỉ số.
  static String metricValueString(HealthRecord record, UserPrefs prefs) {
    final t = record.type;
    if (t == HealthMetricType.bloodPressure) {
      return '${record.systolic ?? '-'}/${record.diastolic ?? '-'}';
    }
    final v = record.value;
    if (v == null) return '-';
    if (t == HealthMetricType.weight) {
      return formatWeightValue(v, prefs.weightUnit);
    }
    if (t == HealthMetricType.temperature) {
      return formatTempValue(v, prefs.tempUnit);
    }
    return v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);
  }

  /// Trả về nhãn đơn vị ứng với lựa chọn hiện tại trong [prefs].
  static String metricUnitLabel(HealthMetricType type, UserPrefs prefs) {
    if (type == HealthMetricType.weight) {
      return weightUnitLabel(prefs.weightUnit);
    }
    if (type == HealthMetricType.temperature) {
      return tempUnitLabel(prefs.tempUnit);
    }
    return type.unit;
  }

  /// Trả về chuỗi đầy đủ "giá trị + đơn vị" để hiển thị ở danh sách Lịch sử và hộp thoại.
  static String formatRecordDisplay(HealthRecord record, UserPrefs prefs) {
    return '${metricValueString(record, prefs)} ${metricUnitLabel(record.type, prefs)}';
  }

  /// Tính BMI luôn theo đơn vị gốc (kg và cm), không phụ thuộc vào đơn vị hiển thị lb/kg.
  static double? computeBmi({required double? weightKg, required double? heightCm}) {
    if (weightKg == null || weightKg <= 0 || heightCm == null || heightCm <= 0) {
      return null;
    }
    final m = heightCm / 100.0;
    return weightKg / (m * m);
  }

  static String bmiCategoryLabel(double bmi) {
    if (bmi < 18.5) return 'Thiếu cân';
    if (bmi < 25.0) return 'Bình thường';
    return 'Thừa cân';
  }

  static String formatBmiSummary({
    required double? weightKg,
    required double? heightCm,
  }) {
    if (heightCm == null || heightCm <= 0) {
      return 'Nhập chiều cao để xem BMI';
    }
    final bmi = computeBmi(weightKg: weightKg, heightCm: heightCm);
    if (bmi == null) return 'Nhập chiều cao để xem BMI';
    return 'BMI ${bmi.toStringAsFixed(1)} · ${bmiCategoryLabel(bmi)}';
  }
}
