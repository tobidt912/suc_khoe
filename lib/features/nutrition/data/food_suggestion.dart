import '../../../core/constants/vn_food_catalog.dart';

/// Cờ tình trạng sức khỏe rút trích từ BMI, huyết áp và đường huyết gần nhất (<= 30 ngày).
enum HealthFlag {
  overweight,
  underweight,
  highBloodPressure,
  lowBloodPressure,
  highGlucose,
  lowGlucose,
}

extension HealthFlagX on HealthFlag {
  String get shortLabel {
    switch (this) {
      case HealthFlag.overweight:
        return 'Kiểm soát cân nặng';
      case HealthFlag.underweight:
        return 'Cần bồi bổ cân nặng';
      case HealthFlag.highBloodPressure:
        return 'Huyết áp cao · Ít muối';
      case HealthFlag.lowBloodPressure:
        return 'Huyết áp thấp · Bù nước';
      case HealthFlag.highGlucose:
        return 'Đường huyết cao · GI thấp';
      case HealthFlag.lowGlucose:
        return 'Đường huyết thấp · Đủ tinh bột';
    }
  }

  String get prioritySummary {
    switch (this) {
      case HealthFlag.highBloodPressure:
        return 'Huyết áp cao → ưu tiên ít muối';
      case HealthFlag.lowBloodPressure:
        return 'Huyết áp thấp → ưu tiên món nước ấm, đủ chất';
      case HealthFlag.highGlucose:
        return 'Đường huyết cao → ưu tiên GI thấp, giàu xơ';
      case HealthFlag.lowGlucose:
        return 'Đường huyết thấp → bổ sung tinh bột vừa phải';
      case HealthFlag.overweight:
        return 'BMI thừa cân → ưu tiên thanh đạm, hạn chế chiên rán';
      case HealthFlag.underweight:
        return 'BMI thiếu cân → ưu tiên giàu đạm & năng lượng lành mạnh';
    }
  }
}

/// Ngữ cảnh dinh dưỡng & sinh trắc học đầu vào cho thuật toán xếp hạng món ăn.
class NutritionContext {
  final double goalKcal;
  final double eatenKcal;
  final String mealType; // 'sáng' | 'trưa' | 'tối' | 'phụ'
  final double? bmi;
  final int? systolic;
  final int? diastolic;
  final double? glucoseMgDl;
  final List<String> recentMealNames; // 3 ngày gần nhất
  final bool hasStaleMetricsIgnored;

  const NutritionContext({
    required this.goalKcal,
    required this.eatenKcal,
    required this.mealType,
    this.bmi,
    this.systolic,
    this.diastolic,
    this.glucoseMgDl,
    this.recentMealNames = const [],
    this.hasStaleMetricsIgnored = false,
  });

  /// Lượng calo còn lại trong ngày (có thể <= 0 nếu đã ăn chạm/vượt mục tiêu).
  double get remainingKcal => goalKcal - eatenKcal;
}

/// Một món ăn được đề xuất kèm điểm số tương thích và lý do giải thích tiếng Việt.
class FoodSuggestion {
  final VnFood food;
  final double score;
  final List<String> reasons;

  const FoodSuggestion({
    required this.food,
    required this.score,
    required this.reasons,
  });

  String get primaryReason =>
      reasons.isEmpty ? 'Cân bằng dinh dưỡng cho bữa ăn' : reasons.first;
}

/// Kết quả xếp hạng thực đơn thông minh cho một bữa ăn cụ thể.
class FoodSuggestionResult {
  static const String disclaimer =
      'Gợi ý dinh dưỡng chung, không phải chỉ định y khoa.';

  final NutritionContext context;
  final Set<HealthFlag> flags;
  final double slotBudgetKcal;
  final List<FoodSuggestion> items;
  final String summary;

  const FoodSuggestionResult({
    required this.context,
    required this.flags,
    required this.slotBudgetKcal,
    required this.items,
    required this.summary,
  });
}
