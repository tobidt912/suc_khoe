import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../app/app_dependencies.dart';
import '../../../app/theme/app_theme.dart';
import '../../../core/utils/date_utils.dart';
import '../../../core/utils/units_utils.dart';
import '../../../core/utils/user_prefs.dart';
import '../../../shared/widgets/clean_controls.dart';
import '../../../shared/widgets/common_widgets.dart';
import '../../../shared/widgets/fade_slide_in.dart';
import '../../../shared/widgets/metric_card.dart';
import '../data/health_record.dart';
import '../domain/record_cubit.dart';
import 'charts_screen.dart';

/// UC03: lịch sử (lọc theo loại + khoảng thời gian) và biểu đồ.
class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  int _tabIndex = 0;
  HealthMetricType? _type;
  int _rangeDays = 0; // 0 = tất cả, 1 = ngày, 7 = tuần, 30 = tháng

  void _reload() {
    final from = _rangeDays == 0
        ? null
        : startOfDay(DateTime.now()).subtract(Duration(days: _rangeDays - 1));
    context.read<RecordCubit>().load(type: _type, from: from);
  }

  @override
  Widget build(BuildContext context) {
    final prefs = context.read<AppDependencies>().prefs;
    return ValueListenableBuilder(
      valueListenable: prefs.listenable,
      builder: (context, box, child) {
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
              child: CleanSegmentedControl<int>(
                options: const [
                  CleanOption(value: 0, label: 'Danh sách'),
                  CleanOption(value: 1, label: 'Biểu đồ'),
                ],
                selected: _tabIndex,
                onSelected: (i) => setState(() => _tabIndex = i),
              ),
            ),
            Expanded(
              child: IndexedStack(
                index: _tabIndex,
                children: [_buildList(context, prefs), const ChartsScreen()],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildList(BuildContext context, UserPrefs prefs) {
    return Column(
      children: [
        const SizedBox(height: 10),
        CleanFilterBar<HealthMetricType?>(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          options: [
            const CleanOption<HealthMetricType?>(value: null, label: 'Tất cả'),
            for (final t in HealthMetricType.values)
              CleanOption<HealthMetricType?>(value: t, label: t.label),
          ],
          selected: _type,
          onSelected: (t) {
            if (_type == t) return;
            setState(() => _type = t);
            _reload();
          },
        ),
        const SizedBox(height: 8),
        CleanFilterBar<int>(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          options: const [
            CleanOption(value: 0, label: 'Tất cả'),
            CleanOption(value: 1, label: 'Hôm nay'),
            CleanOption(value: 7, label: '7 ngày'),
            CleanOption(value: 30, label: '30 ngày'),
          ],
          selected: _rangeDays,
          onSelected: (d) {
            if (_rangeDays == d) return;
            setState(() => _rangeDays = d);
            _reload();
          },
        ),
        const SizedBox(height: 6),
        Expanded(
          child: BlocBuilder<RecordCubit, RecordState>(
            builder: (context, state) {
              if (state is RecordLoading || state is RecordInitial) {
                return const Center(child: CircularProgressIndicator());
              }
              if (state is RecordError) {
                return ErrorState(message: state.message, onRetry: _reload);
              }
              final records = (state as RecordLoaded).records;
              if (records.isEmpty) {
                return const EmptyState(icon: Icons.history_rounded);
              }
              final bottomPad = MediaQuery.paddingOf(context).bottom;
              return ListView.builder(
                padding: EdgeInsets.fromLTRB(12, 6, 12, bottomPad + 88),
                itemCount: records.length,
                itemBuilder: (context, i) => FadeSlideIn(
                  index: i,
                  child: _RecordTile(record: records[i], prefs: prefs),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _RecordTile extends StatelessWidget {
  const _RecordTile({required this.record, required this.prefs});

  final HealthRecord record;
  final UserPrefs prefs;

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final primaryText = AppTheme.primaryTextColor(context);
    final secondaryText = AppTheme.secondaryTextColor(context);
    final t = record.type;
    final accent = MetricCard.colorFor(t);
    final value = UnitsUtils.formatRecordDisplay(record, prefs);
    final sourceLabel = switch (record.source) {
      'ocr' => 'Quét ảnh',
      'sensor' => 'Cảm biến',
      _ => 'Nhập tay',
    };
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 5),
      decoration: BoxDecoration(
        color: AppTheme.cardBg(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.cardBorderColor(context), width: 1),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        leading: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: accent.withValues(alpha: isDark ? 0.18 : 0.10),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Center(
            child: FaIcon(MetricCard.faIconFor(t), color: accent, size: 17),
          ),
        ),
        title: Row(
          children: [
            Flexible(
              child: Text(
                t.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w600,
                  color: secondaryText,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              value,
              style: TextStyle(
                fontSize: 16.5,
                fontWeight: FontWeight.w700,
                color: primaryText,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 3),
          child: Text(
            '${dateTimeFormat.format(record.measuredAt)} · $sourceLabel'
            '${record.note != null ? '\n${record.note}' : ''}',
            style: TextStyle(fontSize: 13, color: secondaryText),
          ),
        ),
        isThreeLine: record.note != null,
        trailing: IconButton(
          tooltip: 'Xóa',
          icon: Icon(
            Icons.delete_outline_rounded,
            size: 21,
            color: secondaryText,
          ),
          onPressed: () async {
            final cubit = context.read<RecordCubit>();
            final ok = await showDialog<bool>(
              context: context,
              builder: (ctx) => AlertDialog(
                title: const Text('Xóa bản ghi?'),
                content: Text(
                  '${t.label}: $value\n${dateTimeFormat.format(record.measuredAt)}',
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('Hủy'),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    child: const Text('Xóa'),
                  ),
                ],
              ),
            );
            if (ok == true) cubit.deleteRecord(record.id);
          },
        ),
      ),
    );
  }
}
