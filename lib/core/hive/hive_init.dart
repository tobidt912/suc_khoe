import 'package:hive_flutter/hive_flutter.dart';

import '../../features/activity/data/daily_activity.dart';
import '../../features/activity/data/meal_log.dart';
import '../../features/alerts/data/alert.dart';
import '../../features/alerts/data/threshold.dart';
import '../../features/recommendations/data/recommendation.dart';
import '../../features/records/data/health_record.dart';

class HiveBoxes {
  static const String records = 'records';
  static const String thresholds = 'thresholds';
  static const String alerts = 'alerts';
  static const String meta = 'meta';
  static const String activities = 'activities';
  static const String meals = 'meals';
  static const String recommendations = 'recommendations';
}

/// Khởi tạo Hive, đăng ký 6 adapter viết tay (typeId 0-5) và mở 7 box.
Future<void> initHive() async {
  await Hive.initFlutter();
  Hive.registerAdapter(HealthRecordAdapter());
  Hive.registerAdapter(ThresholdAdapter());
  Hive.registerAdapter(AlertAdapter());
  Hive.registerAdapter(DailyActivityAdapter());
  Hive.registerAdapter(MealLogAdapter());
  Hive.registerAdapter(RecommendationAdapter());

  await Hive.openBox<HealthRecord>(HiveBoxes.records);
  await Hive.openBox<Threshold>(HiveBoxes.thresholds);
  await Hive.openBox<Alert>(HiveBoxes.alerts);
  await Hive.openBox<dynamic>(HiveBoxes.meta);
  await Hive.openBox<DailyActivity>(HiveBoxes.activities);
  await Hive.openBox<MealLog>(HiveBoxes.meals);
  await Hive.openBox<Recommendation>(HiveBoxes.recommendations);
}
