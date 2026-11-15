import 'package:hive/hive.dart';

import '../../auth/data/auth_service.dart';
import '../../records/data/health_record.dart';
import 'threshold.dart';

/// Vùng cảnh báo sớm (nằm trong ngưỡng an toàn, sát ngưỡng trên/dưới ~10%).
class EarlyWarningRange {
  const EarlyWarningRange({
    required this.lowWarningAt,
    required this.highWarningAt,
  });

  final double? lowWarningAt;
  final double? highWarningAt;
}

class ThresholdService {
  ThresholdService({required Box<Threshold> box, required AuthService auth})
    : _box = box,
      _auth = auth;

  final Box<Threshold> _box;
  final AuthService _auth;

  /// Ngưỡng tâm trương mặc định (cố định, Threshold chỉ có 1 cặp min/max cho huyết áp = tâm thu).
  static const double diastolicMin = 60;
  static const double diastolicMax = 90;

  static double _round1(double v) => (v * 10).roundToDouble() / 10.0;

  /// Tính vùng cảnh báo sớm 10% sát ngưỡng cho từng loại chỉ số.
  /// Ngưỡng gốc [min]..[max] giữ nguyên; cảnh báo sớm chỉ kích hoạt khi giá trị nằm trong [[min], [max]].
  static EarlyWarningRange earlyWarningRange(
    HealthMetricType type, {
    required double min,
    required double max,
  }) {
    if (type == HealthMetricType.weight || max <= min) {
      return const EarlyWarningRange(lowWarningAt: null, highWarningAt: null);
    }

    final span = max - min;
    late double low;
    late double high;

    switch (type) {
      case HealthMetricType.temperature:
        // Thang nhiệt độ cơ thể hẹp (36.0–37.5°C): dùng biên theo độ rộng vùng an toàn.
        low = _round1(min + span * 0.15);
        high = _round1(max - span * 0.25);
      case HealthMetricType.bloodPressure:
        low = _round1(min + span * 0.10);
        high = _round1(max * 0.9);
      case HealthMetricType.heartRate:
      case HealthMetricType.bloodGlucose:
        low = _round1(min * 1.1);
        high = _round1(max * 0.9);
      case HealthMetricType.weight:
        return const EarlyWarningRange(lowWarningAt: null, highWarningAt: null);
    }

    if (high <= min || high > max) {
      high = _round1(max - span * 0.10);
    }
    if (low >= max || low < min) {
      low = _round1(min + span * 0.10);
    }
    if (low >= high) {
      low = _round1(min + span * 0.10);
      high = _round1(max - span * 0.10);
      if (low >= high) {
        return const EarlyWarningRange(lowWarningAt: null, highWarningAt: null);
      }
    }
    return EarlyWarningRange(lowWarningAt: low, highWarningAt: high);
  }

  String get _uid => _auth.currentUserId ?? '';

  Map<HealthMetricType, Threshold> defaultThresholds(String userId) {
    Threshold make(
      HealthMetricType t,
      double min,
      double max, {
      bool enabled = true,
    }) => Threshold(
      id: Threshold.buildId(userId, t),
      userId: userId,
      type: t,
      min: min,
      max: max,
      enabled: enabled,
    );
    return {
      HealthMetricType.bloodPressure: make(
        HealthMetricType.bloodPressure,
        90,
        140,
      ),
      HealthMetricType.heartRate: make(HealthMetricType.heartRate, 60, 100),
      HealthMetricType.bloodGlucose: make(
        HealthMetricType.bloodGlucose,
        70,
        180,
      ),
      HealthMetricType.temperature: make(
        HealthMetricType.temperature,
        36.0,
        37.5,
      ),
      HealthMetricType.weight: make(
        HealthMetricType.weight,
        0,
        0,
        enabled: false,
      ),
    };
  }

  Future<Threshold?> getThreshold(HealthMetricType type) async {
    final uid = _uid;
    if (uid.isEmpty) return null;
    final existing = _box.get(Threshold.buildId(uid, type));
    if (existing != null) return existing;
    // Lần đầu dùng: lưu sẵn ngưỡng mặc định.
    final def = defaultThresholds(uid)[type]!;
    await _box.put(def.id, def);
    return def;
  }

  Future<void> saveThreshold(Threshold t) async {
    await _box.put(t.id, t);
  }

  Future<List<Threshold>> getAllThresholds() async {
    final result = <Threshold>[];
    for (final type in HealthMetricType.values) {
      final t = await getThreshold(type);
      if (t != null) result.add(t);
    }
    return result;
  }
}
