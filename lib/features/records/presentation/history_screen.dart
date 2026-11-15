import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../app/app_dependencies.dart';
import '../../../core/utils/date_utils.dart';
import '../../../core/utils/units_utils.dart';
import '../../../core/utils/user_prefs.dart';
import '../../../shared/widgets/common_widgets.dart';
import '../../../shared/widgets/fade_slide_in.dart';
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
        return DefaultTabController(
          length: 2,
          child: Column(
            children: [
              const TabBar(
                labelStyle: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
                tabs: [
                  Tab(text: 'Danh sách'),
                  Tab(text: 'Biểu đồ'),
                ],
              ),
              Expanded(
                child: TabBarView(
                  children: [_buildList(context, prefs), const ChartsScreen()],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildList(BuildContext context, UserPrefs prefs) {
    return Column(
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
          child: Row(
            children: [
              ChoiceChip(
                label: const Text('Tất cả', style: TextStyle(fontSize: 16)),
                selected: _type == null,
                onSelected: (_) {
                  setState(() => _type = null);
                  _reload();
                },
              ),
              ...HealthMetricType.values.map(
                (t) => Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: ChoiceChip(
                    label: Text(t.label, style: const TextStyle(fontSize: 16)),
                    selected: _type == t,
                    onSelected: (_) {
                      setState(() => _type = t);
                      _reload();
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: [
              for (final e in const {
                0: 'Tất cả',
                1: 'Hôm nay',
                7: '7 ngày',
                30: '30 ngày',
              }.entries)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(e.value, style: const TextStyle(fontSize: 16)),
                    selected: _rangeDays == e.key,
                    onSelected: (_) {
                      setState(() => _rangeDays = e.key);
                      _reload();
                    },
                  ),
                ),
            ],
          ),
        ),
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
              return ListView.builder(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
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
    final t = record.type;
    final value = UnitsUtils.formatRecordDisplay(record, prefs);
    final sourceLabel = switch (record.source) {
      'ocr' => 'Quét ảnh',
      'sensor' => 'Cảm biến',
      _ => 'Nhập tay',
    };
    return Card(
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        title: Text(
          '${t.label}: $value',
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          '${dateTimeFormat.format(record.measuredAt)} • $sourceLabel'
          '${record.note != null ? '\n${record.note}' : ''}',
          style: const TextStyle(fontSize: 15),
        ),
        isThreeLine: record.note != null,
        trailing: IconButton(
          tooltip: 'Xóa',
          icon: const Icon(Icons.delete_outline_rounded, size: 28),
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
