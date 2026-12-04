import 'dart:math' as math;

import '../../../core/utils/date_utils.dart';
import '../../activity/data/daily_activity.dart';
import '../../records/data/health_record.dart';
import 'gamification_catalog.dart';
import 'gamification_models.dart';

/// Bộ tính toán thuần (pure) cho Thử thách, Chuỗi ngày & Mở khóa Huy chương.
/// Không phụ thuộc Hive hay UI — chạy idempotent và dễ kiểm thử đơn vị.
class GamificationEngine {
  GamificationEngine._();

  static const double _fallbackKmPerStep = 0.00075;

  /// Thời điểm kết thúc ngày (23:59:59.999) của ngày [d].
  static DateTime endOfDay(DateTime d) =>
      DateTime(d.year, d.month, d.day, 23, 59, 59, 999);

  /// Tạo mốc kết thúc của thử thách kéo dài [durationDays] ngày kể từ [startDate].
  static DateTime computeEndsAt(DateTime startDate, int durationDays) {
    final start = startOfDay(startDate);
    final days = durationDays < 1 ? 1 : durationDays;
    final lastDay = DateTime(start.year, start.month, start.day + (days - 1));
    return endOfDay(lastDay);
  }

  /// Quãng đường hiệu dụng (km) của một ngày: ưu tiên `distanceKm`, fallback từ `steps`.
  static double effectiveDistanceKm(DailyActivity a) =>
      a.distanceKm > 0 ? a.distanceKm : a.steps * _fallbackKmPerStep;

  /// Phút vận động hiệu dụng của một ngày: ưu tiên `activeMinutes`, fallback `steps / 100`.
  static int effectiveActiveMinutes(DailyActivity a) =>
      a.activeMinutes > 0 ? a.activeMinutes : (a.steps / 100).round();

  /// Hợp nhất danh sách hoạt động với `today` realtime theo từng ngày (không đếm trùng).
  static List<DailyActivity> normalizeActivities(
    List<DailyActivity> activities,
    DailyActivity? today,
  ) {
    final byDay = <String, DailyActivity>{};
    for (final a in activities) {
      final key = DailyActivity.dateKey(a.date);
      final existing = byDay[key];
      if (existing == null) {
        byDay[key] = a;
      } else {
        byDay[key] = existing.copyWith(
          steps: math.max(existing.steps, a.steps),
          distanceKm: math.max(existing.distanceKm, a.distanceKm),
          activeMinutes: math.max(existing.activeMinutes, a.activeMinutes),
          caloriesBurned: math.max(existing.caloriesBurned, a.caloriesBurned),
          caloriesEaten: math.max(existing.caloriesEaten, a.caloriesEaten),
        );
      }
    }
    if (today != null) {
      final key = DailyActivity.dateKey(today.date);
      final existing = byDay[key];
      if (existing == null) {
        byDay[key] = today;
      } else {
        // Dữ liệu live của hôm nay luôn là nguồn mới nhất cho steps/distance/minutes.
        byDay[key] = existing.copyWith(
          steps: math.max(existing.steps, today.steps),
          distanceKm: math.max(existing.distanceKm, today.distanceKm),
          activeMinutes: math.max(existing.activeMinutes, today.activeMinutes),
          caloriesBurned: math.max(
            existing.caloriesBurned,
            today.caloriesBurned,
          ),
          caloriesEaten: today.caloriesEaten > 0
              ? today.caloriesEaten
              : existing.caloriesEaten,
          updatedAt: today.updatedAt,
        );
      }
    }
    return byDay.values.toList();
  }

