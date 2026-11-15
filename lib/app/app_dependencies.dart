import 'package:hive/hive.dart';

import '../core/hive/hive_init.dart';
import '../core/sync/sync_service.dart';
import '../core/utils/user_prefs.dart';
import '../features/activity/data/daily_activity.dart';
import '../features/activity/data/meal_log.dart';
import '../features/activity/data/meal_service.dart';
import '../features/activity/data/step_service.dart';
import '../features/alerts/data/alert.dart';
import '../features/alerts/data/alert_service.dart';
import '../features/alerts/data/threshold.dart';
import '../features/alerts/data/threshold_service.dart';
import '../features/auth/data/auth_service.dart';
import '../features/recommendations/data/recommendation.dart';
import '../features/recommendations/data/recommendation_service.dart';
import '../features/records/data/health_record.dart';
import '../features/records/data/record_repository.dart';
import '../features/scan/data/device_ocr_service.dart';

/// Nơi duy nhất khởi tạo và nối các service (composition root).
class AppDependencies {
  AppDependencies._({
    required this.metaBox,
    required this.prefs,
    required this.auth,
    required this.thresholds,
    required this.alerts,
    required this.records,
    required this.meals,
    required this.steps,
    required this.recommendations,
    required this.ocr,
    required this.sync,
  });

  final Box<dynamic> metaBox;
  final UserPrefs prefs;
  final AuthService auth;
  final ThresholdService thresholds;
  final AlertService alerts;
  final RecordRepository records;
  final MealService meals;
  final StepService steps;
  final RecommendationService recommendations;
  final DeviceOcrService ocr;
  final SyncService sync;

  /// Gọi sau khi Hive đã init và Firebase đã thử khởi tạo.
  factory AppDependencies.create({required bool firebaseConfigured}) {
    final meta = Hive.box<dynamic>(HiveBoxes.meta);
    final recordsBox = Hive.box<HealthRecord>(HiveBoxes.records);
    final thresholdsBox = Hive.box<Threshold>(HiveBoxes.thresholds);
    final alertsBox = Hive.box<Alert>(HiveBoxes.alerts);
    final activitiesBox = Hive.box<DailyActivity>(HiveBoxes.activities);
    final mealsBox = Hive.box<MealLog>(HiveBoxes.meals);
    final recsBox = Hive.box<Recommendation>(HiveBoxes.recommendations);

    final prefs = UserPrefs(metaBox: meta);
    final auth = AuthService(
      metaBox: meta,
      isFirebaseConfigured: firebaseConfigured,
    );
    final thresholds = ThresholdService(box: thresholdsBox, auth: auth);
    final alerts = AlertService(
      box: alertsBox,
      auth: auth,
      thresholds: thresholds,
    );
    final records = RecordRepository(
      box: recordsBox,
      auth: auth,
      alerts: alerts,
    );
    final meals = MealService(box: mealsBox, auth: auth);
    final steps = StepService(
      activities: activitiesBox,
      meta: meta,
      auth: auth,
      meals: meals,
    );
    final recommendations = RecommendationService(
      box: recsBox,
      meta: meta,
      auth: auth,
      records: records,
      steps: steps,
      thresholds: thresholds,
    );
    records.recommendations = recommendations;

    return AppDependencies._(
      metaBox: meta,
      prefs: prefs,
      auth: auth,
      thresholds: thresholds,
      alerts: alerts,
      records: records,
      meals: meals,
      steps: steps,
      recommendations: recommendations,
      ocr: DeviceOcrService(),
      sync: SyncService(
        auth: auth,
        records: recordsBox,
        thresholds: thresholdsBox,
        alerts: alertsBox,
        activities: activitiesBox,
        meals: mealsBox,
        recommendations: recsBox,
      ),
    );
  }
}
