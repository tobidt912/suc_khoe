import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:suc_khoe/app/theme/app_theme.dart';
import 'package:suc_khoe/core/utils/user_prefs.dart';
import 'package:suc_khoe/features/activity/data/daily_activity.dart';
import 'package:suc_khoe/features/activity/data/meal_log.dart';
import 'package:suc_khoe/features/gamification/gamification.dart';
import 'package:suc_khoe/features/records/data/health_record.dart';

DailyActivity _act(
  DateTime day, {
  String uid = 'u1',
  int steps = 0,
  double distanceKm = 0,
  int activeMinutes = 0,
  double caloriesBurned = 0,
}) {
  final d = DateTime(day.year, day.month, day.day);
  return DailyActivity(
    id: DailyActivity.buildId(uid, d),
    userId: uid,
    date: d,
    steps: steps,
    caloriesBurned: caloriesBurned,
    caloriesEaten: 0,
    updatedAt: d,
    distanceKm: distanceKm,
    activeMinutes: activeMinutes,
  );
}

MealLog _meal(
  String id,
  DateTime day, {
  String uid = 'u1',
  bool isDeleted = false,
}) {
  final d = DateTime(day.year, day.month, day.day, 12);
  return MealLog(
    id: id,
    userId: uid,
    date: DateTime(day.year, day.month, day.day),
    mealType: 'trưa',
    name: 'Cơm gạo lứt',
    calories: 450,
    createdAt: d,
    updatedAt: d,
    isDeleted: isDeleted,
  );
}

HealthRecord _record(
  String id,
  DateTime measuredAt, {
  String uid = 'u1',
  HealthMetricType type = HealthMetricType.bloodPressure,
  bool isDeleted = false,
}) {
  return HealthRecord(
    id: id,
    userId: uid,
    type: type,
    systolic: type == HealthMetricType.bloodPressure ? 120 : null,
    diastolic: type == HealthMetricType.bloodPressure ? 80 : null,
    value: type == HealthMetricType.bloodPressure ? null : 72,
    unit: type.unit,
    measuredAt: measuredAt,
    createdAt: measuredAt,
    updatedAt: measuredAt,
    isDeleted: isDeleted,
  );
}

