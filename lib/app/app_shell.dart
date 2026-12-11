import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../features/activity/domain/activity_cubit.dart';
import '../features/activity/presentation/activity_screen.dart';
import '../features/activity/tracking/step_tracking_provider.dart';
import '../features/alerts/domain/alert_cubit.dart';
import '../features/alerts/presentation/alerts_screen.dart';
import '../features/gamification/gamification.dart';
import '../features/nutrition/presentation/ai_chat_floating_bubble.dart';
import '../features/recommendations/domain/recommendation_cubit.dart';
import '../features/records/domain/record_cubit.dart';
import '../features/records/presentation/dashboard_screen.dart';
import '../features/records/presentation/history_screen.dart';
import '../features/settings/presentation/settings_screen.dart';
import '../shared/widgets/update_available_dialog.dart';
import 'app_dependencies.dart';
import 'theme/app_theme.dart';

class AppShell extends StatefulWidget {
  const AppShell({super.key});

  /// Chuyển tab từ bất kỳ widget con nào trong cây của [AppShell].
  static void switchTab(BuildContext context, int index) {
    final state =
        context.findAncestorStateOfType<_AppShellState>() ??
        _AppShellState._active;
    state?.setTab(index);
  }

  /// Đóng mọi màn hình phụ đang chồng lên và chuyển thẳng về Trang chủ (tab Tổng quan).
  static void goHome(BuildContext context) {
    Navigator.of(context).popUntil((route) => route.isFirst);
    switchTab(context, 0);
  }

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  static _AppShellState? _active;
  int _index = 0;

  void setTab(int index) {
    if (index < 0 || index >= _titles.length) return;
    if (_index != index && mounted) {
      setState(() => _index = index);
    }
  }

  @override
  void initState() {
    super.initState();
    _active = this;
    context.read<RecordCubit>().load();
    context.read<AlertCubit>().load();
    context.read<ActivityCubit>().loadToday();
    context.read<RecommendationCubit>().refresh();
    // Bắt đầu theo dõi bước chân/GPS realtime (idempotent, không crash khi thiếu cảm biến)
    // và nạp thử thách/huy chương của tài khoản đang đăng nhập.
    context.read<StepTrackingProvider>().start();
    context.read<GamificationCubit>().load();
    // Kiểm tra bản mới trên GitHub Releases sau khung hình đầu (không chặn khởi động,
    // tối đa 1 lần / 6 giờ, im lặng khi offline).
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _checkForUpdateSilently(),
    );
  }

  @override
  void dispose() {
    if (_active == this) _active = null;
    super.dispose();
  }

  Future<void> _checkForUpdateSilently() async {
    if (!mounted) return;
    final updates = context.read<AppDependencies>().updates;
    final result = await updates.checkSilentlyIfDue();
    if (result == null || !result.hasUpdate || !mounted) return;
    await showUpdateAvailableDialog(
      context,
      result: result,
      service: updates,
      allowSkip: true,
    );
  }

  static const _titles = [
    'Tổng quan',
    'Lịch sử',
    'Vận động',
    'Cảnh báo',
    'Cài đặt',
  ];

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    return PopScope(
      canPop: _index == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _index != 0) {
          setTab(0);
        }
      },
      child: GamificationUnlockListener(
        child: Scaffold(
          extendBody: true,
          appBar: _index == 0
              ? null
              : AppBar(
                  leading: IconButton(
                    tooltip: 'Về trang chủ',
                    icon: const Icon(
                      Icons.arrow_back_ios_new_rounded,
                      size: 19,
                    ),
                    onPressed: () => setTab(0),
                  ),
                  title: Text(_titles[_index]),
                ),
          body: AiChatFloatingOverlay(
            visible: _index <= 2,
            bottomInset:
                kBottomNavigationBarHeight +
                MediaQuery.paddingOf(context).bottom +
                12,
            child: IndexedStack(
              index: _index,
              children: const [
                DashboardScreen(),
                HistoryScreen(),
                ActivityScreen(),
                AlertsScreen(),
                SettingsScreen(),
              ],
            ),
          ),
          bottomNavigationBar: BlocBuilder<AlertCubit, AlertState>(
            builder: (context, alertState) {
              final unread = alertState is AlertLoaded
                  ? alertState.unreadCount
                  : 0;
              final navBg = (isDark ? AppTheme.darkSurfaceColor : Colors.white)
                  .withValues(alpha: isDark ? 0.84 : 0.88);
              return ClipRect(
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                  child: Container(
                    decoration: BoxDecoration(
                      color: navBg,
                      border: Border(
                        top: BorderSide(
                          color: AppTheme.cardBorderColor(
                            context,
                          ).withValues(alpha: isDark ? 0.7 : 0.85),
                          width: 0.7,
                        ),
                      ),
                    ),
                    child: BottomNavigationBar(
                      currentIndex: _index,
                      onTap: (i) => setState(() => _index = i),
                      backgroundColor: Colors.transparent,
                      selectedItemColor: AppTheme.accentTextColor(context),
                      unselectedItemColor: AppTheme.secondaryTextColor(context),
                      selectedFontSize: 11,
                      unselectedFontSize: 11,
                      elevation: 0,
                      type: BottomNavigationBarType.fixed,
                      items: [
                        const BottomNavigationBarItem(
                          icon: Icon(Icons.home_outlined),
                          activeIcon: Icon(Icons.home_rounded),
                          label: 'Tổng quan',
                        ),
                        const BottomNavigationBarItem(
                          icon: Icon(Icons.show_chart_rounded),
                          activeIcon: Icon(Icons.insights_rounded),
                          label: 'Lịch sử',
                        ),
                        const BottomNavigationBarItem(
                          icon: Icon(Icons.directions_walk_outlined),
                          activeIcon: Icon(Icons.directions_walk_rounded),
                          label: 'Vận động',
                        ),
                        BottomNavigationBarItem(
                          icon: Badge(
                            isLabelVisible: unread > 0,
                            label: Text('$unread'),
                            child: const Icon(Icons.notifications_none_rounded),
                          ),
                          activeIcon: Badge(
                            isLabelVisible: unread > 0,
                            label: Text('$unread'),
                            child: const Icon(Icons.notifications_rounded),
                          ),
                          label: 'Cảnh báo',
                        ),
                        const BottomNavigationBarItem(
                          icon: Icon(Icons.settings_outlined),
                          activeIcon: Icon(Icons.settings_rounded),
                          label: 'Cài đặt',
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
