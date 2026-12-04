# Kiến trúc kỹ thuật & phân chia Task — 6 tính năng mới (Phase 1)

> Tài liệu thiết kế, KHÔNG phải code. Phạm vi: `D:\suc_khoe`. Không đụng `.env`, `lib/firebase_options.dart`, `android/app/google-services.json`.
> Tác giả: architect (swarm). Căn cứ: đọc codebase tại commit `1b2a81b init`.

---

## 0. Hiện trạng quan trọng (đã đọc code)

| Điểm | Hiện trạng | Hệ quả thiết kế |
|---|---|---|
| State | 6 Cubit tạo trong `_SucKhoeAppState` (`app.dart`), cung cấp qua `MultiBlocProvider`; `AppDependencies` là composition root. | Provider mới (`ChangeNotifierProvider.value`) cũng tạo & dispose trong `_SucKhoeAppState`, bọc cùng cây. |
| Bước chân | `ActivityCubit._listenSteps()` tự subscribe `StepService.stepsStream` (Pedometer) và ghi Hive qua `updateToday`. `loadToday/refresh` lại gọi `getTodayActivity()` → đọc `Pedometer.stepCountStream.first` (subscription thứ 2). | Nếu thêm provider mà giữ nguyên → **2 writer** cho `steps` → xung đột. Quy tắc mới: **StepTrackingProvider là chủ duy nhất của cảm biến & writer duy nhất của steps/distance/activeMinutes hôm nay**. |
| Baseline | `StepService._todayFromRaw`: `stepBase_<yyyy-MM-dd>` trong box `meta`, base = raw − stored. | Giữ cơ chế, công khai hóa + thêm `rebaseToStored()` cho import. |
| Race | `updateToday()` đọc `existing` **trước** `await _meals.dailyCaloriesEaten` rồi mới `put` → có thể ghi đè số bước mới hơn. | Sửa: đọc `existing` **sau** await. |
| Phút vận động | Không lưu; `StepProgressCircle` ước tính `steps/100`. | Thêm `activeMinutes` (Hive-only) + param tùy chọn cho widget. |
| Quãng đường | `UnitsUtils.formatDistanceFromSteps` cố định 0.75 m/bước. | Thêm `distanceKm` (Hive-only) tính theo stride/GPS. |
| Hive | 6 adapter viết tay typeId 0–5, ghi dạng `writeMap(toMap())`; `fromMap` dùng cast → thêm field mới **an toàn** nếu đọc kiểu `(m['x'] as num?) ?? 0`. 7 box. | Không thêm adapter/typeId mới. Gamification lưu JSON string trong box `meta`. |
| Firestore | `isValidActivity` dùng `keys().hasOnly([...])`. `SyncService._push*` liệt kê field tường minh. | Field mới của `DailyActivity` **không bao giờ** được đẩy lên Firestore → không cần sửa `firestore.rules`. Gamification không đồng bộ cloud (local + export/import). |
| Export | `extension SyncDataManagement on SyncService` trong `data_management_service.dart`: keys `app, exportedAt, account, profile, healthRecords, meals, dailyActivities, thresholds, alerts, recommendations`. Thiếu: `updatedAt` (meal/activity), `recordId` (alert), `id` (threshold – suy ra được bằng `Threshold.buildId`). | Giữ nguyên keys; chỉ **bổ sung** `schemaVersion: 2`, `gamification`, và field tùy chọn trong item. Import chấp nhận cả file cũ (không có `schemaVersion` ⇒ v1). |
| Làm mới UI | `SyncService.remoteChanges` (broadcast) → `app.dart._onRemoteChanged` debounce 300 ms refresh cubit. `_remoteChanges` private, `syncAll()` bỏ qua nếu `_running`. | Thêm `notifyLocalChanges()` công khai + cơ chế rerun cho `syncAll` để import tái dùng đường refresh sẵn có. |
| Hồ sơ | `prefs.gender` ∈ {'Nam','Nữ','Khác'}; chiều cao `RecommendationService.heightCm` (meta `heightCm`); cân nặng = HealthRecord `weight` gần nhất. | Dùng cho stride & calo. |

---

## 1. Package & cấu hình nền tảng

### 1.1 `pubspec.yaml` (dependencies)
Chạy `flutter pub add provider geolocator file_picker` để pub tự chọn bản mới nhất tương thích SDK `^3.13.5` (ghi lại version đã resolve vào PR). Ràng buộc tối thiểu tham khảo:
```yaml
  provider: ^6.1.2
  geolocator: ^13.0.0      # hoặc mới hơn do pub resolve
  file_picker: ^8.1.0      # hoặc mới hơn do pub resolve
```
Không thêm package nào khác (Haversine tự viết hoặc dùng `Geolocator.distanceBetween`; JSON dùng `dart:convert`). **Không** dùng permission_handler cho location (tránh 2 hệ quyền chồng nhau) — location dùng API của geolocator; `ACTIVITY_RECOGNITION` vẫn dùng permission_handler như hiện tại.

### 1.2 `android/app/src/main/AndroidManifest.xml`
Thêm cạnh các `uses-permission` hiện có:
```xml
<uses-permission android:name="android.permission.ACCESS_FINE_LOCATION" />
<uses-permission android:name="android.permission.ACCESS_COARSE_LOCATION" />
<!-- ACTIVITY_RECOGNITION đã có -->
<uses-feature android:name="android.hardware.location.gps" android:required="false" />
<uses-feature android:name="android.hardware.sensor.stepcounter" android:required="false" />
<uses-feature android:name="android.hardware.sensor.stepdetector" android:required="false" />
```
- **KHÔNG** thêm `ACCESS_BACKGROUND_LOCATION`, `FOREGROUND_SERVICE(_LOCATION)`: theo dõi GPS chỉ khi app ở foreground (tránh chính sách Play về vị trí nền; pin). Bước chân hardware `TYPE_STEP_COUNTER` vẫn cộng dồn khi app nền nên mở lại vẫn đúng tổng.
- `required="false"` để app cài được trên máy không GPS/không cảm biến bước.
- file_picker dùng Storage Access Framework → **không cần** quyền storage.
- Android 12+: người dùng có thể chỉ cấp vị trí *gần đúng* → xử lý `LocationAccuracyStatus.reduced` (xem §2.4).

### 1.3 `ios/Runner/Info.plist` (thư mục ios có tồn tại)
`NSLocationWhenInUseUsageDescription`, `NSMotionUsageDescription` (chuỗi tiếng Việt). Không thêm background modes.

---

## 2. Thiết kế từng tính năng

### 2.1 Mô hình dữ liệu dùng chung (Task T0)

