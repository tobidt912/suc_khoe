import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../app/app_dependencies.dart';
import '../../../app/theme/app_theme.dart';
import '../../../shared/widgets/home_nav_button.dart';
import '../../activity/tracking/step_tracking_provider.dart';
import '../../auth/data/auth_service.dart';
import '../../gamification/gamification.dart';
import '../../recommendations/domain/recommendation_cubit.dart';

/// Màn hình Hồ sơ cá nhân (My page): biệt danh, email, giới tính, ngày sinh (+tuổi), chiều cao, mức vận động.
/// Học bố cục từ `HomeDrawer` (`custom_drawer/home_drawer.dart`) và `BodyMeasurementView`
/// (`fitness_app/ui_view/body_measurement.dart`) trong `Best-Flutter-UI-Templates`.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  String get _displayName {
    final auth = context.read<AppDependencies>().auth;
    final n = auth.currentDisplayName?.trim() ?? '';
    if (n.isNotEmpty) return n;
    final e = auth.currentEmail?.trim() ?? '';
    if (e.isEmpty) return 'Người dùng';
    final at = e.indexOf('@');
    return at > 0 ? e.substring(0, at) : e;
  }

  int? _calculateAge(String? ymd) {
    if (ymd == null || ymd.isEmpty) return null;
    final parts = ymd.split('-');
    if (parts.length != 3) return null;
    final y = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    final d = int.tryParse(parts[2]);
    if (y == null || m == null || d == null) return null;
    final now = DateTime.now();
    var age = now.year - y;
    if (now.month < m || (now.month == m && now.day < d)) {
      age--;
    }
    return age >= 0 ? age : null;
  }

  String _formatBirthdate(String? ymd) {
    if (ymd == null || ymd.isEmpty) return 'Chưa đặt';
    final parts = ymd.split('-');
    if (parts.length != 3) return ymd;
    final age = _calculateAge(ymd);
    final formatted = '${parts[2]}/${parts[1]}/${parts[0]}';
    return age != null ? '$formatted ($age tuổi)' : formatted;
  }

  Future<void> _editNickname() async {
    final deps = context.read<AppDependencies>();
    final messenger = ScaffoldMessenger.of(context);
    final result = await showDialog<String>(
      context: context,
      builder: (_) => _NicknameDialog(initialValue: _displayName),
    );
    if (result == null) return;
    final trimmed = result.trim();
    if (trimmed.isEmpty) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Tên hiển thị không được để trống')),
      );
      return;
    }
    try {
      await deps.auth.updateDisplayName(trimmed);
      if (!mounted) return;
      setState(() {});
      messenger.showSnackBar(
        const SnackBar(content: Text('Đã cập nhật tên hiển thị')),
      );
    } on AuthException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Future<void> _editHeight() async {
    final deps = context.read<AppDependencies>();
    final recCubit = context.read<RecommendationCubit>();
    final messenger = ScaffoldMessenger.of(context);
    final currentH = deps.recommendations.heightCm;
    final result = await showDialog<String>(
      context: context,
      builder: (_) => _HeightDialog(
        initialText: currentH == null ? '' : currentH.toStringAsFixed(0),
      ),
    );
    if (result == null) return;
    final text = result.trim();
    if (text.isEmpty) {
      await deps.recommendations.setHeightCm(null);
      _reloadStride();
      await recCubit.refresh();
      if (!mounted) return;
      setState(() {});
      messenger.showSnackBar(const SnackBar(content: Text('Đã xóa chiều cao')));
      return;
    }
    final cm = double.tryParse(text.replaceAll(',', '.'));
    if (cm == null || cm < 50 || cm > 250) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Chiều cao phải từ 50 đến 250 cm')),
      );
      return;
    }
    await deps.recommendations.setHeightCm(cm);
    _reloadStride();
    await recCubit.refresh();
    if (!mounted) return;
    setState(() {});
    messenger.showSnackBar(const SnackBar(content: Text('Đã lưu chiều cao')));
  }

  Future<void> _pickBirthdate() async {
    final prefs = context.read<AppDependencies>().prefs;
    DateTime initial = DateTime(1995, 1, 1);
    final existing = prefs.birthdate;
    if (existing != null && existing.contains('-')) {
      final p = existing.split('-');
      if (p.length == 3) {
        final y = int.tryParse(p[0]);
        final m = int.tryParse(p[1]);
        final d = int.tryParse(p[2]);
        if (y != null && m != null && d != null) {
          initial = DateTime(y, m, d);
        }
      }
    }
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(1920),
      lastDate: DateTime.now(),
    );
    if (picked == null) return;
    final ymd =
        '${picked.year.toString().padLeft(4, '0')}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
    await prefs.setBirthdate(ymd);
    if (mounted) setState(() {});
  }

  Future<void> _pickGender() async {
    final prefs = context.read<AppDependencies>().prefs;
    const options = ['Nam', 'Nữ', 'Khác'];
    final chosen = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                'Chọn giới tính',
                style: TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                  color: AppTheme.primaryTextColor(ctx),
                ),
              ),
            ),
            for (final o in options)
              ListTile(
                title: Text(o, style: const TextStyle(fontSize: 17)),
                trailing: prefs.gender == o
                    ? const Icon(Icons.check_rounded, color: Color(0xFF00C853))
                    : null,
                onTap: () => Navigator.pop(ctx, o),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (chosen != null) {
      await prefs.setGender(chosen);
      _reloadStride();
      if (mounted) setState(() {});
    }
  }

  /// Chiều cao/giới tính đổi -> StepTrackingProvider tính lại sải chân & quãng đường ngay.
  void _reloadStride() {
    if (!mounted) return;
    unawaited(context.read<StepTrackingProvider>().reloadFromStore());
  }

  Future<void> _pickActivityLevel() async {
    final prefs = context.read<AppDependencies>().prefs;
    const options = ['Ít vận động', 'Vận động vừa', 'Vận động nhiều'];
    final chosen = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                'Mức vận động hằng ngày',
                style: TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                  color: AppTheme.primaryTextColor(ctx),
                ),
              ),
            ),
            for (final o in options)
              ListTile(
                title: Text(o, style: const TextStyle(fontSize: 17)),
                trailing: prefs.activityLevel == o
                    ? const Icon(Icons.check_rounded, color: Color(0xFF00C853))
                    : null,
                onTap: () => Navigator.pop(ctx, o),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (chosen != null) {
      await prefs.setActivityLevel(chosen);
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final deps = context.read<AppDependencies>();
    final auth = deps.auth;
    final prefs = deps.prefs;
    final name = _displayName;
    final initial = name.isNotEmpty
        ? String.fromCharCode(name.runes.first).toUpperCase()
        : '?';
    final email = auth.currentEmail ?? 'Chưa có email';
    final heightCm = deps.recommendations.heightCm;
    final age = _calculateAge(prefs.birthdate);
    final textPrimary = AppTheme.primaryTextColor(context);
    final textSecondary = AppTheme.secondaryTextColor(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Hồ sơ'),
        actions: const [HomeActionButton()],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 22,
                ),
                child: Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: AppTheme.primaryColor.withValues(alpha: 0.35),
                          width: 2.5,
                        ),
                      ),
                      child: CircleAvatar(
                        radius: 40,
                        backgroundColor: const Color(0xFF00C853),
                        child: Text(
                          initial,
                          style: const TextStyle(
                            fontSize: 34,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: _editNickname,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                name,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 22,
                                  fontWeight: FontWeight.w800,
                                  color: textPrimary,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.edit_rounded,
                              size: 20,
                              color: Color(0xFF00C853),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      email,
                      style: TextStyle(fontSize: 16, color: textSecondary),
                    ),
                    const SizedBox(height: 18),
                    Container(
                      height: 1.2,
                      color: AppTheme.cardBorderColor(context),
                    ),
                    const SizedBox(height: 14),
                    // Dải 3 cột tóm tắt nhanh học từ `BodyMeasurementView`
                    // (`fitness_app/ui_view/body_measurement.dart`)
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: [
                        _QuickSummaryCol(
                          value: heightCm == null
                              ? '-- cm'
                              : '${heightCm.toStringAsFixed(0)} cm',
                          label: 'Chiều cao',
                          onTap: _editHeight,
                        ),
                        _QuickSummaryCol(
                          value: age == null ? '--' : '$age tuổi',
                          label: 'Độ tuổi',
                          onTap: _pickBirthdate,
                        ),
                        _QuickSummaryCol(
                          value: prefs.gender ?? '--',
                          label: 'Giới tính',
                          onTap: _pickGender,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            // Tóm tắt huy chương (T4) ngay dưới thẻ Avatar.
            const ProfileAchievementsCard(),
            const SizedBox(height: 12),
            Card(
              child: Column(
                children: [
                  _ProfileRow(
                    faIcon: FontAwesomeIcons.user,
                    iconColor: const Color(0xFF00C853),
                    label: 'Biệt danh',
                    value: name,
                    onTap: _editNickname,
                  ),
                  const Divider(height: 1),
                  _ProfileRow(
                    icon: Icons.email_outlined,
                    iconColor: const Color(0xFF2979FF),
                    label: 'Email',
                    value: email,
                    onTap: null,
                  ),
                  const Divider(height: 1),
                  _ProfileRow(
                    icon: Icons.wc_rounded,
                    iconColor: const Color(0xFF7B1FA2),
                    label: 'Giới tính',
                    value: prefs.gender ?? 'Chưa chọn',
                    onTap: _pickGender,
                  ),
                  const Divider(height: 1),
                  _ProfileRow(
                    icon: Icons.cake_outlined,
                    iconColor: const Color(0xFFE91E63),
                    label: 'Ngày sinh',
                    value: _formatBirthdate(prefs.birthdate),
                    onTap: _pickBirthdate,
                  ),
                  const Divider(height: 1),
                  _ProfileRow(
                    icon: Icons.height_rounded,
                    iconColor: const Color(0xFF00897B),
                    label: 'Chiều cao',
                    value: heightCm == null
                        ? 'Chưa nhập'
                        : '${heightCm.toStringAsFixed(0)} cm',
                    onTap: _editHeight,
                  ),
                  const Divider(height: 1),
                  _ProfileRow(
                    faIcon: FontAwesomeIcons.personWalking,
                    iconColor: const Color(0xFFFB8C00),
                    label: 'Mức vận động',
                    value: prefs.activityLevel ?? 'Chưa chọn',
                    onTap: _pickActivityLevel,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _QuickSummaryCol extends StatelessWidget {
  const _QuickSummaryCol({
    required this.value,
    required this.label,
    required this.onTap,
  });

  final String value;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textPrimary = AppTheme.primaryTextColor(context);
    final textSecondary = AppTheme.secondaryTextColor(context);
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: Column(
          children: [
            Text(
              value,
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: textPrimary,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ProfileRow extends StatelessWidget {
  const _ProfileRow({
    this.icon,
    this.faIcon,
    required this.iconColor,
    required this.label,
    required this.value,
    required this.onTap,
  });

  final IconData? icon;
  final FaIconData? faIcon;
  final Color iconColor;
  final String label;
  final String value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final textPrimary = AppTheme.primaryTextColor(context);
    final textSecondary = AppTheme.secondaryTextColor(context);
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
                  color: iconColor.withValues(alpha: isDark ? 0.20 : 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Center(
                  child: faIcon != null
                      ? FaIcon(faIcon!, color: iconColor, size: 18)
                      : Icon(icon, color: iconColor, size: 22),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                    color: textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  value,
                  textAlign: TextAlign.end,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: textSecondary,
                  ),
                ),
              ),
              if (onTap != null) ...[
                const SizedBox(width: 6),
                Icon(Icons.chevron_right_rounded, color: textSecondary),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _NicknameDialog extends StatefulWidget {
  const _NicknameDialog({required this.initialValue});

  final String initialValue;

  @override
  State<_NicknameDialog> createState() => _NicknameDialogState();
}

class _NicknameDialogState extends State<_NicknameDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialValue,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Sửa biệt danh'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        textCapitalization: TextCapitalization.words,
        decoration: const InputDecoration(labelText: 'Tên hiển thị'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Hủy'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, _controller.text),
          child: const Text('Lưu'),
        ),
      ],
    );
  }
}

class _HeightDialog extends StatefulWidget {
  const _HeightDialog({required this.initialText});

  final String initialText;

  @override
  State<_HeightDialog> createState() => _HeightDialogState();
}

class _HeightDialogState extends State<_HeightDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialText,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Chiều cao'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: const InputDecoration(
          labelText: 'Chiều cao (cm)',
          hintText: '50 – 250 cm (để trống để xóa)',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Hủy'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, _controller.text),
          child: const Text('Lưu'),
        ),
      ],
    );
  }
}
