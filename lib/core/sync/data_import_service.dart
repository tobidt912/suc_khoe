import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:hive/hive.dart';
import 'package:uuid/uuid.dart';

import '../../features/activity/data/daily_activity.dart';
import '../../features/activity/data/meal_log.dart';
import '../../features/alerts/data/alert.dart';
import '../../features/alerts/data/threshold.dart';
import '../../features/recommendations/data/recommendation.dart';
import '../../features/recommendations/data/recommendation_service.dart';
import '../../features/records/data/health_record.dart';
import '../constants/foods.dart' show kMealTypes;
import '../hive/hive_init.dart';
import '../utils/date_utils.dart' show isSameDay;
import '../utils/user_prefs.dart';
import '../utils/validators.dart';
import 'data_import_models.dart';
import 'data_management_service.dart'
    show GamificationMetaCodec, kPersonalDataAppName, kPersonalDataSchemaVersion;
import 'sync_service.dart';

export 'data_import_models.dart';

/// Nhập dữ liệu cá nhân từ tệp JSON do [SyncDataManagement.buildPersonalDataExport] tạo ra
/// (hỗ trợ định dạng v1 — không có `schemaVersion` — và v2).
///
/// Quy trình dùng:
/// 1. `final preview = await sync.previewImportJson(text);` — validate chặt, KHÔNG ghi gì.
/// 2. Hiển thị `preview` cho người dùng; nếu `preview.isValid` thì
/// 3. `await sync.importPersonalData(preview: preview, mode: ..., prefs: ..., recommendationService: ...)`.
extension SyncDataImport on SyncService {
  /// Kích thước tệp tối đa (byte).
  static const int maxFileBytes = 10 * 1024 * 1024;

  /// Số phần tử tối đa của mỗi mục danh sách.
  static const int maxItemsPerSection = 50000;

  /// Các collection (và pseudo-collection) được thông báo làm mới sau khi nhập.
  static const List<String> refreshCollections = [
    'health_records',
    'meals',
    'activities',
    'thresholds',
    'alerts',
    'recommendations',
    'profile',
    'gamification',
  ];

  /// Đọc & validate chuỗi JSON, tính trước số bản ghi mới/trùng so với dữ liệu trên máy.
  /// Không bao giờ throw với dữ liệu đầu vào xấu: lỗi được trả trong [ImportPreview.errors].
  Future<ImportPreview> previewImportJson(String jsonString) async {
    ImportPreview invalid(String message, {int schemaVersion = 1}) =>
        ImportPreview(
          isValid: false,
          schemaVersion: schemaVersion,
          targetUserId: auth.currentUserId,
          errors: [ImportIssue('', message)],
        );

    if (jsonString.length > maxFileBytes) {
      return invalid('Tệp quá lớn (tối đa 10 MB).');
    }
    var text = jsonString;
    if (text.startsWith('\uFEFF')) text = text.substring(1);
    if (text.trim().isEmpty) return invalid('Tệp rỗng.');

    Object? root;
    try {
      root = jsonDecode(text);
    } catch (_) {
      return invalid('Tệp không phải JSON hợp lệ.');
    }
    if (root is! Map<String, dynamic>) {
      return invalid('Cấu trúc tệp không hợp lệ (cần một đối tượng JSON).');
    }
    if (!ImportSections.all.any(root.containsKey)) {
      return invalid('Không tìm thấy dữ liệu của $kPersonalDataAppName trong tệp.');
    }

    // --- schemaVersion ---
    var schemaVersion = 1;
    final rawVersion = root['schemaVersion'];
    if (rawVersion != null) {
      if (rawVersion is! num ||
          !rawVersion.isFinite ||
          rawVersion != rawVersion.roundToDouble()) {
        return invalid('Trường "schemaVersion" không hợp lệ.');
      }
      schemaVersion = rawVersion.toInt();
      if (schemaVersion > kPersonalDataSchemaVersion) {
        return invalid(
          'Tệp được tạo từ phiên bản ứng dụng mới hơn (định dạng v$schemaVersion). '
          'Hãy cập nhật ứng dụng rồi thử lại.',
          schemaVersion: schemaVersion,
        );
      }
      if (schemaVersion < 1) {
        return invalid('Trường "schemaVersion" không hợp lệ.');
      }
    }

    final uid = auth.currentUserId;
    if (uid == null || uid.isEmpty) {
      return invalid('Bạn chưa đăng nhập.', schemaVersion: schemaVersion);
    }

    final issues = _Issues();

    // --- metadata ---
    final appName = root['app'] is String ? root['app'] as String : null;
    if (appName == null) {
      issues.warn('', 'Tệp không ghi tên ứng dụng nguồn.');
    } else if (appName != kPersonalDataAppName) {
      issues.warn('', 'Tệp được tạo bởi "$appName", không phải $kPersonalDataAppName.');
    }
    DateTime? exportedAt;
    if (root['exportedAt'] is String) {
      exportedAt = DateTime.tryParse(root['exportedAt'] as String);
    }
    if (exportedAt == null) {
      issues.warn('', 'Không đọc được thời điểm xuất tệp.');
    }
    String? sourceUid;
    String? sourceEmail;
    final account = root['account'];
    if (account is Map) {
      final u = account['userId'];
      final e = account['email'];
      if (u is String && u.trim().isNotEmpty) sourceUid = u.trim();
      if (e is String && e.trim().isNotEmpty) sourceEmail = e.trim();
    }

    // --- parse ---
    final parser = _Parser(
      uid: uid,
      sourceUid: sourceUid,
      now: DateTime.now(),
      issues: issues,
    );
    final bundle = parser.parse(root);

    // --- thống kê so với dữ liệu hiện có (mô phỏng chế độ Gộp) ---
    final importer = _Importer(this, uid, DateTime.now());
    final counts = await importer.merge(bundle, dryRun: true);

    final sections = <String, ImportSectionStats>{};
    for (final s in ImportSections.lists) {
      final total = parser.totals[s] ?? 0;
      final inv = parser.invalids[s] ?? 0;
      sections[s] = ImportSectionStats(
        total: total,
        valid: _validCount(bundle, s),
        invalid: inv,
        toAdd: counts.added[s] ?? 0,
        toUpdate: counts.updated[s] ?? 0,
        duplicates: counts.skipped[s] ?? 0,
      );
    }
    if (bundle.gamification != null) {
      final n = GamificationMetaCodec.countItems(bundle.gamification);
      sections[ImportSections.gamification] = ImportSectionStats(
        total: n,
        valid: n,
        toAdd: n,
      );
    }

    final hasContent =
        bundle.listItemCount > 0 ||
        (bundle.profile != null && !bundle.profile!.isEmpty) ||
        bundle.gamification != null;
    if (issues.errors.isEmpty && !hasContent) {
      issues.error('', 'Tệp không có bản ghi hợp lệ nào để nhập.');
    }

    return ImportPreview(
      isValid: issues.errors.isEmpty && hasContent,
      schemaVersion: schemaVersion,
      appName: appName,
      exportedAt: exportedAt,
      sourceUserId: sourceUid,
      sourceEmail: sourceEmail,
      targetUserId: uid,
      isDifferentAccount: sourceUid != null && sourceUid != uid,
      sections: sections,
      errors: List.unmodifiable(issues.errors),
      warnings: List.unmodifiable(issues.warnings),
      invalidItemCount: issues.invalidCount,
      bundle: bundle,
    );
  }

