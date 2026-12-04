import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:hive/hive.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../core/utils/date_utils.dart';
import '../../auth/data/auth_service.dart';
import 'daily_activity.dart';
import 'meal_service.dart';

/// Mốc bộ đếm bước của thiết bị, lưu thưa (khi app vào nền / đổi ngày / dừng) trong box `meta`.
///
/// [net] là số bước đã lưu của [userId] tại thời điểm ghi mốc. Khi mở lại app:
/// bước offline = (rawHiệnTại − [raw]) − (sốBướcĐãLưu − [net]) ⇒ không đếm lặp
/// kể cả khi app bị tắt đột ngột sau lần ghi Hive cuối.
class StepCursor {
  const StepCursor({
    required this.raw,
    required this.at,
    required this.dayKey,
    required this.userId,
    required this.net,
  });

  final int raw;
  final DateTime at;
  final String dayKey;
  final String userId;
  final int net;

  Map<String, dynamic> toMap() => {
    'raw': raw,
    'at': at.millisecondsSinceEpoch,
    'day': dayKey,
    'uid': userId,
    'net': net,
  };

  static StepCursor? fromMap(Object? m) {
    if (m is! Map) return null;
    final raw = m['raw'];
    final at = m['at'];
    final day = m['day'];
    final uid = m['uid'];
    final net = m['net'];
    if (raw is! int ||
        at is! int ||
        day is! String ||
        uid is! String ||
        net is! int) {
      return null;
    }
    return StepCursor(
      raw: raw,
      at: DateTime.fromMillisecondsSinceEpoch(at),
      dayKey: day,
      userId: uid,
      net: net,
    );
  }
}

/// Lưu trữ hoạt động ngày (Hive) cho bước chân / quãng đường / phút vận động.
///
/// KHÔNG đọc cảm biến: việc nghe Pedometer + GPS thuộc DUY NHẤT về
/// `StepTrackingProvider` (single-writer cho số liệu vận động hôm nay).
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

  /// Calo tiêu hao ước tính từ số bước khi chưa có cân nặng (không phải đo trực tiếp).
  static const double kcalPerStep = 0.04;

  /// Khóa mốc bộ đếm cảm biến (cấp thiết bị) trong box `meta`.
  static const String cursorKey = 'trk_cursor';

  String get _uid => _auth.currentUserId ?? '';

  /// uid đang đăng nhập ('' nếu chưa có).
  String get userId => _uid;

  double caloriesBurnedFromSteps(int steps) => steps * kcalPerStep;

  /// Xin quyền "Hoạt động thể chất" (Android 10+). Nền tảng khác: true.
  Future<bool> ensurePermission() async {
    if (kIsWeb || !Platform.isAndroid) return true;
    try {
      final status = await Permission.activityRecognition.request();
      return status.isGranted;
    } catch (_) {
      return false;
    }
  }

  // ---------------------------------------------------------------------------
  // Mốc bộ đếm cảm biến
  // ---------------------------------------------------------------------------

  StepCursor? readCursor() {
    try {
      return StepCursor.fromMap(_meta.get(cursorKey));
    } catch (_) {
      return null;
    }
  }

  Future<void> writeCursor(StepCursor c) => _meta.put(cursorKey, c.toMap());

  // ---------------------------------------------------------------------------
  // Đọc / ghi hoạt động ngày
  // ---------------------------------------------------------------------------

  DailyActivity? storedFor(DateTime day, {String? userId}) =>
      _activities.get(DailyActivity.buildId(userId ?? _uid, day));

  DailyActivity? storedToday() => storedFor(DateTime.now());

  /// Ghi hoạt động của ngày [day]. Field null → giữ giá trị đang lưu.
  /// - `caloriesBurned` null: nếu có truyền `steps` → steps × 0.04, ngược lại giữ giá trị cũ.
  /// - `caloriesEaten` luôn cộng dồn lại từ MealLog của ngày đó.
  /// Bản ghi hiện có được đọc SAU khi tính xong calo ăn vào để không ghi đè số bước mới hơn.
  Future<DailyActivity> saveDay(
    DateTime day, {
    String? userId,
    int? steps,
    double? distanceKm,
    int? activeMinutes,
    double? caloriesBurned,
  }) async {
    final uid = userId ?? _uid;
    final now = DateTime.now();
    final id = DailyActivity.buildId(uid, day);
    final eatenFromMeals = uid == _uid
        ? await _meals.dailyCaloriesEaten(day)
        : null;
    final existing = _activities.get(id);
    final s = steps ?? existing?.steps ?? 0;
    final burned =
        caloriesBurned ??
        (steps == null
            ? (existing?.caloriesBurned ?? caloriesBurnedFromSteps(s))
            : caloriesBurnedFromSteps(s));
    final activity = DailyActivity(
      id: id,
      userId: uid,
      date: startOfDay(day),
      steps: s < 0 ? 0 : s,
      caloriesBurned: burned.isFinite && burned > 0 ? burned : 0,
      caloriesEaten: eatenFromMeals ?? existing?.caloriesEaten ?? 0,
      updatedAt: now,
      distanceKm: distanceKm ?? existing?.distanceKm ?? 0,
      activeMinutes: activeMinutes ?? existing?.activeMinutes ?? 0,
    );
    await _activities.put(id, activity);
    return activity;
  }

  /// Ghi lại hoạt động hôm nay (xem [saveDay]).
  Future<DailyActivity> updateToday({
    int? steps,
    double? distanceKm,
    int? activeMinutes,
    double? caloriesBurned,
  }) => saveDay(
    DateTime.now(),
    steps: steps,
    distanceKm: distanceKm,
    activeMinutes: activeMinutes,
    caloriesBurned: caloriesBurned,
  );

  /// Hoạt động hôm nay từ Hive (làm mới calo ăn vào). Không đọc cảm biến.
  Future<DailyActivity> getTodayActivity() => updateToday();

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
