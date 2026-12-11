import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../../../app/app_dependencies.dart';
import '../../../app/theme/app_theme.dart';
import '../../../app/theme/theme_cubit.dart';
import '../../../core/sync/data_import_models.dart';
import '../../../core/sync/data_management_service.dart';
import '../../../core/update/app_update_service.dart';
import '../../../core/utils/user_prefs.dart';
import '../../../shared/widgets/smooth_page_route.dart';
import '../../../shared/widgets/update_available_dialog.dart';
import '../../activity/tracking/step_tracking_provider.dart';
import '../../auth/data/auth_service.dart';
import '../../auth/domain/auth_cubit.dart';
import '../../gamification/gamification.dart';
import '../../nutrition/data/ai_food_advisor_service.dart';
import 'goals_screen.dart';
import 'import_data_flow.dart';
import 'manage_home_screen.dart';
import 'profile_screen.dart';
import 'thresholds_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _exporting = false;
  bool _importing = false;
  bool _checkingUpdate = false;
  String? _versionLabel;

  @override
  void initState() {
    super.initState();
    _loadVersionLabel();
  }

  Future<void> _loadVersionLabel() async {
    final label = await context
        .read<AppDependencies>()
        .updates
        .getCurrentVersionLabel();
    if (mounted) setState(() => _versionLabel = label);
  }

  /// Kiểm tra thủ công: luôn báo bản mới (kể cả bản từng bị "Bỏ qua").
  Future<void> _checkForUpdate() async {
    if (_checkingUpdate) return;
    setState(() => _checkingUpdate = true);
    final updates = context.read<AppDependencies>().updates;
    final messenger = ScaffoldMessenger.of(context);
    final result = await updates.checkForUpdate(force: true);
    if (!mounted) return;
    setState(() {
      _checkingUpdate = false;
      _versionLabel = result.currentVersion;
    });
    switch (result.status) {
      case AppUpdateStatus.updateAvailable:
        await showUpdateAvailableDialog(
          context,
          result: result,
          service: updates,
        );
      case AppUpdateStatus.upToDate:
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              'Bạn đang dùng phiên bản mới nhất (${AppUpdateService.displayVersion(result.currentVersion)}).',
            ),
          ),
        );
      case AppUpdateStatus.noRelease:
        messenger.showSnackBar(
          const SnackBar(
            content: Text('Chưa có bản phát hành nào trên GitHub.'),
          ),
        );
      case AppUpdateStatus.error:
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              result.errorMessage ?? 'Không kiểm tra được bản cập nhật.',
            ),
          ),
        );
    }
  }

  Future<void> _configureAiProxy() async {
    final ai = context.read<AppDependencies>().aiFoodAdvisor;
    final messenger = ScaffoldMessenger.of(context);
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _AiProxyConfigDialog(ai: ai),
    );
    if (saved == true && mounted) {
      setState(() {});
      messenger.showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(
            ai.isProxyConfigured
                ? 'Đã lưu địa chỉ máy chủ AI'
                : 'Đã chuyển về địa chỉ máy chủ AI mặc định',
          ),
        ),
      );
    }
  }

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

  Future<void> _changePassword() async {
    final service = context.read<AuthCubit>().service;
    final messenger = ScaffoldMessenger.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => _ChangePasswordDialog(service: service),
    );
    if (ok == true) {
      messenger.showSnackBar(const SnackBar(content: Text('Đã đổi mật khẩu')));
    }
  }

  Future<void> _openProfile() async {
    await Navigator.push<void>(
      context,
      buildSmoothRoute(const ProfileScreen()),
    );
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _showUnitsSheet(UserPrefs prefs) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: AppTheme.cardBg(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => _UnitsBottomSheet(prefs: prefs),
    );
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _showThemeSheet() async {
    final themeCubit = context.read<ThemeCubit>();
    final currentKey = themeCubit.modeKey;
    final picked = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      backgroundColor: AppTheme.cardBg(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) {
        final primaryText = AppTheme.primaryTextColor(ctx);
        const options = [
          ('light', 'Sáng', Icons.light_mode_rounded),
          ('dark', 'Tối', Icons.dark_mode_rounded),
          ('system', 'Theo hệ thống', Icons.brightness_auto_rounded),
        ];
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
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
                    'Chọn giao diện',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      color: primaryText,
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                for (final opt in options)
                  ListTile(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                    leading: Icon(
                      opt.$3,
                      color: opt.$1 == currentKey
                          ? AppTheme.primaryColor
                          : AppTheme.secondaryTextColor(ctx),
                    ),
                    title: Text(
                      opt.$2,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: opt.$1 == currentKey
                            ? FontWeight.w700
                            : FontWeight.w600,
                        color: primaryText,
                      ),
                    ),
                    trailing: opt.$1 == currentKey
                        ? const Icon(
                            Icons.check_circle_rounded,
                            color: AppTheme.primaryColor,
                          )
                        : null,
                    onTap: () => Navigator.pop(ctx, opt.$1),
                  ),
              ],
            ),
          ),
        );
      },
    );
    if (picked != null && mounted) {
      await themeCubit.setMode(picked);
      if (mounted) {
        setState(() {});
      }
    }
  }

  Future<void> _exportMyData() async {
    if (_exporting) return;
    setState(() => _exporting = true);
    final deps = context.read<AppDependencies>();
    final messenger = ScaffoldMessenger.of(context);
    try {
      final file = await deps.sync.writePersonalDataExportFile(
        prefs: deps.prefs,
        recommendationService: deps.recommendations,
        metaBox: deps.metaBox,
        gamification: deps.gamification.exportSnapshot(
          deps.auth.currentUserId ?? '',
        ),
      );
      if (!mounted) return;
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: 'application/json')],
          subject: 'Dữ liệu Sức Khỏe Tại Nhà',
          text: 'Bản sao lưu dữ liệu sức khỏe cá nhân (JSON)',
        ),
      );
    } catch (e) {
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(content: Text('Không thể xuất dữ liệu: $e')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _exporting = false);
      }
    }
  }

  /// Nhập tệp JSON (xem trước → Gộp / Ghi đè). Sau khi nhập, SyncService.notifyLocalChanges
  /// làm mới toàn bộ cubit/provider qua `_onRemoteChanged` trong app.dart và kích hoạt sync.
  Future<void> _importMyData() async {
    if (_importing) return;
    setState(() => _importing = true);
    final gamification = context.read<GamificationCubit>();
    final stepTracking = context.read<StepTrackingProvider>();
    try {
      final result = await showImportDataFlow(
        context,
        importGamification: (data, replace) async {
          await gamification.importSnapshot(data, replace: replace);
        },
      );
      if (result != null && result.mode == ImportMode.replace) {
        // Ghi đè: số bước hôm nay lấy đúng theo dữ liệu đã nhập (không giữ số live lớn hơn).
        await stepTracking.reloadFromStore(keepHigherLive: false);
      }
    } finally {
      if (mounted) {
        setState(() => _importing = false);
      }
    }
  }

  Future<void> _deleteMyData() async {
    final step1 = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Xóa dữ liệu của tôi'),
        content: const Text(
          'Xóa toàn bộ dữ liệu sức khỏe của bạn trên thiết bị này và trên đám mây?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Hủy'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(
              foregroundColor: const Color(0xFFD32F2F),
            ),
            child: const Text(
              'Xóa',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
    if (step1 != true || !mounted) return;

    final step2 = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Xác nhận xóa vĩnh viễn'),
        content: const Text(
          'Thao tác này không thể hoàn tác. Bạn chắc chắn muốn xóa?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Hủy'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(
              foregroundColor: const Color(0xFFB71C1C),
            ),
            child: const Text(
              'Xóa vĩnh viễn',
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );
    if (step2 != true || !mounted) return;

    final deps = context.read<AppDependencies>();
    final authCubit = context.read<AuthCubit>();
    final themeCubit = context.read<ThemeCubit>();
    final stepTracking = context.read<StepTrackingProvider>();
    final gamification = context.read<GamificationCubit>();
    final messenger = ScaffoldMessenger.of(context);
    await stepTracking.flush();
    await deps.sync.eraseAllPersonalData(metaBox: deps.metaBox);
    // Nạp lại trạng thái sạch (box đã trống) để provider/gamification không giữ số cũ trong bộ nhớ.
    await stepTracking.reloadFromStore(keepHigherLive: false);
    await gamification.load(notifyNew: false);
    await themeCubit.setMode('system');
    if (!mounted) return;
    messenger.showSnackBar(
      const SnackBar(content: Text('Đã xóa toàn bộ dữ liệu cá nhân')),
    );
    await authCubit.signOut();
  }

  @override
  Widget build(BuildContext context) {
    final deps = context.read<AppDependencies>();
    final auth = deps.auth;
    final prefs = deps.prefs;

    return ValueListenableBuilder(
      valueListenable: prefs.listenable,
      builder: (context, box, child) {
        final primaryText = AppTheme.primaryTextColor(context);
        final secondaryText = AppTheme.secondaryTextColor(context);
        final stepsSummary = '${_formatThousands(prefs.goalSteps)} bước/ngày';
        final unitsSummary = prefs.unitsSummary;
        final themeLabel = ThemeCubit.labelForKey(prefs.themeMode);

        final bottomPad = MediaQuery.paddingOf(context).bottom;
        return ListView(
          padding: EdgeInsets.fromLTRB(12, 10, 12, bottomPad + 88),
          children: [
            _AccountCard(
              email: auth.currentEmail,
              displayName: auth.currentDisplayName,
              photoUrl: auth.currentPhotoUrl,
              onTap: _openProfile,
            ),
            if (auth.isFirebaseConfigured) ...[
              const SizedBox(height: 8),
              Card(
                child: Column(
                  children: [
                    _MenuRow(
                      icon: Icons.lock_reset_rounded,
                      iconColor: const Color(0xFF2979FF),
                      title: 'Đổi mật khẩu',
                      subtitle: 'Cập nhật mật khẩu bảo vệ tài khoản',
                      onTap: _changePassword,
                    ),
                    const Divider(height: 1),
                    _MenuRow(
                      icon: Icons.logout_rounded,
                      iconColor: const Color(0xFFD32F2F),
                      title: 'Đăng xuất',
                      color: const Color(0xFFD32F2F),
                      onTap: () => context.read<AuthCubit>().signOut(),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 16),
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 6),
              child: Text(
                'Sức khỏe & Giao diện',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: secondaryText,
                ),
              ),
            ),
            Card(
              child: Column(
                children: [
                  _MenuRow(
                    icon: Icons.emoji_events_rounded,
                    iconColor: const Color(0xFFFFB300),
                    title: 'Thử thách',
                    subtitle: 'Tham gia thử thách ngày, tuần, tháng',
                    onTap: () {
                      Navigator.push<void>(
                        context,
                        buildSmoothRoute(const ChallengesScreen()),
                      );
                    },
                  ),
                  const Divider(height: 1),
                  _MenuRow(
                    icon: Icons.military_tech_rounded,
                    iconColor: const Color(0xFFFF8F00),
                    title: 'Thành tựu & Huy chương',
                    subtitle: 'Tủ huy chương Đồng, Bạc, Vàng, Kim cương',
                    onTap: () {
                      Navigator.push<void>(
                        context,
                        buildSmoothRoute(const AchievementsScreen()),
                      );
                    },
                  ),
                  const Divider(height: 1),
                  _MenuRow(
                    faIcon: FontAwesomeIcons.sliders,
                    iconColor: const Color(0xFFE53935),
                    title: 'Ngưỡng cảnh báo',
                    subtitle:
                        'Giới hạn an toàn cho huyết áp, nhịp tim, đường huyết',
                    onTap: () {
                      Navigator.push<void>(
                        context,
                        buildSmoothRoute(const ThresholdsScreen()),
                      );
                    },
                  ),
                  const Divider(height: 1),
                  _MenuRow(
                    icon: Icons.flag_rounded,
                    iconColor: AppTheme.primaryColor,
                    title: 'Mục tiêu',
                    subtitle: 'Bước chân, phút vận động và calo hằng ngày',
                    trailingText: stepsSummary,
                    onTap: () {
                      Navigator.push<void>(
                        context,
                        buildSmoothRoute(const GoalsScreen()),
                      );
                    },
                  ),
                  const Divider(height: 1),
                  _MenuRow(
                    icon: Icons.dashboard_customize_rounded,
                    iconColor: const Color(0xFF2979FF),
                    title: 'Tùy chỉnh màn chính',
                    subtitle: 'Ẩn hoặc hiện các mục trên màn Tổng quan',
                    onTap: () {
                      Navigator.push<void>(
                        context,
                        buildSmoothRoute(const ManageHomeScreen()),
                      );
                    },
                  ),
                  const Divider(height: 1),
                  _MenuRow(
                    icon: Icons.straighten_rounded,
                    iconColor: const Color(0xFF7B1FA2),
                    title: 'Đơn vị đo',
                    trailingText: unitsSummary,
                    onTap: () => _showUnitsSheet(prefs),
                  ),
                  const Divider(height: 1),
                  _MenuRow(
                    icon: Icons.contrast_rounded,
                    iconColor: const Color(0xFFFB8C00),
                    title: 'Giao diện',
                    trailingText: themeLabel,
                    onTap: _showThemeSheet,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 6),
              child: Text(
                'Dữ liệu',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: secondaryText,
                ),
              ),
            ),
            Card(
              child: Column(
                children: [
                  _MenuRow(
                    icon: Icons.download_rounded,
                    iconColor: const Color(0xFF00897B),
                    title: 'Xuất dữ liệu (JSON)',
                    subtitle: 'Sao lưu toàn bộ lịch sử sức khỏe, thử thách & huy chương',
                    trailingText: _exporting ? 'Đang xuất...' : null,
                    onTap: _exportMyData,
                  ),
                  const Divider(height: 1),
                  _MenuRow(
                    icon: Icons.upload_file_rounded,
                    iconColor: const Color(0xFF2979FF),
                    title: 'Nhập dữ liệu (JSON)',
                    subtitle:
                        'Khôi phục từ tệp sao lưu: xem trước, Gộp hoặc Ghi đè',
                    trailingText: _importing ? 'Đang nhập...' : null,
                    onTap: _importMyData,
                  ),
                  const Divider(height: 1),
                  _MenuRow(
                    icon: Icons.delete_forever_rounded,
                    iconColor: const Color(0xFFD32F2F),
                    title: 'Xóa dữ liệu của tôi',
                    subtitle: 'Xóa vĩnh viễn dữ liệu trên máy và đám mây',
                    color: const Color(0xFFD32F2F),
                    onTap: _deleteMyData,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Text(
                'Dữ liệu cá nhân được lưu trữ an toàn trên thiết bị và đồng bộ tự động với tài khoản của bạn.',
                style: TextStyle(fontSize: 14, color: secondaryText),
              ),
            ),
            const SizedBox(height: 16),
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 6),
              child: Text(
                'Ứng dụng',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: secondaryText,
                ),
              ),
            ),
            Card(
              child: Column(
                children: [
                  if (kDebugMode) ...[
                    _MenuRow(
                      icon: Icons.auto_awesome_rounded,
                      iconColor: AppTheme.primaryColor,
                      title: 'Trợ lý thực đơn AI (Debug)',
                      subtitle: 'Dán URL Cloudflare Worker để test cục bộ',
                      trailingText: deps.aiFoodAdvisor.isProxyConfigured
                          ? 'Đã kết nối'
                          : 'Chưa cấu hình',
                      onTap: _configureAiProxy,
                    ),
                    const Divider(height: 1),
                  ],
                  _MenuRow(
                    icon: Icons.system_update_rounded,
                    iconColor: AppTheme.secondaryColor,
                    title: 'Kiểm tra cập nhật',
                    subtitle: 'Tải bản mới nhất từ GitHub Releases',
                    trailingText: _checkingUpdate
                        ? 'Đang kiểm tra...'
                        : (_versionLabel == null
                              ? null
                              : AppUpdateService.displayVersion(
                                  _versionLabel!,
                                )),
                    onTap: _checkForUpdate,
                  ),
                ],
              ),
            ),
            // Keep reference to primaryText so unused warning never triggers
            SizedBox(
              height: 0,
              child: Text('', style: TextStyle(color: primaryText)),
            ),
          ],
        );
      },
    );
  }
}

/// Thẻ hồ sơ: avatar tròn (ảnh hoặc chữ cái đầu) kèm viền sáng học từ `HomeDrawer`
/// (`custom_drawer/home_drawer.dart`), tên hiển thị, email, nhãn "Hồ sơ cá nhân".
/// Bấm vào mở màn Hồ sơ cá nhân (`ProfileScreen`).
class _AccountCard extends StatelessWidget {
  const _AccountCard({
    this.email,
    this.displayName,
    this.photoUrl,
    required this.onTap,
  });

  final String? email;
  final String? displayName;
  final String? photoUrl;
  final VoidCallback onTap;

  String get _name {
    final n = displayName?.trim() ?? '';
    if (n.isNotEmpty) return n;
    final e = email?.trim() ?? '';
    if (e.isEmpty) return 'Chưa đăng nhập';
    final at = e.indexOf('@');
    return at > 0 ? e.substring(0, at) : e;
  }

  @override
  Widget build(BuildContext context) {
    final loggedIn =
        (email?.trim().isNotEmpty ?? false) ||
        (displayName?.trim().isNotEmpty ?? false);
    final initial = loggedIn
        ? String.fromCharCode(_name.runes.first).toUpperCase()
        : '?';
    final photo = photoUrl;
    final primaryText = AppTheme.primaryTextColor(context);
    final secondaryText = AppTheme.secondaryTextColor(context);

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: AppTheme.primaryColor.withValues(alpha: 0.35),
                    width: 2,
                  ),
                ),
                child: CircleAvatar(
                  radius: 28,
                  backgroundColor: AppTheme.primaryColor,
                  foregroundImage: (photo != null && photo.isNotEmpty)
                      ? NetworkImage(photo)
                      : null,
                  child: Text(
                    initial,
                    style: const TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        color: primaryText,
                      ),
                    ),
                    if (loggedIn && (email?.isNotEmpty ?? false)) ...[
                      const SizedBox(height: 2),
                      Text(
                        email!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 15, color: secondaryText),
                      ),
                    ],
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        const FaIcon(
                          FontAwesomeIcons.user,
                          size: 12,
                          color: AppTheme.primaryColor,
                        ),
                        const SizedBox(width: 6),
                        const Text(
                          'Chạm để xem hồ sơ',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.primaryColor,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: secondaryText),
            ],
          ),
        ),
      ),
    );
  }
}

