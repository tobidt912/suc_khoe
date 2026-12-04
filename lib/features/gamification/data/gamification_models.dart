import '../../activity/data/daily_activity.dart';
import '../../activity/data/meal_log.dart';
import '../../records/data/health_record.dart';

/// Chu kỳ của thử thách (Ngày / Tuần / Tháng).
enum ChallengePeriod { daily, weekly, monthly }

extension ChallengePeriodX on ChallengePeriod {
  String get label {
    switch (this) {
      case ChallengePeriod.daily:
        return 'Hằng ngày';
      case ChallengePeriod.weekly:
        return 'Tuần này';
      case ChallengePeriod.monthly:
        return 'Tháng này';
    }
  }

  String get shortLabel {
    switch (this) {
      case ChallengePeriod.daily:
        return 'Ngày';
      case ChallengePeriod.weekly:
        return 'Tuần';
      case ChallengePeriod.monthly:
        return 'Tháng';
    }
  }

  int get defaultDurationDays {
    switch (this) {
      case ChallengePeriod.daily:
        return 1;
      case ChallengePeriod.weekly:
        return 7;
      case ChallengePeriod.monthly:
        return 30;
    }
  }
}

/// Trạng thái tiến độ của một thử thách người dùng đã tham gia.
enum ChallengeStatus { active, completed, failed, abandoned }

extension ChallengeStatusX on ChallengeStatus {
  String get label {
    switch (this) {
      case ChallengeStatus.active:
        return 'Đang thực hiện';
      case ChallengeStatus.completed:
        return 'Đã hoàn thành';
      case ChallengeStatus.failed:
        return 'Hết hạn';
      case ChallengeStatus.abandoned:
        return 'Đã rời';
    }
  }
}

ChallengeStatus challengeStatusFromName(String? name) {
  for (final s in ChallengeStatus.values) {
    if (s.name == name) return s;
  }
  return ChallengeStatus.active;
}

/// Nhóm màu & biểu tượng cho thử thách.
enum ChallengeCategory { steps, distance, nutrition, health }

extension ChallengeCategoryX on ChallengeCategory {
  String get label {
    switch (this) {
      case ChallengeCategory.steps:
        return 'Bước chân';
      case ChallengeCategory.distance:
        return 'Quãng đường';
      case ChallengeCategory.nutrition:
        return 'Dinh dưỡng';
      case ChallengeCategory.health:
        return 'Sức khỏe';
    }
  }
}

/// Nhóm lọc cho thành tựu / huy chương.
enum AchievementCategory { steps, health, nutrition }

extension AchievementCategoryX on AchievementCategory {
  String get label {
    switch (this) {
      case AchievementCategory.steps:
        return 'Bước chân';
      case AchievementCategory.health:
        return 'Sức khỏe';
      case AchievementCategory.nutrition:
        return 'Dinh dưỡng';
    }
  }
}

/// 4 hạng huy chương theo cấp bậc động lực: Đồng → Bạc → Vàng → Kim cương.
enum MedalTier { bronze, silver, gold, diamond }

extension MedalTierX on MedalTier {
  String get label {
    switch (this) {
      case MedalTier.bronze:
        return 'Đồng';
      case MedalTier.silver:
        return 'Bạc';
      case MedalTier.gold:
        return 'Vàng';
      case MedalTier.diamond:
        return 'Kim cương';
    }
  }

  int get points {
    switch (this) {
      case MedalTier.bronze:
        return 20;
      case MedalTier.silver:
        return 50;
      case MedalTier.gold:
        return 100;
      case MedalTier.diamond:
        return 200;
    }
  }
}

/// Chỉ số dùng để tính tự động tiến độ thử thách & điều kiện mở khóa huy chương.
enum GoalMetric {
  steps,
  maxDailySteps,
  distanceKm,
  lifetimeDistanceKm,
  lifetimeSteps,
  activeMinutes,
  caloriesBurned,
  stepGoalDays,
  goalStreakDays,
  mealsLogged,
  fullMealDays,
  mealLoggedDays,
  recordsLogged,
  recordDays,
  bpRecordDays,
  challengesCompleted,
}

