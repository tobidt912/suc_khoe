import 'dart:math' as math;

import '../../../core/constants/foods.dart';
import '../../../core/constants/vn_food_catalog.dart';
import '../../../core/utils/units_utils.dart';
import '../../../core/utils/user_prefs.dart';
import '../../activity/data/meal_service.dart';
import '../../alerts/data/threshold.dart';
import '../../alerts/data/threshold_service.dart';
import '../../records/data/health_record.dart';
import '../../records/data/record_repository.dart';
import 'food_suggestion.dart';

/// Dịch vụ đề xuất món ăn Việt thông minh dựa trên:
/// - Ngân sách calo còn lại trong ngày & khung bữa ăn (Sáng/Trưa/Tối/Phụ)
/// - BMI (từ cân nặng gần nhất + chiều cao hồ sơ)
/// - Huyết áp & Đường huyết đo trong vòng <= 30 ngày (so với ngưỡng [ThresholdService])
/// - Đa dạng thực đơn (tránh lặp món đã ăn trong 3 ngày gần nhất).
class FoodSuggestionService {
  FoodSuggestionService({
    required RecordRepository records,
    required MealService meals,
    required UserPrefs prefs,
    required double? Function() heightCm,
    ThresholdService? thresholds,
    List<VnFood> catalog = kVnFoodCatalog,
  }) : _records = records,
       _meals = meals,
       _prefs = prefs,
       _heightCm = heightCm,
       _thresholds = thresholds,
       _catalog = catalog;

  final RecordRepository _records;
  final MealService _meals;
  final UserPrefs _prefs;
  final double? Function() _heightCm;
  final ThresholdService? _thresholds;
  final List<VnFood> _catalog;

  /// Chỉ dùng chỉ số huyết áp / đường huyết đo trong vòng 30 ngày gần nhất.
  static const Duration maxMetricAge = Duration(days: 30);

  /// Xác định loại bữa ăn mặc định theo giờ trong ngày:
  /// 5–9h: sáng · 10–13h: trưa · 14–16h: phụ · 17–20h: tối · còn lại: phụ.
  static String mealTypeForHour(int hour) {
    if (hour >= 5 && hour < 10) return 'sáng';
    if (hour >= 10 && hour < 14) return 'trưa';
    if (hour >= 14 && hour < 17) return 'phụ';
    if (hour >= 17 && hour < 21) return 'tối';
    return 'phụ';
  }

  /// Tỷ trọng ngân sách calo của từng bữa so với tổng mục tiêu ngày.
  static double slotShareForMealType(String mealType) {
    switch (mealType) {
      case 'sáng':
        return 0.25;
      case 'trưa':
        return 0.35;
      case 'tối':
        return 0.30;
      case 'phụ':
      default:
        return 0.10;
    }
  }

  /// Rút trích tập cờ sức khỏe từ [NutritionContext] và các ngưỡng lâm sàng.
  static Set<HealthFlag> deriveFlags(
    NutritionContext ctx, {
    double sysMax = 140,
    double sysMin = 90,
    double diaMax = ThresholdService.diastolicMax,
    double diaMin = ThresholdService.diastolicMin,
    double glucoseMax = 180,
    double glucoseMin = 70,
  }) {
    final flags = <HealthFlag>{};

    final bmi = ctx.bmi;
    if (bmi != null && bmi.isFinite && bmi > 0) {
      if (bmi >= 25.0) {
        flags.add(HealthFlag.overweight);
      } else if (bmi < 18.5) {
        flags.add(HealthFlag.underweight);
      }
    }

    final sys = ctx.systolic;
    final dia = ctx.diastolic;
    if (sys != null || dia != null) {
      final isHighBp =
          (sys != null && sys > sysMax) || (dia != null && dia > diaMax);
      final isLowBp =
          (sys != null && sys < sysMin) || (dia != null && dia < diaMin);
      if (isHighBp) {
        flags.add(HealthFlag.highBloodPressure);
      } else if (isLowBp) {
        flags.add(HealthFlag.lowBloodPressure);
      }
    }

    final glu = ctx.glucoseMgDl;
    if (glu != null && glu.isFinite) {
      if (glu > glucoseMax) {
        flags.add(HealthFlag.highGlucose);
      } else if (glu < glucoseMin) {
        flags.add(HealthFlag.lowGlucose);
      }
    }

    return flags;
  }

