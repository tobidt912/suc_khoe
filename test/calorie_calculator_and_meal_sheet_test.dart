import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:suc_khoe/app/theme/app_theme.dart';
import 'package:suc_khoe/features/activity/data/daily_activity.dart';
import 'package:suc_khoe/features/activity/data/meal_log.dart';
import 'package:suc_khoe/features/activity/data/meal_service.dart';
import 'package:suc_khoe/features/activity/data/step_service.dart';
import 'package:suc_khoe/features/activity/domain/activity_cubit.dart';
import 'package:suc_khoe/features/auth/data/auth_service.dart';
import 'package:suc_khoe/features/nutrition/nutrition.dart';
import 'package:suc_khoe/shared/widgets/home_nav_button.dart';
import 'package:suc_khoe/shared/widgets/smooth_page_route.dart';

void main() {
  group('CalorieCalculator (pure Dart)', () {
    test('normalizeViSearch bỏ dấu tiếng Việt chính xác', () {
      expect(normalizeViSearch('Phở bò tái'), 'pho bo tai');
      expect(normalizeViSearch('Đậu hũ sốt cà'), 'dau hu sot ca');
      expect(normalizeViSearch('  Cơm   Tấm  '), 'com tam');
    });

    test('calculateIngredientsTotal tính đúng kcal và đa lượng theo gram', () {
      final rice = kCommonIngredients.firstWhere(
        (e) => e.id == 'ing_com_trang',
      );
      final chicken = kCommonIngredients.firstWhere(
        (e) => e.id == 'ing_uc_ga',
      );
      final oil = kCommonIngredients.firstWhere((e) => e.id == 'ing_dau_an');

      final total = calculateIngredientsTotal([
        (ingredient: rice, grams: 150), // 195 kcal
        (ingredient: chicken, grams: 100), // 165 kcal
        (ingredient: oil, grams: 10), // 90 kcal
      ]);

      expect(total.kcal, closeTo(450, 0.01));
      expect(total.proteinG, closeTo(35.05, 0.01));
      expect(total.fatG, closeTo(14.05, 0.01));
    });

    test('calculateMacroCalories theo công thức 4P + 4C + 9F', () {
      expect(
        calculateMacroCalories(proteinG: 25, carbsG: 50, fatG: 10),
        closeTo(390, 1e-9),
      );
      expect(
        calculateMacroCalories(proteinG: -5, carbsG: 10, fatG: 0),
        closeTo(40, 1e-9),
      );
    });
  });

  group('CustomFoodStore & Meal delete (Hive)', () {
    late Directory tempDir;
    late Box<dynamic> meta;
    late Box<DailyActivity> activities;
    late Box<MealLog> mealsBox;
    late AuthService auth;
    late MealService meals;
    late StepService steps;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('suc_khoe_calc_');
      Hive.init(tempDir.path);
      if (!Hive.isAdapterRegistered(3)) {
        Hive.registerAdapter(DailyActivityAdapter());
      }
      if (!Hive.isAdapterRegistered(4)) {
        Hive.registerAdapter(MealLogAdapter());
      }
      meta = await Hive.openBox<dynamic>('meta_calc');
      activities = await Hive.openBox<DailyActivity>('act_calc');
      mealsBox = await Hive.openBox<MealLog>('meals_calc');
      auth = AuthService(metaBox: meta, isFirebaseConfigured: false);
      meals = MealService(box: mealsBox, auth: auth);
      steps = StepService(
        activities: activities,
        meta: meta,
        auth: auth,
        meals: meals,
      );
    });

    tearDown(() async {
      await Hive.close();
      try {
        await tempDir.delete(recursive: true);
      } catch (_) {}
    });

    test('CustomFoodStore lưu, đọc và xóa món tự tạo', () async {
      final store = CustomFoodStore(meta);
      expect(store.load(), isEmpty);

      await store.upsert(
        const CustomFoodItem(
          id: 'c1',
          name: 'Cơm gà xối mỡ',
          serving: '1 đĩa',
          kcal: 620,
          proteinG: 32,
          carbsG: 70,
          fatG: 22,
        ),
      );
      final loaded = store.load();
      expect(loaded.length, 1);
      expect(loaded.single.name, 'Cơm gà xối mỡ');
      expect(loaded.single.kcal, 620);

      await store.remove('c1');
      expect(store.load(), isEmpty);
    });

    test('ActivityCubit.deleteMeal xóa mềm và trừ lại calo ăn vào', () async {
      final cubit = ActivityCubit(steps, meals);
      await cubit.loadToday();
      await cubit.addMeal(mealType: 'trưa', name: 'Cơm gà', calories: 550);
      var state = cubit.state as ActivityLoaded;
      expect(state.todayMeals.length, 1);
      expect(state.todayActivity.caloriesEaten, 550);

      final id = state.todayMeals.single.id;
      await cubit.deleteMeal(id);
      state = cubit.state as ActivityLoaded;
      expect(state.todayMeals, isEmpty);
      expect(state.todayActivity.caloriesEaten, 0);
      expect(mealsBox.get(id)?.isDeleted, isTrue);
      await cubit.close();
    });
  });

  group('AddMealSheet & iOS Navigation (Widget)', () {
    late Directory tempDir;
    late Box<dynamic> meta;
    late Box<DailyActivity> activities;
    late Box<MealLog> mealsBox;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('suc_khoe_meal_ui_');
      Hive.init(tempDir.path);
      if (!Hive.isAdapterRegistered(3)) {
        Hive.registerAdapter(DailyActivityAdapter());
      }
      if (!Hive.isAdapterRegistered(4)) {
        Hive.registerAdapter(MealLogAdapter());
      }
      meta = await Hive.openBox<dynamic>('meta_ui', bytes: Uint8List(0));
      activities = await Hive.openBox<DailyActivity>(
        'act_ui',
        bytes: Uint8List(0),
      );
      mealsBox = await Hive.openBox<MealLog>('meals_ui', bytes: Uint8List(0));
    });

    tearDown(() async {
      await Hive.close();
      try {
        await tempDir.delete(recursive: true);
      } catch (_) {}
    });

    testWidgets(
      'AddMealSheet tìm món không dấu và chuyển sang tab Tính calo không lỗi tràn giao diện',
      (tester) async {
        tester.view.physicalSize = const Size(1170, 2532);
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.reset);

        final auth = AuthService(metaBox: meta, isFirebaseConfigured: false);
        final meals = MealService(box: mealsBox, auth: auth);
        final steps = StepService(
          activities: activities,
          meta: meta,
          auth: auth,
          meals: meals,
        );
        final cubit = ActivityCubit(steps, meals);
        addTearDown(cubit.close);

        await tester.pumpWidget(
          BlocProvider<ActivityCubit>.value(
            value: cubit,
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: Scaffold(
                body: Builder(
                  builder: (ctx) => Center(
                    child: ElevatedButton(
                      onPressed: () => showAddMealSheet(ctx),
                      child: const Text('Mở ghi bữa ăn'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Mở ghi bữa ăn'));
        await tester.pumpAndSettle();
        expect(find.text('Ghi bữa ăn'), findsOneWidget);
        expect(find.text('Tính calo'), findsOneWidget);

        // Tìm kiếm không dấu trên 100+ món Việt
        await tester.enterText(find.byType(TextField).first, 'pho');
        await tester.pumpAndSettle();
        expect(find.textContaining('Phở'), findsWidgets);

        // Chuyển sang tab Tính calo -> chế độ Đạm/Bột/Béo
        await tester.tap(find.text('Tính calo'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Theo Đạm · Bột · Béo'));
        await tester.pumpAndSettle();
        expect(find.text('0 kcal'), findsOneWidget);

        await tester.drag(find.byType(ListView).first, const Offset(0, -180));
        await tester.pumpAndSettle();
        final fields = find.byType(TextField);
        expect(fields, findsNWidgets(4)); // Tên món + Đạm + Tinh bột + Béo
        await tester.enterText(fields.at(1), '25');
        await tester.enterText(fields.at(2), '50');
        await tester.enterText(fields.at(3), '10');
        await tester.pumpAndSettle();
        expect(find.text('390 kcal'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'buildSmoothRoute dùng CupertinoPageRoute trên iOS và HomeActionButton pop về màn gốc',
      variant: TargetPlatformVariant.only(TargetPlatform.iOS),
      (tester) async {
        final route = buildSmoothRoute<void>(const SizedBox.shrink());
        expect(route, isA<CupertinoPageRoute<void>>());

        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (ctx) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () => Navigator.of(ctx).push(
                      buildSmoothRoute<void>(
                        Scaffold(
                          appBar: AppBar(
                            title: const Text('Trang con'),
                            actions: const [HomeActionButton()],
                          ),
                        ),
                      ),
                    ),
                    child: const Text('Đi tới trang con'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Đi tới trang con'));
        await tester.pumpAndSettle();
        expect(find.text('Trang con'), findsOneWidget);

        await tester.tap(find.byTooltip('Về trang chủ'));
        await tester.pumpAndSettle();
        expect(find.text('Đi tới trang con'), findsOneWidget);
      },
    );
  });
}
