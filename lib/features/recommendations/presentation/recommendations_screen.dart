import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../app/theme/app_theme.dart';
import '../../../shared/widgets/common_widgets.dart';
import '../../../shared/widgets/home_nav_button.dart';
import '../domain/recommendation_cubit.dart';

class RecommendationsScreen extends StatefulWidget {
  const RecommendationsScreen({super.key});

  @override
  State<RecommendationsScreen> createState() => _RecommendationsScreenState();
}

class _RecommendationsScreenState extends State<RecommendationsScreen> {
  @override
  void initState() {
    super.initState();
    context.read<RecommendationCubit>().refresh();
  }

  IconData _icon(String type) {
    switch (type) {
      case 'diet':
        return Icons.restaurant_rounded;
      case 'activity':
        return Icons.directions_walk_rounded;
      case 'warning':
        return Icons.warning_amber_rounded;
      default:
        return Icons.lightbulb_rounded;
    }
  }

  Color _color(String type, bool isDark) {
    switch (type) {
      case 'warning':
        return isDark ? const Color(0xFFFF8A80) : const Color(0xFFD32F2F);
      case 'activity':
        return isDark ? const Color(0xFF64B5F6) : const Color(0xFF1565C0);
      case 'diet':
        return const Color(0xFFFB8C00);
      default:
        return const Color(0xFF00C853);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final secondaryText = AppTheme.secondaryTextColor(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Đề xuất sức khỏe'),
        actions: const [HomeActionButton()],
      ),
      body: BlocBuilder<RecommendationCubit, RecommendationState>(
        builder: (context, state) {
          if (state is RecommendationLoading ||
              state is RecommendationInitial) {
            return const Center(child: CircularProgressIndicator());
          }
          if (state is RecommendationError) {
            return ErrorState(
              message: state.message,
              onRetry: () => context.read<RecommendationCubit>().refresh(),
            );
          }
          final list = (state as RecommendationLoaded).recommendations;
          if (list.isEmpty) {
            return const EmptyState(
              message:
                  'Chưa có đề xuất. Hãy ghi chỉ số hoặc bữa ăn để nhận gợi ý.',
              icon: Icons.lightbulb_outline_rounded,
            );
          }
          return ListView.builder(
            padding: const EdgeInsets.all(12),
            itemCount: list.length,
            itemBuilder: (context, i) {
              final r = list[i];
              final color = _color(r.type, isDark);
              return Card(
                child: InkWell(
                  borderRadius: BorderRadius.circular(24),
                  onTap: r.isRead
                      ? null
                      : () =>
                            context.read<RecommendationCubit>().markRead(r.id),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(_icon(r.type), color: color, size: 30),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                r.title,
                                style: TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w700,
                                  color: color,
                                ),
                              ),
                            ),
                            if (!r.isRead)
                              const Icon(
                                Icons.circle,
                                size: 12,
                                color: Color(0xFFD32F2F),
                              ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          r.message,
                          style: const TextStyle(fontSize: 17, height: 1.4),
                        ),
                        if (!r.isRead)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(
                              'Bấm để đánh dấu đã đọc',
                              style: TextStyle(
                                fontSize: 14,
                                color: secondaryText,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