  /// Ghi dữ liệu đã xem trước vào máy theo [mode], sau đó thông báo làm mới
  /// (`notifyLocalChanges`) và kích hoạt [syncAll].
  ///
  /// - [includeProfile]: nhập cả hồ sơ & mục tiêu (Gộp: chỉ điền field còn trống;
  ///   Ghi đè: thay bằng giá trị trong tệp).
  /// - [metaBox]: box `meta` (mặc định box đang mở) — dùng cho hồ sơ & thử thách/huy chương.
  /// - [importGamification]: nếu có, dùng thay cho ghi trực tiếp vào [metaBox]
  ///   (vd. `GamificationRepository.importForUser`).
  ///
  /// Throw [DataImportException] nếu preview không hợp lệ, tài khoản đã đổi, hoặc ghi thất bại
  /// (khi đó dữ liệu trên máy đã được khôi phục như trước khi nhập).
  Future<ImportResult> importPersonalData({
    required ImportPreview preview,
    required ImportMode mode,
    required UserPrefs prefs,
    required RecommendationService recommendationService,
    bool includeProfile = true,
    Box<dynamic>? metaBox,
    Future<void> Function(Map<String, dynamic> data, bool replace)?
    importGamification,
  }) async {
    if (!preview.isValid) {
      throw const DataImportException('Tệp không hợp lệ, không thể nhập.');
    }
    final uid = auth.currentUserId;
    if (uid == null || uid.isEmpty) {
      throw const DataImportException('Bạn chưa đăng nhập.');
    }
    if (preview.targetUserId != uid) {
      throw const DataImportException(
        'Tài khoản đã thay đổi sau khi xem trước. Vui lòng chọn lại tệp.',
      );
    }
    final meta =
        metaBox ??
        (Hive.isBoxOpen(HiveBoxes.meta) ? Hive.box<dynamic>(HiveBoxes.meta) : null);
    final importer = _Importer(this, uid, DateTime.now());
    final bundle = preview.bundle;
    final warnings = <String>[];

    Future<bool> applyGamification(bool replace) async {
      final data = bundle.gamification;
      if (data == null) return false;
      if (importGamification != null) {
        await importGamification(data, replace);
        return true;
      }
      if (meta != null) {
        await GamificationMetaCodec.write(meta, uid, data, replace: replace);
        return true;
      }
      warnings.add('Không ghi được thử thách & huy chương (thiếu bộ nhớ meta).');
      return false;
    }

    final profile = includeProfile ? bundle.profile : null;
    late _Counts counts;
    var profileApplied = false;
    var gamificationApplied = false;
    var remoteOk = true;

    if (mode == ImportMode.merge) {
      final snapshot = _Snapshot.capture(this, uid, meta, recommendationService);
      try {
        counts = await importer.merge(bundle, dryRun: false);
        if (profile != null && !profile.isEmpty) {
          profileApplied = await importer.applyProfile(
            profile,
            replace: false,
            prefs: prefs,
            recs: recommendationService,
            meta: meta,
          );
        }
        gamificationApplied = await applyGamification(false);
      } catch (e) {
        await snapshot.restore(this, uid, meta, recommendationService);
        throw DataImportException(
          'Nhập dữ liệu thất bại, đã khôi phục dữ liệu cũ. Chi tiết: $e',
        );
      }
    } else {
      final snapshot = _Snapshot.capture(this, uid, meta, recommendationService);
      final hadRealtime = realtimeUid != null;
      stopRealtime();
      try {
        counts = await importer.replace(bundle);
        if (profile != null && !profile.isEmpty) {
          profileApplied = await importer.applyProfile(
            profile,
            replace: true,
            prefs: prefs,
            recs: recommendationService,
            meta: meta,
          );
        }
        gamificationApplied = await applyGamification(true);
      } catch (e) {
        await snapshot.restore(this, uid, meta, recommendationService);
        if (hadRealtime || canSync) startRealtime();
        throw DataImportException(
          'Ghi đè thất bại, đã khôi phục dữ liệu cũ. Chi tiết: $e',
        );
      }
      if (canSync) {
        remoteOk = await importer.cleanupRemote(counts.keepIds);
        if (!remoteOk) {
          warnings.add(
            'Chưa xóa hết dữ liệu cũ trên đám mây (có thể do mất mạng). '
            'Việc xóa sẽ tiếp tục khi có kết nối.',
          );
        }
      }
    }

    notifyLocalChanges([
      for (final s in ImportSections.lists)
        if ((counts.added[s] ?? 0) +
                (counts.updated[s] ?? 0) +
                (counts.removed[s] ?? 0) >
            0)
          ImportSections.collectionOf(s),
      if (profileApplied) 'profile',
      if (gamificationApplied) 'gamification',
    ]);
    final sync = syncAll();
    if (mode == ImportMode.replace && canSync) {
      unawaited(sync.whenComplete(() {
        if (canSync && auth.currentUserId == uid) startRealtime();
      }));
    } else {
      unawaited(sync);
    }

    return ImportResult(
      mode: mode,
      added: Map.unmodifiable(counts.added),
      updated: Map.unmodifiable(counts.updated),
      skipped: Map.unmodifiable(counts.skipped),
      removed: Map.unmodifiable(counts.removed),
      profileApplied: profileApplied,
      gamificationApplied: gamificationApplied,
      remoteCleanupComplete: remoteOk,
      warnings: List.unmodifiable(warnings),
    );
  }
}

int _validCount(ParsedImportBundle b, String section) {
  switch (section) {
    case ImportSections.healthRecords:
      return b.records.length;
    case ImportSections.meals:
      return b.meals.length;
    case ImportSections.dailyActivities:
      return b.activities.length;
    case ImportSections.thresholds:
      return b.thresholds.length;
    case ImportSections.alerts:
      return b.alerts.length;
    case ImportSections.recommendations:
      return b.recommendations.length;
  }
  return 0;
}

// =============================================================================
// Thu thập lỗi
// =============================================================================

class _Issues {
  static const int maxListed = 50;

  final List<ImportIssue> errors = [];
  final List<ImportIssue> warnings = [];
  int invalidCount = 0;

  void error(String section, String message) =>
      errors.add(ImportIssue(section, message));

  void warn(String section, String message) {
    if (warnings.length < maxListed) warnings.add(ImportIssue(section, message));
  }

  void invalid(String section, int index, String message) {
    invalidCount++;
    if (warnings.length < maxListed) {
      warnings.add(ImportIssue(section, 'bỏ qua — $message', index: index));
    }
  }
}

class _InvalidItem implements Exception {
  final String message;
  const _InvalidItem(this.message);
}