/// Hàng cài đặt học từ `HomeDrawer` & `FiltersScreen` (`Best-Flutter-UI-Templates`):
/// bên trái là ô icon bo góc 12dp nền tint dịu, ở giữa là tiêu đề + mô tả phụ tuỳ chọn,
/// bên phải là giá trị tóm tắt + chevron.
class _MenuRow extends StatelessWidget {
  const _MenuRow({
    this.icon,
    this.faIcon,
    this.iconColor,
    required this.title,
    this.subtitle,
    required this.onTap,
    this.trailingText,
    this.color,
  });

  final IconData? icon;
  final FaIconData? faIcon;
  final Color? iconColor;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;
  final String? trailingText;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final primaryText = AppTheme.primaryTextColor(context);
    final secondaryText = AppTheme.secondaryTextColor(context);
    final textColor = color ?? primaryText;
    final badgeColor = iconColor ?? color ?? AppTheme.primaryColor;

    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 60),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: badgeColor.withValues(alpha: isDark ? 0.20 : 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Center(
                  child: faIcon != null
                      ? FaIcon(faIcon!, color: badgeColor, size: 18)
                      : Icon(icon, color: badgeColor, size: 22),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                        color: textColor,
                      ),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle!,
                        style: TextStyle(fontSize: 13, color: secondaryText),
                      ),
                    ],
                  ],
                ),
              ),
              if (trailingText != null) ...[
                const SizedBox(width: 8),
                Text(
                  trailingText!,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.primaryColor,
                  ),
                ),
              ],
              const SizedBox(width: 4),
              Icon(Icons.chevron_right_rounded, color: color ?? secondaryText),
            ],
          ),
        ),
      ),
    );
  }
}

