import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../app/theme/app_theme.dart';
import '../../../core/utils/date_utils.dart';
import '../../../shared/widgets/common_widgets.dart';
import '../../records/data/health_record.dart';
import '../domain/alert_cubit.dart';

class AlertsScreen extends StatelessWidget {
  const AlertsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final secondaryText = AppTheme.secondaryTextColor(context);

    return BlocBuilder<AlertCubit, AlertState>(
      builder: (context, state) {
        if (state is AlertLoading || state is AlertInitial) {
          return const Center(child: CircularProgressIndicator());
        }
        if (state is AlertError) {
          return ErrorState(
            message: state.message,
            onRetry: () => context.read<AlertCubit>().load(),
          );
        }
        final alerts = (state as AlertLoaded).alerts;
        if (alerts.isEmpty) {
          return const EmptyState(
            message: 'Chưa có cảnh báo nào',
            icon: Icons.notifications_none_rounded,
          );
        }
        final bottomPad = MediaQuery.paddingOf(context).bottom;
        return ListView.builder(
          padding: EdgeInsets.fromLTRB(12, 8, 12, bottomPad + 88),
          itemCount: alerts.length,
          itemBuilder: (context, i) {
            final a = alerts[i];
            final isEarly = a.isEarlyWarning;
            final activeColor = isEarly
                ? (isDark ? const Color(0xFFFFD54F) : const Color(0xFFB45309))
                : (isDark ? const Color(0xFFFF8A80) : const Color(0xFFD32F2F));
            final color = a.isRead ? secondaryText : activeColor;
            final badgeBg = activeColor.withValues(alpha: isDark ? 0.22 : 0.12);

            return Card(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
                side: BorderSide(
                  color: a.isRead
                      ? AppTheme.cardBorderColor(context)
                      : activeColor.withValues(alpha: 0.75),
                  width: a.isRead ? 1 : 1.5,
                ),
              ),
              child: ListTile(
                contentPadding: const EdgeInsets.all(16),
                leading: Icon(
                  a.level == 'high'
                      ? Icons.arrow_upward_rounded
                      : Icons.arrow_downward_rounded,
                  color: color,
                  size: 34,
                ),
                title: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 3,
                      ),
                      margin: const EdgeInsets.only(bottom: 6),
                      decoration: BoxDecoration(
                        color: a.isRead
                            ? AppTheme.subtleSurfaceColor(context)
                            : badgeBg,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        isEarly ? 'Cảnh báo sớm' : 'Vượt ngưỡng',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: color,
                        ),
                      ),
                    ),
                    Text(
                      a.message,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: color,
                      ),
                    ),
                  ],
                ),
                subtitle: Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    '${a.type.label} • ${dateTimeFormat.format(a.createdAt)}'
                    '${a.isRead ? ' • Đã xem' : ' • Bấm để đánh dấu đã xem'}',
                    style: TextStyle(fontSize: 15, color: secondaryText),
                  ),
                ),
                onTap: a.isRead
                    ? null
                    : () => context.read<AlertCubit>().markRead(a.id),
              ),
            );
          },
        );
      },
    );
  }
}