// =============================================================================
// Parser: validate chặt từng field theo validators.dart & firestore.rules
// =============================================================================

class _Parser {
  _Parser({
    required this.uid,
    required this.sourceUid,
    required this.now,
    required this.issues,
  });

  final String uid;
  final String? sourceUid;
  final DateTime now;
  final _Issues issues;

  final Map<String, int> totals = {};
  final Map<String, int> invalids = {};

  static final RegExp _dateKeyRe = RegExp(r'^\d{4}-\d{2}-\d{2}$');
  static const Set<String> _sources = {'ocr', 'manual', 'sensor'};
  static const Set<String> _genders = {'Nam', 'Nữ', 'Khác'};

  DateTime get _minDate => DateTime(1900);
  DateTime get _maxDate => now.add(const Duration(days: 1));

  ParsedImportBundle parse(Map<String, dynamic> root) {
    var badSource = 0;
    var badMealType = 0;

    final records = _list<HealthRecord>(
      root[ImportSections.healthRecords],
      ImportSections.healthRecords,
      (m) {
        final r = _record(m);
        if (!_sources.contains(m['source'])) badSource++;
        return r;
      },
      (r) => r.id,
    );
    final meals = _list<MealLog>(
      root[ImportSections.meals],
      ImportSections.meals,
      (m) {
        final meal = _meal(m);
        if (!kMealTypes.contains(m['mealType'])) badMealType++;
        return meal;
      },
      (m) => m.id,
    );
    final activities = _list<DailyActivity>(
      root[ImportSections.dailyActivities],
      ImportSections.dailyActivities,
      _activity,
      (a) => a.id,
    );
    final thresholds = _list<Threshold>(
      root[ImportSections.thresholds],
      ImportSections.thresholds,
      _threshold,
      (t) => t.id,
    );
    final alerts = _list<Alert>(
      root[ImportSections.alerts],
      ImportSections.alerts,
      _alert,
      (a) => a.id,
    );
    final recs = _list<Recommendation>(
      root[ImportSections.recommendations],
      ImportSections.recommendations,
      _recommendation,
      (r) => r.id,
    );

    if (badSource > 0) {
      issues.warn(
        ImportSections.healthRecords,
        '$badSource bản ghi có nguồn không xác định, đã đặt là "manual".',
      );
    }
    if (badMealType > 0) {
      issues.warn(
        ImportSections.meals,
        '$badMealType bữa ăn có loại bữa không hợp lệ, đã đặt là "phụ".',
      );
    }

    return ParsedImportBundle(
      records: records,
      meals: meals,
      activities: activities,
      thresholds: thresholds,
      alerts: alerts,
      recommendations: recs,
      profile: _profile(root[ImportSections.profile]),
      gamification: _gamification(root[ImportSections.gamification]),
    );
  }

  List<T> _list<T>(
    Object? raw,
    String section,
    T Function(Map<String, dynamic>) parseItem,
    String Function(T) keyOf,
  ) {
    if (raw == null) return const [];
    if (raw is! List) {
      issues.error(section, 'phải là một danh sách.');
      return const [];
    }
    totals[section] = raw.length;
    if (raw.length > SyncDataImport.maxItemsPerSection) {
      issues.error(
        section,
        'quá nhiều phần tử (${raw.length} > ${SyncDataImport.maxItemsPerSection}).',
      );
      return const [];
    }
    final out = <T>[];
    final seen = <String>{};
    var dup = 0;
    var bad = 0;
    for (var i = 0; i < raw.length; i++) {
      final item = raw[i];
      if (item is! Map<String, dynamic>) {
        bad++;
        issues.invalid(section, i, 'không phải đối tượng JSON.');
        continue;
      }
      try {
        final v = parseItem(item);
        if (!seen.add(keyOf(v))) {
          dup++;
          continue;
        }
        out.add(v);
      } on _InvalidItem catch (e) {
        bad++;
        issues.invalid(section, i, e.message);
      } catch (e) {
        bad++;
        issues.invalid(section, i, 'dữ liệu hỏng ($e).');
      }
    }
    invalids[section] = bad;
    if (dup > 0) {
      issues.warn(section, '$dup mục trùng lặp trong tệp đã được bỏ qua.');
    }
    return out;
  }

  // ---------------- field helpers ----------------

  String _id(Map<String, dynamic> m) {
    final v = m['id'];
    if (v is! String) throw const _InvalidItem('thiếu "id".');
    final s = v.trim();
    if (s.isEmpty || s.length > 200 || s.contains('/')) {
      throw const _InvalidItem('"id" không hợp lệ.');
    }
    return s;
  }

  String _str(
    Map<String, dynamic> m,
    String key,
    int minLen,
    int maxLen,
    String label,
  ) {
    final v = m[key];
    if (v is! String) throw _InvalidItem('thiếu $label.');
    final s = v.trim();
    if (s.length < minLen || s.length > maxLen) {
      throw _InvalidItem('$label phải dài $minLen–$maxLen ký tự.');
    }
    return s;
  }

  String? _optStr(Map<String, dynamic> m, String key, int maxLen, String label) {
    final v = m[key];
    if (v == null) return null;
    if (v is! String) throw _InvalidItem('$label không hợp lệ.');
    final s = v.trim();
    if (s.length > maxLen) throw _InvalidItem('$label dài quá $maxLen ký tự.');
    return s.isEmpty ? null : s;
  }

  double _num(
    Map<String, dynamic> m,
    String key,
    double lo,
    double hi,
    String label,
  ) {
    final v = m[key];
    if (v is! num || !v.isFinite) throw _InvalidItem('thiếu hoặc sai $label.');
    if (v < lo || v > hi) {
      throw _InvalidItem('$label phải từ ${_fmt(lo)} đến ${_fmt(hi)}.');
    }
    return v.toDouble();
  }

  double? _optNum(
    Map<String, dynamic> m,
    String key,
    double lo,
    double hi,
    String label,
  ) => m[key] == null ? null : _num(m, key, lo, hi, label);

  int _int(Map<String, dynamic> m, String key, int lo, int hi, String label) {
    final v = m[key];
    if (v is! num || !v.isFinite || v != v.roundToDouble()) {
      throw _InvalidItem('thiếu hoặc sai $label (cần số nguyên).');
    }
    final i = v.toInt();
    if (i < lo || i > hi) throw _InvalidItem('$label phải từ $lo đến $hi.');
    return i;
  }

  int? _optInt(Map<String, dynamic> m, String key, int lo, int hi, String label) =>
      m[key] == null ? null : _int(m, key, lo, hi, label);

  bool _bool(Map<String, dynamic> m, String key, bool fallback, String label) {
    final v = m[key];
    if (v == null) return fallback;
    if (v is! bool) throw _InvalidItem('$label phải là true/false.');
    return v;
  }