class _UnitsBottomSheet extends StatefulWidget {
  const _UnitsBottomSheet({required this.prefs});

  final UserPrefs prefs;

  @override
  State<_UnitsBottomSheet> createState() => _UnitsBottomSheetState();
}

class _UnitsBottomSheetState extends State<_UnitsBottomSheet> {
  late String _weight;
  late String _distance;
  late String _temp;

  @override
  void initState() {
    super.initState();
    _weight = widget.prefs.weightUnit;
    _distance = widget.prefs.distanceUnit;
    _temp = widget.prefs.tempUnit;
  }

  @override
  Widget build(BuildContext context) {
    final primaryText = AppTheme.primaryTextColor(context);
    final secondaryText = AppTheme.secondaryTextColor(context);

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Đơn vị đo',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: primaryText,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Dữ liệu gốc vẫn lưu theo chuẩn quốc tế (kg, km, °C), chỉ đổi đơn vị hiển thị.',
              style: TextStyle(fontSize: 14, color: secondaryText),
            ),
            const SizedBox(height: 16),
            _UnitGroupRow(
              label: 'Cân nặng',
              options: const [('kg', 'kg'), ('lb', 'lb')],
              selected: _weight,
              onChanged: (v) async {
                setState(() => _weight = v);
                await widget.prefs.setWeightUnit(v);
              },
            ),
            const SizedBox(height: 12),
            _UnitGroupRow(
              label: 'Quãng đường',
              options: const [('km', 'km'), ('mi', 'dặm (mi)')],
              selected: _distance,
              onChanged: (v) async {
                setState(() => _distance = v);
                await widget.prefs.setDistanceUnit(v);
              },
            ),
            const SizedBox(height: 12),
            _UnitGroupRow(
              label: 'Nhiệt độ',
              options: const [('C', '°C'), ('F', '°F')],
              selected: _temp,
              onChanged: (v) async {
                setState(() => _temp = v);
                await widget.prefs.setTempUnit(v);
              },
            ),
            const SizedBox(height: 20),
            ElevatedButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Xong'),
            ),
          ],
        ),
      ),
    );
  }
}