**`DailyActivity`** (`lib/features/activity/data/daily_activity.dart`) — thêm 2 field Hive-only, giữ typeId 3:
```dart
final double distanceKm;   // default 0
final int activeMinutes;   // default 0
// toMap: 'distanceKm', 'activeMinutes'
// fromMap: (m['distanceKm'] as num?)?.toDouble() ?? 0, (m['activeMinutes'] as num?)?.toInt() ?? 0
// copyWith: thêm 2 tham số
```
Constructor dùng tham số tùy chọn có mặc định (`this.distanceKm = 0, this.activeMinutes = 0`) để mọi call-site cũ (SyncService, StepService.getWeek…) vẫn biên dịch.

**`UserPrefs`** (`lib/core/utils/user_prefs.dart`) — thêm:
```dart
static const String keyGpsTrackingEnabled = 'pref_gpsTrackingEnabled';
static const String keyCalibratedStrideM  = 'pref_calibratedStrideM';
bool get gpsTrackingEnabled;                 // default false
Future<void> setGpsTrackingEnabled(bool v);
double? get calibratedStrideM;               // null = chưa hiệu chỉnh
Future<void> setCalibratedStrideM(double? v);
```

### 2.2 StepTrackingProvider (Task T1 – lõi, T2 – UI)

#### Luồng dữ liệu (single-writer)
```mermaid
flowchart LR
  P["Pedometer.stepCountStream"] --> STP
  W["Pedometer.pedestrianStatusStream"] --> STP
  G["GpsTracker (geolocator)"] --> STP
  STP["StepTrackingProvider (ChangeNotifier)"] -- "notifyListeners (mỗi sự kiện)" --> UI["Consumer/select: ActivityScreen, Dashboard"]
  STP -- "flush ≤ mỗi 10s / ≥25 bước / pause / đổi ngày" --> SS["StepService.updateToday → Hive activities"]
  STP -- "onPersisted(today)" --> AC["ActivityCubit.applyLiveToday"]
  STP -- "onPersisted(today)" --> GC["GamificationCubit.onLiveActivity"]
  AC --> Dash["Dashboard (caloriesEaten, tuần, bữa ăn)"]
```
- Provider: **chỉ** nơi subscribe Pedometer & GPS. `ActivityCubit` bỏ `_listenSteps`/`_sub`; `loadToday()`/`refresh()` dùng `_steps.updateToday()` (không đọc Pedometer) → không còn subscription thứ 2.
- UI cần realtime (số bước, km, kcal, phút, trạng thái) đọc provider (`context.select`/`Consumer`) → cập nhật mỗi sự kiện mà không reload. UI cần bữa ăn/tuần đọc `ActivityCubit`.
- Provider **không** gọi `onDataChanged` của cubit mỗi tick (tránh bão `RecommendationCubit.refresh` + `syncAll`). `applyLiveToday` chỉ emit state mới (thay `todayActivity` + phần tử hôm nay trong `weekActivities`).

#### File & API (T1)
`lib/features/activity/tracking/activity_metrics.dart` (pure):
```dart
class ActivityMetrics {
  static const double defaultStrideM = 0.75;
  static const double kcalPerStepFallback = 0.04;          // = StepService.kcalPerStep
  /// Nam 0.415×h, Nữ 0.413×h, khác/null 0.414×h; clamp [0.45, 1.00] m; h null → 0.75
  static double strideFromHeight({double? heightCm, String? gender});
  /// calibrated nếu ∈ [0.40, 1.20], ngược lại strideFromHeight
  static double effectiveStride({double? heightCm, String? gender, double? calibratedStrideM});
  static double distanceKmFromSteps(int steps, double strideM);
  /// weightKg != null: 0.5 × kg × km (đi bộ); ngược lại steps × 0.04
  static double caloriesKcal({required int steps, required double distanceKm, double? weightKg});
  static int fallbackActiveMinutes(int steps) => (steps / 100).round();
}
```
`lib/features/activity/tracking/gps_noise_filter.dart` (pure, test được):
```dart
enum MotionClass { stationary, walking, running, fast, vehicle }
class GpsSample { final double lat, lng, accuracyM; final double? speedMps; final DateTime time; }
class GpsFilteredDelta { final double distanceM; final Duration dt; final double speedMps; final MotionClass motion; final bool highQuality; }
class GpsNoiseFilter {
  GpsNoiseFilter({this.maxAccuracyM = 25, this.calibrationAccuracyM = 15});
  GpsFilteredDelta? accept(GpsSample s);   // null = mẫu bị loại / chưa đủ dịch chuyển
  MotionClass get motion;  bool get inVehicle;
  void reset();
}
```
`lib/features/activity/tracking/gps_tracker.dart` (I/O, bọc geolocator):
```dart
enum GpsStatus { off, unsupported, serviceDisabled, permissionDenied, permissionDeniedForever, reducedAccuracy, acquiring, active, error }
class GpsTracker {
  Stream<GpsStatus> get statusStream;  GpsStatus get status;
  Stream<GpsFilteredDelta> get deltas;
  Future<GpsStatus> start({bool requestPermission = true}); // KHÔNG BAO GIỜ throw
  Future<void> stop();
  Future<bool> openLocationSettings();   // Geolocator.openLocationSettings
  Future<bool> openAppSettings();        // Geolocator.openAppSettings
  void dispose();
}
```
`lib/features/activity/tracking/step_fusion_engine.dart` (pure, toàn bộ thuật toán kết hợp – xem bên dưới):
```dart
enum StepSource { pedometer, gpsEstimate, none }
class FusionState { final int steps; final double distanceKm; final int activeMinutes; final int excludedSteps; final double strideM; final StepSource source; }
class StepFusionEngine {
  StepFusionEngine({required double strideM, required FusionState initial});
  FusionState onPedometerSteps(int todaySensorSteps, DateTime t);   // giá trị đã quy về "hôm nay"
  FusionState onGpsDelta(GpsFilteredDelta d, DateTime t);
  FusionState onPedestrianStatus(String status, DateTime t);        // 'walking'|'stopped'|'unknown'
  double? takeCalibratedStride();                                   // != null khi có mẫu hiệu chỉnh mới
  void updateStride(double strideM);
  FusionState resetForNewDay(FusionState initial);
}
```
`lib/features/activity/tracking/step_tracking_provider.dart`:
```dart
enum StepSensorStatus { initializing, active, permissionDenied, unavailable }
enum WalkingStatus { walking, stopped, unknown }
class StepTrackingProvider extends ChangeNotifier with WidgetsBindingObserver {
  StepTrackingProvider({
    required StepService steps,
    required UserPrefs prefs,
    required RecordRepository records,          // cân nặng gần nhất
    required double? Function() heightCm,        // deps.recommendations.heightCm
    GpsTracker? gps,                              // inject để test
  });
  // ---- state (getter) ----
  int get steps; double get distanceKm; double get caloriesKcal; int get activeMinutes;
  WalkingStatus get walkingStatus; StepSensorStatus get sensorStatus; GpsStatus get gpsStatus;
  bool get gpsEnabled; bool get inVehicle; double get currentSpeedKmh; double get strideM;
  StepSource get stepSource; DateTime get day; DailyActivity? get lastPersisted;
  // ---- điều khiển ----
  Future<void> start();                 // idempotent; KHÔNG tự chạy trong constructor (để widget_test an toàn)
  Future<void> stop();
  Future<bool> setGpsEnabled(bool enabled);   // lưu pref; trả trạng thái thực tế (false nếu bị từ chối)
  Future<void> reloadFromStore();       // sau import / remote change / đổi tài khoản: đọc lại Hive, rebase, reload hồ sơ
  Future<void> flush();                 // ghi Hive ngay
  void Function(DailyActivity today)? onPersisted;
}
```
Sửa `step_service.dart` (T1):
```dart
int todayFromRaw(int raw);                 // đổi _todayFromRaw → public (giữ logic baseline)
int? get lastRaw;                          // raw gần nhất đã thấy
Future<void> rebaseToStored();             // base = lastRaw − storedToday.steps (dùng sau import)
Stream<int> get rawStepStream;             // Pedometer.stepCountStream.map(e.steps) + permission, handleError
Stream<String> get pedestrianStatusStream; // Pedometer.pedestrianStatusStream.map(e.status), handleError
Future<DailyActivity> updateToday({int? steps, double? distanceKm, int? activeMinutes, double? caloriesBurned});
// – đọc existing SAU await dailyCaloriesEaten; field null → giữ giá trị existing
// – caloriesBurned null → caloriesBurnedFromSteps(s) như cũ
```
Sửa `activity_cubit.dart` (T1): bỏ `_listenSteps`, `_sub`; `loadToday/refresh` dùng `updateToday()`; thêm
```dart
void applyLiveToday(DailyActivity today); // chỉ khi state is ActivityLoaded; thay today + phần tử cùng ngày trong week
```
Chữ ký `addMeal(...)` **giữ nguyên** (T3 dùng).

