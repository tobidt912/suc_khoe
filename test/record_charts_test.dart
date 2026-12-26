import 'dart:typed_data';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart' hide Threshold;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:suc_khoe/app/app_dependencies.dart';
import 'package:suc_khoe/core/utils/user_prefs.dart';
import 'package:suc_khoe/features/alerts/data/alert.dart';
import 'package:suc_khoe/features/alerts/data/alert_service.dart';
import 'package:suc_khoe/features/alerts/data/threshold.dart';
import 'package:suc_khoe/features/alerts/data/threshold_service.dart';
import 'package:suc_khoe/features/auth/data/auth_service.dart';
import 'package:suc_khoe/features/records/data/health_record.dart';
import 'package:suc_khoe/features/records/data/record_repository.dart';
import 'package:suc_khoe/features/records/presentation/charts_screen.dart';

class _ChartDependencies extends Fake implements AppDependencies {
  @override
  late final RecordRepository records;
  @override
  late final ThresholdService thresholds;
  @override
  late final UserPrefs prefs;
}

void main() {
  late _ChartDependencies deps;
  late Box<HealthRecord> box;
  late String uid;
  setUp(() async {
    final meta = await Hive.openBox('meta', bytes: Uint8List(0));
    final auth = AuthService(metaBox: meta, isFirebaseConfigured: false);
    uid = auth.currentUserId!;
    deps = _ChartDependencies();
    deps.prefs = UserPrefs(metaBox: meta);
    deps.thresholds = ThresholdService(
      box: await Hive.openBox<Threshold>('thresholds', bytes: Uint8List(0)),
      auth: auth,
    );
    box = await Hive.openBox<HealthRecord>('records', bytes: Uint8List(0));
    deps.records = RecordRepository(
      box: box,
      auth: auth,
      alerts: AlertService(
        box: await Hive.openBox<Alert>('alerts', bytes: Uint8List(0)),
        auth: auth,
        thresholds: deps.thresholds,
      ),
    );
  });
  tearDown(Hive.close);

  Future<void> put(
    String id,
    HealthMetricType type,
    double value, {
    String? owner,
    int minutesAgo = 0,
    bool deleted = false,
  }) async {
    final time = DateTime.now().subtract(Duration(minutes: minutesAgo));
    await box.put(
      id,
      HealthRecord(
        id: id,
        userId: owner ?? uid,
        type: type,
        value: value,
        unit: type.unit,
        measuredAt: time,
        createdAt: time,
        updatedAt: time,
        isDeleted: deleted,
      ),
    );
  }

  testWidgets(
    'Trục Y và đường ngưỡng theo °F, cân nặng theo lb, dữ liệu gốc giữ nguyên',
    (t) async {
      await put('temp', HealthMetricType.temperature, 37);
      await put('weight', HealthMetricType.weight, 60);
      await deps.prefs.setTempUnit('F');
      await deps.prefs.setWeightUnit('lb');
      await t.pumpWidget(
        RepositoryProvider<AppDependencies>.value(
          value: deps,
          child: const MaterialApp(home: Scaffold(body: ChartsScreen())),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('Nhiệt độ').first);
      await t.pumpAndSettle();
      final data = t.widget<LineChart>(find.byType(LineChart)).data;
      expect(data.lineBarsData.single.spots.single.y, closeTo(98.6, 0.01));
      expect(data.extraLinesData.horizontalLines.first.y, closeTo(99.5, 0.01));
      expect(data.extraLinesData.horizontalLines.last.y, closeTo(96.8, 0.01));
      await t.tap(find.text('Cân nặng').first);
      await t.pumpAndSettle();
      final weight = t.widget<LineChart>(find.byType(LineChart)).data;
      expect(weight.lineBarsData.single.spots.single.y, closeTo(132.28, 0.01));
      expect(box.get('weight')!.value, 60);
      expect(box.get('temp')!.value, 37);
    },
  );

  test(
    'Chỉ lấy bản ghi mới nhất chưa xóa của từng loại và đúng người dùng',
    () async {
      await put('recent', HealthMetricType.heartRate, 81, minutesAgo: 2);
      await put('old', HealthMetricType.heartRate, 70, minutesAgo: 5);
      await put('deleted', HealthMetricType.heartRate, 82, deleted: true);
      await put('other', HealthMetricType.heartRate, 100, owner: 'otherUser');
      await put('weight', HealthMetricType.weight, 62);
      final latest = await deps.records.watchLatestByType().first;
      expect(latest.length, 2);
      expect(latest[HealthMetricType.heartRate]!.id, 'recent');
      expect(latest[HealthMetricType.weight]!.value, 62);
      await deps.records.deleteRecord('recent');
      expect(
        deps.records.latestByType()[HealthMetricType.heartRate]!.id,
        'old',
      );
    },
  );

  test('Không xóa bản ghi của tài khoản khác', () async {
    await put('other', HealthMetricType.heartRate, 105, owner: 'otherUser');
    await deps.records.deleteRecord('other');
    expect(box.get('other')!.isDeleted, isFalse);
  });
}
