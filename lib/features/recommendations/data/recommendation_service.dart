import 'package:hive/hive.dart';

import '../../activity/data/daily_activity.dart';
import '../../activity/data/step_service.dart';
import '../../alerts/data/threshold.dart';
import '../../alerts/data/threshold_service.dart';
import '../../auth/data/auth_service.dart';
import '../../records/data/health_record.dart';
import '../../records/data/record_repository.dart';
import 'recommendation.dart';

/// UC08 — engine đề xuất THEO LUẬT chạy local, không gọi API ngoài.
/// Đề xuất là gợi ý sức khỏe chung, KHÔNG phải chẩn đoán.
class RecommendationService {
  RecommendationService({
    required Box<Recommendation> box,
    required Box<dynamic> meta,
    required AuthService auth,
    required RecordRepository records,
    required StepService steps,
    ThresholdService? thresholds,
  }) : _box = box,
       _meta = meta,
       _auth = auth,
       _records = records,
       _steps = steps,
       _thresholds = thresholds;

  final Box<Recommendation> _box;
  final Box<dynamic> _meta;
  final AuthService _auth;
  final RecordRepository _records;
  final StepService _steps;
  final ThresholdService? _thresholds;

  static const String heightKey = 'heightCm';

  double? get heightCm => (_meta.get(heightKey) as num?)?.toDouble();

  Future<void> setHeightCm(double? cm) async {
    if (cm == null) {
      await _meta.delete(heightKey);
    } else {
      await _meta.put(heightKey, cm);
    }
  }