class _UnitGroupRow extends StatelessWidget {
  const _UnitGroupRow({
    required this.label,
    required this.options,
    required this.selected,
    required this.onChanged,
  });

  final String label;
  final List<(String, String)> options;
  final String selected;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final primaryText = AppTheme.primaryTextColor(context);
    final subtleBg = AppTheme.subtleSurfaceColor(context);

    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w600,
              color: primaryText,
            ),
          ),
        ),
        Container(
          decoration: BoxDecoration(
            color: subtleBg,
            borderRadius: BorderRadius.circular(20),
          ),
          padding: const EdgeInsets.all(4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final opt in options)
                GestureDetector(
                  onTap: () => onChanged(opt.$1),
                  child: Container(
                    constraints: const BoxConstraints(
                      minWidth: 68,
                      minHeight: 40,
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: selected == opt.$1
                          ? AppTheme.primaryColor
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Text(
                      opt.$2,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: selected == opt.$1 ? Colors.white : primaryText,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Hộp thoại đổi mật khẩu: controller do State quản lý và tự giải phóng.
class _ChangePasswordDialog extends StatefulWidget {
  const _ChangePasswordDialog({required this.service});

  final AuthService service;

  @override
  State<_ChangePasswordDialog> createState() => _ChangePasswordDialogState();
}

class _ChangePasswordDialogState extends State<_ChangePasswordDialog> {
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _confirm = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_current.text.isEmpty) {
      setState(() => _error = 'Vui lòng nhập mật khẩu hiện tại');
      return;
    }
    if (_next.text.length < 6) {
      setState(() => _error = 'Mật khẩu mới tối thiểu 6 ký tự');
      return;
    }
    if (_next.text != _confirm.text) {
      setState(() => _error = 'Mật khẩu nhập lại không khớp');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.service.changePassword(_current.text, _next.text);
      if (mounted) Navigator.pop(context, true);
    } on AuthException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Đổi mật khẩu'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _current,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Mật khẩu hiện tại'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _next,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Mật khẩu mới (tối thiểu 6 ký tự)',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _confirm,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Nhập lại mật khẩu mới',
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  _error!,
                  style: const TextStyle(color: Color(0xFFD32F2F)),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context, false),
          child: const Text('Hủy'),
        ),
        TextButton(
          onPressed: _busy ? null : _submit,
          child: const Text('Đổi mật khẩu'),
        ),
      ],
    );
  }
}