  /// Thu thập dữ liệu thực tế từ Hive (`RecordRepository`, `MealService`, `UserPrefs`)
  /// để dựng [NutritionContext].
  Future<NutritionContext> buildContext({
    String? mealType,
    DateTime? now,
  }) async {
    final clock = now ?? DateTime.now();
    final resolvedMeal = (mealType != null && kMealTypes.contains(mealType))
        ? mealType
        : mealTypeForHour(clock.hour);

    final goalKcal = _prefs.goalCaloriesIntake.toDouble();
    final eatenKcal = await _meals.dailyCaloriesEaten(clock);

    final recentNames = <String>[];
    for (var i = 0; i < 3; i++) {
      final dayMeals = await _meals.getMealsByDate(
        clock.subtract(Duration(days: i)),
      );
      for (final m in dayMeals) {
        if (m.name.trim().isNotEmpty) {
          recentNames.add(m.name.trim());
        }
      }
    }

    final cutoff = clock.subtract(maxMetricAge);
    var staleIgnored = false;

    int? systolic;
    int? diastolic;
    final bpList = await _records.getRecords(
      type: HealthMetricType.bloodPressure,
    );
    if (bpList.isNotEmpty) {
      final latestBp = bpList.first;
      if (!latestBp.measuredAt.isBefore(cutoff)) {
        systolic = latestBp.systolic;
        diastolic = latestBp.diastolic;
      } else {
        staleIgnored = true;
      }
    }

    double? glucose;
    final gluList = await _records.getRecords(
      type: HealthMetricType.bloodGlucose,
    );
    if (gluList.isNotEmpty) {
      final latestGlu = gluList.first;
      if (!latestGlu.measuredAt.isBefore(cutoff)) {
        glucose = latestGlu.value;
      } else {
        staleIgnored = true;
      }
    }

    double? bmi;
    final weightList = await _records.getRecords(type: HealthMetricType.weight);
    if (weightList.isNotEmpty) {
      final latestWeight = weightList.first;
      if (!latestWeight.measuredAt.isBefore(cutoff)) {
        bmi = UnitsUtils.computeBmi(
          weightKg: latestWeight.value,
          heightCm: _heightCm(),
        );
      } else {
        // Cân nặng ít biến động nhanh hơn HA/ĐH nhưng vẫn tôn trọng hạn 30 ngày
        staleIgnored = true;
      }
    }

    return NutritionContext(
      goalKcal: goalKcal,
      eatenKcal: eatenKcal,
      mealType: resolvedMeal,
      bmi: bmi,
      systolic: systolic,
      diastolic: diastolic,
      glucoseMgDl: glucose,
      recentMealNames: recentNames,
      hasStaleMetricsIgnored: staleIgnored,
    );
  }

  /// Dựng ngữ cảnh + đọc ngưỡng cá nhân từ [ThresholdService] rồi xếp hạng món ăn.
  Future<FoodSuggestionResult> suggest({
    String? mealType,
    int limit = 8,
    DateTime? now,
  }) async {
    final ctx = await buildContext(mealType: mealType, now: now);

    double sysMin = 90;
    double sysMax = 140;
    double gluMin = 70;
    double gluMax = 180;

    final Threshold? bpT = await _thresholds?.getThreshold(
      HealthMetricType.bloodPressure,
    );
    if (bpT != null && bpT.enabled && bpT.max > bpT.min) {
      sysMin = bpT.min;
      sysMax = bpT.max;
    }

    final Threshold? gluT = await _thresholds?.getThreshold(
      HealthMetricType.bloodGlucose,
    );
    if (gluT != null && gluT.enabled && gluT.max > gluT.min) {
      gluMin = gluT.min;
      gluMax = gluT.max;
    }

    final flags = deriveFlags(
      ctx,
      sysMax: sysMax,
      sysMin: sysMin,
      glucoseMax: gluMax,
      glucoseMin: gluMin,
    );

    return rank(ctx, _catalog, limit: limit, flags: flags);
  }