  DateTime _dateTime(Map<String, dynamic> m, String key, String label) {
    final v = m[key];
    final d = v is String ? DateTime.tryParse(v) : null;
    if (d == null) throw _InvalidItem('thiếu hoặc sai $label.');
    if (d.isBefore(_minDate) || d.isAfter(_maxDate)) {
      throw _InvalidItem('$label nằm ngoài khoảng hợp lệ.');
    }
    return d;
  }

  /// Field thời gian phụ: sai định dạng thì bỏ qua (dùng giá trị thay thế).
  DateTime? _optDateTime(Map<String, dynamic> m, String key) {
    final v = m[key];
    final d = v is String ? DateTime.tryParse(v) : null;
    if (d == null || d.isBefore(_minDate) || d.isAfter(_maxDate)) return null;
    return d;
  }

  DateTime? _tryDateKey(Object? v) {
    if (v is! String || !_dateKeyRe.hasMatch(v)) return null;
    final p = v.split('-').map(int.parse).toList();
    final d = DateTime(p[0], p[1], p[2]);
    if (d.year != p[0] || d.month != p[1] || d.day != p[2]) return null;
    return d;
  }

  DateTime _dateKey(Map<String, dynamic> m, String key, String label) {
    final d = _tryDateKey(m[key]);
    if (d == null) throw _InvalidItem('$label phải có dạng yyyy-MM-dd hợp lệ.');
    if (d.isBefore(_minDate) || d.isAfter(_maxDate)) {
      throw _InvalidItem('$label nằm ngoài khoảng hợp lệ.');
    }
    return d;
  }

  HealthMetricType _type(Map<String, dynamic> m) {
    final v = m['type'];
    for (final t in HealthMetricType.values) {
      if (t.name == v) return t;
    }
    throw const _InvalidItem('loại chỉ số không hợp lệ.');
  }

