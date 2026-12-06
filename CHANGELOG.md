# Changelog

Ghi lại các thay đổi đáng chú ý của project. Định dạng theo [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

### Added
- Tự kiểm tra bản cập nhật qua GitHub Releases (`package_info_plus`, `url_launcher`): kiểm tra ngầm khi mở app (tối đa 1 lần / 6 giờ) và nút "Kiểm tra cập nhật" trong Cài đặt. Hộp thoại có "Cập nhật ngay" để mở link APK, và "Bỏ qua bản này".
- Khai báo rõ quyền `INTERNET` cho bản release và `<queries>` mở link `https` (Android 11+).

## [1.1.0] - 2026-12-06

### Added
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
