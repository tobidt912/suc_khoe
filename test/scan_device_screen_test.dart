import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart' hide Threshold;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:image_picker/image_picker.dart';
import 'package:suc_khoe/app/app_dependencies.dart';
import 'package:suc_khoe/app/theme/app_theme.dart';
import 'package:suc_khoe/features/alerts/data/alert.dart';
import 'package:suc_khoe/features/alerts/data/alert_service.dart';
import 'package:suc_khoe/features/alerts/data/threshold.dart';
import 'package:suc_khoe/features/alerts/data/threshold_service.dart';
import 'package:suc_khoe/features/auth/data/auth_service.dart';
import 'package:suc_khoe/features/records/data/health_record.dart';
import 'package:suc_khoe/features/records/data/record_repository.dart';
import 'package:suc_khoe/features/records/domain/record_cubit.dart';
import 'package:suc_khoe/features/records/presentation/add_record_screen.dart';
import 'package:suc_khoe/features/scan/data/device_ocr_service.dart';
import 'package:suc_khoe/features/scan/presentation/scan_device_screen.dart';

class _PhotoReader extends DeviceOcrService {
  Future<OcrResult> Function() read = () async => const OcrResult(
    systolic: 138,
    diastolic: 65,
    heartRate: 79,
    confidence: 0.9,
    rawText: '',
  );
  bool cancelled = false;
  @override
  Future<XFile?> pickImage({required bool fromCamera}) async =>
      cancelled ? null : XFile('missing-preview.jpg');
  @override
  Future<OcrResult> parseDevicePhoto(XFile image, HealthMetricType type) =>
      read();
}

class _Dependencies extends Fake implements AppDependencies {
  @override
  final _PhotoReader ocr = _PhotoReader();
}

