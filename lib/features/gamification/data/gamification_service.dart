import 'dart:convert';

import 'package:hive/hive.dart';

import 'gamification_models.dart';

/// Dịch vụ lưu/đọc JSON Thử thách & Huy chương vào Hive box `meta`.
///
/// Khóa chuẩn (đồng bộ 100% với T5 Export/Import `GamificationMetaCodec`):
/// - `gam_challenges_<uid>` → JSON string danh sách [ChallengeProgress]
/// - `gam_achievements_<uid>` → JSON string map `{achievementId: {unlockedAt, value}}`
/// - Định dạng snapshot xuất/nhập: `{version: 1, challenges: [...], achievements: {...}}`
class GamificationService {
  GamificationService({required Box<dynamic> metaBox}) : _meta = metaBox;

  final Box<dynamic> _meta;

  static const int schemaVersion = 1;

  static String challengesKey(String uid) => 'gam_challenges_$uid';
  static String achievementsKey(String uid) => 'gam_achievements_$uid';

  static Object? _decodeRaw(Object? raw) {
    if (raw == null) return null;
    try {
      if (raw is String) {
        if (raw.trim().isEmpty) return null;
        return jsonDecode(raw);
      }
      return jsonDecode(jsonEncode(raw));
    } catch (_) {
      return null;
    }
  }

  /// Đọc danh sách tiến độ thử thách của [uid]; dữ liệu hỏng trả rỗng không crash.
  List<ChallengeProgress> loadChallenges(String uid) {
    if (uid.isEmpty) return const [];
    final decoded = _decodeRaw(_meta.get(challengesKey(uid)));
    if (decoded is! List) return const [];
    final result = <ChallengeProgress>[];
    final seenIds = <String>{};
    for (final item in decoded) {
      final parsed = ChallengeProgress.tryFromJson(item);
      if (parsed == null) continue;
      if (seenIds.add(parsed.id)) {
        result.add(parsed);
      }
    }
    return result;
  }

  /// Lưu danh sách tiến độ thử thách của [uid] dưới dạng JSON string vào box `meta`.
  Future<void> saveChallenges(
    String uid,
    List<ChallengeProgress> challenges,
  ) async {
    if (uid.isEmpty) return;
    final payload = challenges.map((c) => c.toJson()).toList();
    await _meta.put(challengesKey(uid), jsonEncode(payload));
  }

  /// Đọc bản đồ huy chương đã mở khóa của [uid]; dữ liệu hỏng trả rỗng không crash.
  Map<String, AchievementUnlock> loadAchievements(String uid) {
    if (uid.isEmpty) return const {};
    final decoded = _decodeRaw(_meta.get(achievementsKey(uid)));
    return _parseAchievementsPayload(decoded);
  }

  /// Lưu bản đồ huy chương đã mở khóa của [uid] dưới dạng JSON string vào box `meta`.
  Future<void> saveAchievements(
    String uid,
    Map<String, AchievementUnlock> unlocks,
  ) async {
    if (uid.isEmpty) return;
    final payload = <String, dynamic>{
      for (final e in unlocks.entries) e.key: e.value.toJson(),
    };
    await _meta.put(achievementsKey(uid), jsonEncode(payload));
  }

  /// Xóa dữ liệu gamification của [uid].
  Future<void> clearForUser(String uid) async {
    if (uid.isEmpty) return;
    await _meta.delete(challengesKey(uid));
    await _meta.delete(achievementsKey(uid));
  }

  /// Xuất snapshot đúng chuẩn `{version: 1, challenges: [...], achievements: {...}}` cho T5.
  Map<String, dynamic> exportSnapshot(String uid) {
    final challenges = loadChallenges(uid);
    final unlocks = loadAchievements(uid);
    return {
      'version': schemaVersion,
      'challenges': challenges.map((c) => c.toJson()).toList(),
      'achievements': {
        for (final e in unlocks.entries) e.key: e.value.toJson(),
      },
    };
  }

  /// Alias tương thích với tài liệu kiến trúc §2.4.
  Map<String, dynamic> exportForUser(String uid) => exportSnapshot(uid);

