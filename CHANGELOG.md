# Changelog

Ghi lại các thay đổi đáng chú ý của project. Định dạng theo [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [1.2.2] - 2026-12-26

### Fixed
- Quét máy đo huyết áp nhận diện tốt hơn các chữ số trên màn hình LCD, phân biệt huyết áp với nhịp tim và bỏ qua mã máy.
- Xóa kết quả cũ khi quét lại hoặc đổi loại chỉ số. Kiểm tra nhịp tim trước khi lưu, lưu cùng lần đo huyết áp và tránh tạo bản ghi trùng khi bấm nhiều lần.
- Phân biệt cân nặng với BMI khi quét cân điện tử. Sửa quy đổi pound và ngưỡng hiển thị trên biểu đồ khi dùng lb hoặc °F.
- Xử lý trường hợp thiết bị Android thiếu cảm biến phát hiện bước chân.

### Changed
- Giảm thời gian xử lý ảnh khi nhận diện được số đo ngay từ ảnh gốc.
- Giảm số lần đọc lịch sử đo trên màn hình Tổng quan và khi tạo gợi ý sức khỏe, dinh dưỡng.

## [1.2.1] - 2026-12-11

### Added
- **Tự tải và cài đặt bản cập nhật APK ngay trong ứng dụng Android:** hộp thoại cập nhật hiển thị thanh tiến độ (`%` và dung lượng MB), hỗ trợ hủy tải, tự động chuyển sang trình cài đặt Android (`FileProvider` + `REQUEST_INSTALL_PACKAGES`) sau khi tải xong và tự tiếp tục cài ngay khi người dùng vừa bật quyền "Cho phép từ nguồn này" quay lại app.
- **Ký APK Release bằng Keystore cố định:** cập nhật `android/app/build.gradle.kts` và workflow `build-release.yml` tự nạp 4 secrets `ANDROID_KEYSTORE_*` để các bản cập nhật sau cài đè mượt trên Android mà không bị xung đột chữ ký.
- **Workflow Shorebird OTA cho iPhone (`.github/workflows/shorebird-ios.yml`):** hỗ trợ build bản nền `.ipa` tích hợp Shorebird (`action=release`) và đẩy bản vá Dart/UI tự động qua mạng (`action=patch`) không cần cài lại qua Sideloadly.
- Mở rộng bộ kiểm thử lên 158 unit/widget test (`test/apk_in_app_updater_test.dart`).

### Changed
- **Logo ứng dụng mới cho Android & iOS:** thay hoàn toàn biểu tượng Flutter mặc định bằng logo trái tim trắng + nhịp ECG trên nền gradient xanh ngọc (`#10B981 → #047857`), đầy đủ Adaptive Icon API 26+ (kèm monochrome) trên Android và 15 kích thước chuẩn `AppIcon.appiconset` trên iOS.

## [1.2.0] - 2026-12-11

### Added
- **Trợ lý dinh dưỡng AI (Cloudflare Worker Proxy + Gemini API):**
  - Nút pop tròn **AI** nổi (kéo thả tự do, tự hít về mép trái/phải) mở màn hình **Khung Chat AI** 2 chiều, nhớ ngữ cảnh hội thoại trong ngày và ẩn danh dữ liệu y tế trước khi gửi.
  - Hỏi gì trả lời đúng trọng tâm (hỏi calo/dinh dưỡng trả lời gọn bằng chữ; khi hỏi gợi ý món/thực đơn mới đính kèm thẻ món có nút **Ghi bữa này** 1 chạm và **Lưu** vào Món của tôi).
  - Xác thực bằng Firebase Auth ID Token, giấu 100% Gemini API key ở Cloudflare Worker Secret (không có key trong app hay GitHub), hỗ trợ tự động build kèm URL proxy qua GitHub Secret `AI_NUTRITION_PROXY_URL` và tự fallback ngoại tuyến khi mất mạng.
- Mở rộng bộ kiểm thử lên 151 unit/widget test (trục biểu đồ, ẩn danh dữ liệu AI, chat đa lượt và nút pop tròn).

### Changed
- **Giao diện Clean UI tràn viền (Edge-to-Edge):** thanh trạng thái trên & thanh điều hướng đáy trong suốt trên Android/iOS, thanh điều hướng đáy kính mờ (`extendBody` + `BackdropFilter`), bảng màu Emerald dịu đồng bộ Light/Dark Mode, thanh lọc pill & segmented control gọn kiểu iOS.
- Tinh giản màn Tổng quan & Vận động: bỏ nút ngôi sao thừa, bỏ thanh màu dày 6px trên thẻ chỉ số, gỡ khối "Gợi ý bữa ăn" tĩnh trùng lặp (gom gọn vào nút pop tròn AI).

### Fixed
- Sửa triệt để lỗi biểu đồ theo dõi tháng: trục X chia đều 6 ngày không còn đè chữ ở góc phải (`09/121/12`), trục Y tự làm tròn bội số đẹp hết dính số ở biên (`34/40`, `140/150`), bỏ `.0` thừa, chuyển sang lưới ngang mảnh và 3 ô KPI ngang; đồng bộ lưới & trục cho biểu đồ 7 ngày.

## [1.1.1] - 2026-12-10

### Added
- Hỗ trợ build và đóng gói bản iOS không ký (`.ipa`, cài qua Sideloadly / SideStore) song song với Android `.apk` trên GitHub Actions (`build-release.yml`), tự động đăng cả 2 file lên GitHub Releases khi đẩy tag `v*`.
- Kiểm tra cập nhật đa nền tảng: tự nhận diện đúng file `.apk` (Android) hoặc `.ipa` (iOS) trên GitHub Releases kèm hướng dẫn cài lại qua Sideloadly/SideStore trên iOS.
- Nâng cấp Ghi bữa ăn (`AddMealSheet`): tìm kiếm không dấu toàn bộ 100+ món Việt, chọn ghép nhiều món với khẩu phần (`0.5x`–`5x`), bộ tính calo theo nguyên liệu/gram (34 nguyên liệu phổ biến) hoặc theo Đạm·Tinh bột·Béo (`4P + 4C + 9F`), lưu "Món của tôi" vào Hive và xóa bữa ăn.
- Bổ sung nút `<` về Trang chủ trên thanh tiêu đề các tab và nút Home 1 chạm ở toàn bộ màn hình phụ; bật vuốt cạnh trái quay lại chuẩn iOS (`CupertinoPageRoute`).
- Mở rộng bộ kiểm thử lên 138 unit/widget test (OCR cân LED trắng, lọc màn hình không phải thiết bị, CoreMotion iOS và bộ tính calo).

### Fixed
- Sửa lỗi văng app khi quét thiết bị (OCR) trên iOS: bổ sung `-ObjC` / `-all_load`, nhúng `LatinOCRResources.bundle` (ML Kit 9.0.3), nâng `google_mlkit_text_recognition` lên `1.0.3` tương thích `firebase-ios-sdk 13`, và tối ưu bộ nhớ/tốc độ tiền xử lý ảnh.
- Cải thiện OCR cho cân điện tử mặt kính trắng LED trắng (lọc hình thái White Top-Hat + nối nét 7 đoạn), nhận diện số thiếu dấu thập phân (`4425` → `44.25`), và chặn đọc nhầm số ảo từ ảnh màn hình code/văn bản không phải thiết bị đo.
- Sửa độ trễ đếm bước và trạng thái "Đứng yên / Đang đi bộ" trên iOS: đồng bộ sẵn số bước `CMPedometer` (CoreMotion) khi mở hoặc quay lại app và khởi chạy `pedestrianStatus` ngay khi bắt đầu theo dõi.

## [1.1.0] - 2026-12-06

### Added
- Tự kiểm tra bản cập nhật qua GitHub Releases (`package_info_plus`, `url_launcher`): kiểm tra ngầm khi mở app (tối đa 1 lần / 6 giờ) và nút "Kiểm tra cập nhật" trong Cài đặt. Hộp thoại có "Cập nhật ngay" để mở link tải bản mới và "Bỏ qua bản này".
- Khai báo rõ quyền `INTERNET` cho bản release và `<queries>` mở link `https` (Android 11+).
- Đếm bước chân realtime qua `StepTrackingProvider` (package `provider`). Số bước, quãng đường, calo và phút vận động cập nhật ngay trên Tổng quan và Vận động mà không cần tải lại.
- Định vị GPS tùy chọn (`geolocator`), chỉ chạy khi app đang mở:
  - Lọc nhiễu khi đứng yên.
  - Bỏ qua số bước khi đang đi xe.
  - Tự hiệu chỉnh sải chân; sải chân mặc định tính theo chiều cao và giới tính.
  - Thêm quyền `ACCESS_FINE_LOCATION` / `ACCESS_COARSE_LOCATION`; không xin quyền vị trí chạy nền.
- Gợi ý món ăn Việt: danh mục 100 món chia theo bữa, lọc theo calo còn lại, BMI, huyết áp và đường huyết gần nhất. Thêm món vào nhật ký bằng 1 chạm.
- Thử thách ngày / tuần / tháng.
- Thành tựu và huy chương 4 hạng (Đồng, Bạc, Vàng, Kim cương). Tự mở khóa khi bước chân, bản ghi hoặc bữa ăn thay đổi. Dữ liệu lưu trong Hive, không đổi `firestore.rules`.
- Nhập dữ liệu từ file JSON sao lưu (`file_picker`): có màn hình xem trước, kiểm tra dữ liệu chặt, chọn Gộp (không trùng ID) hoặc Ghi đè (có khôi phục nếu lỗi).
- Hai mục mới có thể bật/tắt trên trang chủ: Thử thách & Huy chương, Gợi ý món ăn.
- Unit test và widget test cho các phần mới (tổng 110 test).
- README song ngữ, ảnh chụp màn hình, CI GitHub Actions (analyze + test), giấy phép MIT.

### Changed
- File xuất JSON lên định dạng v2: thêm `schemaVersion`, dữ liệu thử thách / huy chương và vài trường tùy chọn. File xuất từ bản cũ vẫn nhập được.
- `DailyActivity` có thêm `distanceKm` và `activeMinutes`. Hai trường này chỉ lưu trong Hive, không đẩy lên Firestore.
- `SyncService` tự chạy lại một lượt nếu được gọi trong lúc đang đồng bộ, để dữ liệu vừa nhập không bị bỏ sót.

### Fixed
- Trạng thái "Đứng yên" bị kẹt trên một số máy Android khi `pedestrianStatusStream` không báo lại "đang đi". Giờ app ưu tiên bước chân thật từ cảm biến và tự chuyển về đứng yên sau vài giây không có bước.
- Khả năng ghi đè mất số bước mới hơn khi vừa thêm bữa ăn: trước đây `StepService.updateToday` đọc dữ liệu cũ trước một lệnh chờ bất đồng bộ.

## [1.0.0] - 2026-11-15

### Added
- Ghi và theo dõi 5 chỉ số: huyết áp, nhịp tim, đường huyết, nhiệt độ, cân nặng (kèm BMI). Có lịch sử và biểu đồ.
- Quét máy đo huyết áp / cân bằng ML Kit OCR, kèm bộ giải mã LCD 7 đoạn chạy offline. Người dùng luôn được kiểm tra, sửa trước khi lưu.
- Ngưỡng cảnh báo cho từng chỉ số. Có cảnh báo sớm khi chỉ số trong khoảng ~10% sát ngưỡng, và đề xuất sức khỏe theo luật.
- Đếm bước chân bằng `pedometer`, ghi bữa ăn và calo.
- Lưu offline-first bằng Hive. Đăng nhập Firebase và đồng bộ Cloud Firestore (có realtime listener); có chế độ Local khi không dùng Firebase.
- Giao diện Sáng / Tối / Theo hệ thống, tùy chỉnh trang chủ, đổi đơn vị đo, xuất dữ liệu JSON, xóa dữ liệu cá nhân.
