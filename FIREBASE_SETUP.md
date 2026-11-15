# Hướng dẫn cấu hình Firebase cho app Sức Khỏe Tại Nhà

App được thiết kế theo hướng **offline-first**. Nếu chưa cấu hình Firebase, app vẫn hoạt động bình thường 100% trên thiết bị bằng cơ sở dữ liệu nội bộ Hive (chế độ local với mã định danh thiết bị duy nhất).

Để bật tính năng đồng bộ đám mây và đăng nhập nhiều thiết bị qua Firebase, bạn chỉ cần thực hiện 3 bước sau:

---

### Bước 1: Cài đặt FlutterFire CLI (nếu chưa có)
Mở terminal trên máy tính và chạy:
```bash
dart pub global activate flutterfire_cli
```

### Bước 2: Đăng nhập Firebase
```bash
firebase login
```
*(Trình duyệt sẽ mở để bạn đăng nhập tài khoản Google của bạn)*

### Bước 3: Cấu hình dự án tự động
Chuyển vào thư mục `suc_khoe` và chạy:
```bash
cd "D:\đồ án chuyên ngành\suc_khoe"
flutterfire configure
```
- Chọn dự án Firebase của bạn (hoặc chọn tạo mới).
- Chọn nền tảng: **Android** (và Web/iOS nếu muốn).
- Lệnh sẽ tự động tải file `google-services.json` vào thư mục `android/app/` và tạo `lib/firebase_options.dart`.

### Bước 4: Triển khai Firestore Security Rules
Trong thư mục `suc_khoe` đã có sẵn file `firestore.rules`. Triển khai lên Firebase bằng lệnh:
```bash
firebase deploy --only firestore:rules
```

---
*Sau khi xong bước 3, khởi động lại app là hệ thống sẽ tự động chuyển từ chế độ **Local** sang chế độ **Firebase Cloud Sync**!*