  /// Tính chuỗi ngày liên tiếp hiện tại & dài nhất đạt `goalSteps`.
  /// Quy tắc: nếu hôm nay chưa đạt mục tiêu, KHÔNG làm gãy chuỗi (tính từ hôm qua trở về trước).
  static ({int current, int best}) computeGoalStreaks(
    List<DailyActivity> activities,
    int goalSteps,
    DateTime today,
  ) {
    if (goalSteps <= 0) return (current: 0, best: 0);

    final todayDate = startOfDay(today);
    final metDays = <DateTime>{};
    final stepsByDay = <DateTime, int>{};

    for (final a in activities) {
      final day = startOfDay(a.date);
      if (day.isAfter(todayDate)) continue;
      final prev = stepsByDay[day] ?? 0;
      if (a.steps > prev) stepsByDay[day] = a.steps;
    }

    for (final entry in stepsByDay.entries) {
      if (entry.value >= goalSteps) {
        metDays.add(entry.key);
      }
    }

    if (metDays.isEmpty) return (current: 0, best: 0);

    // 1. Chuỗi hiện tại (hôm nay chưa đạt vẫn nối tiếp từ hôm qua).
    DateTime cursor = metDays.contains(todayDate)
        ? todayDate
        : DateTime(todayDate.year, todayDate.month, todayDate.day - 1);
    var current = 0;
    while (metDays.contains(cursor)) {
      current++;
      cursor = DateTime(cursor.year, cursor.month, cursor.day - 1);
    }

    // 2. Chuỗi dài nhất từng đạt được trong lịch sử.
    final sorted = metDays.toList()..sort();
    var best = 1;
    var run = 1;
    for (var i = 1; i < sorted.length; i++) {
      final expectedNext = DateTime(
        sorted[i - 1].year,
        sorted[i - 1].month,
        sorted[i - 1].day + 1,
      );
      if (sorted[i] == expectedNext) {
        run++;
        if (run > best) best = run;
      } else {
        run = 1;
      }
    }
    if (current > best) best = current;

    return (current: current, best: best);
  }

  /// Chuỗi ngày liên tiếp hiện tại đạt mục tiêu bước.
  static int goalStreak(
    List<DailyActivity> activities,
    int goalSteps,
    DateTime today,
  ) => computeGoalStreaks(activities, goalSteps, today).current;

  /// Tự động tham gia các thử thách hằng ngày được gắn `autoJoin: true` (nếu hôm nay chưa có).
  static ({List<ChallengeProgress> challenges, bool added})
  ensureAutoJoinedDailyChallenges({
    required List<ChallengeProgress> existing,
    required DateTime now,
    required int goalSteps,
    required int goalActiveMinutes,
    List<Challenge> catalog = kChallengeCatalog,
  }) {
    final result = List<ChallengeProgress>.from(existing);
    final todayStart = startOfDay(now);
    final ids = {for (final c in result) c.id};
    var added = false;

    for (final def in catalog) {
      if (!def.autoJoin || def.period != ChallengePeriod.daily) continue;
      final progressId = ChallengeProgress.buildId(def.id, todayStart);
      if (ids.contains(progressId)) continue;
      result.add(
        ChallengeProgress(
          id: progressId,
          challengeId: def.id,
          startedAt: todayStart,
          endsAt: computeEndsAt(todayStart, def.durationDays),
          progress: 0,
          target: def.effectiveTarget(
            goalSteps: goalSteps,
            goalActiveMinutes: goalActiveMinutes,
          ),
          status: ChallengeStatus.active,
        ),
      );
      ids.add(progressId);
      added = true;
    }

    return (challenges: result, added: added);
  }

  /// Tạo đối tượng [ChallengeProgress] mới khi người dùng bấm Tham gia.
  static ChallengeProgress createJoinProgress({
    required Challenge definition,
    required DateTime now,
    required int goalSteps,
    required int goalActiveMinutes,
  }) {
    final start = startOfDay(now);
    return ChallengeProgress(
      id: ChallengeProgress.buildId(definition.id, start),
      challengeId: definition.id,
      startedAt: start,
      endsAt: computeEndsAt(start, definition.durationDays),
      progress: 0,
      target: definition.effectiveTarget(
        goalSteps: goalSteps,
        goalActiveMinutes: goalActiveMinutes,
      ),
      status: ChallengeStatus.active,
    );
  }

