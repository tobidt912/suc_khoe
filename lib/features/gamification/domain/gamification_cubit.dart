import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:hive/hive.dart';

import '../../../core/utils/user_prefs.dart';
import '../../activity/data/daily_activity.dart';
import '../../activity/data/meal_log.dart';
import '../../records/data/health_record.dart';
import '../../records/data/record_repository.dart';
import '../data/gamification_catalog.dart';
import '../data/gamification_engine.dart';
import '../data/gamification_models.dart';
import '../data/gamification_service.dart';
import 'gamification_state.dart';

/// Quản lý trạng thái Thử thách & Huy chương theo thời gian thực.
class GamificationCubit extends Cubit<GamificationState> {
  GamificationCubit({
    required GamificationService service,
    required Box<DailyActivity> activitiesBox,
    required Box<MealLog> mealsBox,
    RecordRepository? records,
    Box<HealthRecord>? recordsBox,
    required UserPrefs prefs,
    required String? Function() userId,
    DateTime Function()? clock,
    Duration liveDebounce = const Duration(milliseconds: 800),
    Duration recomputeDebounce = const Duration(milliseconds: 300),
  }) : assert(
         records != null || recordsBox != null,
         'Cần cung cấp records (RecordRepository) hoặc recordsBox.',
       ),
       _service = service,
       _activitiesBox = activitiesBox,
       _mealsBox = mealsBox,
       _records = records,
       _recordsBox = recordsBox,
       _prefs = prefs,
       _userId = userId,
       _clock = clock ?? DateTime.now,
       _liveDebounce = liveDebounce,
       _recomputeDebounce = recomputeDebounce,
       super(const GamificationState());

  final GamificationService _service;
  final Box<DailyActivity> _activitiesBox;
  final Box<MealLog> _mealsBox;
  final RecordRepository? _records;
  final Box<HealthRecord>? _recordsBox;
  final UserPrefs _prefs;
  final String? Function() _userId;
  final DateTime Function() _clock;
  final Duration _liveDebounce;
  final Duration _recomputeDebounce;

  String? _loadedUid;
  List<ChallengeProgress> _storedChallenges = const [];
  Map<String, AchievementUnlock> _storedUnlocks = const {};

  List<DailyActivity> _cachedActivities = const [];
  List<MealLog> _cachedMeals = const [];
  List<HealthRecord> _cachedRecords = const [];
  DailyActivity? _liveToday;

  Timer? _liveTimer;
  Timer? _recomputeTimer;
  final List<Completer<void>> _recomputeWaiters = [];

  String get _uid => (_userId() ?? '').trim();

  /// Nạp dữ liệu từ box `meta` + quét các box sức khỏe cho tài khoản hiện tại.
  /// Tự động tham gia thử thách ngày mặc định và đánh giá mở khóa.
  Future<void> load({bool notifyNew = true}) async {
    if (isClosed) return;
    _liveTimer?.cancel();
    _recomputeTimer?.cancel();

    final uid = _uid;
    if (uid.isEmpty) {
      _resetMemory();
      emit(const GamificationState(hasLoaded: true));
      return;
    }

    if (!state.hasLoaded || _loadedUid != uid) {
      emit(state.copyWith(isLoading: true, clearError: true));
    }

    try {
      if (_loadedUid != uid) {
        _liveToday = null;
      }
      _loadedUid = uid;
      _storedChallenges = _service.loadChallenges(uid);
      _storedUnlocks = _service.loadAchievements(uid);
      await _scanBoxes(uid);
      await _evaluateAndEmit(uid, notifyNew: notifyNew);
    } catch (_) {
      if (!isClosed) {
        emit(
          state.copyWith(
            isLoading: false,
            hasLoaded: true,
            errorMessage: 'Không thể tải dữ liệu thử thách và huy chương',
          ),
        );
      }
    }
  }

  /// Quét lại dữ liệu từ Hive và đánh giá lại thử thách/huy chương (dùng sau khi thêm bữa, thêm chỉ số, sync hoặc import).
  /// Mặc định debounce ngắn để gom nhiều sự kiện liên tiếp; truyền `immediate: true` để chạy ngay.
  Future<void> recompute({bool immediate = false, bool notifyNew = true}) {
    if (isClosed) return Future.value();
    if (immediate || _recomputeDebounce == Duration.zero) {
      _recomputeTimer?.cancel();
      return _executeRecompute(notifyNew: notifyNew);
    }

    final completer = Completer<void>();
    _recomputeWaiters.add(completer);
    _recomputeTimer?.cancel();
    _recomputeTimer = Timer(_recomputeDebounce, () {
      _executeRecompute(notifyNew: notifyNew);
    });
    return completer.future;
  }