#### Thuật toán kết hợp Pedometer + GPS
1. **Nguồn bước chính = Pedometer** (`TYPE_STEP_COUNTER`). `todaySensorSteps = StepService.todayFromRaw(raw)`; `steps = todaySensorSteps − excludedSteps (+ gpsEstimatedSteps nếu không có cảm biến)`. `steps` luôn **đơn điệu không giảm trong ngày** (trừ khi rebase do import).
2. **Lọc nhiễu GPS** (`GpsNoiseFilter`):
   - `LocationSettings`: `accuracy: high`, `distanceFilter: 5 m`; Android `AndroidSettings(intervalDuration: 3s)`.
   - Loại mẫu `accuracy > 25 m`, mẫu có `time` không tăng, mẫu đầu tiên chỉ làm anchor.
   - Jitter: `d = distanceBetween(anchor, s)`; nếu `d < max(5, 0.5×(accA+accS))` → không dịch anchor, không cộng quãng đường.
   - Teleport: `d/dt > 50 m/s` → loại.
   - Tốc độ = `s.speed` nếu hợp lệ (≥0) ngược lại `d/dt`; làm mượt EMA α=0.3.
   - Phân lớp: `<0.4 m/s` stationary · `≤2.5` walking · `≤4.5` running · `4.5–6.0` fast · `>6.0 m/s (21.6 km/h) liên tục ≥10 s` → **vehicle**; thoát vehicle khi `<2.5 m/s` liên tục ≥20 s (hysteresis).
   - `highQuality = accuracy ≤ 15 m && motion ∈ {walking, running}`.
3. **Lọc tốc độ đi xe**: khi `inVehicle`: mọi bước tăng thêm cộng vào `excludedSteps` (không tính), GPS distance không cộng. Không có GPS: nếu nhịp `Δsteps/Δt > 4.5 bước/s` (phi sinh lý) → phần vượt cộng vào `excludedSteps`. `excludedSteps` lưu meta `trk_excluded_<yyyy-MM-dd>` (qua `StepService`) để không mất khi khởi động lại.
4. **Quãng đường theo từng khoảng** giữa 2 sự kiện bước: có GPS `highQuality` trong khoảng → dùng GPS distance nhưng **kẹp** vào `[0.5×, 1.6×] × Δsteps × stride` khi Δsteps > 0; không có → `Δsteps × stride`. Cộng dồn `distanceKm` (không tính lại từ đầu → không double-count).
5. **Không có cảm biến bước** (emulator/máy cũ) mà GPS walking/running highQuality → `gpsEstimatedSteps += gpsDist / stride`, `stepSource = gpsEstimate`.
6. **Stride**: `ActivityMetrics.effectiveStride(heightCm, gender, calibratedStrideM)`. **Hiệu chỉnh**: cửa sổ walking highQuality tích lũy `gpsDist ≥ 100 m` và `Δsteps ≥ 120` → `obs = gpsDist/Δsteps`; nếu `0.40 ≤ obs ≤ 1.20` → `new = old==null ? obs : 0.8×old + 0.2×obs`; lưu `prefs.setCalibratedStrideM` (throttle ≥ 60 s).
7. **Phút vận động**: bucket theo phút; phút được tính "vận động" nếu `≥ 60 bước/phút` HOẶC pedestrianStatus=walking ≥ 30 s trong phút đó (và không inVehicle). Khởi tạo từ `DailyActivity.activeMinutes` đã lưu.
8. **Calo**: `ActivityMetrics.caloriesKcal(steps, distanceKm, weightKg = cân nặng gần nhất)`; fallback `steps × 0.04` (đúng logic cũ).
9. **Đổi ngày**: mỗi sự kiện kiểm tra `dateKey`; khác ngày → `flush()` ngày cũ, `resetForNewDay`, `excludedSteps=0`.
10. **Persist**: `notifyListeners()` mỗi sự kiện (coalesce bằng microtask); ghi Hive ≤ 1 lần / 10 s hoặc `Δsteps ≥ 25`, và luôn ghi ở `paused`/`dispose`/đổi ngày. Sau khi ghi → `onPersisted(today)`.

#### Bật/tắt định vị & chống crash
- Mặc định GPS **tắt** (`pref_gpsTrackingEnabled=false`); bật trong ActivityScreen (Switch) → `setGpsEnabled(true)` → `GpsTracker.start()`: kiểm tra `kIsWeb`/nền tảng (→ `unsupported`), `isLocationServiceEnabled` (→ `serviceDisabled`, UI có nút mở cài đặt), `checkPermission/requestPermission` (→ `permissionDenied(Forever)`), `getLocationAccuracy()` (→ `reducedAccuracy`: chỉ dùng GPS để phát hiện vehicle, không dùng cho distance/hiệu chỉnh).
- Nghe `Geolocator.getServiceStatusStream()` → người dùng tắt GPS giữa chừng: chuyển `serviceDisabled`, giữ chế độ pedometer-only, tự chạy lại khi bật.
- `AppLifecycleState.paused` → `gps.stop()` + `flush()`; `resumed` → nếu `gpsEnabled` thì `start(requestPermission:false)`.
- Mọi lời gọi geolocator/pedometer trong `try/catch` (`MissingPluginException`, `PlatformException`, `LocationServiceDisabledException`, `PermissionDeniedException`, `TimeoutException`); stream dùng `handleError`. Pedometer lỗi → `sensorStatus = unavailable` (emulator) — app vẫn chạy, hiện gợi ý.