  /// Hàm thuần (pure, deterministic) chấm điểm & xếp hạng danh sách món ăn Việt.
  static FoodSuggestionResult rank(
    NutritionContext ctx,
    List<VnFood> catalog, {
    int limit = 8,
    Set<HealthFlag>? flags,
  }) {
    final activeFlags = flags ?? deriveFlags(ctx);
    final safeGoal = ctx.goalKcal > 0 ? ctx.goalKcal : 1730.0;
    final mealType = kMealTypes.contains(ctx.mealType) ? ctx.mealType : 'phụ';
    final slotBudget = safeGoal * slotShareForMealType(mealType);
    final remaining = ctx.remainingKcal;
    final ceilingBudget = slotBudget > 80.0 ? slotBudget : 80.0;
    final targetKcal = math
        .min(remaining, slotBudget)
        .clamp(80.0, ceilingBudget);

    final hasHighBp = activeFlags.contains(HealthFlag.highBloodPressure);
    final hasLowBp = activeFlags.contains(HealthFlag.lowBloodPressure);
    final hasHighGlu = activeFlags.contains(HealthFlag.highGlucose);
    final hasLowGlu = activeFlags.contains(HealthFlag.lowGlucose);
    final isOverweight = activeFlags.contains(HealthFlag.overweight);
    final isUnderweight = activeFlags.contains(HealthFlag.underweight);

    bool passesClinicalHardFilter(VnFood f) {
      if (hasHighBp && f.sodiumMg > 1200) return false;
      if (hasHighGlu) {
        if (f.tags.contains(FoodTag.highGI) ||
            f.tags.contains(FoodTag.sugary)) {
          return false;
        }
        if (f.glycemicIndex != null && f.glycemicIndex! >= 70) {
          return false;
        }
      }
      if (remaining <= 0) {
        return f.tags.contains(FoodTag.light) && f.kcal <= 150.0;
      }
      return true;
    }

    final clinicallySafe = catalog.where(passesClinicalHardFilter).toList();

    List<VnFood> calorieFiltered;
    if (remaining <= 0) {
      calorieFiltered = clinicallySafe;
    } else {
      final maxAllowedKcal = math.max(remaining, 0.0) + 100.0;
      calorieFiltered = clinicallySafe
          .where((f) => f.kcal <= maxAllowedKcal)
          .toList();
      // Dự phòng khi danh mục thử nghiệm nhỏ và ngân sách còn rất ít (> 0)
      if (calorieFiltered.isEmpty && clinicallySafe.isNotEmpty) {
        calorieFiltered = clinicallySafe
            .where((f) => f.kcal <= maxAllowedKcal + 150.0)
            .toList();
        if (calorieFiltered.isEmpty) {
          calorieFiltered = clinicallySafe;
        }
      }
    }

    final inMealSlot = calorieFiltered
        .where((f) => f.mealTypes.contains(mealType))
        .toList();
    final strictSlot = inMealSlot.length >= 5;
    final candidates = strictSlot ? inMealSlot : calorieFiltered;

    final normalizedRecent = ctx.recentMealNames
        .map((n) => n.trim().toLowerCase())
        .where((n) => n.isNotEmpty)
        .toList();

    bool isRecentlyEaten(VnFood f) {
      final nameLower = f.name.toLowerCase();
      final displayLower = f.displayName.toLowerCase();
      for (final r in normalizedRecent) {
        if (r == displayLower || r == nameLower || r.contains(nameLower)) {
          return true;
        }
      }
      return false;
    }

    final scored = <FoodSuggestion>[];
    for (final food in candidates) {
      var score = 100.0;
      final reasons = <String>[];

      if (!food.mealTypes.contains(mealType)) {
        score -= 30.0;
      }

      // Độ khớp calo mục tiêu của bữa
      final kcalDeviation = (food.kcal - targetKcal).abs() / targetKcal;
      score -= (40.0 * kcalDeviation).clamp(0.0, 65.0);

      // Khi calo còn lại ít (0 < remaining <= 240): ưu tiên mạnh món thanh nhẹ
      if (remaining > 0 && remaining <= 240) {
        if (food.tags.contains(FoodTag.light) || food.kcal <= 180) {
          score += 14.0;
        }
        if (food.kcal > remaining + 20) {
          score -= 18.0;
        }
      }

      // Huyết áp cao / thấp
      if (hasHighBp) {
        if (food.sodiumMg > 700 || food.tags.contains(FoodTag.highSodium)) {
          score -= 25.0;
        }
        if (food.tags.contains(FoodTag.lowSodium) || food.sodiumMg <= 300) {
          score += 15.0;
          reasons.add('Ít muối (${food.sodiumMg}mg Na), phù hợp huyết áp cao');
        }
      } else if (hasLowBp) {
        if (food.tags.contains(FoodTag.soup)) {
          score += 12.0;
          reasons.add('Món nước ấm hỗ trợ bù dịch khi huyết áp thấp');
        }
        if (food.tags.contains(FoodTag.highProtein)) {
          score += 6.0;
        }
      }

      // Đường huyết cao / thấp
      if (hasHighGlu) {
        if (food.tags.contains(FoodTag.lowGI) ||
            (food.glycemicIndex != null && food.glycemicIndex! <= 55)) {
          score += 15.0;
          final giStr = food.glycemicIndex != null
              ? ' (GI ${food.glycemicIndex})'
              : '';
          reasons.add('Chỉ số đường huyết thấp$giStr, hạn chế tăng đường máu');
        }
        if (food.fiberG >= 3.0 || food.tags.contains(FoodTag.highFiber)) {
          score += 10.0;
          if (reasons.length < 2) {
            reasons.add(
              'Giàu chất xơ (${food.fiberG.toStringAsFixed(1)}g) giúp no êm',
            );
          }
        }
        if (food.sugarG > 10.0) {
          score -= 15.0;
        }
      } else if (hasLowGlu) {
        if (food.carbG >= 18.0) {
          score += 14.0;
          reasons.add(
            'Cung cấp ${food.carbG.toStringAsFixed(0)}g tinh bột nâng đỡ đường huyết',
          );
        }
      }

      // BMI thừa cân / thiếu cân
      if (isOverweight) {
        if (food.tags.contains(FoodTag.fried)) {
          score -= 20.0;
        }
        if (food.tags.contains(FoodTag.energyDense)) {
          score -= 12.0;
        }
        if (food.tags.contains(FoodTag.highFiber) ||
            food.tags.contains(FoodTag.light)) {
          score += 10.0;
          if (reasons.length < 2) {
            reasons.add('Thanh nhẹ, giàu xơ hỗ trợ kiểm soát BMI');
          }
        }
        if (food.tags.contains(FoodTag.highProtein)) {
          score += 5.0;
          if (reasons.length < 2) {
            reasons.add(
              'Giàu đạm nạc (${food.proteinG.toStringAsFixed(0)}g) giúp no lâu',
            );
          }
        }
      } else if (isUnderweight) {
        if (food.tags.contains(FoodTag.energyDense)) {
          score += 12.0;
          if (reasons.length < 2) {
            reasons.add('Giàu năng lượng lành mạnh hỗ trợ cải thiện cân nặng');
          }
        }
        if (food.tags.contains(FoodTag.highProtein)) {
          score += 10.0;
          if (reasons.length < 2) {
            reasons.add(
              'Bổ sung ${food.proteinG.toStringAsFixed(0)}g đạm bồi bổ cơ thể',
            );
          }
        }
        if (food.tags.contains(FoodTag.light) && food.kcal < 120) {
          score -= 10.0;
        }
      }

      // Phạt món trùng trong 3 ngày gần nhất để đa dạng thực đơn
      if (isRecentlyEaten(food)) {
        score -= 15.0;
      }

      // Lý do về ngân sách calo / bữa ăn
      if (reasons.length < 3) {
        if (remaining <= 0) {
          reasons.add(
            'Nhẹ bụng (${food.kcal.round()} kcal) khi đã đủ calo mục tiêu ngày',
          );
        } else if (remaining <= 250) {
          reasons.add(
            'Vừa vặn với ${remaining.round()} kcal còn lại trong ngày',
          );
        } else if ((food.kcal - targetKcal).abs() <= targetKcal * 0.30) {
          reasons.add(
            'Phù hợp ngân sách bữa $mealType (~${food.kcal.round()} kcal)',
          );
        }
      }

      if (reasons.isEmpty) {
        reasons.add(
          'Cân đối cho bữa $mealType (${food.proteinG.toStringAsFixed(0)}g đạm · ${food.kcal.round()} kcal)',
        );
      }

      scored.add(
        FoodSuggestion(
          food: food,
          score: double.parse(score.toStringAsFixed(4)),
          reasons: reasons.take(3).toList(),
        ),
      );
    }

    scored.sort((a, b) {
      final diff = b.score - a.score;
      if (diff.abs() > 1e-9) return diff > 0 ? 1 : -1;
      return a.food.id.compareTo(b.food.id);
    });

    final safeLimit = limit < 0 ? 0 : limit;
    final topItems = scored.take(safeLimit).toList();

    return FoodSuggestionResult(
      context: ctx,
      flags: activeFlags,
      slotBudgetKcal: slotBudget,
      items: topItems,
      summary: _buildSummary(ctx, activeFlags),
    );
  }