  Future<void> _executeRecompute({required bool notifyNew}) async {
    try {
      if (isClosed) return;
      final uid = _uid;
      if (uid.isEmpty) {
        _resetMemory();
        emit(const GamificationState(hasLoaded: true));
        return;
      }
      if (_loadedUid != uid) {
        await load(notifyNew: notifyNew);
        return;
      }
      _storedChallenges = _service.loadChallenges(uid);
      _storedUnlocks = _service.loadAchievements(uid);
      await _scanBoxes(uid);
      await _evaluateAndEmit(uid, notifyNew: notifyNew);
    } catch (_) {
      // Giữ trạng thái hiện tại nếu lỗi đọc tạm thời.
    } finally {
      _completeWaiters();
    }
  }

  /// Cập nhật realtime từ `StepTrackingProvider.onPersisted(today)`.
  /// Dùng cache sẵn của bữa ăn & chỉ số để tránh quét lại toàn bộ Hive mỗi lần bước chân thay đổi.
  void onLiveActivity(DailyActivity today) {
    if (isClosed) return;
    final uid = _uid;
    if (uid.isEmpty || (today.userId.isNotEmpty && today.userId != uid)) {
      return;
    }

    _liveToday = today;
    if (_loadedUid != uid || !state.hasLoaded) {
      unawaited(load());
      return;
    }

    if (_liveDebounce == Duration.zero) {
      unawaited(_runLiveEvaluation(uid));
      return;
    }

    _liveTimer?.cancel();
    _liveTimer = Timer(_liveDebounce, () {
      if (!isClosed && _uid == uid) {
        unawaited(_runLiveEvaluation(uid));
      }
    });
  }

  Future<void> _runLiveEvaluation(String uid) async {
    try {
      await _evaluateAndEmit(uid, notifyNew: true);
    } catch (_) {
      // Bỏ qua lỗi tạm thời trong luồng live.
    }
  }

  /// Tham gia một thử thách từ danh mục theo [challengeId].
  Future<void> joinChallenge(String challengeId) async {
    if (isClosed) return;
    final uid = _uid;
    if (uid.isEmpty) return;

    final def = findChallengeById(challengeId);
    if (def == null) return;

    if (_loadedUid != uid || !state.hasLoaded) {
      await load(notifyNew: false);
    }

    final now = _clock();
    final fresh = GamificationEngine.createJoinProgress(
      definition: def,
      now: now,
      goalSteps: _prefs.goalSteps,
      goalActiveMinutes: _prefs.goalActiveMinutes,
    );

    // Không tạo trùng nếu thử thách này đang active.
    final alreadyActive = _storedChallenges.any(
      (c) =>
          c.challengeId == challengeId &&
          c.isActive &&
          (def.period != ChallengePeriod.daily || c.id == fresh.id),
    );
    if (alreadyActive) return;

    final nextList = List<ChallengeProgress>.from(_storedChallenges);
    final existingIdx = nextList.indexWhere((c) => c.id == fresh.id);
    if (existingIdx >= 0) {
      if (nextList[existingIdx].isCompleted) {
        return; // Đã hoàn thành chu kỳ hôm nay rồi.
      }
      nextList[existingIdx] = fresh;
    } else {
      nextList.add(fresh);
    }

    _storedChallenges = nextList;
    await _service.saveChallenges(uid, _storedChallenges);
    await _evaluateAndEmit(uid, notifyNew: true, forcePersist: false);
  }

  /// Rời một thử thách đang tham gia (nhận `progress.id` hoặc `challenge.id`).
  Future<void> leaveChallenge(String progressOrChallengeId) async {
    if (isClosed) return;
    final uid = _uid;
    if (uid.isEmpty) return;

    if (_loadedUid != uid || !state.hasLoaded) {
      await load(notifyNew: false);
    }

    var modified = false;
    final nextList = _storedChallenges.map((c) {
      if (c.isActive &&
          (c.id == progressOrChallengeId ||
              c.challengeId == progressOrChallengeId)) {
        modified = true;
        return c.copyWith(status: ChallengeStatus.abandoned);
      }
      return c;
    }).toList();

    if (!modified) return;
    _storedChallenges = nextList;
    await _service.saveChallenges(uid, _storedChallenges);
    await _evaluateAndEmit(uid, notifyNew: false);
  }

  /// Xác nhận đã hiển thị thông báo mở khóa huy chương / hoàn thành thử thách mới.
  void consumeNewlyUnlocked() {
    if (isClosed || !state.hasPendingNotifications) return;
    emit(
      state.copyWith(
        newlyUnlockedAchievements: const [],
        newlyCompletedChallenges: const [],
      ),
    );
  }

