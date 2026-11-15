import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:suc_khoe/core/utils/validators.dart';
import 'package:suc_khoe/features/activity/data/daily_activity.dart';
import 'package:suc_khoe/features/activity/data/meal_log.dart';
import 'package:suc_khoe/features/activity/data/meal_service.dart';
import 'package:suc_khoe/features/activity/data/step_service.dart';
import 'package:suc_khoe/features/alerts/data/alert.dart';
import 'package:suc_khoe/features/alerts/data/alert_service.dart';
import 'package:suc_khoe/features/alerts/data/threshold.dart';
import 'package:suc_khoe/features/alerts/data/threshold_service.dart';
import 'package:suc_khoe/features/auth/data/auth_service.dart';
import 'package:suc_khoe/features/recommendations/data/recommendation.dart';
import 'package:suc_khoe/features/recommendations/data/recommendation_service.dart';
import 'package:suc_khoe/features/records/data/health_record.dart';
import 'package:suc_khoe/features/records/data/record_repository.dart';
import 'package:suc_khoe/features/scan/data/device_ocr_service.dart';

void main() {
  group('validateRecord', () {
    test('huyết áp hợp lệ', () {
      expect(validateRecord(HealthMetricType.bloodPressure, systolic: 120, diastolic: 80), isNull);
    });
    test('tâm thu phải lớn hơn tâm trương', () {
      expect(validateRecord(HealthMetricType.bloodPressure, systolic: 80, diastolic: 90), isNotNull);
    });
    test('tâm thu ngoài khoảng 50-250', () {
      expect(validateRecord(HealthMetricType.bloodPressure, systolic: 300, diastolic: 80), isNotNull);
    });
    test('nhiệt độ 30-45', () {
      expect(validateRecord(HealthMetricType.temperature, value: 36.8), isNull);
      expect(validateRecord(HealthMetricType.temperature, value: 50), isNotNull);
    });
    test('thiếu giá trị', () {
      expect(validateRecord(HealthMetricType.heartRate), isNotNull);
    });
  });

  group('displayValue', () {
    test('huyết áp hiển thị 120/80', () {
      final now = DateTime(2026, 1, 1);
      final r = HealthRecord(
        id: '1',
        userId: 'u',
        type: HealthMetricType.bloodPressure,
        systolic: 120,
        diastolic: 80,
        unit: 'mmHg',
        measuredAt: now,
        createdAt: now,
        updatedAt: now,
      );
      expect(HealthMetricType.bloodPressure.displayValue(r), '120/80');
    });
  });

  group('DeviceOcrService.parseText', () {
    final ocr = DeviceOcrService();
    test('đọc huyết áp 3 dòng SYS/DIA/PUL', () {
      final r = ocr.parseText('SYS\n128\nDIA\n82\nPUL\n74', HealthMetricType.bloodPressure);
      expect(r.systolic, 128);
      expect(r.diastolic, 82);
      expect(r.heartRate, 74);
      expect(r.confidence, greaterThan(0.8));
    });
    test('đọc cân nặng có số thập phân', () {
      final r = ocr.parseText('65.4 kg', HealthMetricType.weight);
      expect(r.weight, 65.4);
    });
    test('không có số thì độ tin cậy 0', () {
      final r = ocr.parseText('hello', HealthMetricType.bloodPressure);
      expect(r.confidence, 0);
      expect(r.hasValue, isFalse);
    });
    test('khôi phục chữ số 7 đoạn bị ML Kit đọc nhầm (IO7 / 7l / Bl)', () {
      final r = ocr.parseText(
        'SYS IO7\nDIA 7l\nPULSE Bl',
        HealthMetricType.bloodPressure,
      );
      expect(r.systolic, 107);
      expect(r.diastolic, 71);
      expect(r.heartRate, 81);
      expect(r.confidence, greaterThanOrEqualTo(0.85));
    });
    test('đọc bố cục nhãn tách khối và số tách khoảng trắng', () {
      final r = ocr.parseText(
        'SYS\nDIA\nPULSE\n1 0 7\n7 1\n8 1',
        HealthMetricType.bloodPressure,
      );
      expect(r.systolic, 107);
      expect(r.diastolic, 71);
      expect(r.heartRate, 81);
    });
    test('lọc giờ và năm 2026 khỏi số đo huyết áp', () {
      final r = ocr.parseText(
        '12:30 2026\n107\n71\n81',
        HealthMetricType.bloodPressure,
      );
      expect(r.systolic, 107);
      expect(r.diastolic, 71);
      expect(r.heartRate, 81);
    });
  });

  group('Cảnh báo sớm 10% (ThresholdService, AlertService, RecommendationService)', () {
    test('tính đúng vùng cảnh báo sớm 10% cho 4 chỉ số có ngưỡng', () {
      final hr = ThresholdService.earlyWarningRange(
        HealthMetricType.heartRate,
        min: 60,
        max: 100,
      );
      expect(hr.lowWarningAt, 66);
      expect(hr.highWarningAt, 90);

      final bp = ThresholdService.earlyWarningRange(
        HealthMetricType.bloodPressure,
        min: 90,
        max: 140,
      );
      expect(bp.lowWarningAt, 95);
      expect(bp.highWarningAt, 126);

      final glu = ThresholdService.earlyWarningRange(
        HealthMetricType.bloodGlucose,
        min: 70,
        max: 180,
      );
      expect(glu.lowWarningAt, 77);
      expect(glu.highWarningAt, 162);

      final temp = ThresholdService.earlyWarningRange(
        HealthMetricType.temperature,
        min: 36.0,
        max: 37.5,
      );
      expect(temp.lowWarningAt, 36.2);
      expect(temp.highWarningAt, 37.1);

      final weight = ThresholdService.earlyWarningRange(
        HealthMetricType.weight,
        min: 0,
        max: 0,
      );
      expect(weight.lowWarningAt, isNull);
      expect(weight.highWarningAt, isNull);
    });

    test('tạo cảnh báo sớm và đề xuất cho HR=99, BP=130/80; cảnh báo đỏ cho HR=105', () async {
      final tempDir = await Directory.systemTemp.createTemp('suc_khoe_test_');
      try {
        Hive.init(tempDir.path);
        if (!Hive.isAdapterRegistered(0)) Hive.registerAdapter(HealthRecordAdapter());
        if (!Hive.isAdapterRegistered(1)) Hive.registerAdapter(ThresholdAdapter());
        if (!Hive.isAdapterRegistered(2)) Hive.registerAdapter(AlertAdapter());
        if (!Hive.isAdapterRegistered(3)) Hive.registerAdapter(DailyActivityAdapter());
        if (!Hive.isAdapterRegistered(4)) Hive.registerAdapter(MealLogAdapter());
        if (!Hive.isAdapterRegistered(5)) Hive.registerAdapter(RecommendationAdapter());

        final recordBox = await Hive.openBox<HealthRecord>('test_records');
        final thresholdBox = await Hive.openBox<Threshold>('test_thresholds');
        final alertBox = await Hive.openBox<Alert>('test_alerts');
        final metaBox = await Hive.openBox<dynamic>('test_meta');
        final activityBox = await Hive.openBox<DailyActivity>('test_activities');
        final mealBox = await Hive.openBox<MealLog>('test_meals');
        final recBox = await Hive.openBox<Recommendation>('test_recs');

        final auth = AuthService(metaBox: metaBox, isFirebaseConfigured: false);
        final uid = auth.currentUserId!;
        final thresholds = ThresholdService(box: thresholdBox, auth: auth);
        final alerts = AlertService(box: alertBox, auth: auth, thresholds: thresholds);
        final records = RecordRepository(box: recordBox, auth: auth, alerts: alerts);
        final meals = MealService(box: mealBox, auth: auth);
        final steps = StepService(activities: activityBox, meta: metaBox, auth: auth, meals: meals);
        final recs = RecommendationService(
          box: recBox,
          meta: metaBox,
          auth: auth,
          records: records,
          steps: steps,
          thresholds: thresholds,
        );
        records.recommendations = recs;

        final now = DateTime.now();

        // 1. HR 80 bpm -> bình thường, không cảnh báo
        await records.addRecord(HealthRecord(
          id: 'r_hr_80',
          userId: uid,
          type: HealthMetricType.heartRate,
          value: 80,
          unit: 'bpm',
          measuredAt: now.subtract(const Duration(minutes: 3)),
          createdAt: now,
          updatedAt: now,
        ));
        expect(alertBox.values.length, 0);

        // 2. HR 99 bpm -> cảnh báo sớm vàng + lời khuyên nghỉ 5 phút
        await records.addRecord(HealthRecord(
          id: 'r_hr_99',
          userId: uid,
          type: HealthMetricType.heartRate,
          value: 99,
          unit: 'bpm',
          measuredAt: now.subtract(const Duration(minutes: 2)),
          createdAt: now,
          updatedAt: now,
        ));
        final hrEarly = alertBox.values.where((a) => a.recordId == 'r_hr_99').toList();
        expect(hrEarly.length, 1);
        expect(hrEarly.first.isEarlyWarning, isTrue);
        expect(hrEarly.first.level, 'high');
        expect(
          recBox.values.any((r) => r.message.contains('99 bpm') && r.message.contains('5 phút')),
          isTrue,
        );

        // 3. Huyết áp 130/80 -> cảnh báo sớm vàng + lời khuyên hạn chế mặn
        await records.addRecord(HealthRecord(
          id: 'r_bp_130',
          userId: uid,
          type: HealthMetricType.bloodPressure,
          systolic: 130,
          diastolic: 80,
          unit: 'mmHg',
          measuredAt: now.subtract(const Duration(minutes: 1)),
          createdAt: now,
          updatedAt: now,
        ));
        final bpEarly = alertBox.values.where((a) => a.recordId == 'r_bp_130').toList();
        expect(bpEarly.length, 1);
        expect(bpEarly.first.isEarlyWarning, isTrue);
        expect(
          recBox.values.any((r) => r.message.contains('130/80') && r.message.contains('Hạn chế mặn')),
          isTrue,
        );

        // 4. HR 105 bpm -> vượt ngưỡng đỏ (không phải cảnh báo sớm)
        await records.addRecord(HealthRecord(
          id: 'r_hr_105',
          userId: uid,
          type: HealthMetricType.heartRate,
          value: 105,
          unit: 'bpm',
          measuredAt: now,
          createdAt: now,
          updatedAt: now,
        ));
        final hrCrit = alertBox.values.where((a) => a.recordId == 'r_hr_105').toList();
        expect(hrCrit.length, 1);
        expect(hrCrit.first.isEarlyWarning, isFalse);
        expect(hrCrit.first.level, 'high');
      } finally {
        await Hive.close();
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      }
    });
  });
}
