import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:provider/provider.dart';

import '../../../app/app_dependencies.dart';
import '../../../app/app_shell.dart';
import '../../../app/theme/app_theme.dart';
import '../../../core/utils/date_utils.dart';
import '../../../core/utils/units_utils.dart';
import '../../../core/utils/user_prefs.dart';
import '../../../shared/widgets/common_widgets.dart';
import '../../../shared/widgets/fade_slide_in.dart';
import '../../../shared/widgets/gps_status_chip.dart';
import '../../../shared/widgets/metric_card.dart';
import '../../../shared/widgets/smooth_page_route.dart';
import '../../../shared/widgets/step_progress_circle.dart';
import '../../activity/domain/activity_cubit.dart';
import '../../activity/presentation/activity_screen.dart';
import '../../activity/tracking/activity_metrics.dart';
import '../../activity/tracking/step_tracking_provider.dart';
import '../../alerts/data/alert.dart';
import '../../alerts/domain/alert_cubit.dart';
import '../../gamification/gamification.dart';
import '../../nutrition/nutrition.dart';
import '../../recommendations/domain/recommendation_cubit.dart';
import '../../recommendations/presentation/recommendations_screen.dart';
import '../../scan/presentation/scan_device_screen.dart';
import '../data/health_record.dart';
import '../domain/record_cubit.dart';
import 'add_record_screen.dart';

