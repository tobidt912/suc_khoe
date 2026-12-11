import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:provider/provider.dart';

import '../features/activity/domain/activity_cubit.dart';
import '../features/activity/tracking/step_tracking_provider.dart';
import '../features/alerts/domain/alert_cubit.dart';
import '../features/auth/domain/auth_cubit.dart';
import '../features/auth/presentation/auth_gate.dart';
import '../features/gamification/gamification.dart';
import '../features/nutrition/data/ai_food_advisor_service.dart';
import '../features/nutrition/data/food_suggestion_service.dart';
import '../features/recommendations/domain/recommendation_cubit.dart';
import '../features/records/domain/record_cubit.dart';
import 'app_dependencies.dart';
import 'theme/app_theme.dart';
import 'theme/theme_cubit.dart';

class SucKhoeApp extends StatefulWidget {
  const SucKhoeApp({super.key, required this.deps});

  final AppDependencies deps;

  @override
  State<SucKhoeApp> createState() => _SucKhoeAppState();
}

class _SucKhoeAppState extends State<SucKhoeApp> {
  late final ThemeCubit _theme;
  late final AuthCubit _auth;
  late final RecordCubit _records;
  late final AlertCubit _alerts;
  late final ActivityCubit _activity;
  late final RecommendationCubit _recs;
  late final GamificationCubit _gamification;

  /// Chủ DUY NHẤT của cảm biến bước chân + GPS và writer duy nhất của số bước hôm nay.
  /// Được `start()` trong AppShell (sau khi đã đăng nhập).
  late final StepTrackingProvider _stepTracking;

  StreamSubscription<dynamic>? _authSub;
  StreamSubscription<dynamic>? _authStateSub;
  StreamSubscription<String>? _remoteSub;
  Timer? _refreshDebounce;
  final Set<String> _pendingCollections = {};

  /// uid đã nạp vào provider/gamification; dùng để phát hiện đăng xuất / đổi tài khoản.
  String? _trackedUid;

  @override
  void initState() {
    super.initState();
    final d = widget.deps;
    _theme = ThemeCubit(d.prefs);
    _auth = AuthCubit(d.auth)..checkAuth();
    _records = RecordCubit(d.records, d.auth);
    _alerts = AlertCubit(d.alerts);
    _activity = ActivityCubit(d.steps, d.meals);
    _recs = RecommendationCubit(d.recommendations, () => d.auth.currentUserId);
    _gamification = GamificationCubit(
      service: d.gamification,
      activitiesBox: d.activitiesBox,
      mealsBox: d.mealsBox,
      records: d.records,
      prefs: d.prefs,
      userId: () => d.auth.currentUserId,
    );
    _stepTracking = StepTrackingProvider(
      steps: d.steps,
      prefs: d.prefs,
      records: d.records,
      heightCm: () => d.recommendations.heightCm,
    );
    _trackedUid = d.auth.currentUserId;

    // Provider vừa ghi Hive (≤ 1 lần/10 s) -> cập nhật thẻ hôm nay + biểu đồ tuần
    // và tiến độ thử thách/huy chương mà KHÔNG kích hoạt đề xuất/sync mỗi tick.
    _stepTracking.onPersisted = (today) {
      _activity.applyLiveToday(today);
      _gamification.onLiveActivity(today);
    };

    _records.onDataChanged = () async {
      await _alerts.refresh();
      await _recs.refresh();
      unawaited(_gamification.recompute());
      // Cân nặng mới -> calo tiêu hao realtime tính lại theo cân nặng.
      if (_stepTracking.isStarted) {
        unawaited(_stepTracking.reloadFromStore());
      }
      unawaited(d.sync.syncAll());
    };
    _activity.onDataChanged = () async {
      await _recs.refresh();
      unawaited(_gamification.recompute());
      unawaited(d.sync.syncAll());
    };
    // remoteChanges phát cả thay đổi remote (Firestore) lẫn thay đổi local hàng loạt
    // (SyncService.notifyLocalChanges — vd. sau khi nhập dữ liệu).
    _remoteSub = d.sync.remoteChanges.listen(_onRemoteChanged);
    // Đăng nhập -> mở listener realtime; đăng xuất / đổi tài khoản -> hủy và mở lại đúng uid.
    _authSub = d.auth.authStateChanges.listen((_) => _syncRealtimeWithAuth());
    _authStateSub = _auth.stream.listen((_) => _syncRealtimeWithAuth());
    _syncRealtimeWithAuth();
    unawaited(d.sync.syncAll());
  }

