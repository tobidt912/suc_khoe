# Thiết kế: Giao diện Clean, Sửa biểu đồ theo dõi tháng & AI Gợi ý đồ ăn (Cloudflare Worker + Gemini API)

**Ngày:** 2026-12-11  
**Dự án:** Sức Khỏe Tại Nhà (`D:\suc_khoe`, Flutter + Firebase + Hive)  
**Trạng thái:** Đã duyệt & triển khai

---

## 1. Mục tiêu & Lý do
1. **Sửa lỗi biểu đồ theo dõi tháng:** Ảnh chụp thực tế trên iPhone cho thấy khi chọn `Tháng` (`30 ngày`), nhãn trục X ở góc phải bị đè chồng (`09/12` đè `11/12` thành `09/121/12`), trục Y bị dính số ở hai đầu (`40`/`34`, `150`/`140`), nhãn đường ngưỡng hiện `.0` thừa (`Ngưỡng cao 140.0`) và nằm đè nét lưới.
2. **Giao diện sạch (Clean UI) hơn:** Giảm màu neon gắt (`#00C853`) và thanh dọc 6px trên thẻ chỉ số, thay `ChoiceChip` / `SegmentedButton` màu xanh rêu xỉn Material 3 kèm dấu `✓` bằng thanh lọc pill & segmented control gọn kiểu iOS, bỏ nút ngôi sao giả trên header, thống nhất bảng màu Emerald dịu + nền sáng/tối tinh khiết và chuẩn hóa cỡ chữ.
3. **Tích hợp AI thật cho mục Gợi ý đồ ăn:** Thay bộ lọc tĩnh 100 món đơn điệu bằng Trợ lý thực đơn AI (Gemini qua **Cloudflare Worker Proxy**) để mọi người dùng đăng nhập đều dùng ngay không cần tự nhập API key, an toàn tuyệt đối (không lộ API key trên repo public hay `.apk`/`.ipa`) và chạy bền vững trên cả iOS Sideloadly lẫn Android APK cài ngoài.

### Non-goals & Anti-goals
- Không đổi schema Hive hay `firestore.rules`.
- Không lưu Gemini API key trong code, git hay binary app.
- Không dùng `firebase_ai` vì Firebase ép buộc App Check (hạn chót 21/01/2027), không tương thích với iOS Sideloadly Apple ID miễn phí và Android APK phát hành ngoài Play Store.
- Không gửi dữ liệu nhận dạng cá nhân hoặc trị số y tế thô lên AI free tier — chỉ gửi cờ phân loại tổng quát (`highBloodPressure`, `highGlucose`, `overweight`...), ngân sách calo, khung bữa và yêu cầu người dùng nhập.

---

## 2. Phương án kiến trúc AI đã chốt
- **Đã chọn: Cloudflare Worker Proxy (`workers/ai-nutrition-proxy/`) + Gemini Developer API (`gemini-3.8-flash` fallback `gemini-3.5-flash-lite`)**
  - Gemini API key lưu 100% trong Cloudflare Worker Secret (`GEMINI_API_KEY`).
  - Worker xác thực **Firebase Auth ID Token** (JWT ký bởi Google cho project `suc-khoe-tai-nha` qua JWKS public keys của Google, kiểm tra `aud`, `iss`, `exp`, `sub`) trước khi gọi Gemini.
  - Worker áp dụng giới hạn chống spam server-side (`25` lượt/user/ngày, kiểm tra kích thước payload) và trả JSON có cấu trúc chuẩn.
  - App Flutter truyền URL Worker qua `--dart-define=AI_NUTRITION_PROXY_URL=...` (nạp từ GitHub Actions Variable/Secret `AI_NUTRITION_PROXY_URL`, kèm tùy chọn dán/đổi URL trong màn Cài đặt cho dev/test) và dùng `dart:io` `HttpClient` chuẩn (không thêm SDK native mới cho iOS/Android).
  - Fallback tự động: khi chưa cấu hình URL Worker, chưa đăng nhập Firebase, mất mạng hoặc gặp lỗi tạm thời, app tự lùi êm về bộ gợi ý offline 100 món (`FoodSuggestionService`) kèm thông báo trạng thái rõ ràng.

---

## 3. Thiết kế chi tiết

### 3.1. Sửa triệt để Biểu đồ theo dõi (`chart_axis_helper.dart`, `charts_screen.dart`, `activity_screen.dart`)
- **Trục X không bao giờ đè chữ:**
  - `Ngày (1d)`: `maxX = 24`, `interval = 6` → `0h, 6h, 12h, 18h, 24h`.
  - `Tuần (7d)`: `maxX = 168`, `interval = 24` (hoặc `48` nếu bề rộng hẹp `< 340px`).
  - `Tháng (30d)`: `maxX = 720`, **`interval = 144` (6 ngày)** → chia đều 5 khoảng (`0, 144, 288, 432, 576, 720`), không bao giờ còn mốc lẻ sát biên (`672` vs `720`).
  - Bảo vệ tổng quát: chỉ vẽ nhãn tại đúng bội `interval` và dùng `SideTitleFitInsideData.fromTitleMeta(meta, distanceFromEdge: 4)`.
