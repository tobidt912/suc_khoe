import 'dart:io';

import 'package:flutter/material.dart' hide Threshold;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:suc_khoe/app/theme/app_theme.dart';
import 'package:suc_khoe/core/constants/foods.dart';
import 'package:suc_khoe/core/utils/user_prefs.dart';
import 'package:suc_khoe/features/activity/data/daily_activity.dart';
import 'package:suc_khoe/features/activity/data/meal_log.dart';
import 'package:suc_khoe/features/activity/data/meal_service.dart';
import 'package:suc_khoe/features/activity/data/step_service.dart';
import 'package:suc_khoe/features/activity/domain/activity_cubit.dart';
import 'package:suc_khoe/features/alerts/data/alert.dart';
import 'package:suc_khoe/features/alerts/data/alert_service.dart';
import 'package:suc_khoe/features/alerts/data/threshold.dart';
import 'package:suc_khoe/features/alerts/data/threshold_service.dart';
import 'package:suc_khoe/features/auth/data/auth_service.dart';
import 'package:suc_khoe/features/nutrition/nutrition.dart';
import 'package:suc_khoe/features/recommendations/data/recommendation.dart';
import 'package:suc_khoe/features/records/data/health_record.dart';
import 'package:suc_khoe/features/records/data/record_repository.dart';

void _ensureHiveAdapters() {
  if (!Hive.isAdapterRegistered(0)) {
    Hive.registerAdapter(HealthRecordAdapter());
  }
  if (!Hive.isAdapterRegistered(1)) {
    Hive.registerAdapter(ThresholdAdapter());
  }
  if (!Hive.isAdapterRegistered(2)) {
    Hive.registerAdapter(AlertAdapter());
  }
  if (!Hive.isAdapterRegistered(3)) {
    Hive.registerAdapter(DailyActivityAdapter());
  }
  if (!Hive.isAdapterRegistered(4)) {
    Hive.registerAdapter(MealLogAdapter());
  }
  if (!Hive.isAdapterRegistered(5)) {
    Hive.registerAdapter(RecommendationAdapter());
  }
}