void main() {
  late RecordCubit cubit;
  late Box<HealthRecord> records;
  late Box<Alert> alerts;
  late _Dependencies deps;
  late int changes;
  setUp(() async {
    deps = _Dependencies();
    records = await Hive.openBox<HealthRecord>('records', bytes: Uint8List(0));
    alerts = await Hive.openBox<Alert>('alerts', bytes: Uint8List(0));
    final auth = AuthService(
      metaBox: await Hive.openBox('meta', bytes: Uint8List(0)),
      isFirebaseConfigured: false,
    );
    final thresholds = ThresholdService(
      box: await Hive.openBox<Threshold>('limits', bytes: Uint8List(0)),
      auth: auth,
    );
    final repo = RecordRepository(
      box: records,
      auth: auth,
      alerts: AlertService(box: alerts, auth: auth, thresholds: thresholds),
    );
    changes = 0;
    cubit = RecordCubit(repo, auth)
      ..onDataChanged = () async {
        changes++;
      };
  });
  tearDown(() async {
    await cubit.close();
    await Hive.close();
  });

  Future<void> open(WidgetTester tester, {bool manual = false}) async {
    tester.view.physicalSize = const Size(400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      RepositoryProvider<AppDependencies>.value(
        value: deps,
        child: BlocProvider.value(
          value: cubit,
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => manual
                          ? const AddRecordScreen(
                              initialType: HealthMetricType.weight,
                            )
                          : const ScanDeviceScreen(),
                    ),
                  ),
                  child: const Text('Mở'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Mở'));
    await tester.pumpAndSettle();
    if (!manual) {
      await tester.tap(find.text('Chọn từ thư viện'));
      await tester.pumpAndSettle();
    }
  }

  final save = find.text('Xác nhận & Lưu');
  bool canSave(WidgetTester t) =>
      t
          .widget<ElevatedButton>(
            find.ancestor(of: save, matching: find.byType(ElevatedButton)),
          )
          .onPressed !=
      null;

  testWidgets('Chỉ đọc được tâm trương, sửa bổ sung rồi kiểm tra nhịp tim', (
    t,
  ) async {
    deps.ocr.read = () async =>
        const OcrResult(diastolic: 65, confidence: 0.15, rawText: '');
    await open(t);
    expect(find.text('65'), findsOneWidget);
    expect(find.textContaining('Không đọc được'), findsNothing);
    expect(canSave(t), isFalse);
    await t.enterText(find.byType(TextField).first, '138');
    await t.pump();
    expect(canSave(t), isTrue);
    await t.enterText(find.byType(TextField).last, '300');
    await t.pump();
    expect(canSave(t), isFalse);
    expect(find.textContaining('220'), findsOneWidget);
    expect(records.isEmpty, isTrue);
  });

  testWidgets(
    'Xác nhận hai lần chỉ lưu một cặp, cùng thời điểm và một lần làm mới',
    (t) async {
      await open(t);
      expect(find.text('138'), findsOneWidget);
      expect(find.text('79'), findsOneWidget);
      expect(records.isEmpty, isTrue);
      await t.enterText(find.byType(TextField).last, '105');
      await t.pump();
      await t.tap(save);
      await t.tap(save);
      await t.pumpAndSettle();
      expect(records.length, 2);
      final pressure = records.values.singleWhere(
        (r) => r.type == HealthMetricType.bloodPressure,
      );
      final pulse = records.values.singleWhere(
        (r) => r.type == HealthMetricType.heartRate,
      );
      expect(
        (pressure.systolic, pressure.diastolic, pressure.source),
        (138, 65, 'ocr'),
      );
      expect((pulse.value, pulse.source), (105.0, 'manual'));
      expect(pulse.measuredAt, pressure.measuredAt);
      expect(
        alerts.values.map((a) => a.recordId),
        containsAll([pressure.id, pulse.id]),
      );
      expect(changes, 1);
      expect(find.byType(ScanDeviceScreen), findsNothing);
    },
  );

  testWidgets('Xóa nhịp tim tùy chọn thì chỉ lưu huyết áp', (t) async {
    await open(t);
    await t.enterText(find.byType(TextField).last, '');
    await t.pump();
    await t.tap(save);
    await t.pumpAndSettle();
    expect(records.values.single.type, HealthMetricType.bloodPressure);
    expect(changes, 1);
  });

  testWidgets('Ghi Hive thất bại giữ nguyên số đo để thử lại', (t) async {
    await open(t);
    await records.close();
    await t.tap(save);
    await t.pumpAndSettle();
    expect(find.textContaining('Không thể lưu'), findsOneWidget);
    expect(find.text('138'), findsOneWidget);
    expect(canSave(t), isTrue);
    expect(changes, 0);
  });

  testWidgets('Chuyển sang cân bỏ bộ số huyết áp, lưu đúng kg', (t) async {
    await open(t);
    await t.tap(find.text('Cân'));
    await t.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    deps.ocr.read = () async =>
        const OcrResult(weight: 65.4, confidence: 0.9, rawText: '');
    await t.tap(find.text('Chọn từ thư viện'));
    await t.pumpAndSettle();
    expect(find.text('65.4'), findsOneWidget);
    await t.tap(save);
    await t.pumpAndSettle();
    final weight = records.values.single;
    expect(
      (weight.type, weight.value, weight.unit, weight.source),
      (HealthMetricType.weight, 65.4, 'kg', 'ocr'),
    );
  });

  testWidgets('Bỏ chọn ảnh giữ dữ liệu, quét lỗi không cho lưu lại số cũ', (
    t,
  ) async {
    await open(t);
    deps.ocr.cancelled = true;
    await t.tap(find.text('Chụp ảnh'));
    await t.pumpAndSettle();
    expect(find.text('138'), findsOneWidget);
    deps.ocr.cancelled = false;
    deps.ocr.read = () async => throw StateError('unreadable');
    await t.tap(find.text('Chụp ảnh'));
    await t.pumpAndSettle();
    expect(find.text('138'), findsNothing);
    expect(find.byType(TextField), findsNWidgets(3));
    expect(canSave(t), isFalse);
  });

  testWidgets('Quét lại khóa đổi loại và khóa lưu bản cũ', (t) async {
    await open(t);
    final pending = Completer<OcrResult>();
    deps.ocr.read = () => pending.future;
    await t.tap(find.text('Chụp ảnh'));
    await t.pump();
    expect(
      t.widget<ChoiceChip>(find.byType(ChoiceChip).last).onSelected,
      isNull,
    );
    expect(save.evaluate().isEmpty || !canSave(t), isTrue);
    pending.complete(const OcrResult(confidence: 0, rawText: ''));
    await t.pumpAndSettle();
    expect(canSave(t), isFalse);
  });

  testWidgets('Lỗi khâu làm mới sau ghi không mời người dùng lưu trùng', (
    t,
  ) async {
    cubit.onDataChanged = () async => throw StateError('refresh');
    await open(t, manual: true);
    await t.enterText(find.byType(TextField).first, '67,2');
    await t.pump();
    await t.tap(find.text('Lưu'));
    await t.pumpAndSettle();
    expect(records.values.single.value, 67.2);
    expect(find.byType(AddRecordScreen), findsNothing);
    expect(find.textContaining('Đã lưu'), findsOneWidget);
  });

  testWidgets('Đổi loại khi nhập tay không dùng cân nặng làm nhịp tim', (
    t,
  ) async {
    await open(t, manual: true);
    await t.enterText(find.byType(TextField).first, '70');
    await t.pump();
    await t.tap(find.text('Nhịp tim'));
    await t.pumpAndSettle();
    expect(find.text('70'), findsNothing);
  });
}