#### UI (T2)
- `activity_screen.dart`: thẻ "Hôm nay" đọc provider (bước, km theo `prefs.distanceUnit`, kcal, phút, chip trạng thái *Đang đi bộ/Đứng yên/Trên xe*, nguồn *Cảm biến/GPS ước tính*), Switch "Dùng GPS để đo chính xác hơn" + banner trạng thái GPS (nút "Mở cài đặt vị trí"/"Cấp quyền"), dòng "Sải chân: 0.68 m (đã hiệu chỉnh GPS)". Nút "Gợi ý món" ở mục *Bữa ăn hôm nay* → `showFoodSuggestionSheet(context)`.
- `dashboard_screen.dart`: `_StepSection` lấy `steps/caloriesKcal/activeMinutes` từ provider (`context.select`), `caloriesEaten` vẫn từ `ActivityCubit`; thêm nút nhanh "Gợi ý món" (→ sheet T3) và "Thử thách" (→ `ChallengesScreen` T4) vào `_QuickActionsRow`/sheet thao tác nhanh; `_onRefresh` gọi thêm `stepTracking.flush()`.
- `step_progress_circle.dart`: thêm `final int? activeMinutes;` — null → giữ ước tính `steps/100`.
- `units_utils.dart`: thêm `static String formatDistanceKm(double km, UserPrefs prefs)`; giữ `formatDistanceFromSteps` (tương thích).

### 2.3 Đề xuất món ăn (Task T3)
**Danh mục**: file mới `lib/core/constants/vn_food_catalog.dart` (giữ nguyên `foods.dart` – đang dùng bởi sheet thêm bữa ăn):
```dart
enum FoodTag { lowSodium, highSodium, lowGI, highGI, highProtein, highFiber, vegetarian, fried, sugary, soup, light, energyDense }
class VnFood {
  final String id;          // snake_case, duy nhất
  final String name;        // 'Phở bò'
  final String serving;     // '1 tô'
  final double kcal, proteinG, carbG, fatG, fiberG, sugarG;
  final int sodiumMg;
  final int? glycemicIndex;
  final Set<String> mealTypes;   // ⊂ kMealTypes ('sáng','trưa','tối','phụ')
  final Set<FoodTag> tags;
  String get displayName => '$name ($serving)';   // ≤ 200 ký tự (rules)
}
const List<VnFood> kVnFoodCatalog = [ /* ≥ 80 món: cơm/bún/phở/miến/xôi/bánh, món mặn, canh, rau, trái cây, đồ uống, ăn vặt lành mạnh */ ];
```
Giá trị dinh dưỡng là **ước tính trung bình 1 khẩu phần** (ghi rõ trong UI, giống `foods.dart`).

**Model + service**: `lib/features/nutrition/data/food_suggestion.dart`, `lib/features/nutrition/data/food_suggestion_service.dart`
```dart
enum HealthFlag { overweight, underweight, highBloodPressure, lowBloodPressure, highGlucose, lowGlucose }
class NutritionContext {
  final double goalKcal, eatenKcal; double get remainingKcal => goalKcal - eatenKcal;
  final String mealType; final double? bmi; final int? systolic, diastolic;
  final double? glucoseMgDl; final List<String> recentMealNames;   // 3 ngày gần nhất
}
class FoodSuggestion { final VnFood food; final double score; final List<String> reasons; }
class FoodSuggestionResult {
  final NutritionContext context; final Set<HealthFlag> flags; final double slotBudgetKcal;
  final List<FoodSuggestion> items; final String summary;   // VD: "Còn 620 kcal · Huyết áp cao → ưu tiên ít muối"
}
class FoodSuggestionService {
  FoodSuggestionService({required RecordRepository records, required MealService meals,
      required UserPrefs prefs, required double? Function() heightCm, ThresholdService? thresholds});
  Future<NutritionContext> buildContext({String? mealType, DateTime? now});
  Future<FoodSuggestionResult> suggest({String? mealType, int limit = 8});
  static FoodSuggestionResult rank(NutritionContext ctx, List<VnFood> catalog, {int limit = 8, Set<HealthFlag>? flags}); // pure
  static Set<HealthFlag> deriveFlags(NutritionContext ctx, {double sysMax = 140, double sysMin = 90, double glucoseMax = 180, double glucoseMin = 70});
  static String mealTypeForHour(int hour); // 5–10 sáng · 10–14 trưa · 14–17 phụ · 17–21 tối · còn lại phụ
}
```
- Nguồn dữ liệu: `prefs.goalCaloriesIntake`; `MealService.dailyCaloriesEaten(today)` (+ meals 3 ngày qua để tránh lặp); BMI = `UnitsUtils.computeBmi(weight gần nhất, heightCm)`; huyết áp/đường huyết gần nhất qua `RecordRepository.getRecords(type:)` — **chỉ dùng bản đo ≤ 30 ngày** (cũ hơn → bỏ qua, ghi chú). Ngưỡng lấy từ `ThresholdService.getThreshold` (fallback mặc định 90–140 / 70–180), tâm trương > 90 cũng là cao.
- **Ngân sách bữa**: sáng 25% · trưa 35% · tối 30% · phụ 10% của goal; `target = clamp(min(remaining, slotBudget), 80, slotBudget)`.
- **Xếp hạng** (điểm gốc 100): loại món không thuộc `mealType` (trừ khi < 5 món còn lại → trừ 30); `remaining ≤ 0` → chỉ món `light` ≤ 150 kcal; loại món `kcal > max(remaining,0) + 100`; độ lệch kcal: `−40 × |kcal−target|/target`.
  HBP: loại `sodium > 1200 mg`, `> 700` −25, `lowSodium` +15. Glucose cao: loại `highGI`/`sugary`, `lowGI` +15, `fiber ≥ 3g` +10. Thừa cân: `fried` −20, `highFiber`/`light` +10, `highProtein` +5. Thiếu cân: `energyDense`/`highProtein` +10. Glucose thấp/HA thấp: thêm lý do an toàn (ăn nhẹ có tinh bột, uống đủ nước). Món trùng 3 ngày gần nhất −15. Hòa điểm → sắp theo `id` (deterministic).
  Mỗi gợi ý kèm `reasons` tiếng Việt + câu "Gợi ý dinh dưỡng chung, không phải chỉ định y khoa."
