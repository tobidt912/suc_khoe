# Đóng góp / Contributing

[Tiếng Việt](#tiếng-việt) · [English](#english)

---

## Tiếng Việt

Tài liệu này ghi lại cách nhóm làm việc với repo, để ai vào cũng làm giống nhau.

### Quy trình

1. **Mở Issue trước.** Lỗi thì dùng mẫu "Báo lỗi", việc mới thì dùng mẫu "Đề xuất tính năng". Sửa vặt (lỗi chính tả, đổi màu) thì có thể bỏ qua bước này.
2. **Tạo nhánh từ `main` mới nhất**, đặt tên theo loại việc:
   ```bash
   git checkout main
   git pull
   git checkout -b feat/goi-y-mon-theo-mua
   ```
   Tiền tố dùng: `feat/`, `fix/`, `docs/`, `chore/`.
3. **Code và commit** theo quy ước bên dưới. Trước khi đẩy lên, chạy:
   ```bash
   flutter analyze
   flutter test
   ```
4. **Mở Pull Request vào `main`.** Điền mẫu PR, ghi `Closes #<số issue>` để issue tự đóng khi merge.
5. **Chờ CI xanh và ít nhất 1 người review**, rồi mới merge.

Không push thẳng lên `main`. Mọi thay đổi đều đi qua PR, kể cả khi chỉ sửa tài liệu.

### Quy ước commit

Dòng đầu ngắn gọn, bắt đầu bằng loại thay đổi:

- `feat:` thêm tính năng
- `fix:` sửa lỗi
- `docs:` tài liệu, README
- `test:` thêm hoặc sửa test
- `chore:` cấu hình, CI, nâng package
- `refactor:` sửa code mà không đổi hành vi

Ví dụ: `fix: trang thai di bo khong bi ket khi pedestrianStatus ngung bao`.

### Phiên bản và phát hành

Phiên bản theo [Semantic Versioning](https://semver.org/) dạng `MAJOR.MINOR.PATCH`:

- `PATCH` (1.1.0 → 1.1.1): chỉ sửa lỗi.
- `MINOR` (1.1.0 → 1.2.0): thêm tính năng, không làm hỏng dữ liệu hay cách dùng cũ.
- `MAJOR` (1.x → 2.0.0): thay đổi lớn, ví dụ đổi cấu trúc dữ liệu không tương thích.

Mỗi PR đáng kể thì ghi vào mục `[Unreleased]` trong `CHANGELOG.md`. Khi đủ một mốc thì mới phát hành:

1. Đổi `[Unreleased]` thành số phiên bản kèm ngày.
2. Tăng `version` trong `pubspec.yaml` (cả số build sau dấu `+`).
3. Tạo tag và GitHub Release `vX.Y.Z`, đính kèm `app-release.apk`. Các bước chi tiết xem trong README, mục "Phát hành bản cập nhật".

Gom nhiều thay đổi vào một bản phát hành. Đừng tạo tag cho từng sửa nhỏ, vì mỗi Release sẽ hiện thông báo cập nhật trên điện thoại người dùng.

### Không commit những file này

- `lib/firebase_options.dart`, `android/app/google-services.json`, `GoogleService-Info.plist`
- `.env`, `.env.*`
- Keystore: `*.jks`, `*.keystore`, `android/key.properties`

Các file này đã nằm trong `.gitignore`. Nếu lỡ commit thì báo nhóm ngay để đổi khóa, vì chỉ xóa khỏi commit mới là chưa đủ: file vẫn còn trong lịch sử git.

---

## English

This file describes how the team works with the repo, so everyone does things the same way.

### Workflow

1. **Open an issue first.** Use the "Bug report" form for bugs and "Feature request" for new work. Tiny fixes (typos, colors) can skip this.
2. **Branch off the latest `main`**, named after the type of work:
   ```bash
   git checkout main
   git pull
   git checkout -b feat/seasonal-meal-suggestions
   ```
   Prefixes: `feat/`, `fix/`, `docs/`, `chore/`.
3. **Code and commit** following the convention below. Before pushing, run:
   ```bash
   flutter analyze
   flutter test
   ```
4. **Open a pull request into `main`.** Fill in the PR template and write `Closes #<issue number>` so the issue closes on merge.
5. **Wait for green CI and at least one review**, then merge.

Do not push directly to `main`. Every change goes through a PR, even docs-only changes.

### Commit messages

Keep the first line short and start it with the type of change:

- `feat:` new feature
- `fix:` bug fix
- `docs:` documentation, README
- `test:` add or update tests
- `chore:` config, CI, dependency bumps
- `refactor:` code changes with no behavior change

Example: `fix: walking status no longer sticks when pedestrianStatus stops reporting`.

### Versioning and releases

Versions follow [Semantic Versioning](https://semver.org/), `MAJOR.MINOR.PATCH`:

- `PATCH` (1.1.0 → 1.1.1): bug fixes only.
- `MINOR` (1.1.0 → 1.2.0): new features that keep old data and behavior working.
- `MAJOR` (1.x → 2.0.0): big or incompatible changes, e.g. a data format change.

Add notable changes to the `[Unreleased]` section of `CHANGELOG.md` in each PR. When a milestone is ready, release it:

1. Rename `[Unreleased]` to the version number and date.
2. Bump `version` in `pubspec.yaml`, including the build number after `+`.
3. Create the tag and GitHub Release `vX.Y.Z` with `app-release.apk` attached. Detailed steps are in the README under "Publishing an update".

Group several changes into one release. Do not tag every small fix, because each Release shows an update prompt on users' phones.

### Never commit these files

- `lib/firebase_options.dart`, `android/app/google-services.json`, `GoogleService-Info.plist`
- `.env`, `.env.*`
- Keystores: `*.jks`, `*.keystore`, `android/key.properties`

They are already in `.gitignore`. If one gets committed by accident, tell the team right away so the keys can be rotated. Removing the file in a new commit is not enough, because it stays in the git history.