  String _num(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

  Future<(double min, double max, bool enabled)> _boundsFor(
    HealthMetricType type,
    double defaultMin,
    double defaultMax,
  ) async {
    final Threshold? t = await _thresholds?.getThreshold(type);
    if (t == null) return (defaultMin, defaultMax, true);
    return (t.min, t.max, t.enabled);
  }

  Future<List<Recommendation>> generateRecommendations(String userId) async {
    final now = DateTime.now();
    final dayKey = DailyActivity.dateKey(now);
    final out = <Recommendation>[];

    void add(String key, String type, String title, String message) {
      final id = '${userId}_${key}_$dayKey';
      final old = _box.get(id);
      out.add(
        Recommendation(
          id: id,
          userId: userId,
          type: type,
          title: title,
          message: '$message\n(Gợi ý sức khỏe chung, không phải chẩn đoán.)',
          createdAt: old?.createdAt ?? now,
          isRead: old?.isRead ?? false,
        ),
      );
    }

    Future<HealthRecord?> latest(HealthMetricType t) async {
      final list = await _records.getRecords(type: t);
      return list.isEmpty ? null : list.first;
    }

    // Huyết áp
    final bp = await latest(HealthMetricType.bloodPressure);
    if (bp?.systolic != null && bp?.diastolic != null) {
      final s = bp!.systolic!;
      final d = bp.diastolic!;
      final (sysMin, sysMax, bpEnabled) = await _boundsFor(
        HealthMetricType.bloodPressure,
        90,
        140,
      );
      const diaMin = ThresholdService.diastolicMin;
      const diaMax = ThresholdService.diastolicMax;
      final sysEarly = ThresholdService.earlyWarningRange(
        HealthMetricType.bloodPressure,
        min: sysMin,
        max: sysMax,
      );
      final diaEarly = ThresholdService.earlyWarningRange(
        HealthMetricType.bloodPressure,
        min: diaMin,
        max: diaMax,
      );

      if (s >= 180 || d >= 120) {
        add(
          'bp_crisis',
          'warning',
          'Huyết áp rất cao',
          'Huyết áp gần nhất $s/$d mmHg rất cao. Hãy nghỉ ngơi, đo lại sau vài phút; nếu vẫn cao hoặc có đau đầu, đau ngực, khó thở, hãy đi khám ngay.',
        );
      } else if (s > sysMax || d > diaMax) {
        add(
          'bp_high',
          'diet',
          'Giảm muối, bớt đồ mặn',
          'Huyết áp gần nhất $s/$d mmHg cao hơn ngưỡng. Nên giảm muối, hạn chế đồ mặn/đồ chế biến sẵn, ăn nhiều rau xanh và trái cây, hạn chế rượu bia.',
        );
      } else if (s < sysMin || d < diaMin) {
        add(
          'bp_low',
          'warning',
          'Huyết áp thấp',
          'Huyết áp gần nhất $s/$d mmHg thấp hơn ngưỡng. Nên uống đủ nước, đứng dậy từ từ; nếu chóng mặt hoặc ngất, hãy đi khám.',
        );
      } else if (bpEnabled &&
          ((sysEarly.highWarningAt != null && s >= sysEarly.highWarningAt!) ||
              (diaEarly.highWarningAt != null &&
                  d >= diaEarly.highWarningAt!))) {
        add(
          'bp_early_high',
          'diet',
          'Huyết áp gần ngưỡng trên',
          'Huyết áp $s/$d mmHg đang gần ngưỡng trên (${_num(sysMax)}/${_num(diaMax)}). Hạn chế mặn, nghỉ ngơi thư giãn và theo dõi thêm vài ngày.',
        );
      } else if (bpEnabled &&
          ((sysEarly.lowWarningAt != null && s <= sysEarly.lowWarningAt!) ||
              (diaEarly.lowWarningAt != null && d <= diaEarly.lowWarningAt!))) {
        add(
          'bp_early_low',
          'general',
          'Huyết áp gần ngưỡng dưới',
          'Huyết áp $s/$d mmHg đang gần ngưỡng dưới (${_num(sysMin)}/${_num(diaMin)}). Nên uống đủ nước, đứng dậy từ từ và theo dõi thêm.',
        );
      }
    }

    // Đường huyết
    final glu = await latest(HealthMetricType.bloodGlucose);
    if (glu?.value != null) {
      final v = glu!.value!;
      final (gluMin, gluMax, gluEnabled) = await _boundsFor(
        HealthMetricType.bloodGlucose,
        70,
        180,
      );
      final gluEarly = ThresholdService.earlyWarningRange(
        HealthMetricType.bloodGlucose,
        min: gluMin,
        max: gluMax,
      );
      if (v >= 300) {
        add(
          'glu_crisis',
          'warning',
          'Đường huyết rất cao',
          'Đường huyết gần nhất ${_num(v)} mg/dL rất cao. Nên liên hệ cơ sở y tế sớm.',
        );
      } else if (v > gluMax) {
        add(
          'glu_high',
          'diet',
          'Giảm đường và tinh bột nhanh',
          'Đường huyết gần nhất ${_num(v)} mg/dL cao hơn ngưỡng. Nên hạn chế nước ngọt, bánh kẹo, bớt cơm trắng/bún/phở, ưu tiên rau và đạm nạc.',
        );
      } else if (v < gluMin) {
        add(
          'glu_low',
          'warning',
          'Đường huyết thấp',
          'Đường huyết gần nhất ${_num(v)} mg/dL thấp hơn ngưỡng. Có thể dùng thức ăn chứa đường nhanh (nước đường, trái cây ngọt) rồi đo lại; nếu hay bị thấp, hãy hỏi bác sĩ.',
        );
      } else if (gluEnabled &&
          gluEarly.highWarningAt != null &&
          v >= gluEarly.highWarningAt!) {
        add(
          'glu_early_high',
          'diet',
          'Đường huyết gần ngưỡng trên',
          'Đường huyết ${_num(v)} mg/dL đang gần ngưỡng trên (${_num(gluMax)}). Nên bớt đồ ngọt/tinh bột nhanh và đi bộ nhẹ sau ăn.',
        );
      } else if (gluEnabled &&
          gluEarly.lowWarningAt != null &&
          v <= gluEarly.lowWarningAt!) {
        add(
          'glu_early_low',
          'general',
          'Đường huyết gần ngưỡng dưới',
          'Đường huyết ${_num(v)} mg/dL đang gần ngưỡng dưới (${_num(gluMin)}). Không nên để bụng quá đói và đo kiểm tra lại sau 1–2 giờ.',
        );
      }
    }

    // Nhịp tim
    final hr = await latest(HealthMetricType.heartRate);
    if (hr?.value != null) {
      final v = hr!.value!;
      final (hrMin, hrMax, hrEnabled) = await _boundsFor(
        HealthMetricType.heartRate,
        60,
        100,
      );
      final hrEarly = ThresholdService.earlyWarningRange(
        HealthMetricType.heartRate,
        min: hrMin,
        max: hrMax,
      );
      if (v > hrMax) {
        add(
          'hr_high',
          'general',
          'Nhịp tim nhanh',
          'Nhịp tim gần nhất ${_num(v)} bpm cao hơn ngưỡng. Hãy nghỉ ngơi, tránh cà phê, trà đặc; nếu hồi hộp kéo dài, hãy đi khám.',
        );
      } else if (v < hrMin) {
        add(
          'hr_low',
          'general',
          'Nhịp tim chậm',
          'Nhịp tim gần nhất ${_num(v)} bpm thấp hơn ngưỡng. Nếu kèm mệt, chóng mặt, hãy đi khám.',
        );
      } else if (hrEnabled &&
          hrEarly.highWarningAt != null &&
          v >= hrEarly.highWarningAt!) {
        add(
          'hr_early_high',
          'general',
          'Nhịp tim gần ngưỡng trên',
          'Nhịp tim ${_num(v)} bpm đang gần ngưỡng trên (${_num(hrMax)}). Hãy ngồi nghỉ 5 phút rồi đo lại.',
        );
      } else if (hrEnabled &&
          hrEarly.lowWarningAt != null &&
          v <= hrEarly.lowWarningAt!) {
        add(
          'hr_early_low',
          'general',
          'Nhịp tim gần ngưỡng dưới',
          'Nhịp tim ${_num(v)} bpm đang gần ngưỡng dưới (${_num(hrMin)}). Hãy theo dõi thêm nếu thấy mệt hoặc choáng nhẹ.',
        );
      }
    }

    // Nhiệt độ
    final temp = await latest(HealthMetricType.temperature);
    if (temp?.value != null) {
      final v = temp!.value!;
      final (tempMin, tempMax, tempEnabled) = await _boundsFor(
        HealthMetricType.temperature,
        36.0,
        37.5,
      );
      final tempEarly = ThresholdService.earlyWarningRange(
        HealthMetricType.temperature,
        min: tempMin,
        max: tempMax,
      );
      if (v >= 39) {
        add(
          'temp_crisis',
          'warning',
          'Sốt cao',
          'Nhiệt độ gần nhất ${_num(v)} °C là sốt cao. Nên uống đủ nước, lau mát và đi khám sớm.',
        );
      } else if (v > tempMax) {
        add(
          'temp_high',
          'general',
          'Nhiệt độ cao hơn bình thường',
          'Nhiệt độ gần nhất ${_num(v)} °C. Nên nghỉ ngơi, uống đủ nước và đo lại sau vài giờ.',
        );
      } else if (v < tempMin) {
        add(
          'temp_low',
          'general',
          'Nhiệt độ thấp hơn bình thường',
          'Nhiệt độ gần nhất ${_num(v)} °C thấp hơn ngưỡng. Hãy giữ ấm cơ thể và đo lại sau vài giờ.',
        );
      } else if (tempEnabled &&
          tempEarly.highWarningAt != null &&
          v >= tempEarly.highWarningAt!) {
        add(
          'temp_early_high',
          'general',
          'Nhiệt độ gần ngưỡng trên',
          'Nhiệt độ ${_num(v)} °C đang gần ngưỡng trên (${_num(tempMax)} °C). Nên nghỉ ngơi, uống đủ nước và đo lại sau vài giờ.',
        );
      } else if (tempEnabled &&
          tempEarly.lowWarningAt != null &&
          v <= tempEarly.lowWarningAt!) {
        add(
          'temp_early_low',
          'general',
          'Nhiệt độ gần ngưỡng dưới',
          'Nhiệt độ ${_num(v)} °C đang gần ngưỡng dưới (${_num(tempMin)} °C). Hãy giữ ấm cơ thể và theo dõi thêm.',
        );
      }
    }

    // Cân nặng + BMI (cần chiều cao do người dùng nhập ở Hồ sơ)
    final w = await latest(HealthMetricType.weight);
    final h = heightCm;
    if (w?.value != null && h != null && h > 0) {
      final m = h / 100;
      final bmi = w!.value! / (m * m);
      if (bmi >= 25) {
        add(
          'bmi_high',
          'diet',
          'Gợi ý giảm cân',
          'BMI ước tính ${_num(bmi)} (từ ${_num(w.value!)} kg, ${_num(h)} cm) ở mức thừa cân. Nên giảm đồ chiên rán, nước ngọt, tăng rau và vận động đều đặn.',
        );
      } else if (bmi < 18.5) {
        add(
          'bmi_low',
          'diet',
          'Cân nặng hơi thấp',
          'BMI ước tính ${_num(bmi)} thấp hơn mức bình thường. Nên ăn đủ bữa, bổ sung đạm và tinh bột lành mạnh.',
        );
      }
    }

    // Vận động + cân bằng calo (hôm nay)
    final act = _steps.storedToday();
    if (act != null) {
      if (act.steps < 5000) {
        add(
          'steps_low',
          'activity',
          'Đi bộ thêm',
          'Hôm nay mới ${act.steps} bước, chưa đạt mục tiêu 5000 bước. Hãy đi bộ nhẹ nhàng thêm vài lần trong ngày.',
        );
      }
      if (act.caloriesEaten > 0 && act.caloriesEaten > act.caloriesBurned) {
        add(
          'calo_balance',
          'diet',
          'Cân đối calo',
          'Calo ăn vào hôm nay ${_num(act.caloriesEaten)} kcal, lớn hơn calo tiêu hao ước tính từ bước chân ${_num(act.caloriesBurned)} kcal (chỉ tính từ số bước, chưa gồm năng lượng cơ thể dùng khi nghỉ). Có thể bớt đồ ngọt/chiên, tăng vận động.',
        );
      }
    }

    // Xóa các đề xuất cùng ngày của các chỉ số không còn nằm trong trạng thái cũ.
    final outIds = out.map((r) => r.id).toSet();
    final staleKeys = _box.values
        .where(
          (r) =>
              r.userId == userId &&
              r.id.endsWith('_$dayKey') &&
              !outIds.contains(r.id),
        )
        .map((r) => r.id)
        .toList();
    for (final id in staleKeys) {
      await _box.delete(id);
    }

    for (final r in out) {
      await _box.put(r.id, r);
    }
    return out;
  }

  List<Recommendation> _read({bool unreadOnly = false}) {
    final uid = _auth.currentUserId ?? '';
    return _box.values
        .where((r) => r.userId == uid && (!unreadOnly || !r.isRead))
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  Future<List<Recommendation>> getRecommendations({
    bool unreadOnly = false,
  }) async => _read(unreadOnly: unreadOnly);

  Future<void> markRead(String id) async {
    final r = _box.get(id);
    if (r != null && !r.isRead) {
      await _box.put(id, r.copyWith(isRead: true));
    }
  }
}