/// Định nghĩa một thử thách trong danh mục chuẩn.
class Challenge {
  const Challenge({
    required this.id,
    required this.title,
    required this.description,
    required this.period,
    required this.category,
    required this.metric,
    required this.target,
    required this.unit,
    required this.iconKey,
    int? durationDays,
    this.autoJoin = false,
    this.targetFromStepGoal = false,
    this.targetFromActiveMinutesGoal = false,
    this.points = 30,
  }) : durationDays = durationDays ??
            (period == ChallengePeriod.daily
                ? 1
                : (period == ChallengePeriod.weekly ? 7 : 30));

  final String id;
  final String title;
  final String description;
  final ChallengePeriod period;
  final ChallengeCategory category;
  final GoalMetric metric;
  final double target;
  final String unit;
  final String iconKey;
  final int durationDays;
  final bool autoJoin;
  final bool targetFromStepGoal;
  final bool targetFromActiveMinutesGoal;
  final int points;

  bool get isDecimalUnit => unit == 'km';

  /// Tính mục tiêu thực tế khi người dùng tham gia (lấy theo UserPrefs nếu cấu hình động).
  double effectiveTarget({
    required int goalSteps,
    required int goalActiveMinutes,
  }) {
    if (targetFromStepGoal && goalSteps > 0) {
      return goalSteps.toDouble();
    }
    if (targetFromActiveMinutesGoal && goalActiveMinutes > 0) {
      return goalActiveMinutes.toDouble();
    }
    return target;
  }
}

/// Tiến độ lưu trữ của một lượt tham gia thử thách.
class ChallengeProgress {
  const ChallengeProgress({
    required this.id,
    required this.challengeId,
    required this.startedAt,
    required this.endsAt,
    required this.progress,
    required this.target,
    required this.status,
    this.completedAt,
  });

  final String id;
  final String challengeId;
  final DateTime startedAt;
  final DateTime endsAt;
  final double progress;
  final double target;
  final ChallengeStatus status;
  final DateTime? completedAt;

  static String buildId(String challengeId, DateTime startDate) =>
      '${challengeId}_${DailyActivity.dateKey(startDate)}';

  bool get isActive => status == ChallengeStatus.active;
  bool get isCompleted => status == ChallengeStatus.completed;
  bool get isFailed => status == ChallengeStatus.failed;
  bool get isAbandoned => status == ChallengeStatus.abandoned;

  double get ratio => target <= 0 ? 0.0 : (progress / target).clamp(0.0, 1.0);
  int get percent => (ratio * 100).round();

  ChallengeProgress copyWith({
    DateTime? startedAt,
    DateTime? endsAt,
    double? progress,
    double? target,
    ChallengeStatus? status,
    DateTime? completedAt,
    bool clearCompletedAt = false,
  }) {
    return ChallengeProgress(
      id: id,
      challengeId: challengeId,
      startedAt: startedAt ?? this.startedAt,
      endsAt: endsAt ?? this.endsAt,
      progress: progress ?? this.progress,
      target: target ?? this.target,
      status: status ?? this.status,
      completedAt: clearCompletedAt ? null : (completedAt ?? this.completedAt),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'challengeId': challengeId,
    'definitionId': challengeId,
    'startedAt': startedAt.toIso8601String(),
    'endsAt': endsAt.toIso8601String(),
    'progress': progress,
    'target': target,
    'status': status.name,
    'completedAt': completedAt?.toIso8601String(),
  };

  /// Giải mã an toàn từ JSON; trả null nếu bản ghi thiếu trường hoặc hỏng.
  static ChallengeProgress? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id']?.toString().trim() ?? '';
    final challengeId =
        (raw['challengeId'] ?? raw['definitionId'])?.toString().trim() ?? '';
    final startedAt = DateTime.tryParse(raw['startedAt']?.toString() ?? '');
    final endsAt = DateTime.tryParse(raw['endsAt']?.toString() ?? '');
    final progressNum = raw['progress'];
    final targetNum = raw['target'];
    if (id.isEmpty ||
        challengeId.isEmpty ||
        startedAt == null ||
        endsAt == null ||
        progressNum is! num ||
        targetNum is! num) {
      return null;
    }
    final progress = progressNum.toDouble();
    final target = targetNum.toDouble();
    if (!progress.isFinite || !target.isFinite || progress < 0 || target <= 0) {
      return null;
    }
    final status = challengeStatusFromName(raw['status']?.toString());
    final completedRaw = raw['completedAt'];
    final completedAt = completedRaw is String
        ? DateTime.tryParse(completedRaw)
        : null;
    return ChallengeProgress(
      id: id,
      challengeId: challengeId,
      startedAt: startedAt,
      endsAt: endsAt,
      progress: progress,
      target: target,
      status: status,
      completedAt: completedAt,
    );
  }
}