  static String _fmt(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

  // ---------------- sections ----------------

  HealthRecord _record(Map<String, dynamic> m) {
    final id = _id(m);
    final type = _type(m);
    int? systolic;
    int? diastolic;
    double? value;
    if (type == HealthMetricType.bloodPressure) {
      systolic = _int(m, 'systolic', 0, 1000, 'tâm thu');
      diastolic = _int(m, 'diastolic', 0, 1000, 'tâm trương');
    } else {
      value = _num(m, 'value', -1000000, 1000000, 'giá trị');
    }
    final err = validateRecord(
      type,
      systolic: systolic,
      diastolic: diastolic,
      value: value,
    );
    if (err != null) throw _InvalidItem(err);
    final measuredAt = _dateTime(m, 'measuredAt', 'thời điểm đo');
    final note = _optStr(m, 'note', 1000, 'ghi chú');
    final rawSource = m['source'];
    final source = _sources.contains(rawSource) ? rawSource as String : 'manual';
    final createdAt = _optDateTime(m, 'createdAt') ?? measuredAt;
    final updatedAt = _optDateTime(m, 'updatedAt') ?? createdAt;
    return HealthRecord(
      id: id,
      userId: uid,
      type: type,
      value: value,
      systolic: systolic,
      diastolic: diastolic,
      unit: type.unit,
      measuredAt: measuredAt,
      note: note,
      createdAt: createdAt,
      updatedAt: updatedAt,
      source: source,
    );
  }

  MealLog _meal(Map<String, dynamic> m) {
    final id = _id(m);
    final date = _dateKey(m, 'date', 'ngày');
    final rawType = m['mealType'];
    final mealType = kMealTypes.contains(rawType) ? rawType as String : 'phụ';
    final name = _str(m, 'name', 1, 200, 'tên món');
    final calories = _num(m, 'calories', 0, 5000, 'calo');
    final createdAt =
        _optDateTime(m, 'createdAt') ??
        DateTime(date.year, date.month, date.day, 12);
    final updatedAt = _optDateTime(m, 'updatedAt') ?? createdAt;
    return MealLog(
      id: id,
      userId: uid,
      date: date,
      mealType: mealType,
      name: name,
      calories: calories,
      createdAt: createdAt,
      updatedAt: updatedAt,
    );
  }

  DailyActivity _activity(Map<String, dynamic> m) {
    final date = _dateKey(m, 'date', 'ngày');
    final steps = _int(m, 'steps', 0, 1000000, 'số bước');
    final burned = _num(m, 'caloriesBurned', 0, 100000, 'calo tiêu hao');
    final eaten = _num(m, 'caloriesEaten', 0, 100000, 'calo ăn vào');
    final distance = _optNum(m, 'distanceKm', 0, 1000, 'quãng đường') ?? 0;
    final minutes = _optInt(m, 'activeMinutes', 0, 1440, 'phút vận động') ?? 0;
    final updatedAt = _optDateTime(m, 'updatedAt') ?? date;
    return DailyActivity(
      // id phụ thuộc uid -> luôn dựng lại theo tài khoản hiện tại.
      id: DailyActivity.buildId(uid, date),
      userId: uid,
      date: date,
      steps: steps,
      caloriesBurned: burned,
      caloriesEaten: eaten,
      updatedAt: updatedAt,
      distanceKm: distance,
      activeMinutes: minutes,
    );
  }

  Threshold _threshold(Map<String, dynamic> m) {
    final type = _type(m);
    final min = _num(m, 'min', -1000000, 1000000, 'ngưỡng dưới');
    final max = _num(m, 'max', -1000000, 1000000, 'ngưỡng trên');
    final enabled = _bool(m, 'enabled', true, 'trạng thái bật');
    final ok = type == HealthMetricType.weight ? min <= max : min < max;
    if (!ok) throw const _InvalidItem('ngưỡng dưới phải nhỏ hơn ngưỡng trên.');
    return Threshold(
      id: Threshold.buildId(uid, type),
      userId: uid,
      type: type,
      min: min,
      max: max,
      enabled: enabled,
    );
  }

  Alert _alert(Map<String, dynamic> m) {
    final id = _id(m);
    final type = _type(m);
    final level = m['level'];
    if (level != 'high' && level != 'low') {
      throw const _InvalidItem('mức cảnh báo phải là "high" hoặc "low".');
    }
    final message = m['message'];
    if (message is! String || message.length > 1000) {
      throw const _InvalidItem('nội dung cảnh báo không hợp lệ.');
    }
    final value = _num(m, 'value', -1000000, 1000000, 'giá trị');
    final recordId = m['recordId'];
    if (recordId != null && (recordId is! String || recordId.length > 200)) {
      throw const _InvalidItem('"recordId" không hợp lệ.');
    }
    return Alert(
      id: id,
      userId: uid,
      recordId: (recordId as String?) ?? '',
      type: type,
      level: level as String,
      message: message,
      value: value,
      isRead: _bool(m, 'isRead', false, 'trạng thái đã đọc'),
      createdAt: _dateTime(m, 'createdAt', 'thời điểm tạo'),
    );
  }

  Recommendation _recommendation(Map<String, dynamic> m) {
    var id = _id(m);
    final src = sourceUid;
    if (src != null && src != uid && id.startsWith('${src}_')) {
      id = '${uid}_${id.substring(src.length + 1)}';
    }
    final type = _str(m, 'type', 1, 50, 'loại đề xuất');
    final title = _str(m, 'title', 1, 200, 'tiêu đề');
    final message = m['message'];
    if (message is! String || message.length > 2000) {
      throw const _InvalidItem('nội dung đề xuất không hợp lệ.');
    }
    return Recommendation(
      id: id,
      userId: uid,
      type: type,
      title: title,
      message: message,
      createdAt: _dateTime(m, 'createdAt', 'thời điểm tạo'),
      isRead: _bool(m, 'isRead', false, 'trạng thái đã đọc'),
    );
  }

  ImportedProfile? _profile(Object? raw) {
    if (raw == null) return null;
    const section = ImportSections.profile;
    if (raw is! Map) {
      issues.warn(section, 'không hợp lệ, đã bỏ qua.');
      return null;
    }
    final keys = <String>{};
    double? height;
    String? gender;
    String? birthdate;
    String? activityLevel;

    if (raw.containsKey('heightCm')) {
      final v = raw['heightCm'];
      if (v == null) {
        keys.add('heightCm');
      } else if (v is num && v.isFinite && v >= 50 && v <= 250) {
        height = v.toDouble();
        keys.add('heightCm');
      } else {
        issues.warn(section, 'chiều cao không hợp lệ (50–250 cm), đã bỏ qua.');
      }
    }
    if (raw.containsKey('gender')) {
      final v = raw['gender'];
      if (v == null) {
        keys.add('gender');
      } else if (v is String && _genders.contains(v)) {
        gender = v;
        keys.add('gender');
      } else {
        issues.warn(section, 'giới tính không hợp lệ, đã bỏ qua.');
      }
    }
    if (raw.containsKey('birthdate')) {
      final v = raw['birthdate'];
      final d = _tryDateKey(v);
      if (v == null) {
        keys.add('birthdate');
      } else if (d != null && d.isAfter(_minDate) && d.isBefore(now)) {
        birthdate = v as String;
        keys.add('birthdate');
      } else {
        issues.warn(section, 'ngày sinh không hợp lệ, đã bỏ qua.');
      }
    }
    if (raw.containsKey('activityLevel')) {
      final v = raw['activityLevel'];
      if (v == null) {
        keys.add('activityLevel');
      } else if (v is String && v.trim().isNotEmpty && v.length <= 50) {
        activityLevel = v.trim();
        keys.add('activityLevel');
      } else {
        issues.warn(section, 'mức độ vận động không hợp lệ, đã bỏ qua.');
      }
    }

    String? weightUnit;
    String? distanceUnit;
    String? tempUnit;
    final units = raw['units'];
    if (units is Map) {
      String? pick(String key, Set<String> allowed, String prefKey, String label) {
        final v = units[key];
        if (v == null) return null;
        if (v is String && allowed.contains(v)) {
          keys.add(prefKey);
          return v;
        }
        issues.warn(section, 'đơn vị $label không hợp lệ, đã bỏ qua.');
        return null;
      }

      weightUnit = pick('weight', {'kg', 'lb'}, 'weightUnit', 'cân nặng');
      distanceUnit = pick('distance', {'km', 'mi'}, 'distanceUnit', 'quãng đường');
      tempUnit = pick('temperature', {'C', 'F'}, 'tempUnit', 'nhiệt độ');
    } else if (units != null) {
      issues.warn(section, 'đơn vị đo không hợp lệ, đã bỏ qua.');
    }

    int? goalSteps;
    int? goalMinutes;
    int? goalBurned;
    int? goalIntake;
    final goals = raw['goals'];
    if (goals is Map) {
      int? pick(String key, int lo, int hi, String prefKey, String label) {
        final v = goals[key];
        if (v == null) return null;
        if (v is num && v.isFinite && v == v.roundToDouble() && v >= lo && v <= hi) {
          keys.add(prefKey);
          return v.toInt();
        }
        issues.warn(section, 'mục tiêu $label không hợp lệ ($lo–$hi), đã bỏ qua.');
        return null;
      }

      goalSteps = pick('steps', 100, 100000, 'goalSteps', 'bước');
      goalMinutes = pick('activeMinutes', 1, 1440, 'goalActiveMinutes', 'phút vận động');
      goalBurned = pick('caloriesBurned', 0, 10000, 'goalCaloriesBurned', 'calo tiêu hao');
      goalIntake = pick('caloriesIntake', 500, 10000, 'goalCaloriesIntake', 'calo ăn vào');
    } else if (goals != null) {
      issues.warn(section, 'mục tiêu không hợp lệ, đã bỏ qua.');
    }

    if (keys.isEmpty) return null;
    return ImportedProfile(
      heightCm: height,
      gender: gender,
      birthdate: birthdate,
      activityLevel: activityLevel,
      weightUnit: weightUnit,
      distanceUnit: distanceUnit,
      tempUnit: tempUnit,
      goalSteps: goalSteps,
      goalActiveMinutes: goalMinutes,
      goalCaloriesBurned: goalBurned,
      goalCaloriesIntake: goalIntake,
      presentKeys: keys,
    );
  }

  Map<String, dynamic>? _gamification(Object? raw) {
    if (raw == null) return null;
    const section = ImportSections.gamification;
    if (raw is! Map<String, dynamic>) {
      issues.warn(section, 'không hợp lệ, đã bỏ qua.');
      return null;
    }
    final version = raw['version'];
    if (version != null && version != GamificationMetaCodec.version) {
      issues.warn(section, 'phiên bản dữ liệu không hỗ trợ ($version), đã bỏ qua.');
      return null;
    }
    final challenges = raw['challenges'];
    final achievements = raw['achievements'];
    if (challenges != null && challenges is! List) {
      issues.warn(section, '"challenges" không hợp lệ, đã bỏ qua.');
      return null;
    }
    if (achievements != null && achievements is! Map && achievements is! List) {
      issues.warn(section, '"achievements" không hợp lệ, đã bỏ qua.');
      return null;
    }
    final cleanChallenges = <dynamic>[
      if (challenges is List)
        for (final c in challenges)
          if (c is Map) c,
    ];
    final droppedChallenges =
        (challenges is List ? challenges.length : 0) - cleanChallenges.length;
    if (droppedChallenges > 0) {
      issues.warn(section, '$droppedChallenges thử thách hỏng đã bị bỏ qua.');
    }
    Object cleanAchievements;
    if (achievements is Map) {
      cleanAchievements = <String, dynamic>{
        for (final e in achievements.entries)
          if (e.value is Map) e.key.toString(): e.value,
      };
    } else if (achievements is List) {
      cleanAchievements = <dynamic>[
        for (final a in achievements)
          if (a is Map) a,
      ];
    } else {
      cleanAchievements = <String, dynamic>{};
    }
    final result = <String, dynamic>{
      'version': GamificationMetaCodec.version,
      'challenges': cleanChallenges,
      'achievements': cleanAchievements,
    };
    if (GamificationMetaCodec.countItems(result) == 0) return null;
    return result;
  }
}

// =============================================================================
// Ghi dữ liệu
// =============================================================================

class _Counts {
  final Map<String, int> added = {};
  final Map<String, int> updated = {};
  final Map<String, int> skipped = {};
  final Map<String, int> removed = {};