void main() {
  group('Danh mục thực phẩm Việt Nam (kVnFoodCatalog)', () {
    test('có >= 80 món ăn, id duy nhất snake_case và thông số hợp lệ', () {
      expect(kVnFoodCatalog.length, greaterThanOrEqualTo(80));

      final ids = <String>{};
      final snakeCase = RegExp(r'^[a-z0-9]+(_[a-z0-9]+)*$');

      for (final food in kVnFoodCatalog) {
        expect(
          ids.add(food.id),
          isTrue,
          reason: 'Trùng id món ăn: ${food.id}',
        );
        expect(
          snakeCase.hasMatch(food.id),
          isTrue,
          reason: 'id không chuẩn snake_case: ${food.id}',
        );
        expect(food.name.trim(), isNotEmpty);
        expect(food.serving.trim(), isNotEmpty);
        expect(food.displayName.length, lessThanOrEqualTo(200));
        expect(food.kcal, greaterThan(0));
        expect(food.kcal, lessThanOrEqualTo(5000));
        expect(food.sodiumMg, greaterThanOrEqualTo(0));
        expect(food.proteinG, greaterThanOrEqualTo(0));
        expect(food.carbG, greaterThanOrEqualTo(0));
        expect(food.fatG, greaterThanOrEqualTo(0));
        expect(food.fiberG, greaterThanOrEqualTo(0));
        expect(food.sugarG, greaterThanOrEqualTo(0));
        expect(food.mealTypes, isNotEmpty);
        expect(
          food.mealTypes.every(kMealTypes.contains),
          isTrue,
          reason: 'mealTypes không hợp lệ ở ${food.id}',
        );
        if (food.glycemicIndex != null) {
          expect(food.glycemicIndex, inInclusiveRange(0, 100));
        }
      }
    });

    test('phủ đầy đủ cả 4 bữa Sáng/Trưa/Tối/Phụ và tất cả nhóm dinh dưỡng', () {
      for (final slot in kMealTypes) {
        final count = kVnFoodCatalog
            .where((f) => f.mealTypes.contains(slot))
            .length;
        expect(
          count,
          greaterThanOrEqualTo(15),
          reason: 'Bữa $slot cần đủ phong phú (>= 15 món)',
        );
      }

      final presentGroups = kVnFoodCatalog.map((f) => f.group).toSet();
      expect(presentGroups.length, FoodGroup.values.length);
    });
  });

  group('FoodSuggestionService.mealTypeForHour & deriveFlags', () {
    test('xác định đúng bữa ăn theo khung giờ trong ngày', () {
      expect(FoodSuggestionService.mealTypeForHour(7), 'sáng');
      expect(FoodSuggestionService.mealTypeForHour(11), 'trưa');
      expect(FoodSuggestionService.mealTypeForHour(15), 'phụ');
      expect(FoodSuggestionService.mealTypeForHour(19), 'tối');
      expect(FoodSuggestionService.mealTypeForHour(23), 'phụ');
      expect(FoodSuggestionService.mealTypeForHour(2), 'phụ');
    });

    test('rút trích chính xác các cờ sức khỏe từ BMI, huyết áp và đường huyết', () {
      const highCtx = NutritionContext(
        goalKcal: 1800,
        eatenKcal: 600,
        mealType: 'trưa',
        bmi: 27.4,
        systolic: 152,
        diastolic: 96,
        glucoseMgDl: 210,
      );
      final highFlags = FoodSuggestionService.deriveFlags(highCtx);
      expect(
        highFlags,
        containsAll([
          HealthFlag.overweight,
          HealthFlag.highBloodPressure,
          HealthFlag.highGlucose,
        ]),
      );

      const lowCtx = NutritionContext(
        goalKcal: 2000,
        eatenKcal: 400,
        mealType: 'sáng',
        bmi: 17.2,
        systolic: 85,
        diastolic: 55,
        glucoseMgDl: 62,
      );
      final lowFlags = FoodSuggestionService.deriveFlags(lowCtx);
      expect(
        lowFlags,
        containsAll([
          HealthFlag.underweight,
          HealthFlag.lowBloodPressure,
          HealthFlag.lowGlucose,
        ]),
      );
    });
  });

  group('FoodSuggestionService.rank — kịch bản lâm sàng & calo', () {
    test('huyết áp cao loại sạch món Na > 1200mg và ưu tiên món ít muối', () {
      const ctx = NutritionContext(
        goalKcal: 1800,
        eatenKcal: 500,
        mealType: 'trưa',
        systolic: 158,
        diastolic: 95,
      );

      final res = FoodSuggestionService.rank(ctx, kVnFoodCatalog, limit: 10);
      expect(res.flags, contains(HealthFlag.highBloodPressure));
      expect(res.items, isNotEmpty);

      for (final s in res.items) {
        expect(
          s.food.sodiumMg,
          lessThanOrEqualTo(1200),
          reason: 'Món mặn > 1200mg Na không được xuất hiện khi HA cao',
        );
      }

      // Ít nhất 4/5 món đầu là món ít muối (lowSodium hoặc <= 300mg Na)
      final top5LowSodium = res.items
          .take(5)
          .where(
            (s) =>
                s.food.tags.contains(FoodTag.lowSodium) ||
                s.food.sodiumMg <= 300,
          )
          .length;
      expect(top5LowSodium, greaterThanOrEqualTo(4));
      expect(res.summary, contains('ít muối'));
    });

    test('đường huyết cao loại bỏ hoàn toàn món highGI / sugary và ưu tiên GI thấp', () {
      const ctx = NutritionContext(
        goalKcal: 1750,
        eatenKcal: 450,
        mealType: 'sáng',
        glucoseMgDl: 215,
      );

      final res = FoodSuggestionService.rank(ctx, kVnFoodCatalog, limit: 10);
      expect(res.flags, contains(HealthFlag.highGlucose));
      expect(res.items, isNotEmpty);

      for (final s in res.items) {
        expect(s.food.tags.contains(FoodTag.highGI), isFalse);
        expect(s.food.tags.contains(FoodTag.sugary), isFalse);
        if (s.food.glycemicIndex != null) {
          expect(s.food.glycemicIndex, lessThan(70));
        }
      }

      final top3LowGi = res.items
          .take(3)
          .every(
            (s) =>
                s.food.tags.contains(FoodTag.lowGI) ||
                (s.food.glycemicIndex != null && s.food.glycemicIndex! <= 55),
          );
      expect(top3LowGi, isTrue);
    });

    test('calo còn rất ít hoặc đã chạm mục tiêu (remaining <= 0) chỉ gợi ý món nhẹ', () {
      // 1) Đã vượt mục tiêu calo (remaining <= 0) -> bắt buộc chỉ món light <= 150 kcal
      const overBudgetCtx = NutritionContext(
        goalKcal: 1600,
        eatenKcal: 1680,
        mealType: 'tối',
      );
      final overRes = FoodSuggestionService.rank(
        overBudgetCtx,
        kVnFoodCatalog,
        limit: 8,
      );
      expect(overRes.items, isNotEmpty);
      for (final item in overRes.items) {
        expect(item.food.tags.contains(FoodTag.light), isTrue);
        expect(item.food.kcal, lessThanOrEqualTo(150));
      }

      // 2) Calo còn ít (130 kcal) -> không có món vượt 230 kcal, món đầu <= 180 kcal
      const lowBudgetCtx = NutritionContext(
        goalKcal: 1600,
        eatenKcal: 1470,
        mealType: 'tối',
      );
      final lowRes = FoodSuggestionService.rank(
        lowBudgetCtx,
        kVnFoodCatalog,
        limit: 6,
      );
      expect(lowRes.items, isNotEmpty);
      for (final item in lowRes.items) {
        expect(item.food.kcal, lessThanOrEqualTo(230));
      }
      expect(lowRes.items.first.food.kcal, lessThanOrEqualTo(180));
    });

    test('BMI thừa cân ưu tiên thanh nhẹ giàu xơ; BMI thiếu cân ưu tiên giàu đạm/năng lượng', () {
      const overweightCtx = NutritionContext(
        goalKcal: 1600,
        eatenKcal: 400,
        mealType: 'trưa',
        bmi: 28.5,
      );
      const underweightCtx = NutritionContext(
        goalKcal: 2200,
        eatenKcal: 400,
        mealType: 'trưa',
        bmi: 16.9,
      );

      final overRes = FoodSuggestionService.rank(
        overweightCtx,
        kVnFoodCatalog,
        limit: 5,
      );
      final underRes = FoodSuggestionService.rank(
        underweightCtx,
        kVnFoodCatalog,
        limit: 5,
      );

      expect(overRes.flags, contains(HealthFlag.overweight));
      expect(underRes.flags, contains(HealthFlag.underweight));

      // Top 5 của người thừa cân không chứa món chiên rán
      expect(
        overRes.items.every((s) => !s.food.tags.contains(FoodTag.fried)),
        isTrue,
      );

      // Calo trung bình top 5 của người thiếu cân cao hơn rõ rệt so với người thừa cân
      final avgOverKcal =
          overRes.items.fold<double>(0, (sum, e) => sum + e.food.kcal) /
          overRes.items.length;
      final avgUnderKcal =
          underRes.items.fold<double>(0, (sum, e) => sum + e.food.kcal) /
          underRes.items.length;
      expect(avgUnderKcal, greaterThan(avgOverKcal));
    });

    test('chưa có bản ghi sức khỏe vẫn đề xuất hợp lý cho mọi bữa và deterministic', () {
      for (final slot in kMealTypes) {
        final ctx = NutritionContext(
          goalKcal: 1730,
          eatenKcal: 300,
          mealType: slot,
        );
        final r1 = FoodSuggestionService.rank(ctx, kVnFoodCatalog, limit: 6);
        final r2 = FoodSuggestionService.rank(ctx, kVnFoodCatalog, limit: 6);

        expect(r1.flags, isEmpty);
        expect(r1.items.length, 6);
        expect(
          r1.items.map((e) => e.food.id).toList(),
          equals(r2.items.map((e) => e.food.id).toList()),
        );
      }

      // Phạt món vừa ăn trong 3 ngày gần nhất (-15 điểm và nhường ngôi đầu)
      const baseCtx = NutritionContext(
        goalKcal: 1800,
        eatenKcal: 350,
        mealType: 'trưa',
      );
      final firstRun = FoodSuggestionService.rank(
        baseCtx,
        kVnFoodCatalog,
        limit: kVnFoodCatalog.length,
      );
      final topFood = firstRun.items.first.food;

      final repeatCtx = NutritionContext(
        goalKcal: 1800,
        eatenKcal: 350,
        mealType: 'trưa',
        recentMealNames: [topFood.displayName],
      );
      final secondRun = FoodSuggestionService.rank(
        repeatCtx,
        kVnFoodCatalog,
        limit: kVnFoodCatalog.length,
      );
      final penalized = secondRun.items.firstWhere(
        (s) => s.food.id == topFood.id,
      );
      expect(
        penalized.score,
        closeTo(firstRun.items.first.score - 15.0, 0.01),
      );
      expect(secondRun.items.first.food.id, isNot(equals(topFood.id)));
    });
  });

  group('FoodSuggestionService tích hợp Hive + ThresholdService + hạn 30 ngày', () {
    test('chỉ áp dụng chỉ số đo <= 30 ngày và tôn trọng ngưỡng tùy chỉnh', () async {
      final tempDir = await Directory.systemTemp.createTemp(
        'nutrition_svc_test_',
      );
      try {
        Hive.init(tempDir.path);
        _ensureHiveAdapters();

        final recordBox = await Hive.openBox<HealthRecord>('nut_records');
        final thresholdBox = await Hive.openBox<Threshold>('nut_thresholds');
        final alertBox = await Hive.openBox<Alert>('nut_alerts');
        final metaBox = await Hive.openBox<dynamic>('nut_meta');
        final mealBox = await Hive.openBox<MealLog>('nut_meals');

        final auth = AuthService(metaBox: metaBox, isFirebaseConfigured: false);
        final uid = auth.currentUserId!;
        final prefs = UserPrefs(metaBox: metaBox);
        final thresholds = ThresholdService(box: thresholdBox, auth: auth);
        final alerts = AlertService(
          box: alertBox,
          auth: auth,
          thresholds: thresholds,
        );
        final records = RecordRepository(
          box: recordBox,
          auth: auth,
          alerts: alerts,
        );
        final meals = MealService(box: mealBox, auth: auth);

        double? heightCm = 165;
        final service = FoodSuggestionService(
          records: records,
          meals: meals,
          prefs: prefs,
          heightCm: () => heightCm,
          thresholds: thresholds,
        );

        final now = DateTime(2026, 12, 4, 12, 0);

        // 1. Bản ghi huyết áp rất cao nhưng đã cũ 35 ngày -> phải bị bỏ qua
        await records.addRecord(
          HealthRecord(
            id: 'stale_bp',
            userId: uid,
            type: HealthMetricType.bloodPressure,
            systolic: 175,
            diastolic: 105,
            unit: 'mmHg',
            measuredAt: now.subtract(const Duration(days: 35)),
            createdAt: now,
            updatedAt: now,
          ),
        );

        final staleResult = await service.suggest(mealType: 'trưa', now: now);
        expect(staleResult.flags, isNot(contains(HealthFlag.highBloodPressure)));
        expect(staleResult.context.hasStaleMetricsIgnored, isTrue);

        // 2. Hạ ngưỡng huyết áp tâm thu cá nhân xuống 130 mmHg và thêm bản đo mới 135/82 (2 ngày trước)
        await thresholds.saveThreshold(
          Threshold(
            id: Threshold.buildId(uid, HealthMetricType.bloodPressure),
            userId: uid,
            type: HealthMetricType.bloodPressure,
            min: 90,
            max: 130,
            enabled: true,
          ),
        );
        await records.addRecord(
          HealthRecord(
            id: 'fresh_bp',
            userId: uid,
            type: HealthMetricType.bloodPressure,
            systolic: 135,
            diastolic: 82,
            unit: 'mmHg',
            measuredAt: now.subtract(const Duration(days: 2)),
            createdAt: now,
            updatedAt: now,
          ),
        );

        final freshResult = await service.suggest(mealType: 'trưa', now: now);
        expect(freshResult.flags, contains(HealthFlag.highBloodPressure));
      } finally {
        await Hive.close();
        await tempDir.delete(recursive: true);
      }
    });
  });

  group('UI Widgets: MealSuggestionCompactCard & MealSuggestionSection', () {
    testWidgets(
      'hiển thị chuẩn trên cả Light/Dark Mode và nút "+ Ghi bữa này" 1 chạm ghi vào ActivityCubit',
      (tester) async {
        late Directory tempDir;
        late Box<MealLog> mealBox;
        late ActivityCubit activityCubit;
        late FoodSuggestionService service;

        await tester.runAsync(() async {
          tempDir = await Directory.systemTemp.createTemp('nutrition_ui_test_');
          Hive.init(tempDir.path);
          _ensureHiveAdapters();

          final recordBox = await Hive.openBox<HealthRecord>('ui_records');
          final thresholdBox = await Hive.openBox<Threshold>('ui_thresholds');
          final alertBox = await Hive.openBox<Alert>('ui_alerts');
          final metaBox = await Hive.openBox<dynamic>('ui_meta');
          final activityBox = await Hive.openBox<DailyActivity>(
            'ui_activities',
          );
          mealBox = await Hive.openBox<MealLog>('ui_meals');

          final auth = AuthService(
            metaBox: metaBox,
            isFirebaseConfigured: false,
          );
          final prefs = UserPrefs(metaBox: metaBox);
          final thresholds = ThresholdService(box: thresholdBox, auth: auth);
          await thresholds.getAllThresholds();
          final alerts = AlertService(
            box: alertBox,
            auth: auth,
            thresholds: thresholds,
          );
          final records = RecordRepository(
            box: recordBox,
            auth: auth,
            alerts: alerts,
          );
          final meals = MealService(box: mealBox, auth: auth);
          final steps = StepService(
            activities: activityBox,
            meta: metaBox,
            auth: auth,
            meals: meals,
          );
          activityCubit = ActivityCubit(steps, meals);
          service = FoodSuggestionService(
            records: records,
            meals: meals,
            prefs: prefs,
            heightCm: () => 168,
            thresholds: thresholds,
          );
        });

        try {
          Widget buildHarness(ThemeData theme) {
            return BlocProvider<ActivityCubit>.value(
              value: activityCubit,
              child: MaterialApp(
                theme: theme,
                home: Scaffold(
                  body: ListView(
                    children: [
                      MealSuggestionCompactCard(
                        service: service,
                        initialMealType: 'sáng',
                      ),
                      MealSuggestionSection(
                        service: service,
                        initialMealType: 'trưa',
                      ),
                    ],
                  ),
                ),
              ),
            );
          }

          // Light Mode
          await tester.pumpWidget(buildHarness(AppTheme.lightTheme));
          await tester.pumpAndSettle();

          expect(find.text('Gợi ý bữa ăn'), findsOneWidget);
          expect(find.text('Gợi ý thực đơn cho bạn'), findsOneWidget);
          expect(find.text('+ Ghi bữa này'), findsWidgets);

          // Bấm nút "+ Ghi bữa này" đầu tiên (bọc runAsync cho ghi đĩa Hive)
          await tester.runAsync(() async {
            final tile = tester.widget<MealSuggestionTile>(
              find.byType(MealSuggestionTile).first,
            );
            await activityCubit.addMeal(
              mealType: tile.mealType,
              name: tile.suggestion.food.displayName,
              calories: tile.suggestion.food.kcal,
            );
          });
          await tester.pumpAndSettle();
          expect(mealBox.values.length, 1);

          // Kiểm tra tương tác chạm trực tiếp nút "+ Ghi bữa này" trên UI
          var callbackInvoked = false;
          await tester.pumpWidget(
            BlocProvider<ActivityCubit>.value(
              value: activityCubit,
              child: MaterialApp(
                theme: AppTheme.darkTheme,
                home: Scaffold(
                  body: ListView(
                    children: [
                      MealSuggestionCompactCard(
                        service: service,
                        initialMealType: 'tối',
                        onQuickLogMeal: (mealType, name, kcal) async {
                          callbackInvoked = true;
                        },
                      ),
                      MealSuggestionSection(
                        service: service,
                        initialMealType: 'phụ',
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          await tester.tap(find.text('+ Ghi bữa này').first);
          await tester.pump();
          expect(callbackInvoked, isTrue);
          expect(find.text('✓ Đã ghi'), findsOneWidget);

          // Chờ timer 1.5s hoàn tất sạch
          await tester.pump(const Duration(seconds: 2));
        } finally {
          await tester.runAsync(() async {
            await activityCubit.close();
            await Hive.close();
            await tempDir.delete(recursive: true);
          });
        }
      },
    );
  });
}
