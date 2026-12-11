# Hướng dẫn thiết lập 1 lần: Android Release Keystore & Shorebird OTA cho iPhone

Hai thiết lập dưới đây chỉ cần làm **đúng 1 lần** trên máy Windows.

---

## 1. Tạo Android Release Keystore cố định (để Android tự cài đè không lỗi chữ ký)

Nếu không có keystore cố định, mỗi lần GitHub Actions build sẽ ký bằng debug key khác nhau khiến Android báo *"Ứng dụng chưa được cài đặt / Xung đột gói"*.

### Bước 1: Tạo file khóa (chạy trong PowerShell, lưu ở thư mục an toàn NGOÀI repo)

```powershell
mkdir "$env:USERPROFILE\suc_khoe_keys" -Force
keytool -genkey -v `
  -keystore "$env:USERPROFILE\suc_khoe_keys\upload-keystore.jks" `
  -keyalg RSA -keysize 2048 -validity 10000 `
  -alias suc_khoe_release
```

Nhập mật khẩu khóa (ghi nhớ lại để điền vào GitHub Secrets) và thông tin cá nhân/tổ chức.

> **Quan trọng:** Tuyệt đối không commit file `.jks` lên Git. Nên sao lưu file `upload-keystore.jks` lên Google Drive cá nhân hoặc ổ cứng ngoài để không bao giờ mất.

### Bước 2: Mã hóa Base64 để đưa lên GitHub Secrets

```powershell
[Convert]::ToBase64String([IO.File]::ReadAllBytes("$env:USERPROFILE\suc_khoe_keys\upload-keystore.jks")) | Set-Clipboard
```

### Bước 3: Nạp 4 Secrets vào GitHub

Vào repo trên GitHub → **Settings** → **Secrets and variables** → **Actions** → **New repository secret**, tạo đủ 4 mục:

| Tên Secret | Giá trị |
| :--- | :--- |
| `ANDROID_KEYSTORE_B64` | Dán (`Ctrl+V`) chuỗi Base64 vừa copy ở Bước 2 |
| `ANDROID_KEYSTORE_PASSWORD` | Mật khẩu keystore bạn vừa đặt |
| `ANDROID_KEY_ALIAS` | `suc_khoe_release` |
| `ANDROID_KEY_PASSWORD` | Mật khẩu key (giống mật khẩu keystore nếu bạn bấm Enter) |

**Lưu ý lần đầu chuyển từ bản cũ sang bản ký Release Keystore:**
Chỉ riêng lần đầu tiên chuyển từ bản ký debug cũ sang bản ký Release Keystore, máy Android đang cài bản cũ cần gỡ bản cũ 1 lần rồi cài bản mới. Từ bản mới đó trở về sau, bấm **"Cập nhật ngay"** trong app sẽ tự tải và cài đè thẳng trong 1 chạm, không bao giờ phải gỡ app nữa.

---

## 2. Thiết lập Shorebird OTA cho iPhone (đẩy bản vá Dart/UI tự động không cần Sideloadly)

### Bước 1: Cài Shorebird CLI trên Windows (PowerShell)

```powershell
Set-ExecutionPolicy RemoteSigned -Scope CurrentUser
irm https://raw.githubusercontent.com/shorebirdtech/install/main/install.ps1 | iex
```

Mở lại PowerShell mới, kiểm tra bằng `shorebird --version`.

### Bước 2: Đăng nhập và khởi tạo dự án

```powershell
cd D:\suc_khoe
shorebird login
shorebird init
```

Lệnh `shorebird init` sẽ tạo file `shorebird.yaml` (chứa `app_id` công khai, an toàn để commit) và thêm `shorebird.yaml` vào mục `assets` của `pubspec.yaml`.

### Bước 3: Tạo Service Account API Key cho GitHub Actions

1. Mở [Shorebird Console](https://console.shorebird.dev) → vào **Settings** → **Service accounts**.
2. Tạo một Service Account (vd `github-actions`, quyền **Developer** hoặc **Admin**).
3. Tạo **API Key** cho Service Account đó rồi copy chuỗi key.
4. Vào GitHub repo → **Settings** → **Secrets and variables** → **Actions** → tạo Secret tên **`SHOREBIRD_TOKEN`** và dán key vào.

### Bước 4: Commit `shorebird.yaml` và chạy bản nền 1 lần

```powershell
git add shorebird.yaml pubspec.yaml
git commit -m "chore: init Shorebird OTA config"
git push origin main
```

1. **Cài bản nền lần đầu (khi có đổi icon / thêm plugin native):**
   - Vào GitHub → tab **Actions** → chọn **Shorebird iOS OTA (Release & Patch)** → **Run workflow** → chọn `action = release`.
   - Tải artifact **`ios-shorebird-ipa`** về, cài lên iPhone qua Sideloadly / SideStore 1 lần.
2. **Các lần sửa giao diện / tính năng Dart sau này (OTA tự động):**
   - Push code mới lên `main`.
   - Vào **Actions** → **Shorebird iOS OTA (Release & Patch)** → **Run workflow** → chọn `action = patch`.
   - Khi bạn mở lại app trên iPhone, Shorebird tự tải bản vá ngầm và áp dụng ở lần mở kế tiếp mà **không cần tải `.ipa` hay cắm cáp Sideloadly**.
