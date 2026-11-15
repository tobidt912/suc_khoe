import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:hive/hive.dart';
import 'package:pedometer/pedometer.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../core/utils/date_utils.dart';
import '../../auth/data/auth_service.dart';
import 'daily_activity.dart';
import 'meal_service.dart';

class StepService {
  StepService({
    required Box<DailyActivity> activities,
    required Box<dynamic> meta,
    required AuthService auth,
    required MealService meals,
  }) : _activities = activities,
       _meta = meta,
       _auth = auth,
       _meals = meals;

  final Box<DailyActivity> _activities;
  final Box<dynamic> _meta;
  final AuthService _auth;
  final MealService _meals;

  /// Calo tiêu hao ước tính từ số bước (không phải đo trực tiếp).
  static const double kcalPerStep = 0.04;

  String get _uid => _auth.currentUserId ?? '';

  double caloriesBurnedFromSteps(int steps) => steps * kcalPerStep;

  Future<bool> ensurePermission() async {
    if (kIsWeb || !Platform.isAndroid) return true;
    final status = await Permission.activityRecognition.request();
    return status.isGranted;
  }

  /// Cảm biến Android trả số bước TỪ LÚC KHỞI ĐỘNG MÁY; quy đổi về số bước hôm nay
  /// bằng mốc (baseline) lưu trong box meta. Số bước tính từ lần đọc đầu tiên trong ngày.
  int _todayFromRaw(int raw) {
    final today = DailyActivity.dateKey(DateTime.now());
    final baseKey = 'stepBase_$today';
    final stored = storedToday()?.steps ?? 0;
    var base = _meta.get(baseKey) as int?;
    if (base == null || raw < base) {
      // Lần đọc đầu trong ngày, hoặc máy vừa khởi động lại (bộ đếm về 0).
      base = raw - stored;
      _meta.put(baseKey, base);
    }
    final steps = raw - base;
    return steps < 0 ? 0 : steps;
  }

  /// Luồng số bước hôm nay (rỗng nếu thiếu quyền hoặc máy không có cảm biến).
  Stream<int> get stepsStream async* {
    if (!await ensurePermission()) return;
    yield* Pedometer.stepCountStream
        .map((e) => _todayFromRaw(e.steps))
        .handleError((Object _) {});
  }

  DailyActivity? storedToday() {
    final uid = _uid;
    return _activities.get(DailyActivity.buildId(uid, DateTime.now()));
  }

  Future<int> getTodaySteps() async {
    try {
      if (await ensurePermission()) {
        final raw = await Pedometer.stepCountStream.first.timeout(
          const Duration(seconds: 3),
        );
        return _todayFromRaw(raw.steps);
      }
    } catch (_) {
      // Không có cảm biến / hết thời gian chờ: dùng số đã lưu.
    }
    return storedToday()?.steps ?? 0;
  }

  /// Ghi lại hoạt động hôm nay (bước + calo tiêu hao ước tính + calo ăn vào cộng dồn từ MealLog).
  Future<DailyActivity> updateToday({int? steps}) async {
    final now = DateTime.now();
    final uid = _uid;
    final id = DailyActivity.buildId(uid, now);
    final existing = _activities.get(id);
    final s = steps ?? existing?.steps ?? 0;
    final eaten = await _meals.dailyCaloriesEaten(now);
    final activity = DailyActivity(
      id: id,
      userId: uid,
      date: startOfDay(now),
      steps: s,
      caloriesBurned: caloriesBurnedFromSteps(s),
      caloriesEaten: eaten,
      updatedAt: now,
    );
    await _activities.put(id, activity);
    return activity;
  }

  Future<DailyActivity> getTodayActivity() async {
    final steps = await getTodaySteps();
    return updateToday(steps: steps);
  }

  /// 7 ngày gần nhất (cũ -> mới). Ngày chưa có dữ liệu bước = 0 bước.
  Future<List<DailyActivity>> getWeek() async {
    final uid = _uid;
    final today = startOfDay(DateTime.now());
    final result = <DailyActivity>[];
    for (var i = 6; i >= 0; i--) {
      final day = today.subtract(Duration(days: i));
      final id = DailyActivity.buildId(uid, day);
      final stored = _activities.get(id);
      final eaten = await _meals.dailyCaloriesEaten(day);
      result.add(
        stored?.copyWith(caloriesEaten: eaten) ??
            DailyActivity(
              id: id,
              userId: uid,
              date: day,
              steps: 0,
              caloriesBurned: 0,
              caloriesEaten: eaten,
              updatedAt: day,
            ),
      );
    }
    return result;
  }
}