/// Dữ liệu hiển thị một thử thách kết hợp định nghĩa danh mục và tiến độ hiện tại.
class ChallengeView {
  const ChallengeView({
    required this.definition,
    required this.effectiveTarget,
    this.progress,
    this.remaining,
  });

  final Challenge definition;
  final ChallengeProgress? progress;
  final double effectiveTarget;
  final Duration? remaining;

  ChallengeStatus? get status => progress?.status;
  bool get isJoined => progress != null && !progress!.isAbandoned;
  bool get isActive => progress?.isActive ?? false;
  bool get isCompleted => progress?.isCompleted ?? false;
  bool get isFailed => progress?.isFailed ?? false;

  double get currentValue => isJoined ? (progress?.progress ?? 0.0) : 0.0;
  double get targetValue => progress?.target ?? effectiveTarget;
  double get ratio =>
      targetValue <= 0 ? 0.0 : (currentValue / targetValue).clamp(0.0, 1.0);
  int get percent => (ratio * 100).round();
  DateTime? get completedAt => progress?.completedAt;
}

/// Định nghĩa một thành tựu / huy chương 4 hạng trong danh mục chuẩn.
class Achievement {
  const Achievement({
    required this.id,
    required this.title,
    required this.description,
    required this.tier,
    required this.category,
    required this.metric,
    required this.threshold,
    required this.unit,
    required this.iconKey,
    this.actionHint,
  });

  final String id;
  final String title;
  final String description;
  final MedalTier tier;
  final AchievementCategory category;
  final GoalMetric metric;
  final double threshold;
  final String unit;
  final String iconKey;
  final String? actionHint;

  bool get isDecimalUnit => unit == 'km';
}

/// Bản ghi lưu trữ thời điểm mở khóa huy chương (không bao giờ tự thu hồi).
class AchievementUnlock {
  const AchievementUnlock({
    required this.achievementId,
    required this.unlockedAt,
    required this.value,
  });

  final String achievementId;
  final DateTime unlockedAt;
  final double value;

  Map<String, dynamic> toJson() => {
    'unlockedAt': unlockedAt.toIso8601String(),
    'value': value,
  };

  /// Giải mã an toàn từ JSON; trả null nếu thiếu trường hoặc hỏng.
  static AchievementUnlock? tryFromJson(String achievementId, Object? raw) {
    final cleanId = achievementId.trim();
    if (cleanId.isEmpty || raw is! Map) return null;
    final unlockedAt = DateTime.tryParse(raw['unlockedAt']?.toString() ?? '');
    if (unlockedAt == null) return null;
    final valRaw = raw['value'];
    final value = valRaw is num && valRaw.toDouble().isFinite
        ? valRaw.toDouble()
        : 0.0;
    return AchievementUnlock(
      achievementId: cleanId,
      unlockedAt: unlockedAt,
      value: value < 0 ? 0.0 : value,
    );
  }
}

/// Dữ liệu hiển thị một huy chương trên UI (kèm trạng thái đã đạt & tiến độ).
class AchievementView {
  const AchievementView({
    required this.definition,
    required this.currentValue,
    this.unlock,
  });

