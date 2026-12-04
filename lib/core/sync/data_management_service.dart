import 'dart:convert';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:hive/hive.dart';

import '../../features/activity/data/daily_activity.dart';
import '../../features/recommendations/data/recommendation_service.dart';
import '../../features/records/data/health_record.dart';
import '../hive/hive_init.dart';
import '../utils/user_prefs.dart';
import 'sync_service.dart';

/// Phiên bản định dạng tệp xuất hiện tại.
/// - v1 (bản cũ): không có khóa `schemaVersion`.
/// - v2: thêm `schemaVersion`, khối `gamification` và vài field tùy chọn trong item
///   (TẤT CẢ khóa của v1 được giữ nguyên tên & kiểu).
const int kPersonalDataSchemaVersion = 2;

/// Tên app ghi trong tệp xuất (khóa `app`).
const String kPersonalDataAppName = 'Sức Khỏe Tại Nhà';

/// Đọc/ghi dữ liệu Thử thách & Huy chương lưu dạng JSON trong box `meta`
/// (khóa `gam_challenges_<uid>` và `gam_achievements_<uid>`), dùng chung cho xuất & nhập.
///
/// Không phụ thuộc cấu trúc chi tiết của module gamification: chỉ yêu cầu
/// challenges là danh sách object (khóa `id` nếu có) và achievements là map
/// `{achievementId: {...}}` hoặc danh sách object.
class GamificationMetaCodec {
  GamificationMetaCodec._();

  static const int version = 1;

  static String challengesKey(String uid) => 'gam_challenges_$uid';
  static String achievementsKey(String uid) => 'gam_achievements_$uid';

  /// Giải mã giá trị lưu trong meta (chuỗi JSON hoặc Map/List thô) thành cấu trúc JSON-safe.
  /// Trả về null nếu không có hoặc hỏng.
  static Object? decodeStored(Object? raw) {
    if (raw == null) return null;
    try {
      if (raw is String) {
        if (raw.trim().isEmpty) return null;
        return jsonDecode(raw);
      }
      // Map/List thô từ Hive (Map<dynamic, dynamic>) -> ép về JSON-safe.
      return jsonDecode(jsonEncode(raw));
    } catch (_) {
      return null;
    }
  }

  /// Khối `gamification` để đưa vào tệp xuất, hoặc null nếu người dùng chưa có dữ liệu.
  static Map<String, dynamic>? read(Box<dynamic> meta, String uid) {
    if (uid.isEmpty) return null;
    final challenges = decodeStored(meta.get(challengesKey(uid)));
    final achievements = decodeStored(meta.get(achievementsKey(uid)));
    if (challenges == null && achievements == null) return null;
    return {
      'version': version,
      'challenges': challenges is List ? challenges : const <dynamic>[],
      'achievements': (achievements is Map || achievements is List)
          ? achievements
          : const <String, dynamic>{},
    };
  }

  /// Ghi khối `gamification` (đã validate) vào meta cho [uid].
  /// - [replace] = true: thay hoàn toàn bằng dữ liệu trong tệp.
  /// - [replace] = false (gộp): hợp nhất; challenge trùng `id` giữ bản local,
  ///   huy chương trùng khóa giữ `unlockedAt` SỚM hơn.
  static Future<void> write(
    Box<dynamic> meta,
    String uid,
    Map<String, dynamic> data, {
    required bool replace,
  }) async {
    final inChallenges = data['challenges'];
    final inAchievements = data['achievements'];

    if (replace) {
      if (inChallenges is List) {
        await meta.put(challengesKey(uid), jsonEncode(inChallenges));
      } else {
        await meta.delete(challengesKey(uid));
      }
      if (inAchievements is Map || inAchievements is List) {
        await meta.put(achievementsKey(uid), jsonEncode(inAchievements));
      } else {
        await meta.delete(achievementsKey(uid));
      }
      return;
    }

    if (inChallenges is List && inChallenges.isNotEmpty) {
      final local = decodeStored(meta.get(challengesKey(uid)));
      final merged = <dynamic>[if (local is List) ...local];
      final ids = <String>{
        for (final c in merged)
          if (c is Map && c['id'] is String) c['id'] as String,
      };
      for (final c in inChallenges) {
        final id = c is Map ? c['id'] : null;
        if (id is String) {
          if (ids.contains(id)) continue;
          ids.add(id);
        }
        merged.add(c);
      }
      await meta.put(challengesKey(uid), jsonEncode(merged));
    }

    if (inAchievements is Map && inAchievements.isNotEmpty) {
      final local = decodeStored(meta.get(achievementsKey(uid)));
      final merged = <String, dynamic>{
        if (local is Map)
          for (final e in local.entries) e.key.toString(): e.value,
      };
      for (final e in inAchievements.entries) {
        final key = e.key.toString();
        final existing = merged[key];
        if (existing == null) {
          merged[key] = e.value;
        } else if (_earlier(e.value, existing)) {
          merged[key] = e.value;
        }
      }
      await meta.put(achievementsKey(uid), jsonEncode(merged));
    } else if (inAchievements is List && inAchievements.isNotEmpty) {
      final local = decodeStored(meta.get(achievementsKey(uid)));
      final merged = <dynamic>[if (local is List) ...local];
      String? idOf(Object? a) => a is Map
          ? (a['id'] ?? a['achievementId'])?.toString()
          : null;
      final ids = <String>{for (final a in merged) ?idOf(a)};
      for (final a in inAchievements) {
        final id = idOf(a);
        if (id != null && ids.contains(id)) continue;
        if (id != null) ids.add(id);
        merged.add(a);
      }
      await meta.put(achievementsKey(uid), jsonEncode(merged));
    }
  }

