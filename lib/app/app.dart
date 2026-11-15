import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../features/activity/domain/activity_cubit.dart';
import '../features/alerts/domain/alert_cubit.dart';
import '../features/auth/domain/auth_cubit.dart';
import '../features/auth/presentation/auth_gate.dart';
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
  StreamSubscription<dynamic>? _authSub;
  StreamSubscription<dynamic>? _authStateSub;
  StreamSubscription<String>? _remoteSub;
  Timer? _refreshDebounce;
  final Set<String> _pendingCollections = {};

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

    _records.onDataChanged = () async {
      await _alerts.refresh();
      await _recs.refresh();
      unawaited(d.sync.syncAll());
    };
    _activity.onDataChanged = () async {
      await _recs.refresh();
      unawaited(d.sync.syncAll());
    };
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
      await _recs.refresh();
    });
  }

  @override
  void dispose() {
    _refreshDebounce?.cancel();
    _remoteSub?.cancel();
    _authSub?.cancel();
    _authStateSub?.cancel();
    widget.deps.sync.stopRealtime();
    _theme.close();
    _auth.close();
    _records.close();
    _alerts.close();
    _activity.close();
    _recs.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepositoryProvider<AppDependencies>.value(
      value: widget.deps,
      child: MultiBlocProvider(
        providers: [
          BlocProvider<ThemeCubit>.value(value: _theme),
          BlocProvider<AuthCubit>.value(value: _auth),
          BlocProvider<RecordCubit>.value(value: _records),
          BlocProvider<AlertCubit>.value(value: _alerts),
          BlocProvider<ActivityCubit>.value(value: _activity),
          BlocProvider<RecommendationCubit>.value(value: _recs),
        ],
        child: BlocBuilder<ThemeCubit, ThemeMode>(
          builder: (context, themeMode) {
            return MaterialApp(
              title: 'Sức Khỏe Tại Nhà',
              debugShowCheckedModeBanner: false,
              theme: AppTheme.lightTheme,
              darkTheme: AppTheme.darkTheme,
              themeMode: themeMode,
              home: const AuthGate(),
            );
          },
        ),
      ),
    );
  }
}