- **Thêm nhanh**: `lib/features/nutrition/presentation/food_suggestion_sheet.dart`
  ```dart
  Future<void> showFoodSuggestionSheet(BuildContext context, {String? mealType});
  ```
  Chip chọn bữa (mặc định theo giờ), danh sách thẻ món (kcal, Na, lý do), nút "+ Thêm" → `context.read<ActivityCubit>().addMeal(mealType:, name: food.displayName, calories: food.kcal)` (API sẵn có, đã validate 0–5000 kcal, kích hoạt `onDataChanged` → recs + sync). Sau khi thêm: snackbar + tự tính lại gợi ý (calo còn lại giảm). Service lấy qua `context.read<AppDependencies>().foodSuggestions`.

### 2.4 Thử thách & 2.5 Thành tựu/Huy chương (Task T4)
**Lưu trữ**: box `meta`, khóa theo uid, giá trị là **JSON string** (tránh lỗi cast `Map<dynamic,dynamic>` lồng nhau; không cần adapter/typeId mới; không lên Firestore ⇒ không đụng `firestore.rules`; `eraseAllPersonalData` đã `metaBox.clear()` ⇒ tự xóa).
```
gam_challenges_<uid>    → '[{"id":..,"definitionId":..,"startedAt":iso,"endsAt":iso,"progress":n,"target":n,"status":"active|completed|failed|abandoned","completedAt":iso|null}]'
gam_achievements_<uid>  → '{"<achievementId>":{"unlockedAt":iso,"value":n}}'
gam_version             → 1
```
Chỉ số thống kê (tổng bước, streak, số bữa, số bản ghi) **tính lại từ box** (activities/meals/records) → idempotent, đúng sau import/sync; chỉ lưu trạng thái tham gia & mở khóa. Mở khóa **không bao giờ bị thu hồi** (trừ Replace-import/xóa dữ liệu).

**File** (`lib/features/gamification/`):
```
data/gamification_models.dart        // GoalMetric, ChallengePeriod, ChallengeDefinition, ChallengeProgress, ChallengeStatus,
                                     // BadgeTier, AchievementDefinition, AchievementUnlock (toJson/fromJson)
data/gamification_definitions.dart   // const kChallengeDefinitions, kAchievementDefinitions
data/gamification_repository.dart
domain/gamification_engine.dart      // pure
domain/gamification_cubit.dart
presentation/challenges_screen.dart
presentation/achievements_screen.dart
presentation/widgets/badge_medal.dart
presentation/gamification_unlock_listener.dart
```
API chính:
```dart
enum GoalMetric { steps, distanceKm, activeMinutes, caloriesBurned, stepGoalDays, goalStreakDays, mealsLogged, fullMealDays, recordsLogged, bpRecordDays, lifetimeSteps, lifetimeDistanceKm, challengesCompleted }
enum ChallengePeriod { daily, rolling }          // daily: trong ngày; rolling: durationDays kể từ ngày tham gia
enum ChallengeStatus { active, completed, failed, abandoned }
enum BadgeTier { bronze, silver, gold, platinum }

class ChallengeDefinition { final String id, title, description, iconKey; final GoalMetric metric; final ChallengePeriod period;
  final double target; final int durationDays; final bool autoJoinDaily; final bool targetFromGoal; final String? rewardAchievementId; }
class ChallengeProgress { final String id /* '${definitionId}_${yyyy-MM-dd}' */, definitionId; final DateTime startedAt, endsAt;
  final double progress, target; final ChallengeStatus status; final DateTime? completedAt; toJson(); fromJson(); copyWith(); }
class AchievementDefinition { final String id, title, description, iconKey; final GoalMetric metric; final double threshold; final BadgeTier tier; }
class AchievementUnlock { final String achievementId; final DateTime unlockedAt; final double value; toJson(); fromJson(); }

class GamificationSnapshot {   // dựng từ box + today live
  final DateTime now; final DailyActivity today; final List<DailyActivity> activities; // của uid, gồm today live
  final int goalSteps, goalActiveMinutes; final List<MealLog> meals; final List<HealthRecord> records; final int challengesCompleted; }
class GamificationEvaluation { final List<ChallengeProgress> challenges; final Map<String, AchievementUnlock> unlocks;
  final List<AchievementDefinition> newlyUnlocked; final List<ChallengeProgress> newlyCompleted; final bool changed; }
class GamificationEngine {
  static GamificationEvaluation evaluate({required GamificationSnapshot snapshot,
      required List<ChallengeProgress> challenges, required Map<String, AchievementUnlock> unlocks});
  static double metricValue(GoalMetric m, GamificationSnapshot s, {required DateTime from, required DateTime to});
  static int goalStreak(List<DailyActivity> acts, int goalSteps, DateTime today); // hôm nay chưa đạt không làm gãy streak
}
class GamificationRepository {
  GamificationRepository({required Box<dynamic> meta});
  static String challengesKey(String uid); static String achievementsKey(String uid);
  List<ChallengeProgress> loadChallenges(String uid);  Future<void> saveChallenges(String uid, List<ChallengeProgress> l);
  Map<String, AchievementUnlock> loadUnlocks(String uid); Future<void> saveUnlocks(String uid, Map<String, AchievementUnlock> m);
  Map<String, dynamic> exportForUser(String uid);                 // {'version':1,'challenges':[...],'achievements':{...}}
  Future<void> importForUser(String uid, Map<String, dynamic> data, {required bool replace}); // validate; merge = union, giữ unlockedAt sớm nhất; trùng id challenge → giữ progress lớn hơn
}
class GamificationState { final bool loading; final List<ChallengeView> active, available, history;
  final List<AchievementView> achievements; final int unlockedCount; final List<AchievementDefinition> pendingUnlockNotices;
  final List<ChallengeProgress> pendingCompletedNotices; }
class GamificationCubit extends Cubit<GamificationState> {
  GamificationCubit({required GamificationRepository repo, required Box<DailyActivity> activities, required Box<MealLog> meals,
      required RecordRepository records, required UserPrefs prefs, required String? Function() userId});
  Future<void> load();                         // đọc repo + auto-join thử thách daily hôm nay + evaluate
  void onLiveActivity(DailyActivity today);    // từ StepTrackingProvider.onPersisted; debounce 1 s; dùng cache, không quét lại box
  Future<void> recompute();                    // debounce 500 ms; quét lại box (sau thêm bữa/bản ghi/remote/import)
  Future<void> joinChallenge(String definitionId);
  Future<void> abandonChallenge(String progressId);
  void acknowledgeNotices();
}
// Widget bọc trong AppShell: BlocListener → dialog "Huy chương mới!" / snackbar "Hoàn thành thử thách"
class GamificationUnlockListener extends StatelessWidget { const GamificationUnlockListener({required this.child}); }
```
**Danh mục gợi ý** — Thử thách: *Đạt mục tiêu bước hôm nay* (daily, auto, target = goalSteps lúc tham gia) · *30 phút vận động* (daily, auto) · *50.000 bước / 7 ngày* · *Đạt mục tiêu 5/7 ngày* · *10 km / 7 ngày* · *Ghi đủ 3 bữa/ngày trong 3 ngày* · *Đo huyết áp 7 ngày liên tiếp* · *300.000 bước / 30 ngày*. Hết hạn chưa đạt → `failed`.
Huy chương — *Bước đầu tiên* (1.000 bước/ngày, đồng) · *10K một ngày* (vàng) · *100K/500K/1M bước tích lũy* (đồng/bạc/vàng/bạch kim) · *Chuỗi 3/7/30 ngày đạt mục tiêu* · *Marathon* (42,195 km tích lũy) · *WHO 150 phút/tuần* · *Bữa ăn đầu tiên*, *50 bữa* · *Bản ghi sức khỏe đầu tiên*, *30 bản ghi* · *Theo dõi huyết áp 7 ngày* · *Hoàn thành thử thách đầu tiên*, *5 thử thách*.