  static bool _earlier(Object? candidate, Object? existing) {
    DateTime? at(Object? v) => v is Map && v['unlockedAt'] is String
        ? DateTime.tryParse(v['unlockedAt'] as String)
        : null;
    final a = at(candidate);
    final b = at(existing);
    return a != null && b != null && a.isBefore(b);
  }

  /// Số mục (thử thách + huy chương) trong một khối `gamification`.
  static int countItems(Map<String, dynamic>? data) {
    if (data == null) return 0;
    final c = data['challenges'];
    final a = data['achievements'];
    return (c is List ? c.length : 0) +
        (a is Map ? a.length : (a is List ? a.length : 0));
  }
}

extension SyncDataManagement on SyncService {
  /// Gom toàn bộ dữ liệu local của tài khoản đang đăng nhập thành chuỗi JSON có định dạng.
  ///
  /// [metaBox] dùng để đọc Thử thách & Huy chương (mặc định: box `meta` đang mở).
  /// [gamification] nếu truyền vào sẽ được dùng thay cho dữ liệu đọc từ [metaBox].
  Map<String, dynamic> buildPersonalDataExport({
    required UserPrefs prefs,
    required RecommendationService recommendationService,
    Box<dynamic>? metaBox,
    Map<String, dynamic>? gamification,
  }) {
    final uid = auth.currentUserId ?? '';
    final now = DateTime.now();

    final userRecords = records.values
        .where((r) => r.userId == uid && !r.isDeleted)
        .toList()
      ..sort((a, b) => b.measuredAt.compareTo(a.measuredAt));

    final userMeals = meals.values
        .where((m) => m.userId == uid && !m.isDeleted)
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

    final userActivities = activities.values
        .where((a) => a.userId == uid)
        .toList()
      ..sort((a, b) => b.date.compareTo(a.date));

    final userThresholds = thresholds.values
        .where((t) => t.userId == uid)
        .toList();

    final userAlerts = alerts.values.where((a) => a.userId == uid).toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

    final userRecs = recommendations.values
        .where((r) => r.userId == uid)
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

    final meta =
        metaBox ??
        (Hive.isBoxOpen(HiveBoxes.meta) ? Hive.box<dynamic>(HiveBoxes.meta) : null);
    final gam =
        gamification ??
        (meta == null ? null : GamificationMetaCodec.read(meta, uid));

    return {
      'app': kPersonalDataAppName,
      'exportedAt': now.toIso8601String(),
      'schemaVersion': kPersonalDataSchemaVersion,
      'account': {
        'userId': uid,
        'email': auth.currentEmail ?? 'local_mode',
        'displayName': auth.currentDisplayName ?? '',
      },
      'profile': {
        'heightCm': recommendationService.heightCm,
        'gender': prefs.gender,
        'birthdate': prefs.birthdate,
        'activityLevel': prefs.activityLevel,
        'units': {
          'weight': prefs.weightUnit,
          'distance': prefs.distanceUnit,
          'temperature': prefs.tempUnit,
        },
        'goals': {
          'steps': prefs.goalSteps,
          'activeMinutes': prefs.goalActiveMinutes,
          'caloriesBurned': prefs.goalCaloriesBurned,
          'caloriesIntake': prefs.goalCaloriesIntake,
        },
      },
      'healthRecords': [
        for (final r in userRecords)
          {
            'id': r.id,
            'type': r.type.name,
            'label': r.type.label,
            'value': r.value,
            'systolic': r.systolic,
            'diastolic': r.diastolic,
            'unit': r.unit,
            'measuredAt': r.measuredAt.toIso8601String(),
            'note': r.note,
            'source': r.source,
            // v2 (bổ sung)
            'createdAt': r.createdAt.toIso8601String(),
            'updatedAt': r.updatedAt.toIso8601String(),
          },
      ],
      'meals': [
        for (final m in userMeals)
          {
            'id': m.id,
            'date': DailyActivity.dateKey(m.date),
            'mealType': m.mealType,
            'name': m.name,
            'calories': m.calories,
            'createdAt': m.createdAt.toIso8601String(),
            // v2 (bổ sung)
            'updatedAt': m.updatedAt.toIso8601String(),
          },
      ],
      'dailyActivities': [
        for (final a in userActivities)
          {
            'id': a.id,
            'date': DailyActivity.dateKey(a.date),
            'steps': a.steps,
            'caloriesBurned': a.caloriesBurned,
            'caloriesEaten': a.caloriesEaten,
            // v2 (bổ sung, chỉ có trên máy)
            'distanceKm': a.distanceKm,
            'activeMinutes': a.activeMinutes,
            'updatedAt': a.updatedAt.toIso8601String(),
          },
      ],
      'thresholds': [
        for (final t in userThresholds)
          {
            'type': t.type.name,
            'min': t.min,
            'max': t.max,
            'enabled': t.enabled,
          },
      ],
      'alerts': [
        for (final a in userAlerts)
          {
            'id': a.id,
            'type': a.type.name,
            'level': a.level,
            'message': a.message,
            'value': a.value,
            'isRead': a.isRead,
            'createdAt': a.createdAt.toIso8601String(),
            // v2 (bổ sung)
            'recordId': a.recordId,
          },
      ],
      'recommendations': [
        for (final r in userRecs)
          {
            'id': r.id,
            'type': r.type,
            'title': r.title,
            'message': r.message,
            'isRead': r.isRead,
            'createdAt': r.createdAt.toIso8601String(),
          },
      ],
      'gamification': ?gam,
    };
  }