  /// Nhập snapshot `{version: 1, challenges: [...], achievements: {...}}`.
  /// - [replace] = true: thay thế hoàn toàn dữ liệu gamification của [uid].
  /// - [replace] = false (mặc định - gộp):
  ///   - Thử thách trùng `id`: ưu tiên bản có trạng thái cao hơn (`completed` > `active` > `failed` > `abandoned`) hoặc `progress` lớn hơn.
  ///   - Huy chương trùng `achievementId`: giữ thời điểm `unlockedAt` sớm hơn và giá trị lớn hơn.
  /// Trả `true` nếu dữ liệu hợp lệ và đã nhập; trả `false` nếu phiên bản không hỗ trợ hoặc `uid` trống.
  Future<bool> importSnapshot(
    String uid,
    Map<String, dynamic> data, {
    bool replace = false,
  }) async {
    if (uid.isEmpty) return false;
    final versionRaw = data['version'];
    if (versionRaw != null && versionRaw != schemaVersion) {
      return false;
    }

    final incomingChallenges = <ChallengeProgress>[];
    final rawChallenges = data['challenges'];
    if (rawChallenges is List) {
      final seen = <String>{};
      for (final item in rawChallenges) {
        final parsed = ChallengeProgress.tryFromJson(item);
        if (parsed != null && seen.add(parsed.id)) {
          incomingChallenges.add(parsed);
        }
      }
    }

    final incomingUnlocks = _parseAchievementsPayload(data['achievements']);

    if (replace) {
      await saveChallenges(uid, incomingChallenges);
      await saveAchievements(uid, incomingUnlocks);
      return true;
    }

    // Gộp thử thách
    final localChallenges = loadChallenges(uid);
    final mergedChallenges = <String, ChallengeProgress>{
      for (final c in localChallenges) c.id: c,
    };
    for (final incoming in incomingChallenges) {
      final existing = mergedChallenges[incoming.id];
      if (existing == null) {
        mergedChallenges[incoming.id] = incoming;
      } else {
        mergedChallenges[incoming.id] = _pickBetterChallenge(
          existing,
          incoming,
        );
      }
    }
    await saveChallenges(uid, mergedChallenges.values.toList());

    // Gộp huy chương (luôn giữ unlockedAt sớm nhất)
    final localUnlocks = loadAchievements(uid);
    final mergedUnlocks = Map<String, AchievementUnlock>.from(localUnlocks);
    for (final entry in incomingUnlocks.entries) {
      final existing = mergedUnlocks[entry.key];
      if (existing == null) {
        mergedUnlocks[entry.key] = entry.value;
      } else {
        final earlierAt = entry.value.unlockedAt.isBefore(existing.unlockedAt)
            ? entry.value.unlockedAt
            : existing.unlockedAt;
        final bestValue = entry.value.value > existing.value
            ? entry.value.value
            : existing.value;
        mergedUnlocks[entry.key] = AchievementUnlock(
          achievementId: entry.key,
          unlockedAt: earlierAt,
          value: bestValue,
        );
      }
    }
    await saveAchievements(uid, mergedUnlocks);
    return true;
  }

  /// Alias tương thích với tài liệu kiến trúc §2.4.
  Future<bool> importForUser(
    String uid,
    Map<String, dynamic> data, {
    required bool replace,
  }) => importSnapshot(uid, data, replace: replace);

  static Map<String, AchievementUnlock> _parseAchievementsPayload(
    Object? decoded,
  ) {
    final result = <String, AchievementUnlock>{};
    if (decoded is Map) {
      for (final entry in decoded.entries) {
        final key = entry.key.toString();
        final parsed = AchievementUnlock.tryFromJson(key, entry.value);
        if (parsed != null) {
          result[parsed.achievementId] = parsed;
        }
      }
    } else if (decoded is List) {
      for (final item in decoded) {
        if (item is! Map) continue;
        final key = (item['achievementId'] ?? item['id'])?.toString() ?? '';
        final parsed = AchievementUnlock.tryFromJson(key, item);
        if (parsed != null) {
          result[parsed.achievementId] = parsed;
        }
      }
    }
    return result;
  }

  static int _statusPriority(ChallengeStatus status) {
    switch (status) {
      case ChallengeStatus.completed:
        return 4;
      case ChallengeStatus.active:
        return 3;
      case ChallengeStatus.failed:
        return 2;
      case ChallengeStatus.abandoned:
        return 1;
    }
  }

  static ChallengeProgress _pickBetterChallenge(
    ChallengeProgress local,
    ChallengeProgress incoming,
  ) {
    final pLocal = _statusPriority(local.status);
    final pIn = _statusPriority(incoming.status);
    if (pIn > pLocal) return incoming;
    if (pLocal > pIn) return local;
    if (local.isCompleted && incoming.isCompleted) {
      final atLocal = local.completedAt;
      final atIn = incoming.completedAt;
      final earlierCompleted = (atLocal != null && atIn != null)
          ? (atIn.isBefore(atLocal) ? atIn : atLocal)
          : (atLocal ?? atIn);
      return local.copyWith(
        progress: incoming.progress > local.progress
            ? incoming.progress
            : local.progress,
        completedAt: earlierCompleted,
      );
    }
    return incoming.progress > local.progress ? incoming : local;
  }
}