  /// Tính giá trị cho một [GoalMetric] trong khoảng `[from, to]` (nếu truyền) hoặc toàn thời gian.
  static double metricValue(
    GoalMetric metric,
    GamificationSnapshot snapshot, {
    DateTime? from,
    DateTime? to,
    int completedChallengesCount = 0,
    List<DailyActivity>? normalizedActivities,
    ({int current, int best})? precomputedStreaks,
  }) {
    final activities =
        normalizedActivities ??
        normalizeActivities(snapshot.activities, snapshot.today);
    final fromDay = from == null ? null : startOfDay(from);
    final toDay = to == null ? null : startOfDay(to);

    bool inDayRange(DateTime d) {
      final day = startOfDay(d);
      if (fromDay != null && day.isBefore(fromDay)) return false;
      if (toDay != null && day.isAfter(toDay)) return false;
      return true;
    }

    final validMeals = snapshot.meals.where((m) => !m.isDeleted);
    final validRecords = snapshot.records.where((r) => !r.isDeleted);

    switch (metric) {
      case GoalMetric.steps:
        var sum = 0;
        for (final a in activities) {
          if (inDayRange(a.date)) sum += a.steps;
        }
        return sum.toDouble();

      case GoalMetric.maxDailySteps:
        var maxSteps = 0;
        for (final a in activities) {
          if (inDayRange(a.date) && a.steps > maxSteps) {
            maxSteps = a.steps;
          }
        }
        return maxSteps.toDouble();

      case GoalMetric.lifetimeSteps:
        var sum = 0;
        for (final a in activities) {
          sum += a.steps;
        }
        return sum.toDouble();

      case GoalMetric.distanceKm:
        var sum = 0.0;
        for (final a in activities) {
          if (inDayRange(a.date)) sum += effectiveDistanceKm(a);
        }
        return sum;

      case GoalMetric.lifetimeDistanceKm:
        var sum = 0.0;
        for (final a in activities) {
          sum += effectiveDistanceKm(a);
        }
        return sum;

      case GoalMetric.activeMinutes:
        var sum = 0;
        for (final a in activities) {
          if (inDayRange(a.date)) sum += effectiveActiveMinutes(a);
        }
        return sum.toDouble();

      case GoalMetric.caloriesBurned:
        var sum = 0.0;
        for (final a in activities) {
          if (inDayRange(a.date)) sum += a.caloriesBurned;
        }
        return sum;

      case GoalMetric.stepGoalDays:
        if (snapshot.goalSteps <= 0) return 0;
        final days = <String>{};
        for (final a in activities) {
          if (inDayRange(a.date) && a.steps >= snapshot.goalSteps) {
            days.add(DailyActivity.dateKey(a.date));
          }
        }
        return days.length.toDouble();

      case GoalMetric.goalStreakDays:
        final streaks =
            precomputedStreaks ??
            computeGoalStreaks(activities, snapshot.goalSteps, snapshot.now);
        return math.max(streaks.current, streaks.best).toDouble();

      case GoalMetric.mealsLogged:
        var count = 0;
        for (final m in validMeals) {
          if (inDayRange(m.date)) count++;
        }
        return count.toDouble();

      case GoalMetric.fullMealDays:
        final countsPerDay = <String, int>{};
        for (final m in validMeals) {
          if (!inDayRange(m.date)) continue;
          final key = DailyActivity.dateKey(m.date);
          countsPerDay[key] = (countsPerDay[key] ?? 0) + 1;
        }
        return countsPerDay.values.where((c) => c >= 3).length.toDouble();

      case GoalMetric.mealLoggedDays:
        final days = <String>{};
        for (final m in validMeals) {
          if (inDayRange(m.date)) days.add(DailyActivity.dateKey(m.date));
        }
        return days.length.toDouble();

      case GoalMetric.recordsLogged:
        var count = 0;
        for (final r in validRecords) {
          if (inDayRange(r.measuredAt)) count++;
        }
        return count.toDouble();

      case GoalMetric.recordDays:
        final days = <String>{};
        for (final r in validRecords) {
          if (inDayRange(r.measuredAt)) {
            days.add(DailyActivity.dateKey(r.measuredAt));
          }
        }
        return days.length.toDouble();

      case GoalMetric.bpRecordDays:
        final days = <String>{};
        for (final r in validRecords) {
          if (r.type == HealthMetricType.bloodPressure &&
              inDayRange(r.measuredAt)) {
            days.add(DailyActivity.dateKey(r.measuredAt));
          }
        }
        return days.length.toDouble();

      case GoalMetric.challengesCompleted:
        return completedChallengesCount.toDouble();
    }
  }

