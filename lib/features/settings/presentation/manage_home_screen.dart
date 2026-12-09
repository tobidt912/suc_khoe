import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../app/app_dependencies.dart';
import '../../../app/theme/app_theme.dart';
import '../../../shared/widgets/home_nav_button.dart';

/// Màn hình bật/tắt từng mục trên màn hình chính (Manage items).
class ManageHomeScreen extends StatefulWidget {
  const ManageHomeScreen({super.key});

  @override
  State<ManageHomeScreen> createState() => _ManageHomeScreenState();
}

class _ManageHomeScreenState extends State<ManageHomeScreen> {
  static const List<({String key, String title, String subtitle, IconData icon, Color color})> _items = [
    (
      key: 'today',
      title: 'Thẻ Hôm nay (vòng hoạt động)',
      subtitle: 'Bước chân, phút vận động ước tính, calo tiêu hao và vòng trái tim',
      icon: Icons.favorite_rounded,
      color: Color(0xFF00C853),
    ),
    (
      key: 'quickActions',
      title: 'Hàng nút nhanh',
      subtitle: 'Đi bộ, Ăn uống, Quét thiết bị, Thêm',
      icon: Icons.flash_on_rounded,
      color: Color(0xFF2979FF),
    ),
    (
      key: 'gamification',
      title: 'Thử thách & Huy chương',
      subtitle: 'Thử thách đang tham gia và tủ huy chương đã mở khóa',
      icon: Icons.emoji_events_rounded,
      color: Color(0xFFFFB300),
    ),
    (
      key: 'meals',
      title: 'Thẻ Ăn uống',
      subtitle: 'Tổng calo ăn vào hôm nay và nút ghi bữa ăn',
      icon: Icons.restaurant_rounded,
      color: Color(0xFFFB8C00),
    ),
    (
      key: 'mealSuggestions',
      title: 'Gợi ý món ăn',
      subtitle: 'Món phù hợp calo còn lại, BMI, huyết áp và đường huyết',
      icon: Icons.ramen_dining_rounded,
      color: Color(0xFF26A69A),
    ),
    (
      key: 'metrics',
      title: 'Chỉ số sức khỏe',
      subtitle: 'Huyết áp, Nhịp tim, Đường huyết, Nhiệt độ, Cân nặng & BMI',
      icon: Icons.monitor_heart_rounded,
      color: Color(0xFFE53935),
    ),
    (
      key: 'alerts',
      title: 'Cảnh báo',
      subtitle: 'Các cảnh báo vượt ngưỡng chưa đọc gần đây',
      icon: Icons.notifications_active_rounded,
      color: Color(0xFFFF5252),
    ),
    (
      key: 'recommendations',
      title: 'Đề xuất',
      subtitle: 'Gợi ý dinh dưỡng và tập luyện thông minh',
      icon: Icons.lightbulb_rounded,
      color: Color(0xFFFFB300),
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final prefs = context.read<AppDependencies>().prefs;
    final sections = prefs.homeSections;
    final textPrimary = AppTheme.primaryTextColor(context);
    final textSecondary = AppTheme.secondaryTextColor(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Tùy chỉnh màn chính'),
        actions: const [HomeActionButton()],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
              child: Text(
                'Chọn các mục bạn muốn hiển thị trên màn hình Tổng quan.',
                style: TextStyle(fontSize: 16, color: textSecondary),
              ),
            ),
            Card(
              child: Column(
                children: [
                  for (var i = 0; i < _items.length; i++) ...[
                    if (i > 0) const Divider(height: 1),
                    SwitchListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 6,
                      ),
                      activeThumbColor: const Color(0xFF00C853),
                      secondary: Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: _items[i].color.withValues(alpha: 0.14),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          _items[i].icon,
                          color: _items[i].color,
                          size: 24,
                        ),
                      ),
                      title: Text(
                        _items[i].title,
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: textPrimary,
                        ),
                      ),
                      subtitle: Text(
                        _items[i].subtitle,
                        style: TextStyle(fontSize: 14, color: textSecondary),
                      ),
                      value: sections[_items[i].key] ?? true,
                      onChanged: (v) async {
                        await prefs.setHomeSection(_items[i].key, v);
                        if (mounted) setState(() {});
                      },
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
