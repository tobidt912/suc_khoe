<p align="center">
  <img src="docs/social_preview.png" alt="Sức Khỏe Tại Nhà" width="100%">
</p>

# Sức Khỏe Tại Nhà

[![CI](https://github.com/tobidt912/suc_khoe/actions/workflows/ci.yml/badge.svg)](https://github.com/tobidt912/suc_khoe/actions/workflows/ci.yml)
[![Flutter](https://img.shields.io/badge/Flutter-3.47-02569B?logo=flutter&logoColor=white)](https://flutter.dev)
[![Dart](https://img.shields.io/badge/Dart-3.13-0175C2?logo=dart&logoColor=white)](https://dart.dev)
[![Platform: Android](https://img.shields.io/badge/platform-Android-3DDC84?logo=android&logoColor=white)](#)
[![License: MIT](https://img.shields.io/badge/license-MIT-green)](LICENSE)

[Tiếng Việt](#tiếng-việt) · [English](#english)

| Tổng quan / Dashboard | Vận động + GPS / Activity + GPS | Gợi ý món ăn / Meal suggestions |
| :---: | :---: | :---: |
| <img src="docs/screenshots/dashboard_light.png" width="210" alt="Dashboard (light mode)"> | <img src="docs/screenshots/activity_gps.png" width="210" alt="Activity screen with GPS"> | <img src="docs/screenshots/meal_suggestions.png" width="210" alt="Meal suggestions"> |
| **Thử thách / Challenges** | **Huy chương / Medals** | **Nhập dữ liệu / Data import** |
| <img src="docs/screenshots/challenges.png" width="210" alt="Challenges"> | <img src="docs/screenshots/achievements.png" width="210" alt="Achievements and medals"> | <img src="docs/screenshots/import_preview.png" width="210" alt="Import preview dialog"> |

Ảnh chụp trên Android emulator với dữ liệu thử. / Screenshots taken on an Android emulator with test data.

---

## Tiếng Việt

Sức Khỏe Tại Nhà là app Flutter giúp ghi lại và theo dõi các chỉ số sức khỏe cơ bản tại nhà. Dữ liệu được lưu trên máy trước (Hive), nên app vẫn dùng được khi không có mạng. Khi đăng nhập Firebase, dữ liệu được đồng bộ lên Cloud Firestore để dùng trên nhiều thiết bị. Nếu Firebase không khởi tạo được, app tự chạy ở chế độ Local với mã định danh riêng của thiết bị.

Các con số app đưa ra (calo, quãng đường, đề xuất, cảnh báo) chỉ là ước tính để tham khảo, không thay thế chẩn đoán của bác sĩ.

### Chức năng

- **Chỉ số sức khỏe:** huyết áp, nhịp tim, đường huyết, nhiệt độ, cân nặng (tính BMI theo chiều cao trong hồ sơ). Có lịch sử, bộ lọc và biểu đồ (`fl_chart`).
- **Quét máy đo:** chụp màn hình máy đo huyết áp / cân, đọc số bằng ML Kit OCR kết hợp bộ giải mã LCD 7 đoạn chạy offline. Kết quả luôn hiện ra để người dùng kiểm tra, sửa rồi mới lưu.
- **Bước chân realtime:**
  - `StepTrackingProvider` (package `provider`) là nơi duy nhất đọc cảm biến bước chân và GPS, nên số bước, quãng đường, calo và phút vận động cập nhật ngay trên màn hình, không cần tải lại.
  - Định vị GPS (`geolocator`) là tùy chọn và chỉ chạy khi app đang mở. GPS dùng để lọc nhiễu khi đứng yên, bỏ qua số bước khi đang đi xe, và tự hiệu chỉnh sải chân. Sải chân mặc định được tính theo chiều cao và giới tính.
- **Cảnh báo 2 mức:** cảnh báo sớm khi chỉ số nằm trong khoảng ~10% sát ngưỡng, và cảnh báo khi vượt ngưỡng. Ngưỡng chỉnh được cho từng chỉ số. Kèm theo là các đề xuất sức khỏe sinh theo luật, chạy ngay trên máy.
- **Ăn uống:** ghi bữa ăn và calo theo ngày. Phần gợi ý món ăn Việt dùng danh mục 100 món chia theo bữa sáng / trưa / tối / phụ, lọc theo calo còn lại trong ngày, BMI, huyết áp và đường huyết gần nhất. Thêm món vào nhật ký chỉ với 1 lần chạm.
- **Thử thách và huy chương:**
  - Thử thách có 3 loại: ngày, tuần, tháng.
  - Huy chương chia 4 hạng: Đồng, Bạc, Vàng, Kim cương. Huy chương tự mở khóa khi bước chân, bản ghi hoặc bữa ăn thay đổi.
- **Cài đặt:**
  - Giao diện Sáng / Tối / Theo hệ thống, tùy chỉnh các mục trên trang chủ.
  - Đổi đơn vị đo (kg/lb, km/dặm, °C/°F).
  - Xuất dữ liệu ra file JSON, và nhập lại từ file sao lưu: có màn hình xem trước, chọn Gộp hoặc Ghi đè.

### Công nghệ

- Flutter (đang dùng 3.47, Dart 3.13), Material 3
- State: `flutter_bloc` (Cubit) cho phần lớn màn hình, `provider` cho theo dõi bước chân realtime
- Lưu trữ local: `hive` / `hive_flutter`
- Đám mây: `firebase_core`, `firebase_auth`, `cloud_firestore`, có luật bảo mật trong `firestore.rules`
- Cảm biến và vị trí: `pedometer`, `geolocator`, `permission_handler`
- Khác: `google_mlkit_text_recognition`, `image_picker`, `image`, `fl_chart`, `file_picker`, `share_plus`, `intl`, `uuid`, `font_awesome_flutter`

### Luồng dữ liệu

Cảm biến chỉ được đọc ở một chỗ là `StepTrackingProvider`. Provider ghi số liệu hôm nay vào Hive khoảng 10 giây một lần, rồi báo cho các Cubit. Hive là nguồn dữ liệu chính; `SyncService` đẩy và kéo dữ liệu với Firestore khi có mạng và đã đăng nhập.

```mermaid
flowchart LR
  P["Pedometer"] --> F["StepFusionEngine"]
  G["Geolocator (GPS)"] --> N["GpsNoiseFilter"] --> F
  F --> STP["StepTrackingProvider"]
  STP --> UI["Giao diện realtime"]
  STP -- "onPersisted" --> C["Cubit: Record, Activity, Alert, Recommendation, Gamification"]
  C --> UI
  STP --> H[("Hive - offline-first")]
  C <--> H
  H <--> S["SyncService"]
  S <--> FS[("Cloud Firestore")]
```

### Cấu trúc thư mục

```
lib/
  app/            # khởi tạo app, nối các service (AppDependencies), theme, khung điều hướng
  core/
    constants/    # danh mục món ăn, hằng số
    hive/         # khởi tạo Hive, đăng ký adapter
    sync/         # đồng bộ Firestore, xuất / nhập dữ liệu JSON
    utils/        # tùy chọn người dùng, đơn vị đo, kiểm tra dữ liệu nhập
  features/
    activity/     # bước chân, GPS, bữa ăn (tracking/ chứa provider và thuật toán kết hợp)
    alerts/       # ngưỡng và cảnh báo
    auth/         # đăng nhập / đăng ký, chế độ Local
    gamification/ # thử thách, thành tựu, huy chương
    nutrition/    # gợi ý món ăn
    recommendations/
    records/      # chỉ số sức khỏe, lịch sử, biểu đồ, trang tổng quan
    scan/         # quét máy đo bằng OCR
    settings/     # hồ sơ, mục tiêu, cài đặt, nhập dữ liệu
  shared/widgets/ # widget dùng chung
test/             # unit test và widget test
docs/             # tài liệu thiết kế
```

### Cài đặt và chạy

1. Cài Flutter SDK và Android SDK. Kiểm tra bằng `flutter doctor`.
2. Clone repo rồi tải package:
   ```bash
   flutter pub get
   ```
3. Tạo file cấu hình Firebase. Hai file `lib/firebase_options.dart` và `android/app/google-services.json` **không** có trong repo (đã gitignore), nhưng project cần chúng mới build được: `main.dart` import `firebase_options.dart`, còn Android có dùng plugin `google-services`. Làm theo [FIREBASE_SETUP.md](FIREBASE_SETUP.md):
   ```bash
   dart pub global activate flutterfire_cli
   firebase login
   flutterfire configure
   firebase deploy --only firestore:rules
   ```
   Dùng project Firebase nào cũng được. Nếu lúc mở app Firebase không khởi tạo được (ví dụ mất mạng, quá 8 giây), app vẫn chạy ở chế độ Local và lưu dữ liệu trên máy.
4. Chạy app:
   ```bash
   flutter run
   ```

Quyền app sẽ xin trên Android:
- Hoạt động thể chất: để đếm bước.
- Camera: để quét máy đo.
- Vị trí: chỉ khi bật GPS trong tab Vận động. App không xin quyền vị trí chạy nền.

Trên emulator thường không có cảm biến đếm bước. Khi đó app sẽ báo không có cảm biến và có thể ước tính số bước từ GPS giả lập. Muốn thử đúng phần bước chân và GPS thì nên dùng điện thoại thật, đi ngoài trời.

### Kiểm thử và build

```bash
flutter analyze
flutter test              # 124 test
flutter build apk --release
```

File APK nằm ở `build/app/outputs/flutter-apk/`. Lệnh `--release` hiện vẫn ký bằng debug key. Muốn phát hành thật thì cần tạo keystore riêng; file `*.jks`, `*.keystore` và `android/key.properties` đã được gitignore.

Trên GitHub, workflow `.github/workflows/ci.yml` chạy `flutter analyze` và `flutter test` mỗi lần push hoặc mở pull request vào `main`. Bước analyze bỏ qua `lib/main.dart` vì repo không có `firebase_options.dart`.

Lịch sử thay đổi xem ở [CHANGELOG.md](CHANGELOG.md). Mã nguồn phát hành theo giấy phép [MIT](LICENSE).

### Phát hành bản cập nhật

App tự kiểm tra bản mới qua GitHub Releases của repo này: khi mở app (tối đa 1 lần mỗi 6 giờ, bỏ qua khi không có mạng) và khi bấm **Cài đặt → Kiểm tra cập nhật**. Nếu tag mới hơn phiên bản đang cài, app hiện hộp thoại; bấm **Cập nhật ngay** sẽ mở link tải file APK.

Các bước phát hành một bản mới:

1. Tăng `version` trong `pubspec.yaml`, ví dụ `1.1.0+2` → `1.2.0+3` (số sau dấu `+` phải tăng để Android chịu cài đè). Ghi thay đổi vào `CHANGELOG.md`.
2. Build: `flutter build apk --release`.
3. Trên GitHub, tạo Release với tag `v1.2.0` (khớp phần trước dấu `+`), đính kèm file `build/app/outputs/flutter-apk/app-release.apk`, phần mô tả ghi những gì đã đổi. Không đánh dấu draft hay pre-release, vì app bỏ qua hai loại này.
4. Điện thoại đã cài bản cũ sẽ tự thấy thông báo ở lần mở app kế tiếp.

Lưu ý: muốn cài đè mà không mất dữ liệu thì mọi bản APK phải được ký bằng **cùng một khóa**. Hiện bản release đang ký bằng debug key của máy build, mà debug key mỗi máy mỗi khác. Vì vậy nên tạo keystore riêng trước lần phát hành đầu tiên và luôn build từ khóa đó.

---

## English

Sức Khỏe Tại Nhà ("Health at Home") is a Flutter app for recording and tracking basic health metrics at home. Data is stored on the device first (Hive), so the app keeps working without a network connection. When you sign in with Firebase, data syncs to Cloud Firestore so it can be used on several devices. If Firebase cannot be initialized, the app runs in Local mode with a device-specific ID.

The app UI is in Vietnamese. All numbers it shows (calories, distance, suggestions, alerts) are rough estimates for reference only and are not a medical diagnosis.

### Features

- **Health metrics:** blood pressure, heart rate, blood glucose, temperature, weight (BMI uses the height from the profile). History, filters and charts (`fl_chart`).
- **Device scanning:** take a photo of a blood pressure monitor or scale display. The reading is extracted with ML Kit OCR plus an offline 7-segment LCD decoder. The result is always shown for the user to check and edit before saving.
- **Real-time steps:**
  - `StepTrackingProvider` (`provider` package) is the only place that reads the step sensor and GPS, so steps, distance, calories and active minutes update on screen without a reload.
  - GPS (`geolocator`) is optional and only runs while the app is open. It is used to filter out noise when standing still, ignore steps while riding a vehicle, and calibrate stride length. The default stride length comes from height and gender.
- **Two alert levels:** an early warning when a value is within ~10% of a threshold, and an alert when the threshold is crossed. Thresholds can be set per metric. The app also shows rule-based health suggestions generated on the device.
- **Meals:** log meals and calories per day. The Vietnamese food suggestions use a catalog of 100 dishes grouped by breakfast / lunch / dinner / snack, filtered by remaining calories for the day, BMI, and the latest blood pressure and blood glucose readings. A dish can be added to the log with one tap.
- **Challenges and medals:**
  - Challenges come in three types: daily, weekly and monthly.
  - Medals have four tiers: Bronze, Silver, Gold, Diamond. Medals unlock automatically when steps, records or meals change.
- **Settings:**
  - Light / Dark / System theme, customizable home screen sections.
  - Unit switching (kg/lb, km/mi, °C/°F).
  - Export data to a JSON file, and import it back from a backup: with a preview screen and a choice between Merge and Replace.

### Tech stack

- Flutter (currently 3.47, Dart 3.13), Material 3
- State: `flutter_bloc` (Cubit) for most screens, `provider` for real-time step tracking
- Local storage: `hive` / `hive_flutter`
- Cloud: `firebase_core`, `firebase_auth`, `cloud_firestore`, with security rules in `firestore.rules`
- Sensors and location: `pedometer`, `geolocator`, `permission_handler`
- Other: `google_mlkit_text_recognition`, `image_picker`, `image`, `fl_chart`, `file_picker`, `share_plus`, `intl`, `uuid`, `font_awesome_flutter`

### Data flow

Sensors are read in one place only, `StepTrackingProvider`. The provider writes today's numbers to Hive roughly every 10 seconds and then notifies the Cubits. Hive is the main data source; `SyncService` pushes and pulls data with Firestore when the user is online and signed in.

```mermaid
flowchart LR
  P["Pedometer"] --> F["StepFusionEngine"]
  G["Geolocator (GPS)"] --> N["GpsNoiseFilter"] --> F
  F --> STP["StepTrackingProvider"]
  STP --> UI["Real-time UI"]
  STP -- "onPersisted" --> C["Cubits: Record, Activity, Alert, Recommendation, Gamification"]
  C --> UI
  STP --> H[("Hive - offline-first")]
  C <--> H
  H <--> S["SyncService"]
  S <--> FS[("Cloud Firestore")]
```

### Project structure

```
lib/
  app/            # app setup, service wiring (AppDependencies), theme, navigation shell
  core/
    constants/    # food catalog, constants
    hive/         # Hive setup and adapters
    sync/         # Firestore sync, JSON export / import
    utils/        # user preferences, units, input validation
  features/
    activity/     # steps, GPS, meals (tracking/ holds the provider and fusion logic)
    alerts/       # thresholds and alerts
    auth/         # sign in / sign up, Local mode
    gamification/ # challenges, achievements, medals
    nutrition/    # food suggestions
    recommendations/
    records/      # health metrics, history, charts, dashboard
    scan/         # OCR device scanning
    settings/     # profile, goals, settings, data import
  shared/widgets/ # shared widgets
test/             # unit and widget tests
docs/             # design notes
```

### Setup and running

1. Install the Flutter SDK and Android SDK. Check with `flutter doctor`.
2. Clone the repo and fetch packages:
   ```bash
   flutter pub get
   ```
3. Generate the Firebase config. `lib/firebase_options.dart` and `android/app/google-services.json` are **not** in the repo (they are gitignored), but the project needs them to build: `main.dart` imports `firebase_options.dart` and the Android build uses the `google-services` plugin. Follow [FIREBASE_SETUP.md](FIREBASE_SETUP.md) (written in Vietnamese):
   ```bash
   dart pub global activate flutterfire_cli
   firebase login
   flutterfire configure
   firebase deploy --only firestore:rules
   ```
   Any Firebase project works. If Firebase cannot initialize at startup (for example no network, or it takes longer than 8 seconds), the app still runs in Local mode and keeps data on the device.
4. Run the app:
   ```bash
   flutter run
   ```

Permissions the app asks for on Android:
- Physical activity: to count steps.
- Camera: to scan devices.
- Location: only when GPS is turned on in the Activity tab. The app does not request background location.

Emulators usually have no step sensor. In that case the app says so and can estimate steps from simulated GPS. To properly test steps and GPS, use a real phone and walk outdoors.

### Tests and build

```bash
flutter analyze
flutter test              # 124 tests
flutter build apk --release
```

The APK is written to `build/app/outputs/flutter-apk/`. The `--release` build is still signed with the debug key. For a real release you need your own keystore; `*.jks`, `*.keystore` and `android/key.properties` are already gitignored.

On GitHub, `.github/workflows/ci.yml` runs `flutter analyze` and `flutter test` on every push or pull request to `main`. The analyze step skips `lib/main.dart` because the repo does not contain `firebase_options.dart`.

See [CHANGELOG.md](CHANGELOG.md) for the change history (written in Vietnamese). The code is released under the [MIT License](LICENSE).

### Publishing an update

The app checks this repo's GitHub Releases for a newer version: when the app opens (at most once every 6 hours, skipped when offline) and when you tap **Settings → Check for updates** (labelled "Kiểm tra cập nhật" in the app). If the latest tag is newer than the installed version, a dialog appears; **Update now** opens the APK download link.

To publish a new version:

1. Bump `version` in `pubspec.yaml`, e.g. `1.1.0+2` → `1.2.0+3` (the number after `+` must go up so Android accepts the update). Add the changes to `CHANGELOG.md`.
2. Build: `flutter build apk --release`.
3. On GitHub, create a Release tagged `v1.2.0` (matching the part before `+`), attach `build/app/outputs/flutter-apk/app-release.apk`, and describe the changes in the release notes. Do not mark it as a draft or pre-release; the app ignores those.
4. Phones running an older version will see the update prompt the next time the app opens.

Note: to install an update over the old app without losing data, every APK must be signed with **the same key**. Release builds are currently signed with the build machine's debug key, which differs from machine to machine. Set up your own keystore before the first public release and always build with it.