  static String _buildSummary(NutritionContext ctx, Set<HealthFlag> flags) {
    final parts = <String>[];
    final rem = ctx.remainingKcal.round();
    if (rem > 0) {
      parts.add('Còn $rem kcal hôm nay');
    } else if (rem == 0) {
      parts.add('Đã chạm mục tiêu calo ngày');
    } else {
      parts.add('Đã vượt ${rem.abs()} kcal mục tiêu · gợi ý món nhẹ');
    }

    // Ưu tiên hiển thị các lưu ý y khoa quan trọng nhất
    const orderedFlags = [
      HealthFlag.highBloodPressure,
      HealthFlag.highGlucose,
      HealthFlag.lowGlucose,
      HealthFlag.lowBloodPressure,
      HealthFlag.overweight,
      HealthFlag.underweight,
    ];
    for (final f in orderedFlags) {
      if (flags.contains(f)) {
        parts.add(f.prioritySummary);
        if (parts.length >= 3) break;
      }
    }

    if (flags.isEmpty) {
      parts.add('Thực đơn cân bằng cho bữa ${ctx.mealType}');
    }
    if (ctx.hasStaleMetricsIgnored && parts.length < 3) {
      parts.add('Chỉ số >30 ngày được bỏ qua');
    }
    return parts.join(' · ');
  }
}