  /// Đánh giá toàn bộ thử thách + mở khóa huy chương + dựng view & thống kê.
  /// - Thử thách quá hạn chưa đạt → chuyển `failed`.
  /// - Thử thách đạt `progress >= target` → chuyển `completed` (1 lần duy nhất).
  /// - Huy chương đã mở khóa KHÔNG BAO GIỜ bị thu hồi và không thông báo trùng lặp.
  static GamificationEvaluation evaluate({
    required GamificationSnapshot snapshot,
    required List<ChallengeProgress> challenges,
    required Map<String, AchievementUnlock> unlocks,
    List<Challenge> challengeCatalog = kChallengeCatalog,
    List<Achievement> achievementCatalog = kAchievementCatalog,
    bool autoJoinDaily = true,
  }) {
    final catalogMap = {for (final c in challengeCatalog) c.id: c};
    final activities = normalizeActivities(snapshot.activities, snapshot.today);
    final streaks = computeGoalStreaks(
      activities,
      snapshot.goalSteps,
      snapshot.now,
    );

    var changed = false;
    List<ChallengeProgress> workingChallenges = challenges;
    if (autoJoinDaily) {
      final ensured = ensureAutoJoinedDailyChallenges(
        existing: challenges,
        now: snapshot.now,
        goalSteps: snapshot.goalSteps,
        goalActiveMinutes: snapshot.goalActiveMinutes,
        catalog: challengeCatalog,
      );
      workingChallenges = ensured.challenges;
      if (ensured.added) changed = true;
    }

    // 1. Đánh giá tiến độ từng thử thách.
    final updatedChallenges = <ChallengeProgress>[];
    final newlyCompleted = <ChallengeProgress>[];

    for (final entry in workingChallenges) {
      if (!entry.isActive) {
        updatedChallenges.add(entry);
        continue;
      }
      final def = catalogMap[entry.challengeId];
      if (def == null) {
        updatedChallenges.add(entry);
        continue;
      }

      final newValue = metricValue(
        def.metric,
        snapshot,
        from: entry.startedAt,
        to: entry.endsAt,
        normalizedActivities: activities,
        precomputedStreaks: streaks,
      );

      if (newValue >= entry.target) {
        final completed = entry.copyWith(
          progress: newValue,
          status: ChallengeStatus.completed,
          completedAt: snapshot.now,
        );
        updatedChallenges.add(completed);
        newlyCompleted.add(completed);
        changed = true;
      } else if (snapshot.now.isAfter(entry.endsAt)) {
        final failed = entry.copyWith(
          progress: newValue,
          status: ChallengeStatus.failed,
        );
        updatedChallenges.add(failed);
        changed = true;
      } else {
        final delta = (newValue - entry.progress).abs();
        final significantThreshold = math.max(1e-6, entry.target * 0.01);
        final updated = entry.copyWith(progress: newValue);
        updatedChallenges.add(updated);
        if (delta >= significantThreshold) {
          changed = true;
        }
      }
    }

    final completedCount = updatedChallenges.where((c) => c.isCompleted).length;

    // 2. Đánh giá mở khóa huy chương 4 hạng (không trùng lặp, không thu hồi).
    final updatedUnlocks = Map<String, AchievementUnlock>.from(unlocks);
    final newlyUnlocked = <Achievement>[];
    final achievementViews = <AchievementView>[];

    for (final def in achievementCatalog) {
      final value = metricValue(
        def.metric,
        snapshot,
        completedChallengesCount: completedCount,
        normalizedActivities: activities,
        precomputedStreaks: streaks,
      );

      var unlock = updatedUnlocks[def.id];
      if (unlock == null && value >= def.threshold) {
        unlock = AchievementUnlock(
          achievementId: def.id,
          unlockedAt: snapshot.now,
          value: value,
        );
        updatedUnlocks[def.id] = unlock;
        newlyUnlocked.add(def);
        changed = true;
      }

      achievementViews.add(
        AchievementView(
          definition: def,
          currentValue: value,
          unlock: unlock,
        ),
      );
    }

    // 3. Dựng danh sách hiển thị thử thách (catalog hiện hành + lịch sử đã hoàn thành).
    final todayKey = DailyActivity.dateKey(snapshot.now);
    final catalogViews = <ChallengeView>[];
    for (final def in challengeCatalog) {
      final matching = updatedChallenges
          .where((c) => c.challengeId == def.id && !c.isAbandoned)
          .toList();

      ChallengeProgress? currentProgress;
      if (def.period == ChallengePeriod.daily) {
        final todayId = '${def.id}_$todayKey';
        for (final c in matching) {
          if (c.id == todayId) {
            currentProgress = c;
            break;
          }
        }
      } else {
        // Ưu tiên phiên đang chạy; nếu không có thì phiên đã hoàn thành trong chu kỳ chưa hết hạn.
        for (final c in matching) {
          if (c.isActive) {
            currentProgress = c;
            break;
          }
        }
        if (currentProgress == null) {
          final recentCompleted = matching
              .where((c) => c.isCompleted && !snapshot.now.isAfter(c.endsAt))
              .toList()
            ..sort((a, b) => b.startedAt.compareTo(a.startedAt));
          if (recentCompleted.isNotEmpty) {
            currentProgress = recentCompleted.first;
          }
        }
      }

      Duration? remaining;
      if (currentProgress != null && currentProgress.isActive) {
        final diff = currentProgress.endsAt.difference(snapshot.now);
        remaining = diff.isNegative ? Duration.zero : diff;
      }

      catalogViews.add(
        ChallengeView(
          definition: def,
          progress: currentProgress,
          effectiveTarget: def.effectiveTarget(
            goalSteps: snapshot.goalSteps,
            goalActiveMinutes: snapshot.goalActiveMinutes,
          ),
          remaining: remaining,
        ),
      );
    }

    final completedHistory = updatedChallenges
        .where((c) => c.isCompleted && catalogMap.containsKey(c.challengeId))
        .toList()
      ..sort((a, b) {
        final atA = a.completedAt ?? a.endsAt;
        final atB = b.completedAt ?? b.endsAt;
        return atB.compareTo(atA);
      });

    final completedHistoryViews = [
      for (final p in completedHistory)
        ChallengeView(
          definition: catalogMap[p.challengeId]!,
          progress: p,
          effectiveTarget: p.target,
        ),
    ];

    // 4. Tổng hợp thống kê (stats).
    final tierCounts = <MedalTier, int>{
      for (final t in MedalTier.values) t: 0,
    };
    var achievementPoints = 0;
    for (final v in achievementViews) {
      if (v.isUnlocked) {
        tierCounts[v.definition.tier] =
            (tierCounts[v.definition.tier] ?? 0) + 1;
        achievementPoints += v.definition.tier.points;
      }
    }

    var challengePoints = 0;
    for (final p in completedHistory) {
      challengePoints += catalogMap[p.challengeId]?.points ?? 0;
    }

    var totalSteps = 0;
    var totalDistanceKm = 0.0;
    for (final a in activities) {
      totalSteps += a.steps;
      totalDistanceKm += effectiveDistanceKm(a);
    }

    final stats = GamificationStats(
      currentStreakDays: streaks.current,
      bestStreakDays: streaks.best,
      totalSteps: totalSteps,
      totalDistanceKm: totalDistanceKm,
      totalMealsLogged: snapshot.meals.where((m) => !m.isDeleted).length,
      totalRecordsLogged: snapshot.records.where((r) => !r.isDeleted).length,
      activeChallengesCount: updatedChallenges.where((c) => c.isActive).length,
      completedChallengesCount: completedCount,
      unlockedAchievementsCount: achievementViews
          .where((a) => a.isUnlocked)
          .length,
      totalAchievementsCount: achievementViews.length,
      tierCounts: tierCounts,
      totalPoints: achievementPoints + challengePoints,
    );

    return GamificationEvaluation(
      challenges: updatedChallenges,
      unlocks: updatedUnlocks,
      catalogViews: catalogViews,
      completedHistoryViews: completedHistoryViews,
      achievementViews: achievementViews,
      newlyUnlocked: newlyUnlocked,
      newlyCompleted: newlyCompleted,
      stats: stats,
      changed: changed,
    );
  }
}