  /// Ghi dữ liệu xuất ra file JSON tạm trong thư mục hệ thống để chia sẻ hoặc kiểm chứng.
  Future<File> writePersonalDataExportFile({
    required UserPrefs prefs,
    required RecommendationService recommendationService,
    Box<dynamic>? metaBox,
    Map<String, dynamic>? gamification,
  }) async {
    final map = buildPersonalDataExport(
      prefs: prefs,
      recommendationService: recommendationService,
      metaBox: metaBox,
      gamification: gamification,
    );
    final jsonString = const JsonEncoder.withIndent('  ').convert(map);
    final file = File(
      '${Directory.systemTemp.path}${Platform.pathSeparator}suc_khoe_du_lieu_ca_nhan.json',
    );
    await file.writeAsString(jsonString, flush: true);
    return file;
  }

  /// Xóa vĩnh viễn toàn bộ dữ liệu trên máy (7 Hive box) và dữ liệu Firestore của tài khoản hiện tại.
  Future<void> eraseAllPersonalData({required Box<dynamic> metaBox}) async {
    stopRealtime();
    final uid = auth.currentUserId;
    if (auth.isFirebaseConfigured && uid != null) {
      final db = FirebaseFirestore.instance;
      const cols = [
        'health_records',
        'meals',
        'activities',
        'thresholds',
        'alerts',
        'recommendations',
      ];
      for (final c in cols) {
        try {
          final snap = await db
              .collection(c)
              .where('userId', isEqualTo: uid)
              .get()
              .timeout(const Duration(seconds: 8));
          for (final doc in snap.docs) {
            await doc.reference.delete();
          }
        } catch (_) {
          // Bỏ qua lỗi mạng đơn lẻ để vẫn xóa sạch dữ liệu trên máy.
        }
        try {
          final subSnap = await db
              .collection('users')
              .doc(uid)
              .collection(c)
              .get()
              .timeout(const Duration(seconds: 8));
          for (final doc in subSnap.docs) {
            await doc.reference.delete();
          }
        } catch (_) {}
      }
    }
    await records.clear();
    await thresholds.clear();
    await alerts.clear();
    await activities.clear();
    await meals.clear();
    await recommendations.clear();
    await metaBox.clear();
  }
}