  final Achievement definition;
  final double currentValue;
  final AchievementUnlock? unlock;

  bool get isUnlocked => unlock != null;
  DateTime? get unlockedAt => unlock?.unlockedAt;

  double get displayedValue {
    if (isUnlocked) {
      final recorded = unlock!.value;
      final best = currentValue > recorded ? currentValue : recorded;
      return best > definition.threshold ? best : definition.threshold;
    }
    return currentValue;
  }

  double get progressRatio {
    if (isUnlocked) return 1.0;
    if (definition.threshold <= 0) return 0.0;
    return (currentValue / definition.threshold).clamp(0.0, 1.0);
  }

  int get progressPercent => (progressRatio * 100).round();
}

/// Tổng hợp thống kê gamification để hiển thị trên Dashboard, Profile, Thử thách, Huy chương.
class GamificationStats {
  const GamificationStats({
    required this.currentStreakDays,
    required this.bestStreakDays,
    required this.totalSteps,
    required this.totalDistanceKm,
    required this.totalMealsLogged,
    required this.totalRecordsLogged,
    required this.activeChallengesCount,
    required this.completedChallengesCount,
    required this.unlockedAchievementsCount,
    required this.totalAchievementsCount,
    required this.tierCounts,
    required this.totalPoints,
  });

  const GamificationStats.empty()
    : currentStreakDays = 0,
      bestStreakDays = 0,
      totalSteps = 0,
      totalDistanceKm = 0,
      totalMealsLogged = 0,
      totalRecordsLogged = 0,
      activeChallengesCount = 0,
      completedChallengesCount = 0,
      unlockedAchievementsCount = 0,
      totalAchievementsCount = 0,
      tierCounts = const {
        MedalTier.bronze: 0,
        MedalTier.silver: 0,
        MedalTier.gold: 0,
        MedalTier.diamond: 0,
      },
      totalPoints = 0;

  final int currentStreakDays;
  final int bestStreakDays;
  final int totalSteps;
  final double totalDistanceKm;
  final int totalMealsLogged;
  final int totalRecordsLogged;
  final int activeChallengesCount;
  final int completedChallengesCount;
  final int unlockedAchievementsCount;
  final int totalAchievementsCount;
  final Map<MedalTier, int> tierCounts;
  final int totalPoints;

  double get achievementCompletionRatio => totalAchievementsCount <= 0
      ? 0.0
      : (unlockedAchievementsCount / totalAchievementsCount).clamp(0.0, 1.0);

  int get achievementCompletionPercent =>
      (achievementCompletionRatio * 100).round();

  int countForTier(MedalTier tier) => tierCounts[tier] ?? 0;
}

/// Ảnh chụp dữ liệu đầu vào thuần để [GamificationEngine] tính toán không phụ thuộc Hive.
class GamificationSnapshot {
  const GamificationSnapshot({
    required this.now,
    required this.activities,
    required this.meals,
    required this.records,
    required this.goalSteps,
    required this.goalActiveMinutes,
    this.today,
  });

  final DateTime now;
  final DailyActivity? today;
  final List<DailyActivity> activities;
  final List<MealLog> meals;
  final List<HealthRecord> records;
  final int goalSteps;
  final int goalActiveMinutes;
}

/// Kết quả tính toán thuần từ [GamificationEngine.evaluate].
class GamificationEvaluation {
  const GamificationEvaluation({
    required this.challenges,
    required this.unlocks,
    required this.catalogViews,
    required this.completedHistoryViews,
    required this.achievementViews,
    required this.newlyUnlocked,
    required this.newlyCompleted,
    required this.stats,
    required this.changed,
  });

  final List<ChallengeProgress> challenges;
  final Map<String, AchievementUnlock> unlocks;
  final List<ChallengeView> catalogViews;
  final List<ChallengeView> completedHistoryViews;
  final List<AchievementView> achievementViews;
  final List<Achievement> newlyUnlocked;
  final List<ChallengeProgress> newlyCompleted;
  final GamificationStats stats;
  final bool changed;
}