class _AiProxyConfigDialog extends StatefulWidget {
  const _AiProxyConfigDialog({required this.ai});

  final AiFoodAdvisorService ai;

  @override
  State<_AiProxyConfigDialog> createState() => _AiProxyConfigDialogState();
}

class _AiProxyConfigDialogState extends State<_AiProxyConfigDialog> {
  late final TextEditingController _ctrl = TextEditingController(
    text: widget.ai.effectiveProxyUrl,
  );
  String? _errorText;
  bool _saving = false;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _errorText = null;
    });
    final err = await widget.ai.setCustomProxyUrl(_ctrl.text);
    if (!mounted) return;
    if (err != null) {
      setState(() {
        _saving = false;
        _errorText = err;
      });
      return;
    }
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Máy chủ AI thực đơn'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Nhập địa chỉ Cloudflare Worker (https://...workers.dev) để kích hoạt Trợ lý thực đơn AI. Để trống sẽ dùng địa chỉ mặc định của bản phát hành.',
              style: TextStyle(
                fontSize: 13.5,
                color: AppTheme.secondaryTextColor(context),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _ctrl,
              keyboardType: TextInputType.url,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _save(),
              decoration: InputDecoration(
                hintText: 'https://suc-khoe-ai-nutrition....workers.dev',
                errorText: _errorText,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
          child: const Text('Hủy'),
        ),
        TextButton(
          onPressed: _saving ? null : _save,
          child: const Text(
            'Lưu',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
      ],
    );
  }
}