  /// (Ghi đè) id được giữ lại theo collection Firestore — dùng để dọn doc cũ trên cloud.
  final Map<String, Set<String>> keepIds = {};

  void add(String s, [int n = 1]) => added[s] = (added[s] ?? 0) + n;
  void update(String s, [int n = 1]) => updated[s] = (updated[s] ?? 0) + n;
  void skip(String s, [int n = 1]) => skipped[s] = (skipped[s] ?? 0) + n;
  void remove(String s, [int n = 1]) => removed[s] = (removed[s] ?? 0) + n;
}

class _Importer {
  _Importer(this.s, this.uid, this.now);

  final SyncService s;
  final String uid;
  final DateTime now;

  static const _uuid = Uuid();

  // ---------------- helpers ----------------

  static String _recordKey(HealthRecord r) =>
      '${r.type.name}|${r.measuredAt.millisecondsSinceEpoch ~/ 1000}|'
      '${r.value}|${r.systolic}|${r.diastolic}';

  static String _mealKey(MealLog m) =>
      '${DailyActivity.dateKey(m.date)}|${m.mealType}|${m.name}|'
      '${m.calories}|${m.createdAt.millisecondsSinceEpoch ~/ 1000}';

  HealthRecord _ownRecord(HealthRecord r, String id) => HealthRecord(
    id: id,
    userId: uid,
    type: r.type,
    value: r.value,
    systolic: r.systolic,
    diastolic: r.diastolic,
    unit: r.unit,
    measuredAt: r.measuredAt,
    note: r.note,
    createdAt: r.createdAt,
    updatedAt: now,
    isDeleted: false,
    isSynced: false,
    source: r.source,
  );

  MealLog _ownMeal(MealLog m, String id) => MealLog(
    id: id,
    userId: uid,
    date: m.date,
    mealType: m.mealType,
    name: m.name,
    calories: m.calories,
    createdAt: m.createdAt,
    updatedAt: now,
    isDeleted: false,
    isSynced: false,
  );

  MealLog _tombstoneMeal(MealLog m) => MealLog(
    id: m.id,
    userId: m.userId,
    date: m.date,
    mealType: m.mealType,
    name: m.name,
    calories: m.calories,
    createdAt: m.createdAt,
    updatedAt: now,
    isDeleted: true,
    isSynced: false,
  );

  Alert _ownAlert(Alert a, String id) => Alert(
    id: id,
    userId: uid,
    recordId: a.recordId,
    type: a.type,
    level: a.level,
    message: a.message,
    value: a.value,
    isRead: a.isRead,
    createdAt: a.createdAt,
  );

  Recommendation _ownRec(Recommendation r, String id) => Recommendation(
    id: id,
    userId: uid,
    type: r.type,
    title: r.title,
    message: r.message,
    createdAt: r.createdAt,
    isRead: r.isRead,
  );

  double _eatenFor(DateTime day) => s.meals.values
      .where((m) => m.userId == uid && !m.isDeleted && isSameDay(m.date, day))
      .fold<double>(0, (total, m) => total + m.calories);

  DailyActivity _ownActivity(DailyActivity a) {
    final eaten = _eatenFor(a.date);
    return a.copyWith(
      caloriesEaten: eaten > 0 ? eaten : a.caloriesEaten,
      updatedAt: now,
      isSynced: false,
    );
  }

  // ---------------- Gộp ----------------

  /// Gộp không trùng ID/nội dung. [dryRun] = true chỉ đếm (dùng cho xem trước).
  Future<_Counts> merge(ParsedImportBundle b, {required bool dryRun}) async {
    final c = _Counts();

    // Chỉ số sức khỏe
    {
      const sec = ImportSections.healthRecords;
      final existingKeys = s.records.values
          .where((r) => r.userId == uid && !r.isDeleted)
          .map(_recordKey)
          .toSet();
      final put = <String, HealthRecord>{};
      for (final r in b.records) {
        final local = s.records.get(r.id);
        var id = r.id;
        if (local != null) {
          if (local.userId == uid) {
            if (local.isDeleted && !existingKeys.contains(_recordKey(r))) {
              put[id] = _ownRecord(r, id); // khôi phục bản đã xóa
              c.update(sec);
            } else {
              c.skip(sec);
            }
            continue;
          }
          id = dryRun ? '' : _uuid.v4(); // id thuộc tài khoản khác trên cùng máy
        }
        if (existingKeys.contains(_recordKey(r))) {
          c.skip(sec);
          continue;
        }
        if (!dryRun) put[id] = _ownRecord(r, id);
        c.add(sec);
      }
      if (!dryRun && put.isNotEmpty) await s.records.putAll(put);
    }

    // Bữa ăn
    {
      const sec = ImportSections.meals;
      final existingKeys = s.meals.values
          .where((m) => m.userId == uid && !m.isDeleted)
          .map(_mealKey)
          .toSet();
      final put = <String, MealLog>{};
      for (final m in b.meals) {
        final local = s.meals.get(m.id);
        var id = m.id;
        if (local != null) {
          if (local.userId == uid) {
            if (local.isDeleted && !existingKeys.contains(_mealKey(m))) {
              put[id] = _ownMeal(m, id);
              c.update(sec);
            } else {
              c.skip(sec);
            }
            continue;
          }
          id = dryRun ? '' : _uuid.v4();
        }
        if (existingKeys.contains(_mealKey(m))) {
          c.skip(sec);
          continue;
        }
        if (!dryRun) put[id] = _ownMeal(m, id);
        c.add(sec);
      }
      if (!dryRun && put.isNotEmpty) await s.meals.putAll(put);
    }

    // Hoạt động ngày: cùng ngày -> lấy giá trị lớn nhất (không cộng dồn).
    {
      const sec = ImportSections.dailyActivities;
      final put = <String, DailyActivity>{};
      for (final a in b.activities) {
        final local = s.activities.get(a.id);
        if (local == null) {
          if (!dryRun) put[a.id] = _ownActivity(a);
          c.add(sec);
          continue;
        }
        final steps = a.steps > local.steps ? a.steps : local.steps;
        final burned = a.caloriesBurned > local.caloriesBurned
            ? a.caloriesBurned
            : local.caloriesBurned;
        final dist = a.distanceKm > local.distanceKm
            ? a.distanceKm
            : local.distanceKm;
        final mins = a.activeMinutes > local.activeMinutes
            ? a.activeMinutes
            : local.activeMinutes;
        final changed =
            steps != local.steps ||
            burned != local.caloriesBurned ||
            dist != local.distanceKm ||
            mins != local.activeMinutes;
        if (!changed) {
          c.skip(sec);
          continue;
        }
        if (!dryRun) {
          final eaten = _eatenFor(local.date);
          put[a.id] = local.copyWith(
            steps: steps,
            caloriesBurned: burned,
            distanceKm: dist,
            activeMinutes: mins,
            caloriesEaten: eaten > 0 ? eaten : local.caloriesEaten,
            updatedAt: now,
            isSynced: false,
          );
        }
        c.update(sec);
      }
      if (!dryRun && put.isNotEmpty) await s.activities.putAll(put);
    }

    // Ngưỡng: giữ cấu hình đang dùng trên máy, chỉ thêm loại còn thiếu.
    {
      const sec = ImportSections.thresholds;
      final put = <String, Threshold>{};
      for (final t in b.thresholds) {
        if (s.thresholds.containsKey(t.id)) {
          c.skip(sec);
          continue;
        }
        put[t.id] = t;
        c.add(sec);
      }
      if (!dryRun && put.isNotEmpty) await s.thresholds.putAll(put);
    }

    // Cảnh báo
    {
      const sec = ImportSections.alerts;
      final put = <String, Alert>{};
      for (final a in b.alerts) {
        final local = s.alerts.get(a.id);
        var id = a.id;
        if (local != null) {
          if (local.userId == uid) {
            c.skip(sec);
            continue;
          }
          id = dryRun ? '' : _uuid.v4();
        }
        if (!dryRun) put[id] = _ownAlert(a, id);
        c.add(sec);
      }
      if (!dryRun && put.isNotEmpty) await s.alerts.putAll(put);
    }

    // Đề xuất
    {
      const sec = ImportSections.recommendations;
      final put = <String, Recommendation>{};
      for (final r in b.recommendations) {
        final local = s.recommendations.get(r.id);
        var id = r.id;
        if (local != null) {
          if (local.userId == uid) {
            c.skip(sec);
            continue;
          }
          id = dryRun ? '' : _uuid.v4();
        }
        if (!dryRun) put[id] = _ownRec(r, id);
        c.add(sec);
      }
      if (!dryRun && put.isNotEmpty) await s.recommendations.putAll(put);
    }

    return c;
  }

