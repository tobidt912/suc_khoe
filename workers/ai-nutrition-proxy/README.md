# AI Nutrition Proxy (Cloudflare Worker + Gemini API)

Proxy miễn phí giúp **mọi người dùng app Sức Khỏe Tại Nhà** (cả Android APK lẫn iOS Sideloadly) đều dùng được **Trợ lý thực đơn AI** mà **không lộ Gemini API key** trong code hay file cài đặt.

## Bảo mật
- `GEMINI_API_KEY` nằm hoàn toàn trong Cloudflare Worker Secret.
- Mọi yêu cầu phải kèm Firebase Auth ID Token hợp lệ của project `suc-khoe-tai-nha`.
- Giới hạn mặc định `25 lượt / người dùng / ngày`.

## Cách triển khai (~5 phút, miễn phí 0đ)

1. **Lấy Gemini API key miễn phí:**
   - Mở https://aistudio.google.com/apikey → bấm **Create API key** → copy key (không dán vào code hay GitHub).

2. **Đăng nhập Cloudflare Workers (tài khoản free, không cần thẻ):**
   ```powershell
   cd workers/ai-nutrition-proxy
   npx wrangler login
   ```

3. **Nạp `GEMINI_API_KEY` vào Worker Secret:**
   ```powershell
   npx wrangler secret put GEMINI_API_KEY
   ```
   *(Dán API key vừa tạo rồi bấm Enter.)*

4. **Deploy Worker:**
   ```powershell
   npx wrangler deploy
   ```
   Sau khi chạy xong, terminal in ra URL dạng:
   `https://suc-khoe-ai-nutrition.<ten-tai-khoan>.workers.dev`

5. **Kiểm tra nhanh:**
   Mở `https://suc-khoe-ai-nutrition.<ten-tai-khoan>.workers.dev/health` trên trình duyệt → thấy `{"ok":true,"configured":true}` là xong.

6. **Gắn URL vào bản build APK + IPA trên GitHub Actions:**
   - Vào repo GitHub → **Settings → Secrets and variables → Actions → New repository secret**
   - Name: `AI_NUTRITION_PROXY_URL`
   - Value: `https://suc-khoe-ai-nutrition.<ten-tai-khoan>.workers.dev`
   - *(Lưu ý: URL Worker không phải bí mật, bạn cũng có thể dán trực tiếp trong mục **Cài đặt → Máy chủ AI dinh dưỡng** ngay trên điện thoại để test trước khi build lại.)*