  void _syncRealtimeWithAuth() {
    final sync = widget.deps.sync;
    if (sync.canSync) {
      final changed = sync.realtimeUid != widget.deps.auth.currentUserId;
      sync.startRealtime();
      if (changed) unawaited(sync.syncAll());
    } else {
      sync.stopRealtime();
    }
    _onAccountMaybeChanged();
  }

  /// Đăng xuất -> dừng cảm biến; đổi sang tài khoản khác -> nạp lại dữ liệu đúng uid.
  /// (Đăng nhập lại sau khi đăng xuất: AppShell.initState gọi `start()` / `load()`.)
  void _onAccountMaybeChanged() {
    final uid = widget.deps.auth.currentUserId;
    if (uid == _trackedUid) return;
    _trackedUid = uid;
    if (uid == null) {
      unawaited(_stepTracking.stop());
      return;
    }
    if (_stepTracking.isStarted) {
      unawaited(_stepTracking.reloadFromStore(keepHigherLive: false));
    }
    unawaited(_gamification.load(notifyNew: false));
  }

  void _onRemoteChanged(String collection) {
    _pendingCollections.add(collection);
    _refreshDebounce?.cancel();
    _refreshDebounce = Timer(const Duration(milliseconds: 300), () async {
      final cols = Set<String>.from(_pendingCollections);
      _pendingCollections.clear();
      if (cols.contains('health_records')) await _records.refresh();
      if (cols.contains('health_records') ||
          cols.contains('thresholds') ||
          cols.contains('alerts')) {
        await _alerts.refresh();
      }
      if (cols.contains('meals') || cols.contains('activities')) {
        await _activity.refresh();
      }
      // Số bước/quãng đường hôm nay (activities) hoặc chiều cao/giới tính/cân nặng (profile)
      // đổi -> provider đọc lại Hive, tính lại sải chân & calo.
      if (_stepTracking.isStarted &&
          (cols.contains('activities') ||
              cols.contains('profile') ||
              cols.contains('health_records'))) {
        unawaited(_stepTracking.reloadFromStore());
      }
      await _recs.refresh();
      if (cols.contains('gamification')) {
        unawaited(_gamification.load(notifyNew: false));
      } else if (cols.contains('health_records') ||
          cols.contains('meals') ||
          cols.contains('activities') ||
          cols.contains('profile')) {
        unawaited(_gamification.recompute());
      }
    });
  }

  @override
  void dispose() {
    _refreshDebounce?.cancel();
    _remoteSub?.cancel();
    _authSub?.cancel();
    _authStateSub?.cancel();
    widget.deps.sync.stopRealtime();
    // Provider ghi nốt số bước trước khi các cubit đóng.
    _stepTracking.onPersisted = null;
    _stepTracking.dispose();
    _theme.close();
    _auth.close();
    _records.close();
    _alerts.close();
    _activity.close();
    _recs.close();
    _gamification.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        Provider<AppDependencies>.value(value: widget.deps),
        ChangeNotifierProvider<StepTrackingProvider>.value(
          value: _stepTracking,
        ),
        Provider<FoodSuggestionService>.value(
          value: widget.deps.foodSuggestions,
        ),
        // Widget gợi ý món (T3) tra cứu kiểu nullable `FoodSuggestionService?`.
        Provider<FoodSuggestionService?>.value(
          value: widget.deps.foodSuggestions,
        ),
        Provider<AiFoodAdvisorService>.value(
          value: widget.deps.aiFoodAdvisor,
        ),
        Provider<AiFoodAdvisorService?>.value(
          value: widget.deps.aiFoodAdvisor,
        ),
      ],
      child: MultiBlocProvider(
        providers: [
          BlocProvider<ThemeCubit>.value(value: _theme),
          BlocProvider<AuthCubit>.value(value: _auth),
          BlocProvider<RecordCubit>.value(value: _records),
          BlocProvider<AlertCubit>.value(value: _alerts),
          BlocProvider<ActivityCubit>.value(value: _activity),
          BlocProvider<RecommendationCubit>.value(value: _recs),
          BlocProvider<GamificationCubit>.value(value: _gamification),
        ],
        child: BlocBuilder<ThemeCubit, ThemeMode>(
          builder: (context, themeMode) {
            return MaterialApp(
              title: 'Sức Khỏe Tại Nhà',
              debugShowCheckedModeBanner: false,
              theme: AppTheme.lightTheme,
              darkTheme: AppTheme.darkTheme,
              themeMode: themeMode,
              builder: (context, child) => AnnotatedRegion(
                value: AppTheme.systemOverlayStyle(
                  Theme.of(context).brightness,
                ),
                child: child ?? const SizedBox.shrink(),
              ),
              home: const AuthGate(),
            );
          },
        ),
      ),
    );
  }
}