  // ---------------- Ghi đè ----------------

  /// Thay toàn bộ dữ liệu của [uid] bằng [b]. Bản ghi sức khỏe & bữa ăn cũ được
  /// đánh dấu xóa (tombstone) để lần đồng bộ sau xóa trên đám mây và không bị kéo về lại.
  Future<_Counts> replace(ParsedImportBundle b) async {
    final c = _Counts();

    // Chỉ số sức khỏe
    {
      const sec = ImportSections.healthRecords;
      final imported = <String, HealthRecord>{};
      for (final r in b.records) {
        final local = s.records.get(r.id);
        final id = (local != null && local.userId != uid) ? _uuid.v4() : r.id;
        imported[id] = _ownRecord(r, id);
      }
      final tombstones = <String, HealthRecord>{};
      for (final r in s.records.values.where((r) => r.userId == uid)) {
        if (imported.containsKey(r.id) || r.isDeleted) continue;
        tombstones[r.id] = r.copyWith(
          isDeleted: true,
          isSynced: false,
          updatedAt: now,
        );
      }
      await s.records.putAll({...tombstones, ...imported});
      c.add(sec, imported.length);
      c.remove(sec, tombstones.length);
    }

    // Bữa ăn
    {
      const sec = ImportSections.meals;
      final imported = <String, MealLog>{};
      for (final m in b.meals) {
        final local = s.meals.get(m.id);
        final id = (local != null && local.userId != uid) ? _uuid.v4() : m.id;
        imported[id] = _ownMeal(m, id);
      }
      final tombstones = <String, MealLog>{};
      for (final m in s.meals.values.where((m) => m.userId == uid)) {
        if (imported.containsKey(m.id) || m.isDeleted) continue;
        tombstones[m.id] = _tombstoneMeal(m);
      }
      await s.meals.putAll({...tombstones, ...imported});
      c.add(sec, imported.length);
      c.remove(sec, tombstones.length);
    }

    // Hoạt động ngày (calo ăn vào tính lại từ bữa ăn vừa nhập)
    {
      const sec = ImportSections.dailyActivities;
      final imported = {for (final a in b.activities) a.id: _ownActivity(a)};
      final stale = s.activities.values
          .where((a) => a.userId == uid && !imported.containsKey(a.id))
          .map((a) => a.id)
          .toList();
      await s.activities.deleteAll(stale);
      await s.activities.putAll(imported);
      c.add(sec, imported.length);
      c.remove(sec, stale.length);
      c.keepIds['activities'] = imported.keys.toSet();
    }

    // Ngưỡng
    {
      const sec = ImportSections.thresholds;
      final imported = {for (final t in b.thresholds) t.id: t};
      final stale = s.thresholds.values
          .where((t) => t.userId == uid && !imported.containsKey(t.id))
          .map((t) => t.id)
          .toList();
      await s.thresholds.deleteAll(stale);
      await s.thresholds.putAll(imported);
      c.add(sec, imported.length);
      c.remove(sec, stale.length);
      c.keepIds['thresholds'] = imported.keys.toSet();
    }

    // Cảnh báo
    {
      const sec = ImportSections.alerts;
      final imported = <String, Alert>{};
      for (final a in b.alerts) {
        final local = s.alerts.get(a.id);
        final id = (local != null && local.userId != uid) ? _uuid.v4() : a.id;
        imported[id] = _ownAlert(a, id);
      }
      final stale = s.alerts.values
          .where((a) => a.userId == uid && !imported.containsKey(a.id))
          .map((a) => a.id)
          .toList();
      await s.alerts.deleteAll(stale);
      await s.alerts.putAll(imported);
      c.add(sec, imported.length);
      c.remove(sec, stale.length);
      c.keepIds['alerts'] = imported.keys.toSet();
    }

    // Đề xuất
    {
      const sec = ImportSections.recommendations;
      final imported = <String, Recommendation>{};
      for (final r in b.recommendations) {
        final local = s.recommendations.get(r.id);
        final id = (local != null && local.userId != uid) ? _uuid.v4() : r.id;
        imported[id] = _ownRec(r, id);
      }
      final stale = s.recommendations.values
          .where((r) => r.userId == uid && !imported.containsKey(r.id))
          .map((r) => r.id)
          .toList();
      await s.recommendations.deleteAll(stale);
      await s.recommendations.putAll(imported);
      c.add(sec, imported.length);
      c.remove(sec, stale.length);
      c.keepIds['recommendations'] = imported.keys.toSet();
    }

    return c;
  }

  // ---------------- Hồ sơ ----------------

