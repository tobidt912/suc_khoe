import '../../features/activity/data/daily_activity.dart';
import '../../features/activity/data/meal_log.dart';
import '../../features/alerts/data/alert.dart';
import '../../features/alerts/data/threshold.dart';
import '../../features/recommendations/data/recommendation.dart';
import '../../features/records/data/health_record.dart';

/// Chế độ nhập dữ liệu.
enum ImportMode {
  /// Gộp: giữ dữ liệu hiện có, chỉ thêm bản ghi chưa có (không trùng ID / nội dung).
  merge,

  /// Ghi đè: thay toàn bộ dữ liệu của tài khoản hiện tại bằng nội dung tệp.
  replace,
}

/// Tên các mục (section) trong tệp JSON xuất/nhập.
class ImportSections {
  ImportSections._();

  static const String healthRecords = 'healthRecords';
  static const String meals = 'meals';
  static const String dailyActivities = 'dailyActivities';
  static const String thresholds = 'thresholds';
  static const String alerts = 'alerts';
  static const String recommendations = 'recommendations';
  static const String profile = 'profile';
  static const String gamification = 'gamification';

  /// 6 mục dạng danh sách (theo thứ tự hiển thị).
  static const List<String> lists = [
    healthRecords,
    meals,
    dailyActivities,
    thresholds,
    alerts,
    recommendations,
  ];

  static const List<String> all = [...lists, profile, gamification];

  /// Nhãn tiếng Việt cho UI.
  static String label(String section) {
    switch (section) {
      case healthRecords:
        return 'Chỉ số sức khỏe';
      case meals:
        return 'Bữa ăn';
      case dailyActivities:
        return 'Hoạt động ngày';
      case thresholds:
        return 'Ngưỡng cảnh báo';
      case alerts:
        return 'Cảnh báo';
      case recommendations:
        return 'Đề xuất';
      case profile:
        return 'Hồ sơ & mục tiêu';
      case gamification:
        return 'Thử thách & huy chương';
    }
    return section;
  }

  /// Tên collection Firestore / khóa refresh tương ứng (dùng cho notifyLocalChanges).
  static String collectionOf(String section) {
    switch (section) {
      case healthRecords:
        return 'health_records';
      case dailyActivities:
        return 'activities';
    }
    return section;
  }
}

/// Một lỗi / cảnh báo khi đọc tệp.
class ImportIssue {
  final String section;
  final int? index;
  final String message;

  const ImportIssue(this.section, this.message, {this.index});

  @override
  String toString() {
    final where = section.isEmpty
        ? ''
        : '${ImportSections.label(section)}${index == null ? '' : ' #${index! + 1}'}: ';
    return '$where$message';
  }
}

/// Thống kê một mục so với dữ liệu hiện có trên máy (tính theo chế độ Gộp).
class ImportSectionStats {
  /// Số phần tử trong tệp.
  final int total;

  /// Số phần tử hợp lệ (sau khi bỏ lỗi và trùng lặp trong tệp).
  final int valid;

  /// Số phần tử lỗi bị bỏ qua.
  final int invalid;

  /// Sẽ được thêm mới.
  final int toAdd;

  /// Sẽ cập nhật bản hiện có (vd. hoạt động ngày lấy giá trị lớn hơn, khôi phục bản đã xóa).
  final int toUpdate;

  /// Đã có trên máy, sẽ bỏ qua khi Gộp.
  final int duplicates;

  const ImportSectionStats({
    this.total = 0,
    this.valid = 0,
    this.invalid = 0,
    this.toAdd = 0,
    this.toUpdate = 0,
    this.duplicates = 0,
  });

  static const ImportSectionStats empty = ImportSectionStats();
}

/// Hồ sơ & mục tiêu đọc từ tệp (chỉ gồm field hợp lệ).
class ImportedProfile {
  final double? heightCm;
  final String? gender;
  final String? birthdate;
  final String? activityLevel;
  final String? weightUnit;
  final String? distanceUnit;
  final String? tempUnit;
  final int? goalSteps;
  final int? goalActiveMinutes;
  final int? goalCaloriesBurned;
  final int? goalCaloriesIntake;

  /// Các khóa hồ sơ có mặt trong tệp với giá trị hợp lệ (kể cả `null` tường minh với
  /// heightCm/gender/birthdate/activityLevel). Dùng ở chế độ Ghi đè để biết field nào cần xóa.
  final Set<String> presentKeys;

  const ImportedProfile({
    this.heightCm,
    this.gender,
    this.birthdate,
    this.activityLevel,
    this.weightUnit,
    this.distanceUnit,
    this.tempUnit,
    this.goalSteps,
    this.goalActiveMinutes,
    this.goalCaloriesBurned,
    this.goalCaloriesIntake,
    this.presentKeys = const {},
  });