void main() {
  group('Danh mục chuẩn (Catalog)', () {
    test('ID thử thách và huy chương duy nhất, đủ 3 chu kỳ & 4 hạng', () {
      final challengeIds = kChallengeCatalog.map((c) => c.id).toSet();
      expect(challengeIds.length, kChallengeCatalog.length);
      expect(
        kChallengeCatalog.map((c) => c.period).toSet(),
        containsAll(ChallengePeriod.values),
      );

      final achievementIds = kAchievementCatalog.map((a) => a.id).toSet();
      expect(achievementIds.length, kAchievementCatalog.length);
      expect(
        kAchievementCatalog.map((a) => a.tier).toSet(),
        containsAll(MedalTier.values),
      );
      expect(
        kAchievementCatalog.map((a) => a.category).toSet(),
        containsAll(AchievementCategory.values),
      );
    });
  });

  group('GamificationEngine — Thử thách Ngày / Tuần / Tháng', () {
    test('tự tham gia thử thách ngày và hoàn thành khi đạt mục tiêu bước', () {
      final now = DateTime(2026, 4, 10, 14, 0);
      final snap1 = GamificationSnapshot(
        now: now,
        today: _act(now, steps: 3000),
        activities: [_act(now, steps: 3000)],
        meals: const [],
        records: const [],
        goalSteps: 6000,
        goalActiveMinutes: 30,
      );

      final eval1 = GamificationEngine.evaluate(
        snapshot: snap1,
        challenges: const [],
        unlocks: const {},
      );
      expect(eval1.challenges.length, 1);
      expect(eval1.challenges.first.challengeId, 'daily_step_goal');
      expect(eval1.challenges.first.target, 6000);
      expect(eval1.challenges.first.progress, 3000);
      expect(eval1.challenges.first.status, ChallengeStatus.active);
      expect(eval1.newlyCompleted, isEmpty);

      // Tăng bước chân đạt mục tiêu 6.000
      final snap2 = GamificationSnapshot(
        now: now.add(const Duration(hours: 2)),
        today: _act(now, steps: 6500),
        activities: [_act(now, steps: 6500)],
        meals: const [],
        records: const [],
        goalSteps: 6000,
        goalActiveMinutes: 30,
      );
      final eval2 = GamificationEngine.evaluate(
        snapshot: snap2,
        challenges: eval1.challenges,
        unlocks: eval1.unlocks,
      );
      expect(eval2.challenges.first.status, ChallengeStatus.completed);
      expect(eval2.newlyCompleted.length, 1);
      expect(eval2.newlyCompleted.first.challengeId, 'daily_step_goal');

      // Đánh giá lại cùng dữ liệu -> không báo hoàn thành trùng
      final eval3 = GamificationEngine.evaluate(
        snapshot: snap2,
        challenges: eval2.challenges,
        unlocks: eval2.unlocks,
      );
      expect(eval3.newlyCompleted, isEmpty);
      expect(eval3.changed, isFalse);
    });

    test('tiến độ thử thách Tuần (7 ngày) & Tháng (30 ngày) và xử lý hết hạn', () {
      final start = DateTime(2026, 4, 1, 8, 0);
      final weeklyDef = findChallengeById('weekly_35k_steps')!;
      final monthlyDef = findChallengeById('monthly_100km')!;
      final weeklyHealthDef = findChallengeById('weekly_health_3_days')!;

      final pWeekly = GamificationEngine.createJoinProgress(
        definition: weeklyDef,
        now: start,
        goalSteps: 6000,
        goalActiveMinutes: 30,
      );
      final pMonthly = GamificationEngine.createJoinProgress(
        definition: monthlyDef,
        now: start,
        goalSteps: 6000,
        goalActiveMinutes: 30,
      );
      final pHealth = GamificationEngine.createJoinProgress(
        definition: weeklyHealthDef,
        now: start,
        goalSteps: 6000,
        goalActiveMinutes: 30,
      );

      // Tạo dữ liệu 5 ngày đầu tháng 4 (mỗi ngày 7.500 bước, 6 km) + 1 ngày ngoài khung (31/03)
      final activities = [
        _act(DateTime(2026, 3, 31), steps: 10000, distanceKm: 8), // ngoài khung
        for (var d = 1; d <= 5; d++)
          _act(DateTime(2026, 4, d), steps: 7500, distanceKm: 6),
      ];
      final records = [
        _record('r1', DateTime(2026, 4, 1, 9)),
        _record('r2', DateTime(2026, 4, 2, 9)),
        _record('r3', DateTime(2026, 4, 3, 9), isDeleted: true), // đã xóa
      ];

      final evalMid = GamificationEngine.evaluate(
        snapshot: GamificationSnapshot(
          now: DateTime(2026, 4, 5, 20, 0),
          activities: activities,
          meals: const [],
          records: records,
          goalSteps: 6000,
          goalActiveMinutes: 30,
        ),
        challenges: [pWeekly, pMonthly, pHealth],
        unlocks: const {},
        autoJoinDaily: false,
      );

      final wRes = evalMid.challenges.firstWhere((c) => c.id == pWeekly.id);
      final mRes = evalMid.challenges.firstWhere((c) => c.id == pMonthly.id);
      final hRes = evalMid.challenges.firstWhere((c) => c.id == pHealth.id);

      // 5 * 7.500 = 37.500 >= 35.000 (không tính 31/03) -> completed!
      expect(wRes.status, ChallengeStatus.completed);
      expect(wRes.progress, 37500);

      // 5 * 6 = 30 km / 100 km -> vẫn active
      expect(mRes.status, ChallengeStatus.active);
      expect(mRes.progress, closeTo(30, 0.001));

      // Chỉ có 2 ngày đo hợp lệ (bỏ bản ghi isDeleted) -> active 2/3
      expect(hRes.status, ChallengeStatus.active);
      expect(hRes.progress, 2);

      // Sang ngày 9/4 (quá hạn 7 ngày của thử thách sức khỏe 1/4..7/4) -> failed!
      final evalExpired = GamificationEngine.evaluate(
        snapshot: GamificationSnapshot(
          now: DateTime(2026, 4, 9, 9, 0),
          activities: activities,
          meals: const [],
          records: records,
          goalSteps: 6000,
          goalActiveMinutes: 30,
        ),
        challenges: evalMid.challenges,
        unlocks: evalMid.unlocks,
        autoJoinDaily: false,
      );
      final hExpired = evalExpired.challenges.firstWhere(
        (c) => c.id == pHealth.id,
      );
      expect(hExpired.status, ChallengeStatus.failed);

      // Cộng thêm 70 km trong tháng (ngày 10..23) -> tháng 100 km hoàn thành!
      final moreActs = [
        ...activities,
        for (var d = 10; d <= 19; d++)
          _act(DateTime(2026, 4, d), steps: 9000, distanceKm: 7),
      ];
      final evalMonthDone = GamificationEngine.evaluate(
        snapshot: GamificationSnapshot(
          now: DateTime(2026, 4, 20, 12, 0),
          activities: moreActs,
          meals: const [],
          records: records,
          goalSteps: 6000,
          goalActiveMinutes: 30,
        ),
        challenges: evalExpired.challenges,
        unlocks: evalExpired.unlocks,
        autoJoinDaily: false,
      );
      final mDone = evalMonthDone.challenges.firstWhere(
        (c) => c.id == pMonthly.id,
      );
      expect(mDone.status, ChallengeStatus.completed);
      expect(mDone.progress, closeTo(100, 0.001));
    });

    test('thử thách bữa ăn bỏ qua bản ghi isDeleted', () {
      final today = DateTime(2026, 4, 10, 18, 0);
      final def = findChallengeById('daily_3_meals')!;
      final progress = GamificationEngine.createJoinProgress(
        definition: def,
        now: today,
        goalSteps: 6000,
        goalActiveMinutes: 30,
      );

      final eval = GamificationEngine.evaluate(
        snapshot: GamificationSnapshot(
          now: today,
          activities: const [],
          meals: [
            _meal('m1', today),
            _meal('m2', today),
            _meal('m3', today, isDeleted: true),
          ],
          records: const [],
          goalSteps: 6000,
          goalActiveMinutes: 30,
        ),
        challenges: [progress],
        unlocks: const {},
        autoJoinDaily: false,
      );
      expect(eval.challenges.first.progress, 2);
      expect(eval.challenges.first.status, ChallengeStatus.active);
    });
  });

  group('GamificationEngine — Chuỗi ngày liên tiếp (Streak)', () {
    test('hôm nay chưa đạt KHÔNG làm gãy chuỗi từ hôm qua', () {
      final today = DateTime(2026, 4, 10, 10, 0);
      final acts = [
        _act(DateTime(2026, 4, 7), steps: 6200),
        _act(DateTime(2026, 4, 8), steps: 7100),
        _act(DateTime(2026, 4, 9), steps: 6000),
        _act(DateTime(2026, 4, 10), steps: 1200), // hôm nay chưa đạt
      ];
      final res = GamificationEngine.computeGoalStreaks(acts, 6000, today);
      expect(res.current, 3);
      expect(res.best, 3);
    });

    test('đạt hôm nay thì cộng nối tiếp vào chuỗi; nghỉ hôm qua thì chuỗi hiện tại = 0 nhưng giữ best', () {
      final today = DateTime(2026, 4, 10, 19, 0);
      final acts = [
        // Chuỗi cũ 4 ngày (1..4/4)
        for (var d = 1; d <= 4; d++) _act(DateTime(2026, 4, d), steps: 6500),
        // Nghỉ ngày 5..9, hôm nay chưa đạt
        _act(today, steps: 500),
      ];
      final broken = GamificationEngine.computeGoalStreaks(acts, 6000, today);
      expect(broken.current, 0);
      expect(broken.best, 4);

      // Đạt hôm nay -> current = 1, best vẫn = 4
      final actsWithToday = [...acts, _act(today, steps: 6000)];
      final resumed = GamificationEngine.computeGoalStreaks(
        actsWithToday,
        6000,
        today,
      );
      expect(resumed.current, 1);
      expect(resumed.best, 4);
    });
  });

  group('GamificationEngine — Mở khóa huy chương 4 cấp không trùng lặp', () {
    test('mở khóa lần lượt Đồng → Bạc → Vàng → Kim cương và không mở trùng / không thu hồi', () {
      final now = DateTime(2026, 4, 10, 12, 0);

      // 3.000 bước -> mở Đồng (daily_steps_3k)
      final e1 = GamificationEngine.evaluate(
        snapshot: GamificationSnapshot(
          now: now,
          today: _act(now, steps: 3200, distanceKm: 2.4),
          activities: const [],
          meals: const [],
          records: const [],
          goalSteps: 6000,
          goalActiveMinutes: 30,
        ),
        challenges: const [],
        unlocks: const {},
        autoJoinDaily: false,
      );
      expect(e1.newlyUnlocked.map((a) => a.id), contains('daily_steps_3k'));
      expect(e1.unlocks['daily_steps_3k']?.unlockedAt, now);

      // 15.500 bước -> mở thêm Bạc, Vàng, Kim cương; KHÔNG báo lại Đồng
      final later = now.add(const Duration(hours: 3));
      final e2 = GamificationEngine.evaluate(
        snapshot: GamificationSnapshot(
          now: later,
          today: _act(now, steps: 15500, distanceKm: 11.5),
          activities: const [],
          meals: const [],
          records: const [],
          goalSteps: 6000,
          goalActiveMinutes: 30,
        ),
        challenges: e1.challenges,
        unlocks: e1.unlocks,
        autoJoinDaily: false,
      );
      final newIds2 = e2.newlyUnlocked.map((a) => a.id).toSet();
      expect(newIds2, isNot(contains('daily_steps_3k')));
      expect(
        newIds2,
        containsAll([
          'daily_steps_6k',
          'daily_steps_10k',
          'daily_steps_15k',
          'lifetime_dist_10km',
        ]),
      );
      expect(e2.stats.countForTier(MedalTier.bronze), greaterThanOrEqualTo(2));
      expect(e2.stats.countForTier(MedalTier.silver), 1);
      expect(e2.stats.countForTier(MedalTier.gold), 1);
      expect(e2.stats.countForTier(MedalTier.diamond), 1);

      // Đánh giá lại với dữ liệu thấp hơn -> huy chương ĐÃ mở không bị thu hồi, không báo mới
      final e3 = GamificationEngine.evaluate(
        snapshot: GamificationSnapshot(
          now: later.add(const Duration(minutes: 5)),
          today: _act(now, steps: 100),
          activities: const [],
          meals: const [],
          records: const [],
          goalSteps: 6000,
          goalActiveMinutes: 30,
        ),
        challenges: e2.challenges,
        unlocks: e2.unlocks,
        autoJoinDaily: false,
      );
      expect(e3.newlyUnlocked, isEmpty);
      expect(e3.unlocks.keys, containsAll(e2.unlocks.keys));
      expect(e3.unlocks['daily_steps_3k']?.unlockedAt, now);
    });
  });

  group('GamificationService — Lưu/đọc Hive meta & Export/Import snapshot', () {
    late Directory tempDir;
    late Box<dynamic> metaBox;
    late GamificationService service;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('gam_svc_test_');
      Hive.init(tempDir.path);
      metaBox = await Hive.openBox<dynamic>('meta_gam_svc');
      service = GamificationService(metaBox: metaBox);
    });

    tearDown(() async {
      await Hive.close();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('lưu đúng khóa gam_challenges_<uid> & gam_achievements_<uid> dạng JSON string và đọc lại nguyên vẹn', () async {
      const uid = 'user_abc';
      final start = DateTime(2026, 4, 10);
      final end = GamificationEngine.endOfDay(start);
      final c = ChallengeProgress(
        id: 'daily_step_goal_2026-04-10',
        challengeId: 'daily_step_goal',
        startedAt: start,
        endsAt: end,
        progress: 4200,
        target: 6000,
        status: ChallengeStatus.active,
      );
      final u = AchievementUnlock(
        achievementId: 'daily_steps_3k',
        unlockedAt: DateTime(2026, 4, 10, 11, 30),
        value: 4200,
      );

      await service.saveChallenges(uid, [c]);
      await service.saveAchievements(uid, {u.achievementId: u});

      // Xác minh khóa chính xác như chuẩn T5 (#14)
      expect(metaBox.get('gam_challenges_$uid'), isA<String>());
      expect(metaBox.get('gam_achievements_$uid'), isA<String>());

      final loadedC = service.loadChallenges(uid);
      final loadedU = service.loadAchievements(uid);
      expect(loadedC.length, 1);
      expect(loadedC.first.id, c.id);
      expect(loadedC.first.progress, 4200);
      expect(loadedU['daily_steps_3k']?.unlockedAt, u.unlockedAt);
      expect(loadedU['daily_steps_3k']?.value, 4200);
    });

    test('JSON hỏng trong box meta trả về rỗng không crash', () async {
      await metaBox.put('gam_challenges_u1', '{not valid json');
      await metaBox.put('gam_achievements_u1', '12345');

      expect(service.loadChallenges('u1'), isEmpty);
      expect(service.loadAchievements('u1'), isEmpty);
    });

    test('exportSnapshot & importSnapshot khớp định dạng T5 (merge & replace)', () async {
      const uid = 'u_sync';
      final tEarly = DateTime(2026, 4, 1, 9, 0);
      final tLate = DateTime(2026, 4, 5, 9, 0);

      await service.saveChallenges(uid, [
        ChallengeProgress(
          id: 'weekly_35k_steps_2026-04-01',
          challengeId: 'weekly_35k_steps',
          startedAt: DateTime(2026, 4, 1),
          endsAt: GamificationEngine.computeEndsAt(DateTime(2026, 4, 1), 7),
          progress: 12000,
          target: 35000,
          status: ChallengeStatus.active,
        ),
      ]);
      await service.saveAchievements(uid, {
        'daily_steps_3k': AchievementUnlock(
          achievementId: 'daily_steps_3k',
          unlockedAt: tLate,
          value: 3500,
        ),
      });

      final exported = service.exportSnapshot(uid);
      expect(exported['version'], 1);
      expect(exported['challenges'], isA<List<dynamic>>());
      expect(exported['achievements'], isA<Map<String, dynamic>>());
      // Khả năng serialize JSON chuẩn
      expect(() => jsonEncode(exported), returnsNormally);

      // Snapshot nhập chứa progress lớn hơn cho cùng challenge id + unlockedAt sớm hơn + huy chương mới
      final incoming = <String, dynamic>{
        'version': 1,
        'challenges': [
          {
            'id': 'weekly_35k_steps_2026-04-01',
            'challengeId': 'weekly_35k_steps',
            'startedAt': DateTime(2026, 4, 1).toIso8601String(),
            'endsAt': GamificationEngine.computeEndsAt(
              DateTime(2026, 4, 1),
              7,
            ).toIso8601String(),
            'progress': 36000,
            'target': 35000,
            'status': 'completed',
            'completedAt': DateTime(2026, 4, 6, 18).toIso8601String(),
          },
          {
            'id': 'daily_3_meals_2026-04-06',
            'challengeId': 'daily_3_meals',
            'startedAt': DateTime(2026, 4, 6).toIso8601String(),
            'endsAt': GamificationEngine.endOfDay(
              DateTime(2026, 4, 6),
            ).toIso8601String(),
            'progress': 3,
            'target': 3,
            'status': 'completed',
            'completedAt': DateTime(2026, 4, 6, 19).toIso8601String(),
          },
        ],
        'achievements': {
          'daily_steps_3k': {
            'unlockedAt': tEarly.toIso8601String(),
            'value': 4100,
          },
          'first_meal_logged': {
            'unlockedAt': tLate.toIso8601String(),
            'value': 1,
          },
        },
      };

      // Merge (replace = false)
      final okMerge = await service.importSnapshot(
        uid,
        incoming,
        replace: false,
      );
      expect(okMerge, isTrue);

      final mergedChallenges = service.loadChallenges(uid);
      expect(mergedChallenges.length, 2);
      final w = mergedChallenges.firstWhere(
        (c) => c.id == 'weekly_35k_steps_2026-04-01',
      );
      expect(w.status, ChallengeStatus.completed);
      expect(w.progress, 36000);

      final mergedUnlocks = service.loadAchievements(uid);
      expect(mergedUnlocks.length, 2);
      expect(mergedUnlocks['daily_steps_3k']?.unlockedAt, tEarly);
      expect(mergedUnlocks['daily_steps_3k']?.value, 4100);
      expect(mergedUnlocks['first_meal_logged'], isNotNull);

      // Version không hợp lệ -> từ chối, giữ nguyên dữ liệu cũ
      final badVersion = await service.importSnapshot(uid, {
        'version': 99,
        'challenges': <dynamic>[],
        'achievements': <String, dynamic>{},
      }, replace: true);
      expect(badVersion, isFalse);
      expect(service.loadChallenges(uid).length, 2);

      // Replace = true -> ghi đè hoàn toàn
      final okReplace = await service.importSnapshot(uid, {
        'version': 1,
        'challenges': <dynamic>[],
        'achievements': {
          'first_health_record': {
            'unlockedAt': tEarly.toIso8601String(),
            'value': 1,
          },
        },
      }, replace: true);
      expect(okReplace, isTrue);
      expect(service.loadChallenges(uid), isEmpty);
      expect(service.loadAchievements(uid).keys, ['first_health_record']);
    });
  });

  group('GamificationCubit & Widget UI (Light/Dark Mode)', () {
    late Directory tempDir;
    late Box<dynamic> metaBox;
    late Box<DailyActivity> activitiesBox;
    late Box<MealLog> mealsBox;
    late Box<HealthRecord> recordsBox;
    late UserPrefs prefs;
    late GamificationService service;
    late DateTime fakeNow;
    String? currentUid;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('gam_cubit_test_');
      Hive.init(tempDir.path);
      if (!Hive.isAdapterRegistered(0)) {
        Hive.registerAdapter(HealthRecordAdapter());
      }
      if (!Hive.isAdapterRegistered(3)) {
        Hive.registerAdapter(DailyActivityAdapter());
      }
      if (!Hive.isAdapterRegistered(4)) {
        Hive.registerAdapter(MealLogAdapter());
      }
      metaBox = await Hive.openBox<dynamic>('meta_cubit');
      activitiesBox = await Hive.openBox<DailyActivity>('act_cubit');
      mealsBox = await Hive.openBox<MealLog>('meal_cubit');
      recordsBox = await Hive.openBox<HealthRecord>('rec_cubit');
      prefs = UserPrefs(metaBox: metaBox);
      service = GamificationService(metaBox: metaBox);
      fakeNow = DateTime(2026, 4, 10, 10, 0);
      currentUid = 'user_1';
    });

    tearDown(() async {
      await Hive.close();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    GamificationCubit createCubit() => GamificationCubit(
      service: service,
      activitiesBox: activitiesBox,
      mealsBox: mealsBox,
      recordsBox: recordsBox,
      prefs: prefs,
      userId: () => currentUid,
      clock: () => fakeNow,
      liveDebounce: Duration.zero,
      recomputeDebounce: Duration.zero,
    );

    test('load → onLiveActivity mở khóa huy chương → consumeNewlyUnlocked → join/leave thử thách', () async {
      final cubit = createCubit();
      addTearDown(cubit.close);

      await cubit.load();
      expect(cubit.state.hasLoaded, isTrue);
      expect(cubit.state.activeChallenges.length, 1); // auto-join daily_step_goal

      // Đẩy bước chân live vượt 6.000 bước -> hoàn thành thử thách ngày + mở khóa 2 huy chương bước
      final liveEmitted = cubit.stream.first;
      cubit.onLiveActivity(
        _act(fakeNow, uid: 'user_1', steps: 6500, distanceKm: 4.9),
      );
      await liveEmitted;

      expect(cubit.state.newlyCompletedChallenges.length, 1);
      expect(
        cubit.state.newlyUnlockedAchievements.map((a) => a.id),
        containsAll(['daily_steps_3k', 'daily_steps_6k']),
      );
      expect(cubit.state.stats.unlockedAchievementsCount, 2);

      // Xác nhận đã tiêu thụ thông báo
      cubit.consumeNewlyUnlocked();
      expect(cubit.state.hasPendingNotifications, isFalse);

      // Tham gia thử thách tuần -> rời -> tham gia lại
      await cubit.joinChallenge('weekly_35k_steps');
      expect(
        cubit.state.activeChallenges.any(
          (c) => c.definition.id == 'weekly_35k_steps',
        ),
        isTrue,
      );

      await cubit.leaveChallenge('weekly_35k_steps');
      expect(
        cubit.state.activeChallenges.any(
          (c) => c.definition.id == 'weekly_35k_steps',
        ),
        isFalse,
      );

      // Export & Import sang user khác
      final snap = cubit.exportSnapshot();
      currentUid = 'user_2';
      await cubit.load(notifyNew: false);
      expect(cubit.state.stats.unlockedAchievementsCount, 0);

      final imported = await cubit.importSnapshot(snap, replace: true);
      expect(imported, isTrue);
      expect(cubit.state.stats.unlockedAchievementsCount, 2);
      expect(cubit.state.hasPendingNotifications, isFalse);
    });

    testWidgets('ChallengesScreen & AchievementsScreen hiển thị đẹp cả Light và Dark Mode', (tester) async {
      final cubit = createCubit();
      addTearDown(cubit.close);
      await tester.runAsync(() async {
        await activitiesBox.put(
          'user_1_2026-04-10',
          _act(fakeNow, uid: 'user_1', steps: 3500, distanceKm: 2.6),
        );
        await cubit.load(notifyNew: false);
      });

      for (final themeMode in [ThemeMode.light, ThemeMode.dark]) {
        await tester.pumpWidget(
          BlocProvider<GamificationCubit>.value(
            value: cubit,
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              darkTheme: AppTheme.darkTheme,
              themeMode: themeMode,
              home: const ChallengesScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Thử thách'), findsOneWidget);
        expect(find.text('Hằng ngày'), findsWidgets);
        expect(find.text('Tuần này'), findsOneWidget);
        expect(find.text('Tháng này'), findsOneWidget);

        // Chuyển bộ lọc sang Tuần này
        await tester.tap(find.text('Tuần này'));
        await tester.pumpAndSettle();
        expect(find.text('Chinh phục 35.000 bước trong tuần'), findsOneWidget);

        await tester.pumpWidget(
          BlocProvider<GamificationCubit>.value(
            value: cubit,
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              darkTheme: AppTheme.darkTheme,
              themeMode: themeMode,
              home: const AchievementsScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Thành tựu & Huy chương'), findsOneWidget);
        expect(find.text('Tủ huy chương'), findsOneWidget);
        expect(find.text('Khởi đầu năng động'), findsOneWidget);

        // Chạm mở sheet chi tiết huy chương
        await tester.tap(find.text('Khởi đầu năng động'));
        await tester.pumpAndSettle();
        expect(find.text('Tuyệt vời!'), findsOneWidget);
        await tester.tap(find.text('Tuyệt vời!'));
        await tester.pumpAndSettle();
      }
    });

    testWidgets('GamificationShortcutRow, ActivityGamificationBanner & ProfileAchievementsCard hiển thị ổn định', (tester) async {
      final cubit = createCubit();
      addTearDown(cubit.close);
      await tester.runAsync(() => cubit.load(notifyNew: false));

      await tester.pumpWidget(
        BlocProvider<GamificationCubit>.value(
          value: cubit,
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: Scaffold(
              body: ListView(
                padding: const EdgeInsets.all(16),
                children: const [
                  GamificationShortcutRow(),
                  ActivityGamificationBanner(),
                  ProfileAchievementsCard(),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Thử thách'), findsWidgets);
      expect(find.text('Huy chương'), findsOneWidget);
      expect(find.text('Huy chương của tôi'), findsOneWidget);
    });

    testWidgets('GamificationUnlockListener hiện SnackBar nổi kèm nút Xem khi mở khóa mới', (tester) async {
      final cubit = createCubit();
      addTearDown(cubit.close);
      await tester.runAsync(() => cubit.load(notifyNew: false));

      await tester.pumpWidget(
        BlocProvider<GamificationCubit>.value(
          value: cubit,
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const GamificationUnlockListener(
              child: Scaffold(body: Center(child: Text('AppShellMock'))),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.runAsync(() async {
        final nextState = cubit.stream.first;
        cubit.onLiveActivity(_act(fakeNow, uid: 'user_1', steps: 3200));
        await nextState;
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('Mở khóa huy chương mới!'), findsOneWidget);
      expect(find.text('Xem'), findsOneWidget);
      expect(cubit.state.hasPendingNotifications, isFalse);

      // Chạm nút "Xem" -> điều hướng tới AchievementsScreen
      await tester.tap(find.text('Xem'));
      await tester.pumpAndSettle();
      expect(find.text('Thành tựu & Huy chương'), findsOneWidget);
    });
  });
}