  Future<bool> applyProfile(
    ImportedProfile p, {
    required bool replace,
    required UserPrefs prefs,
    required RecommendationService recs,
    required Box<dynamic>? meta,
  }) async {
    var changed = false;
    bool has(String k) => p.presentKeys.contains(k);
    // Gộp: chỉ ghi khi máy chưa có giá trị (không thể biết với meta == null -> bỏ qua).
    bool missing(String prefKey) => meta != null && !meta.containsKey(prefKey);

    if (has('heightCm') && (replace || (recs.heightCm == null && p.heightCm != null))) {
      await recs.setHeightCm(p.heightCm);
      changed = true;
    }
    if (has('gender') && (replace || (prefs.gender == null && p.gender != null))) {
      await prefs.setGender(p.gender);
      changed = true;
    }
    if (has('birthdate') &&
        (replace || (prefs.birthdate == null && p.birthdate != null))) {
      await prefs.setBirthdate(p.birthdate);
      changed = true;
    }
    if (has('activityLevel') &&
        (replace || (prefs.activityLevel == null && p.activityLevel != null))) {
      await prefs.setActivityLevel(p.activityLevel);
      changed = true;
    }

    Future<void> apply<T>(
      T? value,
      String prefKey,
      Future<void> Function(T v) setter,
    ) async {
      if (value == null) return;
      if (replace || missing(prefKey)) {
        await setter(value);
        changed = true;
      }
    }

    await apply<String>(p.weightUnit, UserPrefs.keyWeightUnit, prefs.setWeightUnit);
    await apply<String>(p.distanceUnit, UserPrefs.keyDistanceUnit, prefs.setDistanceUnit);
    await apply<String>(p.tempUnit, UserPrefs.keyTempUnit, prefs.setTempUnit);
    await apply<int>(p.goalSteps, UserPrefs.keyGoalSteps, prefs.setGoalSteps);
    await apply<int>(
      p.goalActiveMinutes,
      UserPrefs.keyGoalActiveMinutes,
      prefs.setGoalActiveMinutes,
    );
    await apply<int>(
      p.goalCaloriesBurned,
      UserPrefs.keyGoalCaloriesBurned,
      prefs.setGoalCaloriesBurned,
    );
    await apply<int>(
      p.goalCaloriesIntake,
      UserPrefs.keyGoalCaloriesIntake,
      prefs.setGoalCaloriesIntake,
    );
    return changed;
  }

  // ---------------- Dọn dữ liệu cũ trên Firestore (Ghi đè) ----------------

  /// Xóa doc của [uid] không còn trong tệp ở 4 collection không có tombstone.
  /// Dùng WriteBatch: khi offline, lệnh xóa được Firestore xếp hàng và tự gửi khi có mạng.
  Future<bool> cleanupRemote(Map<String, Set<String>> keepIds) async {
    final db = FirebaseFirestore.instance;
    Future<bool> one(String collection, Set<String> keep) async {
      try {
        final snap = await db
            .collection(collection)
            .where('userId', isEqualTo: uid)
            .get()
            .timeout(const Duration(seconds: 8));
        final stale = snap.docs.where((d) => !keep.contains(d.id)).toList();
        for (var i = 0; i < stale.length; i += 400) {
          final batch = db.batch();
          for (final d in stale.skip(i).take(400)) {
            batch.delete(d.reference);
          }
          await batch.commit().timeout(const Duration(seconds: 8));
        }
        return true;
      } catch (_) {
        return false;
      }
    }

    final results = await Future.wait([
      for (final e in keepIds.entries) one(e.key, e.value),
    ]);
    return results.every((ok) => ok);
  }
}

// =============================================================================
// Snapshot để rollback khi ghi lỗi
// =============================================================================

class _Snapshot {
  _Snapshot._();

  late final Map<String, HealthRecord> records;
  late final Map<String, MealLog> meals;
  late final Map<String, DailyActivity> activities;
  late final Map<String, Threshold> thresholds;
  late final Map<String, Alert> alerts;
  late final Map<String, Recommendation> recommendations;

  /// Giá trị thô trong meta (null nếu khóa chưa tồn tại => xóa khi khôi phục).
  final Map<String, Object?> metaValues = {};
  final Set<String> metaPresent = {};

  static List<String> _metaKeys(String uid) => [
    RecommendationService.heightKey,
    UserPrefs.keyGender,
    UserPrefs.keyBirthdate,
    UserPrefs.keyActivityLevel,
    UserPrefs.keyWeightUnit,
    UserPrefs.keyDistanceUnit,
    UserPrefs.keyTempUnit,
    UserPrefs.keyGoalSteps,
    UserPrefs.keyGoalActiveMinutes,
    UserPrefs.keyGoalCaloriesBurned,
    UserPrefs.keyGoalCaloriesIntake,
    GamificationMetaCodec.challengesKey(uid),
    GamificationMetaCodec.achievementsKey(uid),
  ];

  static _Snapshot capture(
    SyncService s,
    String uid,
    Box<dynamic>? meta,
    RecommendationService recs,
  ) {
    final snap = _Snapshot._();
    snap.records = {
      for (final r in s.records.values.where((r) => r.userId == uid)) r.id: r,
    };
    snap.meals = {
      for (final m in s.meals.values.where((m) => m.userId == uid)) m.id: m,
    };
    snap.activities = {
      for (final a in s.activities.values.where((a) => a.userId == uid)) a.id: a,
    };
    snap.thresholds = {
      for (final t in s.thresholds.values.where((t) => t.userId == uid)) t.id: t,
    };
    snap.alerts = {
      for (final a in s.alerts.values.where((a) => a.userId == uid)) a.id: a,
    };
    snap.recommendations = {
      for (final r in s.recommendations.values.where((r) => r.userId == uid))
        r.id: r,
    };
    if (meta != null) {
      for (final k in _metaKeys(uid)) {
        if (meta.containsKey(k)) {
          snap.metaPresent.add(k);
          snap.metaValues[k] = meta.get(k);
        }
      }
    }
    return snap;
  }

  Future<void> _restoreBox<T>(
    Box<T> box,
    bool Function(T) isOwned,
    Map<String, T> original,
  ) async {
    final current = <dynamic>[
      for (final key in box.keys)
        if (box.get(key) case final T v when isOwned(v)) key,
    ];
    await box.deleteAll(current);
    await box.putAll(original);
  }

  Future<void> restore(
    SyncService s,
    String uid,
    Box<dynamic>? meta,
    RecommendationService recs,
  ) async {
    try {
      await _restoreBox<HealthRecord>(s.records, (r) => r.userId == uid, records);
      await _restoreBox<MealLog>(s.meals, (m) => m.userId == uid, meals);
      await _restoreBox<DailyActivity>(
        s.activities,
        (a) => a.userId == uid,
        activities,
      );
      await _restoreBox<Threshold>(
        s.thresholds,
        (t) => t.userId == uid,
        thresholds,
      );
      await _restoreBox<Alert>(s.alerts, (a) => a.userId == uid, alerts);
      await _restoreBox<Recommendation>(
        s.recommendations,
        (r) => r.userId == uid,
        recommendations,
      );
      if (meta != null) {
        for (final k in _metaKeys(uid)) {
          if (metaPresent.contains(k)) {
            await meta.put(k, metaValues[k]);
          } else if (meta.containsKey(k)) {
            await meta.delete(k);
          }
        }
      }
    } catch (_) {
      // Khôi phục tốt nhất có thể; lỗi gốc vẫn được báo cho người dùng.
    }
  }
}