  bool get isEmpty => presentKeys.isEmpty;
}

/// Dữ liệu đã validate & đã gán lại `userId` (và id phụ thuộc uid) theo tài khoản hiện tại.
class ParsedImportBundle {
  final List<HealthRecord> records;
  final List<MealLog> meals;
  final List<DailyActivity> activities;
  final List<Threshold> thresholds;
  final List<Alert> alerts;
  final List<Recommendation> recommendations;
  final ImportedProfile? profile;
  final Map<String, dynamic>? gamification;

  const ParsedImportBundle({
    this.records = const [],
    this.meals = const [],
    this.activities = const [],
    this.thresholds = const [],
    this.alerts = const [],
    this.recommendations = const [],
    this.profile,
    this.gamification,
  });

  static const ParsedImportBundle empty = ParsedImportBundle();

  int get listItemCount =>
      records.length +
      meals.length +
      activities.length +
      thresholds.length +
      alerts.length +
      recommendations.length;
}

/// Kết quả xem trước (KHÔNG ghi gì vào máy).
class ImportPreview {
  final bool isValid;
  final int schemaVersion;
  final String? appName;
  final DateTime? exportedAt;
  final String? sourceUserId;
  final String? sourceEmail;

  /// uid của tài khoản đang đăng nhập lúc xem trước — import sẽ từ chối nếu tài khoản đã đổi.
  final String? targetUserId;
  final bool isDifferentAccount;
  final Map<String, ImportSectionStats> sections;
  final List<ImportIssue> errors;
  final List<ImportIssue> warnings;

  /// Tổng số lỗi phần tử (danh sách [errors]/[warnings] có thể bị cắt bớt để hiển thị).
  final int invalidItemCount;
  final ParsedImportBundle bundle;

  const ImportPreview({
    required this.isValid,
    required this.schemaVersion,
    this.appName,
    this.exportedAt,
    this.sourceUserId,
    this.sourceEmail,
    this.targetUserId,
    this.isDifferentAccount = false,
    this.sections = const {},
    this.errors = const [],
    this.warnings = const [],
    this.invalidItemCount = 0,
    this.bundle = ParsedImportBundle.empty,
  });

  ImportSectionStats stats(String section) =>
      sections[section] ?? ImportSectionStats.empty;

  bool get hasProfile => bundle.profile != null && !bundle.profile!.isEmpty;
  bool get hasGamification => bundle.gamification != null;
  int get totalValidItems => bundle.listItemCount;
  int get totalNewItems => ImportSections.lists.fold(
    0,
    (sum, s) => sum + stats(s).toAdd + stats(s).toUpdate,
  );
}

/// Kết quả sau khi nhập.
class ImportResult {
  final ImportMode mode;
  final Map<String, int> added;
  final Map<String, int> updated;
  final Map<String, int> skipped;
  final Map<String, int> removed;
  final bool profileApplied;
  final bool gamificationApplied;

  /// `false` nếu chế độ Ghi đè không xóa được hết dữ liệu cũ trên đám mây (vd. offline).
  final bool remoteCleanupComplete;
  final List<String> warnings;

  const ImportResult({
    required this.mode,
    this.added = const {},
    this.updated = const {},
    this.skipped = const {},
    this.removed = const {},
    this.profileApplied = false,
    this.gamificationApplied = false,
    this.remoteCleanupComplete = true,
    this.warnings = const [],
  });

  int get totalAdded => added.values.fold(0, (a, b) => a + b);
  int get totalUpdated => updated.values.fold(0, (a, b) => a + b);
  int get totalSkipped => skipped.values.fold(0, (a, b) => a + b);
  int get totalRemoved => removed.values.fold(0, (a, b) => a + b);

  /// Tóm tắt ngắn gọn tiếng Việt cho SnackBar.
  String get summary {
    final parts = <String>[];
    for (final s in ImportSections.lists) {
      final n = (added[s] ?? 0) + (updated[s] ?? 0);
      if (n > 0) parts.add('$n ${ImportSections.label(s).toLowerCase()}');
    }
    final head = mode == ImportMode.replace ? 'Đã ghi đè' : 'Đã gộp';
    final body = parts.isEmpty ? 'không có bản ghi mới' : parts.join(', ');
    final extra = <String>[
      if (profileApplied) 'hồ sơ',
      if (gamificationApplied) 'thử thách & huy chương',
    ];
    final skippedText = totalSkipped > 0 ? ' · bỏ qua $totalSkipped mục trùng' : '';
    return '$head: $body${extra.isEmpty ? '' : ' + ${extra.join(', ')}'}$skippedText';
  }
}

/// Lỗi khi nhập (đã rollback dữ liệu trên máy nếu xảy ra trong lúc ghi).
class DataImportException implements Exception {
  final String message;
  const DataImportException(this.message);

  @override
  String toString() => message;
}