- **Trục Y tròn đẹp (`computeNiceYAxis`):**
  - Tính bước nhảy đẹp (`1, 2, 5, 10, 20, 25, 50`), làm tròn `minY` xuống bội `interval` (`>= 0`) và `maxY` lên bội `interval` có khoảng đệm hợp lý để đường ngưỡng không dính mép.
  - Tùy chỉnh `leftTitles` cỡ `11.5`, `tabularFigures`, bỏ `.0` thừa cho số nguyên.
- **Lưới & Tóm tắt gọn:**
  - Chỉ vẽ lưới ngang siêu mảnh (`drawVerticalLine: false`), bỏ viền hộp ngoài.
  - Nhãn ngưỡng ngắn gọn (`Cao 140`, `Thấp 90`), bỏ `.0` thừa.
  - Thay thẻ dọc dưới biểu đồ bằng hàng 3 ô KPI gọn (`Cao nhất` | `Thấp nhất` | `Số lần đo`).
  - Áp dụng lưới ngang mảnh + nhãn trục Y gọn cho `_StepsChart` & `_CaloriesChart` trong `activity_screen.dart`.

### 3.2. Clean UI toàn app (`app_theme.dart`, `clean_controls.dart`, các màn chính)
- **Bảng màu & Theme:** Emerald dịu `#10B981` (Light text/icon `#059669`, Dark `#34D399`); Light nền `#F8FAFC` / card `#FFFFFF` / viền `1px #E2E8F0`; Dark nền `#0F1115` / card `#171A21` / viền `1px #262B36`. Bỏ shadow nặng, bo góc đồng bộ `16–20px`, thoáng dấu tiếng Việt (`letterSpacing` nhẹ), `tabularFigures` cho số liệu.
- **Component lọc sạch (`clean_controls.dart`):** `CleanFilterBar` (pill không có dấu `✓`) và `CleanSegmentedControl<T>` kiểu iOS gọn cho `HistoryScreen` & `ChartsScreen`.
- **Dashboard & Cards:** Bỏ nút ngôi sao giả trên `_DashboardHeader`; bỏ thanh dọc 6px bên trái `MetricCard`; làm gọn BottomNavigationBar (viền trên mảnh 1px, bỏ shadow `elevation: 12`); đồng bộ hằng màu `#00C853` sang `AppTheme.primaryColor`.

### 3.3. AI Gợi ý đồ ăn (`ai_food_advisor_service.dart`, `food_suggestion_sheet.dart`, `meal_suggestion_widgets.dart`)
- **Dịch vụ `AiFoodAdvisorService`:**
  - Interface `AiNutritionClient` (dễ mock 100% trong test) + bản thật `CloudflareAiNutritionClient` gọi HTTPS `POST` tới Cloudflare Worker kèm header `Authorization: Bearer <firebaseIdToken>`.
  - Đầu vào gửi lên Worker đã ẩn danh: `mealType` (`sáng|trưa|tối|phụ|cả ngày`), `goalKcal`, `eatenKcal`, `remainingKcal`, `healthFlags` (chỉ danh sách cờ phân loại, không gửi số đo thô/tên/email), `recentMeals` (tối đa 8 tên món đã ăn 3 ngày gần đây để tránh trùng), `presets` (chip người dùng chọn), `userPrompt` (<= 300 ký tự), `variationSeed` (khi bấm "Gợi ý khác").
  - Cache theo chữ ký yêu cầu + giới hạn cooldown `3s` + giới hạn tối đa `25` lượt/ngày/thiết bị trong `metaBox`.
  - Parser phòng thủ chặt (validate `kcal` 20..2500, macro không âm, fallback offline `FoodSuggestionService` êm ái khi thiếu cấu hình/chưa đăng nhập/offline/lỗi server).
- **Trải nghiệm UI:**
  - Mở từ nút **"Hỏi AI thực đơn"** → gọi AI ngay 1 lần (nếu đã có cache thì hiện tức thì).
  - Chuyển 5 khung bữa (`Sáng | Trưa | Tối | Phụ | Cả ngày`) không tự bắn request thừa; hiện cache AI nếu có hoặc gợi ý offline kèm nút gọi AI rõ ràng.
  - 6 chip yêu cầu (`Theo sức khỏe`, `Giảm cân`, `Tăng đạm`, `Tiết kiệm < 40k`, `Nấu nhanh 15p`, `Thanh đạm`) chọn kết hợp được với ô nhập nguyên liệu tự do rồi bấm nút **Gợi ý AI** hoặc **Đổi thực đơn**.
  - Mỗi món AI có nút **`+ Ghi bữa này`** (1 chạm vào `ActivityCubit.addMeal`) và nút **`Lưu món`** (cất vào `CustomFoodStore` — "Món của tôi").
- **Cloudflare Worker (`workers/ai-nutrition-proxy/`):**
  - Code chuẩn ES Module (`src/index.js`), `wrangler.toml`, hướng dẫn deploy 5 phút (`README.md`) kèm verify Firebase JWT, gọi Gemini REST API (`gemini-3.8-flash` fallback `gemini-3.5-flash-lite`) với `responseMimeType: 'application/json'`, rate limit theo `uid`, CORS/security headers.
  - Cập nhật `.github/workflows/build-release.yml` truyền tùy chọn `--dart-define=AI_NUTRITION_PROXY_URL=...` từ GitHub Variable/Secret `AI_NUTRITION_PROXY_URL` nếu có.
