import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';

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

class ActivityCubit extends Cubit<ActivityState> {
  ActivityCubit(this._steps, this._meals) : super(const ActivityInitial());

  final StepService _steps;
  final MealService _meals;

  /// Gọi sau khi dữ liệu thay đổi (cập nhật đề xuất UC08).
  Future<void> Function()? onDataChanged;

  StreamSubscription<int>? _sub;
  List<DailyActivity> _week = const [];

  Future<void> loadToday() async {
    emit(const ActivityLoading());
    try {
      final today = await _steps.getTodayActivity();
      final meals = await _meals.getMealsByDate(DateTime.now());
      _week = await _steps.getWeek();
      emit(ActivityLoaded(today, _week, meals));
      _listenSteps();
      await onDataChanged?.call();
    } catch (_) {
      emit(const ActivityError('Không thể tải dữ liệu vận động'));
    }
  }

  /// Tải lại số liệu sau khi dữ liệu remote được áp vào Hive (không kích hoạt onDataChanged/sync).
  Future<void> refresh() async {
    if (state is! ActivityLoaded) return;
    try {
      final today = await _steps.getTodayActivity();
      final meals = await _meals.getMealsByDate(DateTime.now());
      _week = await _steps.getWeek();
      emit(ActivityLoaded(today, _week, meals));
    } catch (_) {
      // Giữ nguyên trạng thái hiện tại nếu lỗi đọc.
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
      emit(const ActivityError('Không thể tải dữ liệu tuần'));
    }
  }

  void _listenSteps() {
    _sub ??= _steps.stepsStream.listen((steps) async {
      try {
        final today = await _steps.updateToday(steps: steps);
        final current = state;
        if (current is ActivityLoaded) {
          emit(
            ActivityLoaded(today, current.weekActivities, current.todayMeals),
          );
        }
      } catch (_) {
        // Bỏ qua lỗi ghi tạm thời của luồng bước chân.
      }
    }, onError: (_) {});
  }

  Future<void> addMeal({
    required String mealType,
    required String name,
    required double calories,
  }) async {
    if (name.trim().isEmpty || calories < 0 || calories > 5000) {
      emit(
        const ActivityError(
          'Tên món không được trống và calo phải từ 0 đến 5000',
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
      emit(const ActivityError('Không thể lưu bữa ăn'));
    }
  }

  @override
  Future<void> close() async {
    await _sub?.cancel();
    return super.close();
  }
}
