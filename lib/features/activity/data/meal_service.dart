import 'package:hive/hive.dart';
import 'package:uuid/uuid.dart';

import '../../../core/utils/date_utils.dart';
import '../../auth/data/auth_service.dart';
import 'meal_log.dart';

class MealService {
  MealService({required Box<MealLog> box, required AuthService auth})
    : _box = box,
      _auth = auth;

  final Box<MealLog> _box;
  final AuthService _auth;

  String get _uid => _auth.currentUserId ?? '';

  Future<void> addMeal(MealLog m) async {
    await _box.put(m.id, m);
  }

  /// Xóa mềm một bữa ăn (đánh dấu isDeleted để đồng bộ xóa lên Firestore).
  Future<void> deleteMeal(String id) async {
    final existing = _box.get(id);
    if (existing == null || existing.userId != _uid || existing.isDeleted) {
      return;
    }
    await _box.put(
      id,
      MealLog(
        id: existing.id,
        userId: existing.userId,
        date: existing.date,
        mealType: existing.mealType,
        name: existing.name,
        calories: existing.calories,
        createdAt: existing.createdAt,
        updatedAt: DateTime.now(),
        isDeleted: true,
        isSynced: false,
      ),
    );
  }

  /// Tạo MealLog mới cho ngày hôm nay (hoặc ngày `date`).
  MealLog buildMeal({
    required String mealType,
    required String name,
    required double calories,
    DateTime? date,
  }) {
    final now = DateTime.now();
    return MealLog(
      id: const Uuid().v4(),
      userId: _uid,
      date: startOfDay(date ?? now),
      mealType: mealType,
      name: name,
      calories: calories,
      createdAt: now,
      updatedAt: now,
    );
  }

  Future<List<MealLog>> getMealsByDate(DateTime date) async {
    final uid = _uid;
    final list =
        _box.values
            .where(
              (m) => m.userId == uid && !m.isDeleted && isSameDay(m.date, date),
            )
            .toList()
          ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return list;
  }

  Future<double> dailyCaloriesEaten(DateTime date) async {
    final meals = await getMealsByDate(date);
    return meals.fold<double>(0, (sum, m) => sum + m.calories);
  }
}