**Cơ chế realtime**:
```mermaid
flowchart LR
  STP["StepTrackingProvider.onPersisted (≤10s)"] --> L["GamificationCubit.onLiveActivity (debounce 1s, cache)"]
  RC["RecordCubit.onDataChanged"] --> R["GamificationCubit.recompute (debounce 500ms)"]
  AC["ActivityCubit.onDataChanged (thêm bữa)"] --> R
  RM["SyncService.remoteChanges / notifyLocalChanges"] --> R
  L --> E["GamificationEngine.evaluate (pure)"]
  R --> E
  E -- "changed" --> S["Repository.save* (meta JSON)"]
  E -- "newlyUnlocked/Completed" --> N["state.pending*Notices → GamificationUnlockListener"]
```
Chỉ ghi Hive khi `evaluation.changed` (progress đổi ≥ 1% hoặc status/unlock đổi) để tránh ghi meta mỗi 10 s.

### 2.6 Xuất + Nhập dữ liệu (Task T5)
**Export** (`data_management_service.dart`, giữ nguyên toàn bộ key hiện có):
- Thêm top-level `'schemaVersion': 2`.
- `buildPersonalDataExport` / `writePersonalDataExportFile` thêm tham số tùy chọn `Map<String, dynamic>? gamification` → nếu != null thêm key `'gamification'`.
- Item `dailyActivities` thêm `distanceKm`, `activeMinutes`; item `meals` thêm `updatedAt`; item `alerts` thêm `recordId` (đều là key bổ sung, file cũ vẫn đọc được).

**Import** — file mới:
`lib/core/sync/data_import_models.dart`
```dart
enum ImportMode { merge, replace }
class ImportIssue { final String section; final int? index; final String message; }
class ImportSectionStats { final int total, toAdd, toUpdate, duplicates, invalid; }
class ImportedProfile { final double? heightCm; final String? gender, birthdate, activityLevel, weightUnit, distanceUnit, tempUnit;
  final int? goalSteps, goalActiveMinutes, goalCaloriesBurned, goalCaloriesIntake; }
class ParsedImportBundle {   // đã re-own sang uid hiện tại, đã validate
  final List<HealthRecord> records; final List<MealLog> meals; final List<DailyActivity> activities;
  final List<Threshold> thresholds; final List<Alert> alerts; final List<Recommendation> recommendations;
  final ImportedProfile? profile; final Map<String, dynamic>? gamification; }
class ImportPreview { final bool isValid; final int schemaVersion; final DateTime? exportedAt; final String? sourceUserId, sourceEmail;
  final bool isDifferentAccount; final Map<String, ImportSectionStats> sections; final List<ImportIssue> errors, warnings;
  final ParsedImportBundle bundle; }
class ImportResult { final ImportMode mode; final Map<String, int> added, updated, skipped, removed;
  final bool remoteCleanupComplete; final List<String> warnings; }
class DataImportException implements Exception { final String message; }
```
`lib/core/sync/data_import_service.dart`
```dart
extension SyncDataImport on SyncService {
  static const int maxFileBytes = 10 * 1024 * 1024;
  static const int maxItemsPerSection = 50000;
  Future<ImportPreview> previewImportJson(String jsonString);      // không ghi gì
  Future<ImportResult> importPersonalData({
    required ImportPreview preview, required ImportMode mode,
    required UserPrefs prefs, required RecommendationService recommendationService,
    bool includeProfile = true,
    Future<void> Function(Map<String, dynamic> data, bool replace)? importGamification, // app nối vào GamificationRepository.importForUser
  });
}
```
Bổ sung `sync_service.dart`:
```dart
void notifyLocalChanges(Iterable<String> collections);   // đẩy vào _remoteChanges → app._onRemoteChanged refresh cubit/provider
// syncAll(): nếu đang _running → đặt _rerunRequested=true; sau finally chạy lại đúng 1 lần (dữ liệu import không bị bỏ sót)
// _applyActivity(): giữ distanceKm/activeMinutes của bản local khi ghi đè từ remote
```
Hằng số pseudo-collection: `'profile'`, `'gamification'` (cùng 6 collection thật).

**Validate chặt (preview)**:
- `jsonDecode` lỗi → error; root phải `Map`; có ít nhất 1 section đã biết; `schemaVersion` vắng ⇒ 1, `> 2` ⇒ error "Tệp từ phiên bản app mới hơn"; `app` khác `'Sức Khỏe Tại Nhà'` ⇒ warning; `exportedAt` parse ISO (lỗi ⇒ warning).
- Section phải là `List`, item là `Map`; số item ≤ 50.000; id trùng trong file ⇒ giữ bản đầu + warning.
- **healthRecords**: `type` ∈ enum name; `validateRecord()` (validators.dart) cho value/systolic/diastolic; `unit` ≤ 30 (ghi lại = `type.unit`); `measuredAt` ISO, `1900 ≤ t ≤ now+1 ngày`; `note` ≤ 1000; `source` ∈ {ocr, manual, sensor} (khác ⇒ 'manual' + warning).
- **meals**: `date` `^\d{4}-\d{2}-\d{2}$` & ngày hợp lệ; `name` trim 1–200; `calories` hữu hạn 0–5000; `mealType` ∈ `kMealTypes` (khác ⇒ 'phụ' + warning); `createdAt` ISO (thiếu ⇒ date 12:00).
- **dailyActivities**: `date` hợp lệ; `steps` int 0–1.000.000; calo 0–100.000; `distanceKm` 0–1000; `activeMinutes` 0–1440; **id dựng lại** `DailyActivity.buildId(currentUid, date)`.
- **thresholds**: `type` hợp lệ; `min/max` hữu hạn ±1e6, `min < max` (riêng weight cho phép 0/0 & disabled); id = `Threshold.buildId(uid, type)`.
- **alerts**: `level` ∈ {high, low}; `message` ≤ 1000; `value` hữu hạn; `recordId` thiếu ⇒ `''`.
- **recommendations**: `title` 1–200, `message` ≤ 2000, `type` 1–50; id bắt đầu bằng `<sourceUid>_` ⇒ thay prefix bằng `<currentUid>_`.
- **profile**: heightCm 50–250; gender ∈ {Nam, Nữ, Khác}; birthdate yyyy-MM-dd trong quá khứ; units ∈ {kg,lb}/{km,mi}/{C,F}; goals: steps 100–100.000, activeMinutes 1–1440, caloriesBurned 0–10.000, caloriesIntake 500–10.000.
- **gamification**: Map có `version` == 1 (khác ⇒ bỏ qua + warning); chuyển nguyên cho callback.
- Mọi item được **re-own** `userId = auth.currentUserId` (bắt buộc cho `userIdOnCreate()` của rules). `uid == null` ⇒ error "Bạn chưa đăng nhập".
- Item lỗi ⇒ `invalid++` + issue (liệt kê tối đa 50) nhưng không chặn; `isValid = false` nếu lỗi cấu trúc hoặc 0 item hợp lệ toàn file.
- Preview tính `toAdd/duplicates` so với Hive hiện tại để UI hiển thị trước khi xác nhận.

