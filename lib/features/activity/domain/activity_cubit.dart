import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/utils/date_utils.dart';
import '../data/daily_activity.dart';
import '../data/meal_log.dart';
import '../data/meal_service.dart';
import '../data/step_service.dart';

abstract class ActivityState {
  const ActivityState();
}

class ActivityInitial extends ActivityState {
  const ActivityInitial();
}

class ActivityLoading extends ActivityState {
  const ActivityLoading();
}

class ActivityLoaded extends ActivityState {
  final DailyActivity todayActivity;
  final List<DailyActivity> weekActivities;
  final List<MealLog> todayMeals;
  const ActivityLoaded(
    this.todayActivity,
    this.weekActivities,
    this.todayMeals,
  );
}

class ActivityError extends ActivityState {
  final String message;
  const ActivityError(this.message);
}

/// Quáº£n lÃ½ bá»¯a Äƒn, calo Äƒn vÃ o vÃ  dá»¯ liá»‡u 7 ngÃ y.
///
/// KHÃ”NG nghe cáº£m biáº¿n: sá»‘ bÆ°á»›c/quÃ£ng Ä‘Æ°á»ng/phÃºt váº­n Ä‘á»™ng realtime do
/// `StepTrackingProvider` (writer duy nháº¥t) ghi Hive rá»“i Ä‘áº©y sang qua [applyLiveToday].
class ActivityCubit extends Cubit<ActivityState> {
  ActivityCubit(this._steps, this._meals) : super(const ActivityInitial());

  final StepService _steps;
  final MealService _meals;

  /// Gá»i sau khi dá»¯ liá»‡u thay Ä‘á»•i (cáº­p nháº­t Ä‘á» xuáº¥t UC08).
  Future<void> Function()? onDataChanged;

  List<DailyActivity> _week = const [];

  Future<void> loadToday() async {
    emit(const ActivityLoading());
    try {
      final today = await _steps.updateToday();
      final meals = await _meals.getMealsByDate(DateTime.now());
      _week = await _steps.getWeek();
      emit(ActivityLoaded(today, _week, meals));
      await onDataChanged?.call();
    } catch (_) {
      emit(const ActivityError('KhÃ´ng thá»ƒ táº£i dá»¯ liá»‡u váº­n Ä‘á»™ng'));
    }
  }

  /// Táº£i láº¡i sá»‘ liá»‡u sau khi dá»¯ liá»‡u remote Ä‘Æ°á»£c Ã¡p vÃ o Hive (khÃ´ng kÃ­ch hoáº¡t onDataChanged/sync).
  Future<void> refresh() async {
    if (state is! ActivityLoaded) return;
    try {
      final today = await _steps.updateToday();
      final meals = await _meals.getMealsByDate(DateTime.now());
      _week = await _steps.getWeek();
      emit(ActivityLoaded(today, _week, meals));
    } catch (_) {
      // Giá»¯ nguyÃªn tráº¡ng thÃ¡i hiá»‡n táº¡i náº¿u lá»—i Ä‘á»c.
    }
  }

  Future<void> loadWeek() async {
    try {
      _week = await _steps.getWeek();
      final current = state;
      if (current is ActivityLoaded) {
        emit(ActivityLoaded(current.todayActivity, _week, current.todayMeals));
      } else {
        await loadToday();
      }
    } catch (_) {
      emit(const ActivityError('KhÃ´ng thá»ƒ táº£i dá»¯ liá»‡u tuáº§n'));
    }
  }

  /// Nháº­n báº£n ghi hÃ´m nay vá»«a Ä‘Æ°á»£c `StepTrackingProvider` lÆ°u Hive: cáº­p nháº­t tháº» hÃ´m nay
  /// vÃ  cá»™t hÃ´m nay trong biá»ƒu Ä‘á»“ 7 ngÃ y mÃ  KHÃ”NG Ä‘á»c láº¡i Hive, KHÃ”NG gá»i [onDataChanged]
  /// (trÃ¡nh sinh láº¡i Ä‘á» xuáº¥t + Ä‘á»“ng bá»™ má»—i vÃ i giÃ¢y).
  void applyLiveToday(DailyActivity today) {
    if (isClosed) return;
    final current = state;
    if (current is! ActivityLoaded) return;
    if (!isSameDay(today.date, current.todayActivity.date)) {
      // ÄÃ£ sang ngÃ y má»›i: táº£i láº¡i Ä‘áº§y Ä‘á»§ (bá»¯a Äƒn, tuáº§n) cho ngÃ y má»›i.
      unawaited(refresh());
      return;
    }
    final week = [
      for (final a in current.weekActivities)
        isSameDay(a.date, today.date) ? today : a,
    ];
    _week = week;
    emit(ActivityLoaded(today, week, current.todayMeals));
  }

  Future<void> addMeal({
    required String mealType,
    required String name,
    required double calories,
  }) async {
    if (name.trim().isEmpty || calories < 0 || calories > 5000) {
      emit(
        const ActivityError(
          'TÃªn mÃ³n khÃ´ng Ä‘Æ°á»£c trá»‘ng vÃ  calo pháº£i tá»« 0 Ä‘áº¿n 5000',
        ),
      );
      return;
    }
    try {
      await _meals.addMeal(
        _meals.buildMeal(
          mealType: mealType,
          name: name.trim(),
          calories: calories,
        ),
      );
      final today = await _steps.updateToday();
      final meals = await _meals.getMealsByDate(DateTime.now());
      _week = await _steps.getWeek();
      emit(ActivityLoaded(today, _week, meals));
      await onDataChanged?.call();
    } catch (_) {
      emit(const ActivityError('KhÃ´ng thá»ƒ lÆ°u bá»¯a Äƒn'));
    }
  }
}