class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key});

  Future<void> _onRefresh(BuildContext context) async {
    final deps = context.read<AppDependencies>();
    final records = context.read<RecordCubit>();
    final activity = context.read<ActivityCubit>();
    final alerts = context.read<AlertCubit>();
    final recs = context.read<RecommendationCubit>();
    final tracking = context.read<StepTrackingProvider>();
    final gamification = context.read<GamificationCubit>();

    await deps.sync.syncAll();
    await Future.wait([
      records.refresh(),
      activity.loadToday(),
      alerts.refresh(),
      recs.refresh(),
      tracking.reloadFromStore(),
      gamification.recompute(),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final deps = context.read<AppDependencies>();
    final prefs = deps.prefs;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: ValueListenableBuilder(
          valueListenable: prefs.listenable,
          builder: (context, box, child) {
            return StreamBuilder<List<HealthRecord>>(
              stream: deps.records.watchRecords(),
              builder: (context, snapshot) {
                final records = snapshot.data ?? const <HealthRecord>[];
                final latest = <HealthMetricType, HealthRecord>{};
                for (final r in records) {
                  latest.putIfAbsent(r.type, () => r);
                }
                return RefreshIndicator(
                  color: const Color(0xFF00C853),
                  onRefresh: () => _onRefresh(context),
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 36),
                    children: [
                      // 1. Header thương hiệu riêng
                      const FadeSlideIn(index: 0, child: _DashboardHeader()),

                      // 2. Thẻ "Hôm nay" (3 dòng chỉ số realtime + GPS chip + vòng hoạt động hình trái tim)
                      if (prefs.isSectionEnabled('today'))
                        FadeSlideIn(
                          index: 1,
                          child: _StepSection(
                            prefs: prefs,
                            goalSteps: prefs.goalSteps,
                            goalMinutes: prefs.goalActiveMinutes,
                            goalCaloriesBurned: prefs.goalCaloriesBurned,
                          ),
                        ),

                      // 3. Hàng 4 nút nhanh (Đi bộ, Ăn uống, Quét thiết bị, Thêm)
                      if (prefs.isSectionEnabled('quickActions'))
                        const FadeSlideIn(index: 2, child: _QuickActionsRow()),

                      // 4. Dải 2 thẻ truy cập nhanh Thử thách & Huy chương
                      if (prefs.isSectionEnabled('gamification'))
                        const FadeSlideIn(
                          index: 3,
                          child: GamificationShortcutRow(),
                        ),

                      // 5. Thẻ Ăn uống (Calo ăn vào hôm nay + nút Ghi)
                      if (prefs.isSectionEnabled('meals'))
                        FadeSlideIn(
                          index: 4,
                          child: _MealSummaryCard(
                            calorieTarget: prefs.goalCaloriesIntake,
                          ),
                        ),

                      // 6. Thẻ Gợi ý bữa ăn thông minh (Sáng/Trưa/Tối/Phụ + ghi 1 chạm)
                      if (prefs.isSectionEnabled('mealSuggestions'))
                        FadeSlideIn(
                          index: 5,
                          child: MealSuggestionCompactCard(
                            onSeeAllTap: () => AppShell.switchTab(context, 2),
                          ),
                        ),

                      // 5. 5 thẻ chỉ số sức khỏe (Huyết áp, Nhịp tim, Đường huyết, Nhiệt độ, Cân nặng)
                      if (prefs.isSectionEnabled('metrics')) ...[
                        SectionTitle(
                          'Chỉ số sức khỏe',
                          actionText: 'Lịch sử',
                          onActionTap: () => AppShell.switchTab(context, 1),
                        ),
                        ...HealthMetricType.values.map(
                          (t) => FadeSlideIn(
                            index: 4 + t.index,
                            child: _LatestMetric(
                              type: t,
                              record: latest[t],
                              prefs: prefs,
                              heightCm: deps.recommendations.heightCm,
                            ),
                          ),
                        ),
                      ],

                      // 6. Cảnh báo gần đây (chỉ hiện khi có cảnh báo chưa đọc)
                      if (prefs.isSectionEnabled('alerts'))
                        const FadeSlideIn(index: 8, child: _AlertsSection()),

                      // 7. Đề xuất sức khỏe thông minh
                      if (prefs.isSectionEnabled('recommendations')) ...[
                        SectionTitle(
                          'Đề xuất sức khỏe',
                          actionText: 'Xem thêm',
                          onActionTap: () => Navigator.of(context).push(
                            buildSmoothRoute<void>(
                              const RecommendationsScreen(),
                            ),
                          ),
                        ),
                        const FadeSlideIn(
                          index: 9,
                          child: _RecommendationCard(),
                        ),
                      ],
                    ],
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}

class _DashboardHeader extends StatefulWidget {
  const _DashboardHeader();

  @override
  State<_DashboardHeader> createState() => _DashboardHeaderState();
}

class _DashboardHeaderState extends State<_DashboardHeader> {
  bool _starred = false;

  @override
  Widget build(BuildContext context) {
    final primaryText = AppTheme.primaryTextColor(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: AppTheme.primaryColor.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Center(
              child: FaIcon(
                FontAwesomeIcons.heartPulse,
                color: AppTheme.primaryColor,
                size: 19,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Sức Khỏe Tại Nhà',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                color: primaryText,
                letterSpacing: -0.4,
              ),
            ),
          ),
          IconButton(
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            tooltip: 'Mục yêu thích',
            icon: Icon(
              _starred ? Icons.star_rounded : Icons.star_border_rounded,
              color: _starred ? const Color(0xFFFFB300) : primaryText,
              size: 26,
            ),
            onPressed: () {
              setState(() => _starred = !_starred);
              ScaffoldMessenger.of(context)
                ..hideCurrentSnackBar()
                ..showSnackBar(
                  SnackBar(
                    duration: const Duration(seconds: 2),
                    content: Text(
                      _starred
                          ? 'Đã đánh dấu bảng tổng quan yêu thích'
                          : 'Đã bỏ đánh dấu yêu thích',
                    ),
                  ),
                );
            },
          ),
          PopupMenuButton<String>(
            tooltip: 'Tùy chọn',
            icon: Icon(
              Icons.more_vert_rounded,
              color: primaryText,
              size: 26,
            ),
            onSelected: (value) {
              if (value == 'settings') {
                AppShell.switchTab(context, 4);
              } else if (value == 'scan') {
                Navigator.of(
                  context,
                ).push(buildSmoothRoute<void>(const ScanDeviceScreen()));
              } else if (value == 'record') {
                Navigator.of(
                  context,
                ).push(buildSmoothRoute<void>(const AddRecordScreen()));
              }
            },
            itemBuilder: (context) => const [
              PopupMenuItem(
                value: 'record',
                child: Text('Ghi chỉ số sức khỏe'),
              ),
              PopupMenuItem(
                value: 'scan',
                child: Text('Quét thiết bị đo'),
              ),
              PopupMenuItem(
                value: 'settings',
                child: Text('Mở Cài đặt'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StepSection extends StatelessWidget {
  const _StepSection({
    required this.prefs,
    required this.goalSteps,
    required this.goalMinutes,
    required this.goalCaloriesBurned,
  });

  final UserPrefs prefs;
  final int goalSteps;
  final int goalMinutes;
  final int goalCaloriesBurned;

  @override
  Widget build(BuildContext context) {
    return Selector<StepTrackingProvider, _LiveTodayData>(
      selector: (_, p) => _LiveTodayData(
        steps: p.steps,
        distanceKm: p.distanceKm,
        caloriesKcal: p.caloriesKcal,
        activeMinutes: p.activeMinutes,
        strideM: p.strideM,
        walkingStatus: p.walkingStatus,
        sensorStatus: p.sensorStatus,
        gpsStatus: p.gpsStatus,
        gpsEnabled: p.gpsEnabled,
        inVehicle: p.inVehicle,
        isStarted: p.isStarted,
      ),
      builder: (context, live, _) {
        return BlocBuilder<ActivityCubit, ActivityState>(
          builder: (context, state) {
            final isLoading = state is! ActivityLoaded && !live.isStarted;
            final caloriesEaten = state is ActivityLoaded
                ? state.todayActivity.caloriesEaten
                : 0.0;
            if (isLoading) {
              return StepProgressCircle(
                steps: 0,
                goal: goalSteps,
                minutesGoal: goalMinutes,
                caloriesGoal: goalCaloriesBurned.toDouble(),
                caloriesBurned: 0,
                caloriesEaten: 0,
                isLoading: true,
                onTap: () => AppShell.switchTab(context, 2),
              );
            }
            final effectiveDistanceKm = live.distanceKm > 0
                ? live.distanceKm
                : ActivityMetrics.distanceKmFromSteps(live.steps, live.strideM);
            final effectiveMinutes = live.activeMinutes > 0
                ? live.activeMinutes
                : ActivityMetrics.fallbackActiveMinutes(live.steps);
            final distanceText = UnitsUtils.formatDistanceKm(
              effectiveDistanceKm,
              prefs,
            );
            return StepProgressCircle(
              steps: live.steps,
              goal: goalSteps,
              minutesGoal: goalMinutes,
              caloriesGoal: goalCaloriesBurned.toDouble(),
              caloriesBurned: live.caloriesKcal,
              caloriesEaten: caloriesEaten,
              activeMinutes: effectiveMinutes,
              distanceText: distanceText,
              walkingStatus: live.walkingStatus,
              sensorStatus: live.sensorStatus,
              gpsStatus: live.gpsStatus,
              gpsEnabled: live.gpsEnabled,
              inVehicle: live.inVehicle,
              onToggleGps: () => handleGpsChipTap(
                context,
                context.read<StepTrackingProvider>(),
              ),
              onTap: () => AppShell.switchTab(context, 2),
            );
          },
        );
      },
    );
  }
}

class _LiveTodayData {
  const _LiveTodayData({
    required this.steps,
    required this.distanceKm,
    required this.caloriesKcal,
    required this.activeMinutes,
    required this.strideM,
    required this.walkingStatus,
    required this.sensorStatus,
    required this.gpsStatus,
    required this.gpsEnabled,
    required this.inVehicle,
    required this.isStarted,
  });

  final int steps;
  final double distanceKm;
  final double caloriesKcal;
  final int activeMinutes;
  final double strideM;
  final WalkingStatus walkingStatus;
  final StepSensorStatus sensorStatus;
  final GpsStatus gpsStatus;
  final bool gpsEnabled;
  final bool inVehicle;
  final bool isStarted;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is _LiveTodayData &&
          steps == other.steps &&
          (distanceKm - other.distanceKm).abs() < 0.001 &&
          (caloriesKcal - other.caloriesKcal).abs() < 0.1 &&
          activeMinutes == other.activeMinutes &&
          (strideM - other.strideM).abs() < 0.001 &&
          walkingStatus == other.walkingStatus &&
          sensorStatus == other.sensorStatus &&
          gpsStatus == other.gpsStatus &&
          gpsEnabled == other.gpsEnabled &&
          inVehicle == other.inVehicle &&
          isStarted == other.isStarted;

  @override
  int get hashCode => Object.hash(
    steps,
    distanceKm.toStringAsFixed(3),
    caloriesKcal.toStringAsFixed(1),
    activeMinutes,
    strideM.toStringAsFixed(3),
    walkingStatus,
    sensorStatus,
    gpsStatus,
    gpsEnabled,
    inVehicle,
    isStarted,
  );
}

class _QuickActionsRow extends StatelessWidget {
  const _QuickActionsRow();

  void _showMoreActionsSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: AppTheme.cardBg(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) {
        final primaryText = AppTheme.primaryTextColor(ctx);
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 8,
                  ),
                  child: Text(
                    'Thao tác nhanh',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      color: primaryText,
                    ),
                  ),
                ),
                _SheetActionTile(
                  icon: Icons.edit_note_rounded,
                  color: const Color(0xFF00C853),
                  title: 'Ghi chỉ số',
                  subtitle:
                      'Nhập huyết áp, nhịp tim, đường huyết, nhiệt độ, cân nặng',
                  onTap: () {
                    Navigator.pop(ctx);
                    Navigator.of(
                      context,
                    ).push(buildSmoothRoute<void>(const AddRecordScreen()));
                  },
                ),
                _SheetActionTile(
                  faIcon: FontAwesomeIcons.camera,
                  color: const Color(0xFF2979FF),
                  title: 'Quét thiết bị',
                  subtitle: 'Chụp ảnh màn hình máy đo để nhận diện số tự động',
                  onTap: () {
                    Navigator.pop(ctx);
                    Navigator.of(
                      context,
                    ).push(buildSmoothRoute<void>(const ScanDeviceScreen()));
                  },
                ),
                _SheetActionTile(
                  faIcon: FontAwesomeIcons.utensils,
                  color: const Color(0xFFFB8C00),
                  title: 'Ghi bữa ăn',
                  subtitle: 'Lưu món ăn và tính calo nạp vào hôm nay',
                  onTap: () {
                    Navigator.pop(ctx);
                    showAddMealSheet(context);
                  },
                ),
                _SheetActionTile(
                  faIcon: FontAwesomeIcons.bowlFood,
                  color: const Color(0xFFFF7043),
                  title: 'Gợi ý món ăn',
                  subtitle:
                      'Thực đơn món Việt theo calo còn lại và tình trạng sức khỏe',
                  onTap: () {
                    Navigator.pop(ctx);
                    showFoodSuggestionSheet(context);
                  },
                ),
                _SheetActionTile(
                  faIcon: FontAwesomeIcons.flagCheckered,
                  color: const Color(0xFF2979FF),
                  title: 'Thử thách',
                  subtitle: 'Tham gia thử thách ngày, tuần và tháng để rèn thói quen',
                  onTap: () {
                    Navigator.pop(ctx);
                    Navigator.of(
                      context,
                    ).push(buildSmoothRoute<void>(const ChallengesScreen()));
                  },
                ),
                _SheetActionTile(
                  faIcon: FontAwesomeIcons.medal,
                  color: const Color(0xFFFFB300),
                  title: 'Huy chương',
                  subtitle: 'Xem tủ thành tựu và tiến độ mở khóa huy chương',
                  onTap: () {
                    Navigator.pop(ctx);
                    Navigator.of(
                      context,
                    ).push(buildSmoothRoute<void>(const AchievementsScreen()));
                  },
                ),
                _SheetActionTile(
                  faIcon: FontAwesomeIcons.chartLine,
                  color: const Color(0xFF7B1FA2),
                  title: 'Xem lịch sử',
                  subtitle: 'Tra cứu và xem biểu đồ biến thiên các chỉ số',
                  onTap: () {
                    Navigator.pop(ctx);
                    AppShell.switchTab(context, 1);
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
      decoration: BoxDecoration(
        color: AppTheme.cardBg(context),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: AppTheme.cardBorderColor(context),
          width: 1.2,
        ),
        boxShadow: isDark
            ? const []
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.02),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ],
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          _QuickActionButton(
            faIcon: FontAwesomeIcons.personWalking,
            label: 'Đi bộ',
            color: const Color(0xFF00C853),
            onTap: () => AppShell.switchTab(context, 2),
          ),
          _QuickActionButton(
            faIcon: FontAwesomeIcons.utensils,
            label: 'Ăn uống',
            color: const Color(0xFFFB8C00),
            onTap: () => showAddMealSheet(context),
          ),
          _QuickActionButton(
            faIcon: FontAwesomeIcons.camera,
            label: 'Quét thiết bị',
            color: const Color(0xFF2979FF),
            onTap: () => Navigator.of(
              context,
            ).push(buildSmoothRoute<void>(const ScanDeviceScreen())),
          ),
          _QuickActionButton(
            icon: Icons.more_horiz_rounded,
            label: 'Thêm',
            color: AppTheme.secondaryTextColor(context),
            onTap: () => _showMoreActionsSheet(context),
          ),
        ],
      ),
    );
  }
}

class _QuickActionButton extends StatelessWidget {
  const _QuickActionButton({
    this.icon,
    this.faIcon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  final IconData? icon;
  final FaIconData? faIcon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final primaryText = AppTheme.primaryTextColor(context);
    final isDark = AppTheme.isDark(context);
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: isDark ? 0.20 : 0.13),
                  shape: BoxShape.circle,
                ),
                child: Center(
                  child: faIcon != null
                      ? FaIcon(faIcon!, color: color, size: 22)
                      : Icon(icon, color: color, size: 28),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                label,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: primaryText,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SheetActionTile extends StatelessWidget {
  const _SheetActionTile({
    this.icon,
    this.faIcon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData? icon;
  final FaIconData? faIcon;
  final Color color;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final primaryText = AppTheme.primaryTextColor(context);
    final secondaryText = AppTheme.secondaryTextColor(context);
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      leading: Container(
        width: 48,
        height: 48,
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.16),
          shape: BoxShape.circle,
        ),
        child: Center(
          child: faIcon != null
              ? FaIcon(faIcon!, color: color, size: 20)
              : Icon(icon, color: color, size: 26),
        ),
      ),
      title: Text(
        title,
        style: TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w700,
          color: primaryText,
        ),
      ),
      subtitle: Text(
        subtitle,
        style: TextStyle(fontSize: 14, color: secondaryText),
      ),
      trailing: Icon(
        Icons.chevron_right_rounded,
        color: secondaryText,
      ),
      onTap: onTap,
    );
  }
}

class _MealSummaryCard extends StatelessWidget {
  const _MealSummaryCard({this.calorieTarget = 1730});

  final int calorieTarget;

  String _formatThousands(int value) {
    final s = value.toString();
    final buf = StringBuffer();
    for (int i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) {
        buf.write('.');
      }
      buf.write(s[i]);
    }
    return buf.toString();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final primaryText = AppTheme.primaryTextColor(context);
    final secondaryText = AppTheme.secondaryTextColor(context);
    final subtleBg = AppTheme.subtleSurfaceColor(context);
    final safeTarget = calorieTarget > 0 ? calorieTarget : 1730;
    final formattedTarget = _formatThousands(safeTarget);
    const accent = Color(0xFFFB8C00);

    return BlocBuilder<ActivityCubit, ActivityState>(
      builder: (context, state) {
        final eaten = state is ActivityLoaded
            ? state.todayActivity.caloriesEaten.round()
            : 0;
        final remaining = (safeTarget - eaten).clamp(0, safeTarget);

        return Container(
          margin: const EdgeInsets.symmetric(vertical: 6),
          decoration: BoxDecoration(
            color: AppTheme.cardBg(context),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: AppTheme.cardBorderColor(context),
              width: 1.2,
            ),
            boxShadow: isDark
                ? const []
                : [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.02),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    ),
                  ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            children: [
              Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(24),
                  onTap: () => AppShell.switchTab(context, 2),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 16,
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 52,
                          height: 52,
                          decoration: BoxDecoration(
                            color: accent.withValues(
                              alpha: isDark ? 0.20 : 0.14,
                            ),
                            shape: BoxShape.circle,
                          ),
                          child: const Center(
                            child: FaIcon(
                              FontAwesomeIcons.utensils,
                              color: accent,
                              size: 22,
                            ),
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Ăn uống',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                  color: secondaryText,
                                ),
                              ),
                              const SizedBox(height: 4),
                              TweenAnimationBuilder<double>(
                                key: ValueKey<int>(eaten * 31 + safeTarget),
                                tween: Tween<double>(
                                  begin: 0,
                                  end: eaten.toDouble(),
                                ),
                                duration: const Duration(milliseconds: 700),
                                curve: Curves.easeOutCubic,
                                builder: (context, v, _) => Text(
                                  'Calo ăn vào hôm nay: ${v.round()} / $formattedTarget kcal',
                                  style: TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w800,
                                    color: primaryText,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 6),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(6),
                                child: LinearProgressIndicator(
                                  value: (eaten / safeTarget).clamp(0.0, 1.0),
                                  minHeight: 6,
                                  backgroundColor: subtleBg,
                                  color: accent,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Còn lại ${_formatThousands(remaining)} kcal trong mục tiêu ngày',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: secondaryText,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        Material(
                          color: subtleBg,
                          borderRadius: BorderRadius.circular(20),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(20),
                            onTap: () => showAddMealSheet(context),
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(
                                minWidth: 64,
                                minHeight: 48,
                              ),
                              child: Center(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 10,
                                  ),
                                  child: Text(
                                    'Ghi',
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w700,
                                      color: primaryText,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const Positioned(
                left: 0,
                top: 0,
                bottom: 0,
                width: 6,
                child: ColoredBox(color: accent),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _LatestMetric extends StatelessWidget {
  const _LatestMetric({
    required this.type,
    required this.record,
    required this.prefs,
    required this.heightCm,
  });

  final HealthMetricType type;
  final HealthRecord? record;
  final UserPrefs prefs;
  final double? heightCm;

  void _openAddRecord(BuildContext context) {
    Navigator.of(
      context,
    ).push(buildSmoothRoute<void>(AddRecordScreen(initialType: type)));
  }

  @override
  Widget build(BuildContext context) {
    final alertState = context.watch<AlertCubit>().state;
    var alertStatus = MetricAlertStatus.none;
    if (record != null && alertState is AlertLoaded) {
      final matches = alertState.alerts.where(
        (a) => a.recordId == record!.id && !a.isRead,
      );
      if (matches.any((a) => !a.isEarlyWarning)) {
        alertStatus = MetricAlertStatus.critical;
      } else {
        final early = matches.firstOrNull;
        if (early != null) {
          alertStatus = early.level == 'low'
              ? MetricAlertStatus.earlyLow
              : MetricAlertStatus.earlyHigh;
        }
      }
    }

    final customValue = record != null
        ? UnitsUtils.metricValueString(record!, prefs)
        : null;
    final customUnit = UnitsUtils.metricUnitLabel(type, prefs);
    final subtitle = type == HealthMetricType.weight && record != null
        ? UnitsUtils.formatBmiSummary(
            weightKg: record?.value,
            heightCm: heightCm,
          )
        : null;

    return MetricCard(
      type: type,
      latestRecord: record,
      alertStatus: alertStatus,
      customValueText: customValue,
      customUnitText: customUnit,
      subtitleText: subtitle,
      onTap: () => _openAddRecord(context),
      onRecordTap: () => _openAddRecord(context),
    );
  }
}

class _AlertsSection extends StatelessWidget {
  const _AlertsSection();

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<AlertCubit, AlertState>(
      builder: (context, state) {
        if (state is! AlertLoaded || state.alerts.isEmpty) {
          return const SizedBox.shrink();
        }
        final unreadAlerts = state.alerts
            .where((a) => !a.isRead)
            .take(3)
            .toList();
        if (unreadAlerts.isEmpty) return const SizedBox.shrink();

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionTitle(
              'Cảnh báo cần chú ý',
              actionText: 'Xem tất cả',
              onActionTap: () => AppShell.switchTab(context, 3),
            ),
            ...unreadAlerts.map((a) => _alertTile(context, a)),
          ],
        );
      },
    );
  }

  Widget _alertTile(BuildContext context, Alert a) {
    final isDark = AppTheme.isDark(context);
    final isEarly = a.isEarlyWarning;
    final bg = isEarly
        ? (isDark ? const Color(0xFF332914) : const Color(0xFFFFF8E1))
        : (isDark ? const Color(0xFF3B1A1D) : const Color(0xFFFFF0F0));
    final border = isEarly
        ? (isDark ? const Color(0xFF6B531B) : const Color(0xFFFFE082))
        : (isDark ? const Color(0xFF6E2A30) : const Color(0xFFFFCDD2));
    final iconBg = isEarly ? const Color(0xFFF59E0B) : const Color(0xFFFF5252);
    final titleColor = isEarly
        ? (isDark ? const Color(0xFFFFD54F) : const Color(0xFFB45309))
        : (isDark ? const Color(0xFFFF8A80) : const Color(0xFFD32F2F));
    final secondaryText = AppTheme.secondaryTextColor(context);

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: border, width: 1.2),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () => AppShell.switchTab(context, 3),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: iconBg,
                    shape: BoxShape.circle,
                  ),
                  child: const Center(
                    child: FaIcon(
                      FontAwesomeIcons.triangleExclamation,
                      color: Colors.white,
                      size: 18,
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        a.message,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: titleColor,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        dateTimeFormat.format(a.createdAt),
                        style: TextStyle(
                          fontSize: 13,
                          color: secondaryText,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  color: titleColor,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RecommendationCard extends StatelessWidget {
  const _RecommendationCard();

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final primaryText = AppTheme.primaryTextColor(context);
    final secondaryText = AppTheme.secondaryTextColor(context);

    return BlocBuilder<RecommendationCubit, RecommendationState>(
      builder: (context, state) {
        final list = state is RecommendationLoaded
            ? state.recommendations
            : const [];
        if (list.isEmpty) {
          return Container(
            margin: const EdgeInsets.symmetric(vertical: 6),
            decoration: BoxDecoration(
              color: AppTheme.cardBg(context),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(
                color: AppTheme.cardBorderColor(context),
                width: 1.2,
              ),
            ),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(24),
                onTap: () => Navigator.of(
                  context,
                ).push(buildSmoothRoute<void>(const RecommendationsScreen())),
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: AppTheme.primaryColor.withValues(alpha: 0.14),
                          shape: BoxShape.circle,
                        ),
                        child: const Center(
                          child: FaIcon(
                            FontAwesomeIcons.lightbulb,
                            color: AppTheme.primaryColor,
                            size: 20,
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Text(
                          'Hãy ghi số đo sức khỏe để AI đưa ra đề xuất dinh dưỡng và tập luyện.',
                          style: TextStyle(
                            fontSize: 16,
                            color: secondaryText,
                          ),
                        ),
                      ),
                      Icon(
                        Icons.chevron_right_rounded,
                        color: secondaryText,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }
        final r = list.first;
        return Container(
          margin: const EdgeInsets.symmetric(vertical: 6),
          decoration: BoxDecoration(
            color: AppTheme.cardBg(context),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: AppTheme.cardBorderColor(context),
              width: 1.2,
            ),
            boxShadow: isDark
                ? const []
                : [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.02),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    ),
                  ],
          ),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(24),
              onTap: () => Navigator.of(
                context,
              ).push(buildSmoothRoute<void>(const RecommendationsScreen())),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: const Color(
                              0xFFFF9800,
                            ).withValues(alpha: isDark ? 0.22 : 0.15),
                            shape: BoxShape.circle,
                          ),
                          child: const Center(
                            child: FaIcon(
                              FontAwesomeIcons.lightbulb,
                              color: Color(0xFFFF9800),
                              size: 18,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            r.title,
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                              color: primaryText,
                            ),
                          ),
                        ),
                        Icon(
                          Icons.chevron_right_rounded,
                          color: secondaryText,
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      r.message,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16,
                        color: secondaryText,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