**Merge (Gộp — không trùng ID)**:
| Section | Khóa | Đã tồn tại local | Mới |
|---|---|---|---|
| records / meals | `id`; + khóa nội dung (records: type+measuredAt(giây)+giá trị; meals: date+mealType+name+calories) | bỏ qua (local thắng) — id trùng nhưng thuộc uid khác ⇒ cấp UUID mới | put, `isSynced=false`, `updatedAt=now` |
| activities | ngày | `steps/distanceKm/activeMinutes = max(...)`; `caloriesEaten` tính lại từ meals; `caloriesBurned = max` | put |
| thresholds | type | giữ local | put |
| alerts / recommendations | id | bỏ qua | put |
| profile | — | chỉ điền field local đang null/mặc định | — |
| gamification | — | callback `replace=false` (union) | — |
Import 2 lần cùng file ⇒ lần 2: 0 added (idempotent).

**Replace (Ghi đè — chỉ dữ liệu của uid hiện tại)**:
1. Snapshot in-memory toàn bộ entry của uid ở 6 box + profile (để rollback).
2. `stopRealtime()`.
3. records/meals: entry local không có trong file ⇒ **tombstone** (`isDeleted=true, isSynced=false, updatedAt=now`) để lần sync xóa trên cloud và `_pull*` không kéo về; entry trong file ⇒ put.
4. activities/thresholds/alerts/recommendations: xóa entry local của uid, put bản import.
5. `canSync` ⇒ best-effort xóa doc Firestore (`where userId==uid`) của 4 collection trên có id ∉ file (timeout 8 s/collection) ⇒ `remoteCleanupComplete`; thất bại (offline) ⇒ warning "dữ liệu cũ trên đám mây có thể xuất hiện lại".
6. profile ghi đè (nếu `includeProfile`), `importGamification(data, true)`.
7. Lỗi ở bước 3–6 ⇒ khôi phục snapshot, ném `DataImportException`.
8. Kết thúc (cả 2 mode): `notifyLocalChanges([...6 collection, 'profile', 'gamification'])` → `await syncAll()` → `startRealtime()` nếu `canSync`.

**UI**: `lib/features/settings/presentation/import_data_flow.dart`
```dart
Future<void> showImportDataFlow(BuildContext context);
```
`FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['json'], withData: true)` → đọc `bytes` (không dựa vào path – SAF) → kiểm tra ≤ 10 MB → `utf8.decode` (lỗi ⇒ thông báo) → `previewImportJson` → dialog xem trước (bảng số lượng theo section, cảnh báo, "Tệp thuộc tài khoản khác: …") → chọn **Gộp** (mặc định) / **Ghi đè** (màu đỏ, xác nhận lần 2) + checkbox "Nhập cả hồ sơ & mục tiêu" → dialog tiến trình không đóng được → snackbar kết quả.

**Làm mới sau import** (T6 trong `app.dart._onRemoteChanged`): records → `_records.refresh()`; records/thresholds/alerts → `_alerts.refresh()`; meals/activities → `_activity.refresh()` **và** `stepTracking.reloadFromStore()` (gọi `StepService.rebaseToStored()` để số bước hôm nay khớp dữ liệu nhập nếu lớn hơn); `profile` → `stepTracking.reloadFromStore()` (stride/cân nặng) ; mọi trường hợp → `_recs.refresh()` + `_gamification.recompute()` (`'gamification'` ⇒ `_gamification.load()`). Units/goals đổi ⇒ `ValueListenableBuilder(prefs.listenable)` tự vẽ lại.

---

## 3. Bản phân chia Task (không 2 task cùng sửa 1 file)