  /// Xuất snapshot JSON `{version: 1, challenges: [...], achievements: {...}}` cho tài khoản hiện tại.
  Map<String, dynamic> exportSnapshot() {
    final uid = _uid;
    if (uid.isEmpty) {
      return const {
        'version': GamificationService.schemaVersion,
        'challenges': <dynamic>[],
        'achievements': <String, dynamic>{},
      };
    }
    return _service.exportSnapshot(uid);
  }

  /// Nhập snapshot JSON từ T5 và tải lại trạng thái mà không phát thông báo lặp.
  Future<bool> importSnapshot(
    Map<String, dynamic> data, {
    bool replace = false,
  }) async {
    final uid = _uid;
    if (uid.isEmpty) return false;
    final ok = await _service.importSnapshot(uid, data, replace: replace);
    if (ok && !isClosed) {
      await load(notifyNew: false);
    }
    return ok;
  }

  Future<void> _scanBoxes(String uid) async {
    _cachedActivities = _activitiesBox.values
        .where((a) => a.userId == uid)
        .toList();
    _cachedMeals = _mealsBox.values
        .where((m) => m.userId == uid && !m.isDeleted)
        .toList();
    if (_records != null) {
      _cachedRecords = await _records.getRecords();
    } else if (_recordsBox != null) {
      _cachedRecords = _recordsBox.values
          .where((r) => r.userId == uid && !r.isDeleted)
          .toList();
    }
  }

  Future<void> _evaluateAndEmit(
    String uid, {
    required bool notifyNew,
    bool forcePersist = false,
  }) async {
    final snapshot = GamificationSnapshot(
      now: _clock(),
      today: _liveToday,
      activities: _cachedActivities,
      meals: _cachedMeals,
      records: _cachedRecords,
      goalSteps: _prefs.goalSteps,
      goalActiveMinutes: _prefs.goalActiveMinutes,
    );

    final eval = GamificationEngine.evaluate(
      snapshot: snapshot,
      challenges: _storedChallenges,
      unlocks: _storedUnlocks,
    );

    _storedChallenges = eval.challenges;
    _storedUnlocks = eval.unlocks;

    if (eval.changed || forcePersist) {
      await _service.saveChallenges(uid, _storedChallenges);
      await _service.saveAchievements(uid, _storedUnlocks);
    }

    if (isClosed) return;

    final pendingAchievements = notifyNew
        ? _mergePendingAchievements(
            state.newlyUnlockedAchievements,
            eval.newlyUnlocked,
          )
        : state.newlyUnlockedAchievements;
    final pendingChallenges = notifyNew
        ? _mergePendingChallenges(
            state.newlyCompletedChallenges,
            eval.newlyCompleted,
          )
        : state.newlyCompletedChallenges;

    emit(
      GamificationState(
        isLoading: false,
        hasLoaded: true,
        catalogChallenges: eval.catalogViews,
        completedHistory: eval.completedHistoryViews,
        achievements: eval.achievementViews,
        stats: eval.stats,
        newlyUnlockedAchievements: pendingAchievements,
        newlyCompletedChallenges: pendingChallenges,
      ),
    );
  }

  List<Achievement> _mergePendingAchievements(
    List<Achievement> current,
    List<Achievement> added,
  ) {
    if (added.isEmpty) return current;
    final ids = {for (final a in current) a.id};
    return [
      ...current,
      for (final a in added)
        if (ids.add(a.id)) a,
    ];
  }

  List<ChallengeProgress> _mergePendingChallenges(
    List<ChallengeProgress> current,
    List<ChallengeProgress> added,
  ) {
    if (added.isEmpty) return current;
    final ids = {for (final c in current) c.id};
    return [
      ...current,
      for (final c in added)
        if (ids.add(c.id)) c,
    ];
  }

  void _resetMemory() {
    _loadedUid = null;
    _storedChallenges = const [];
    _storedUnlocks = const {};
    _cachedActivities = const [];
    _cachedMeals = const [];
    _cachedRecords = const [];
    _liveToday = null;
  }

  void _completeWaiters() {
    if (_recomputeWaiters.isEmpty) return;
    final copy = List<Completer<void>>.from(_recomputeWaiters);
    _recomputeWaiters.clear();
    for (final c in copy) {
      if (!c.isCompleted) c.complete();
    }
  }

  @override
  Future<void> close() {
    _liveTimer?.cancel();
    _recomputeTimer?.cancel();
    _completeWaiters();
    return super.close();
  }
}
