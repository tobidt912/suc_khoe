import 'package:hive/hive.dart';

import '../core/hive/hive_init.dart';
import '../core/sync/sync_service.dart';
import '../core/update/app_update_service.dart';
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
import '../features/gamification/gamification.dart';
import '../features/nutrition/data/ai_food_advisor_service.dart';
import '../features/nutrition/data/food_suggestion_service.dart';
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
    required this.activitiesBox,
    required this.mealsBox,
    required this.foodSuggestions,
    required this.aiFoodAdvisor,
    required this.gamification,
    required this.updates,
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

  /// Box Hive dùng trực tiếp (chỉ đọc) cho GamificationCubit.
  final Box<DailyActivity> activitiesBox;
  final Box<MealLog> mealsBox;

  /// Đề xuất món ăn Việt theo calo còn lại, BMI, huyết áp, đường huyết.
  final FoodSuggestionService foodSuggestions;

  /// Trợ lý thực đơn AI (Gemini qua Cloudflare Worker Proxy, fallback ngoại tuyến).
  final AiFoodAdvisorService aiFoodAdvisor;

  /// Lưu thử thách & huy chương (JSON trong box `meta`, khóa `gam_*_<uid>`).
  final GamificationService gamification;

  /// Kiểm tra bản cập nhật qua GitHub Releases.
  final AppUpdateService updates;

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
    // Trong app, RecordCubit.onDataChanged tạo lại đề xuất sau khi lưu hoặc xóa.
    // Không gắn thêm callback tạo đề xuất ở tầng lưu trữ.

    final foodSuggestions = FoodSuggestionService(
      records: records,
      meals: meals,
      prefs: prefs,
      heightCm: () => recommendations.heightCm,
      thresholds: thresholds,
    );
    final aiFoodAdvisor = AiFoodAdvisorService(
      offlineService: foodSuggestions,
      metaBox: meta,
      auth: auth,
    );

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
      activitiesBox: activitiesBox,
      mealsBox: mealsBox,
      foodSuggestions: foodSuggestions,
      aiFoodAdvisor: aiFoodAdvisor,
      gamification: GamificationService(metaBox: meta),
      updates: AppUpdateService(metaBox: meta),
    );
  }
}