### Ma trận sở hữu file
| Task | Sở hữu (tạo mới **M** / sửa **S**) |
|---|---|
| **T0 Nền tảng** (tuần tự, làm trước, ~30') | S `pubspec.yaml` (+ `pubspec.lock`), S `android/app/src/main/AndroidManifest.xml`, S `ios/Runner/Info.plist`, S `lib/features/activity/data/daily_activity.dart`, S `lib/core/utils/user_prefs.dart` |
| **T1 Lõi theo dõi bước + GPS** | M `lib/features/activity/tracking/{activity_metrics,gps_noise_filter,gps_tracker,step_fusion_engine,step_tracking_provider}.dart`; S `lib/features/activity/data/step_service.dart`, S `lib/features/activity/domain/activity_cubit.dart`; M `test/activity_metrics_test.dart`, `test/gps_noise_filter_test.dart`, `test/step_fusion_engine_test.dart` |
| **T2 UI vận động & Dashboard** | S `lib/features/activity/presentation/activity_screen.dart`, S `lib/features/records/presentation/dashboard_screen.dart`, S `lib/shared/widgets/step_progress_circle.dart`, S `lib/core/utils/units_utils.dart` |
| **T3 Đề xuất món ăn** | M `lib/core/constants/vn_food_catalog.dart`, M `lib/features/nutrition/data/{food_suggestion,food_suggestion_service}.dart`, M `lib/features/nutrition/presentation/food_suggestion_sheet.dart`, M `test/food_suggestion_service_test.dart` |
| **T4 Thử thách + Thành tựu/Huy chương** | M toàn bộ `lib/features/gamification/**`, M `test/gamification_engine_test.dart`, `test/gamification_repository_test.dart` |
| **T5 Xuất/Nhập dữ liệu** | S `lib/core/sync/data_management_service.dart`, S `lib/core/sync/sync_service.dart`, M `lib/core/sync/{data_import_models,data_import_service}.dart`, M `lib/features/settings/presentation/import_data_flow.dart`, M `test/data_import_test.dart` |
| **T6 Tích hợp** (cuối) | S `lib/app/app_dependencies.dart`, S `lib/app/app.dart`, S `lib/app/app_shell.dart`, S `lib/features/settings/presentation/settings_screen.dart`, S `test/widget_test.dart` (nếu cần) |

Không ai sửa: `firestore.rules`, `hive_init.dart`, `foods.dart`, `main.dart`, các adapter typeId 0–5 khác, file bí mật.

### Chi tiết & tiêu chí xong
- **T0** — thêm package (§1.1), manifest/plist (§1.2–1.3), field `DailyActivity` (§2.1), key `UserPrefs`. ✅ `flutter pub get` OK, `flutter analyze` 0 lỗi mới, app cũ chạy y nguyên; box cũ đọc được (field mới = 0).
- **T1** — §2.2 (lõi). ✅ unit test pure: stride theo chiều cao/giới tính & clamp; calo có/không cân nặng; filter: đứng yên jitter 10 m → 0 m, đi bộ 1,3 m/s → khoảng cách ±10%, xe buýt 12 m/s ≥10 s → `vehicle` & bước bị loại, teleport bị loại, accuracy 40 m bị loại; fusion: không double-count distance, kẹp GPS/steps, hiệu chỉnh stride hội tụ, active minutes, đổi ngày; provider không throw khi không có plugin (test với `GpsTracker` giả). `ActivityCubit` không còn tham chiếu Pedometer.
- **T2** — §2.2 UI. Code theo hợp đồng API của T1/T3/T4; merge sau T1 (T3/T4 cho các nút điều hướng). ✅ số bước/km/kcal/phút trên Activity & Dashboard nhảy realtime khi đi (không pull-to-refresh); Switch GPS phản ánh đúng `gpsStatus` (tắt dịch vụ, từ chối quyền, gần đúng); đơn vị km/dặm đúng.
- **T3** — §2.3. ✅ ≥ 80 món, id duy nhất, `displayName ≤ 200`; test `rank`: HA cao không có món Na > 1200, đường huyết cao không có món highGI/sugary, remaining ≤ 0 chỉ món light, kết quả deterministic; thêm nhanh tạo `MealLog` & calo còn lại cập nhật.
- **T4** — §2.4–2.5. ✅ test engine: streak (hôm nay chưa đạt không gãy), rolling challenge hết hạn → failed, unlock một lần (đánh giá lại không tạo thông báo trùng), round-trip `exportForUser/importForUser` merge & replace, JSON hỏng trong meta → trả rỗng không crash.
- **T5** — §2.6. ✅ test (Hive temp dir + register 6 adapter): JSON sai/không phải Map/`schemaVersion: 3` → `isValid=false`; HA 300/80 bị đánh invalid; file v1 (không schemaVersion) import được; Merge 2 lần idempotent; Replace tạo tombstone cho records/meals, xóa activities cũ, rollback khi lỗi; re-own userId & id activity; export → import vòng tròn giữ nguyên số lượng; `syncAll` khi đang chạy được rerun.
- **T6** — `AppDependencies`: thêm `foodSuggestions` (`FoodSuggestionService`), `gamification` (`GamificationRepository`), mở `activitiesBox`/`mealsBox` cho `GamificationCubit`. `app.dart`: tạo `StepTrackingProvider` + `GamificationCubit`; `ChangeNotifierProvider<StepTrackingProvider>.value` bọc `MultiBlocProvider`; `BlocProvider<GamificationCubit>`; nối `stepTracking.onPersisted = (a) { _activity.applyLiveToday(a); _gamification.onLiveActivity(a); }`; thêm `_gamification.recompute()` vào `_records.onDataChanged` & `_activity.onDataChanged`; mở rộng `_onRemoteChanged` (§2.6 cuối); auth đổi uid ⇒ `stepTracking.reloadFromStore()` + `_gamification.load()`; dispose đúng thứ tự (flush provider trước). `app_shell.dart`: `initState` gọi `stepTracking.start()`, `_gamification.load()`; bọc `Scaffold` bằng `GamificationUnlockListener`. `settings_screen.dart`: ô "Nhập dữ liệu" (`showImportDataFlow`), ô "Thử thách" & "Thành tựu & Huy chương", export truyền `gamification: deps.gamification.exportForUser(uid)`. ✅ `flutter analyze` sạch, `flutter test` xanh, `flutter build apk --debug` OK.

### Thứ tự tích hợp
```mermaid
flowchart LR
  T0["T0 Nền tảng"] --> T1["T1 Lõi bước+GPS"]
  T0 --> T3["T3 Món ăn"]
  T0 --> T4["T4 Gamification"]
  T0 --> T5["T5 Xuất/Nhập"]
  T0 --> T2["T2 UI (code theo contract)"]
  T1 --> M2["merge T2"]
  T3 --> M2
  T4 --> M2
  T2 --> M2
  M2 --> T6["T6 Tích hợp app/settings"]
  T5 --> T6
  T6 --> QA["QA thiết bị thật + emulator"]
```
Merge vào nhánh chính theo thứ tự: T0 → T1 → T3 → T4 → T5 → T2 → T6. Mỗi merge: `flutter analyze` + `flutter test`.

---

## 4. Kiểm thử tổng (QA sau T6)
1. **Thiết bị thật, GPS tắt**: đi 200 bước → số bước/kcal/phút trên Dashboard & Vận động tăng realtime; đóng app 5' đi thêm → mở lại cộng đúng; Hive `activities` hôm nay khớp UI.
2. **GPS bật**: đi bộ 500 m ngoài trời → quãng đường lệch ≤ 10% so với bản đồ; sau ≥ 2 lần đi, "Sải chân (đã hiệu chỉnh)" xuất hiện.
3. **Đi xe buýt/xe máy 10'** với GPS bật → bước không tăng đáng kể, chip "Trên xe".
4. **Tắt dịch vụ vị trí giữa chừng / thu hồi quyền / chỉ cấp vị trí gần đúng** → không crash, banner đúng trạng thái, vẫn đếm bước.
5. **Emulator không cảm biến bước** → app chạy, thông báo "thiết bị không có cảm biến"; giả lập route GPS → `gpsEstimate`.
6. **Qua nửa đêm** (đổi giờ máy) → ngày mới bắt đầu 0, ngày cũ được lưu.
7. **Gợi ý món**: nhập HA 160/100 → danh sách ưu tiên ít muối, lý do hiển thị; thêm nhanh → bữa ăn xuất hiện, calo còn lại giảm, gợi ý tính lại.
8. **Thành tựu**: đạt 1.000 bước → dialog huy chương xuất hiện 1 lần; thêm bữa đầu tiên/bản ghi đầu tiên → mở khóa ngay; khởi động lại không thông báo lặp.
9. **Xuất → Nhập**: xuất, Gộp lại chính file → 0 bản ghi mới; Ghi đè bằng file cũ → dữ liệu khớp file, cloud (khi online) không kéo dữ liệu cũ về; nhập file của tài khoản khác/chế độ local → userId được gán lại, sync lên Firestore không bị rules từ chối; file hỏng/không phải JSON → thông báo lỗi, không ghi gì.
10. Đăng xuất/đăng nhập tài khoản khác → provider & gamification nạp đúng dữ liệu uid mới.
