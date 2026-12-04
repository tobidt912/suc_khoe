import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:suc_khoe/core/sync/data_import_service.dart';
import 'package:suc_khoe/core/sync/data_management_service.dart';
import 'package:suc_khoe/core/sync/sync_service.dart';
import 'package:suc_khoe/core/utils/user_prefs.dart';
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

/// Môi trường Hive cô lập cho mỗi test (box tên riêng, local mode => canSync = false).
class _Env {
  _Env._(
    this.metaBox,
    this.records,
    this.thresholds,
    this.alerts,
    this.activities,
    this.meals,
    this.recs,
    this.auth,
    this.sync,
    this.prefs,
    this.recommendations,
  );

  final Box<dynamic> metaBox;
  final Box<HealthRecord> records;
  final Box<Threshold> thresholds;
  final Box<Alert> alerts;
  final Box<DailyActivity> activities;
  final Box<MealLog> meals;
  final Box<Recommendation> recs;
  final AuthService auth;
  final SyncService sync;
  final UserPrefs prefs;
  final RecommendationService recommendations;

  String get uid => auth.currentUserId!;

  static int _counter = 0;

  static Future<_Env> create() async {
    final n = _counter++;
    final metaBox = await Hive.openBox<dynamic>('imp_meta_$n');
    final records = await Hive.openBox<HealthRecord>('imp_records_$n');
    final thresholds = await Hive.openBox<Threshold>('imp_thresholds_$n');
    final alerts = await Hive.openBox<Alert>('imp_alerts_$n');
    final activities = await Hive.openBox<DailyActivity>('imp_activities_$n');
    final meals = await Hive.openBox<MealLog>('imp_meals_$n');
    final recs = await Hive.openBox<Recommendation>('imp_recs_$n');

    final auth = AuthService(metaBox: metaBox, isFirebaseConfigured: false);
    final thresholdService = ThresholdService(box: thresholds, auth: auth);
    final alertService = AlertService(
      box: alerts,
      auth: auth,
      thresholds: thresholdService,
    );
    final recordRepo = RecordRepository(
      box: records,
      auth: auth,
      alerts: alertService,
    );
    final mealService = MealService(box: meals, auth: auth);
    final steps = StepService(
      activities: activities,
      meta: metaBox,
      auth: auth,
      meals: mealService,
    );
    final recommendations = RecommendationService(
      box: recs,
      meta: metaBox,
      auth: auth,
      records: recordRepo,
      steps: steps,
      thresholds: thresholdService,
    );
    final sync = SyncService(
      auth: auth,
      records: records,
      thresholds: thresholds,
      alerts: alerts,
      activities: activities,
      meals: meals,
      recommendations: recs,
    );
    return _Env._(
      metaBox,
      records,
      thresholds,
      alerts,
      activities,
      meals,
      recs,
      auth,
      sync,
      UserPrefs(metaBox: metaBox),
      recommendations,
    );
  }

  Future<ImportResult> import(
    ImportPreview preview,
    ImportMode mode, {
    bool includeProfile = true,
    Future<void> Function(Map<String, dynamic>, bool)? importGamification,
  }) => sync.importPersonalData(
    preview: preview,
    mode: mode,
    prefs: prefs,
    recommendationService: recommendations,
    includeProfile: includeProfile,
    metaBox: metaBox,
    importGamification: importGamification,
  );
}

String _day(DateTime d) => DailyActivity.dateKey(d);

/// Tệp định dạng v1 (không có schemaVersion / gamification), giống bản xuất cũ.
Map<String, dynamic> _v1File({String sourceUid = 'old_user'}) {
  final today = DateTime.now();
  final yesterday = today.subtract(const Duration(days: 1));
  return {
    'app': 'Sức Khỏe Tại Nhà',
    'exportedAt': today.toIso8601String(),
    'account': {
      'userId': sourceUid,
      'email': 'old@example.com',
      'displayName': 'Old',
    },
    'profile': {
      'heightCm': 165.0,
      'gender': 'Nữ',
      'birthdate': '1960-05-20',
      'activityLevel': 'Vận động vừa',
      'units': {'weight': 'kg', 'distance': 'km', 'temperature': 'C'},
      'goals': {
        'steps': 7000,
        'activeMinutes': 60,
        'caloriesBurned': 400,
        'caloriesIntake': 1800,
      },
    },
    'healthRecords': [
      {
        'id': 'rec_bp_1',
        'type': 'bloodPressure',
        'label': 'Huyết áp',
        'value': null,
        'systolic': 128,
        'diastolic': 82,
        'unit': 'mmHg',
        'measuredAt': yesterday.toIso8601String(),
        'note': 'Sau khi đi bộ',
        'source': 'manual',
      },
      {
        'id': 'rec_hr_1',
        'type': 'heartRate',
        'label': 'Nhịp tim',
        'value': 72,
        'systolic': null,
        'diastolic': null,
        'unit': 'bpm',
        'measuredAt': yesterday.toIso8601String(),
        'note': null,
        'source': 'ocr',
      },
    ],
    'meals': [
      {
        'id': 'meal_1',
        'date': _day(yesterday),
        'mealType': 'trưa',
        'name': 'Phở bò (1 tô)',
        'calories': 450,
        'createdAt': yesterday.toIso8601String(),
      },
    ],
    'dailyActivities': [
      {
        'id': '${sourceUid}_${_day(yesterday)}',
        'date': _day(yesterday),
        'steps': 3000,
        'caloriesBurned': 120.0,
        'caloriesEaten': 450.0,
      },
    ],
    'thresholds': [
      {'type': 'heartRate', 'min': 55, 'max': 105, 'enabled': true},
    ],
    'alerts': [
      {
        'id': 'alert_1',
        'type': 'heartRate',
        'level': 'high',
        'message': 'Nhịp tim cao',
        'value': 110,
        'isRead': false,
        'createdAt': yesterday.toIso8601String(),
      },
    ],
    'recommendations': [
      {
        'id': '${sourceUid}_steps_low_${_day(yesterday)}',
        'type': 'activity',
        'title': 'Đi bộ thêm',
        'message': 'Hãy đi bộ thêm.',
        'isRead': true,
        'createdAt': yesterday.toIso8601String(),
      },
    ],
  };
}

void main() {
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('suc_khoe_import_test_');
    Hive.init(tempDir.path);
    if (!Hive.isAdapterRegistered(0)) Hive.registerAdapter(HealthRecordAdapter());
    if (!Hive.isAdapterRegistered(1)) Hive.registerAdapter(ThresholdAdapter());
    if (!Hive.isAdapterRegistered(2)) Hive.registerAdapter(AlertAdapter());
    if (!Hive.isAdapterRegistered(3)) Hive.registerAdapter(DailyActivityAdapter());
    if (!Hive.isAdapterRegistered(4)) Hive.registerAdapter(MealLogAdapter());
    if (!Hive.isAdapterRegistered(5)) Hive.registerAdapter(RecommendationAdapter());
  });

  tearDownAll(() async {
    await Hive.close();
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  group('previewImportJson — từ chối tệp hỏng', () {
    test('JSON hỏng, không phải object, không có dữ liệu đã biết', () async {
      final env = await _Env.create();
      for (final bad in ['{not json', '[1,2,3]', '"chuỗi"', '', '{"foo": 1}']) {
        final p = await env.sync.previewImportJson(bad);
        expect(p.isValid, isFalse, reason: bad);
        expect(p.errors, isNotEmpty, reason: bad);
      }
    });

    test('schemaVersion mới hơn hoặc sai kiểu bị từ chối', () async {
      final env = await _Env.create();
      final v3 = _v1File()..['schemaVersion'] = 3;
      final p3 = await env.sync.previewImportJson(jsonEncode(v3));
      expect(p3.isValid, isFalse);
      expect(p3.errors.first.message, contains('mới hơn'));

      final bad = _v1File()..['schemaVersion'] = 'hai';
      final pBad = await env.sync.previewImportJson(jsonEncode(bad));
      expect(pBad.isValid, isFalse);
    });

    test('mục danh sách sai kiểu là lỗi cấu trúc', () async {
      final env = await _Env.create();
      final f = _v1File()..['healthRecords'] = {'id': 'x'};
      final p = await env.sync.previewImportJson(jsonEncode(f));
      expect(p.isValid, isFalse);
    });

    test('vượt biên từng field: bỏ qua phần tử lỗi, giữ phần tử hợp lệ', () async {
      final env = await _Env.create();
      // Đi qua JSON để danh sách có kiểu List<dynamic> như khi đọc tệp thật.
      final f = jsonDecode(jsonEncode(_v1File())) as Map<String, dynamic>;
      final now = DateTime.now().toIso8601String();
      (f['healthRecords'] as List).addAll([
        // tâm thu ngoài 50–250
        {
          'id': 'bad_bp',
          'type': 'bloodPressure',
          'systolic': 300,
          'diastolic': 80,
          'measuredAt': now,
          'source': 'manual',
        },
        // loại chỉ số lạ
        {'id': 'bad_type', 'type': 'spo2', 'value': 98, 'measuredAt': now},
        // thời điểm đo ở tương lai xa
        {
          'id': 'bad_time',
          'type': 'heartRate',
          'value': 70,
          'measuredAt': '2999-01-01T00:00:00.000',
        },
        // nhịp tim NaN không biểu diễn được trong JSON -> dùng chuỗi
        {'id': 'bad_val', 'type': 'heartRate', 'value': '70', 'measuredAt': now},
      ]);
      (f['meals'] as List).addAll([
        {
          'id': 'bad_cal',
          'date': _day(DateTime.now()),
          'mealType': 'tối',
          'name': 'Lẩu',
          'calories': 6000,
        },
        {
          'id': 'bad_date',
          'date': '2024-02-30',
          'mealType': 'tối',
          'name': 'Cơm',
          'calories': 300,
        },
        {
          'id': 'bad_name',
          'date': _day(DateTime.now()),
          'mealType': 'tối',
          'name': '   ',
          'calories': 300,
        },
      ]);
      (f['dailyActivities'] as List).add({
        'date': _day(DateTime.now()),
        'steps': -5,
        'caloriesBurned': 0,
        'caloriesEaten': 0,
      });
      (f['thresholds'] as List).add({
        'type': 'bloodGlucose',
        'min': 200,
        'max': 100,
        'enabled': true,
      });
      (f['alerts'] as List).add({
        'id': 'bad_level',
        'type': 'heartRate',
        'level': 'medium',
        'message': 'x',
        'value': 1,
        'createdAt': now,
      });

      final p = await env.sync.previewImportJson(jsonEncode(f));
      expect(p.isValid, isTrue);
      expect(p.stats(ImportSections.healthRecords).valid, 2);
      expect(p.stats(ImportSections.healthRecords).invalid, 4);
      expect(p.stats(ImportSections.meals).valid, 1);
      expect(p.stats(ImportSections.meals).invalid, 3);
      expect(p.stats(ImportSections.dailyActivities).invalid, 1);
      expect(p.stats(ImportSections.thresholds).invalid, 1);
      expect(p.stats(ImportSections.alerts).invalid, 1);
      expect(p.invalidItemCount, 10);
      expect(p.warnings.any((w) => w.message.contains('Tâm thu')), isTrue);
      // Xem trước không ghi gì.
      expect(env.records.isEmpty, isTrue);
      expect(env.meals.isEmpty, isTrue);
    });

    test('tệp toàn phần tử lỗi => không hợp lệ', () async {
      final env = await _Env.create();
      final f = {
        'app': 'Sức Khỏe Tại Nhà',
        'healthRecords': [
          {'id': 'x', 'type': 'heartRate', 'value': 999, 'measuredAt': 'abc'},
        ],
      };
      final p = await env.sync.previewImportJson(jsonEncode(f));
      expect(p.isValid, isFalse);
    });
  });

  group('Gộp (merge)', () {
    test('nhập tệp v1: chuẩn hóa userId, dựng lại id hoạt động & đề xuất', () async {
      final env = await _Env.create();
      final p = await env.sync.previewImportJson(jsonEncode(_v1File()));
      expect(p.isValid, isTrue);
      expect(p.schemaVersion, 1);
      expect(p.isDifferentAccount, isTrue);
      expect(p.stats(ImportSections.healthRecords).toAdd, 2);

      final r = await env.import(p, ImportMode.merge);
      expect(r.added[ImportSections.healthRecords], 2);
      expect(r.added[ImportSections.meals], 1);
      expect(r.added[ImportSections.dailyActivities], 1);
      expect(r.added[ImportSections.thresholds], 1);
      expect(r.added[ImportSections.alerts], 1);
      expect(r.added[ImportSections.recommendations], 1);

      final uid = env.uid;
      expect(env.records.values.every((x) => x.userId == uid), isTrue);
      expect(env.records.values.every((x) => !x.isSynced), isTrue);
      expect(env.meals.values.single.userId, uid);
      final yesterday = DateTime.now().subtract(const Duration(days: 1));
      final act = env.activities.get(DailyActivity.buildId(uid, yesterday));
      expect(act, isNotNull);
      expect(act!.steps, 3000);
      expect(act.caloriesEaten, 450);
      expect(env.thresholds.get(Threshold.buildId(uid, HealthMetricType.heartRate))!.max, 105);
      expect(env.alerts.get('alert_1')!.recordId, '');
      expect(env.recs.values.single.id, '${uid}_steps_low_${_day(yesterday)}');
      expect(env.recs.values.single.userId, uid);
      expect(r.profileApplied, isTrue);
      expect(env.recommendations.heightCm, 165);
      expect(env.prefs.goalSteps, 7000);
    });

    test('nhập lại cùng tệp là idempotent (không trùng bản ghi)', () async {
      final env = await _Env.create();
      final text = jsonEncode(_v1File());
      await env.import(await env.sync.previewImportJson(text), ImportMode.merge);
      final counts = [
        env.records.length,
        env.meals.length,
        env.activities.length,
        env.thresholds.length,
        env.alerts.length,
        env.recs.length,
      ];

      final p2 = await env.sync.previewImportJson(text);
      expect(p2.totalNewItems, 0);
      expect(p2.stats(ImportSections.healthRecords).duplicates, 2);
      final r2 = await env.import(p2, ImportMode.merge);
      expect(r2.totalAdded, 0);
      expect(r2.totalUpdated, 0);
      expect([
        env.records.length,
        env.meals.length,
        env.activities.length,
        env.thresholds.length,
        env.alerts.length,
        env.recs.length,
      ], counts);
    });

    test('hoạt động cùng ngày lấy giá trị lớn nhất, ngưỡng local được giữ', () async {
      final env = await _Env.create();
      final uid = env.uid;
      final yesterday = DateTime.now().subtract(const Duration(days: 1));
      final id = DailyActivity.buildId(uid, yesterday);
      await env.activities.put(
        id,
        DailyActivity(
          id: id,
          userId: uid,
          date: DateTime(yesterday.year, yesterday.month, yesterday.day),
          steps: 5000,
          caloriesBurned: 200,
          caloriesEaten: 0,
          updatedAt: yesterday,
          isSynced: true,
          distanceKm: 1.0,
          activeMinutes: 10,
        ),
      );
      final tId = Threshold.buildId(uid, HealthMetricType.heartRate);
      await env.thresholds.put(
        tId,
        Threshold(
          id: tId,
          userId: uid,
          type: HealthMetricType.heartRate,
          min: 60,
          max: 100,
          enabled: true,
        ),
      );

      final f = _v1File();
      final a = (f['dailyActivities'] as List).first as Map<String, dynamic>;
      a['distanceKm'] = 2.5;
      a['activeMinutes'] = 40;
      final p = await env.sync.previewImportJson(jsonEncode(f));
      expect(p.stats(ImportSections.dailyActivities).toUpdate, 1);
      final r = await env.import(p, ImportMode.merge);
      expect(r.updated[ImportSections.dailyActivities], 1);
      expect(r.skipped[ImportSections.thresholds], 1);

      final merged = env.activities.get(id)!;
      expect(merged.steps, 5000); // local lớn hơn
      expect(merged.distanceKm, 2.5); // tệp lớn hơn
      expect(merged.activeMinutes, 40);
      expect(merged.caloriesBurned, 200);
      expect(merged.caloriesEaten, 450); // tính lại từ bữa ăn vừa nhập
      expect(merged.isSynced, isFalse);
      expect(env.thresholds.get(tId)!.max, 100); // giữ cấu hình local
    });

    test('Gộp chỉ điền hồ sơ còn trống', () async {
      final env = await _Env.create();
      await env.recommendations.setHeightCm(170);
      await env.prefs.setGoalSteps(9000);
      final p = await env.sync.previewImportJson(jsonEncode(_v1File()));
      await env.import(p, ImportMode.merge);
      expect(env.recommendations.heightCm, 170);
      expect(env.prefs.goalSteps, 9000);
      expect(env.prefs.gender, 'Nữ'); // trước đó trống
      expect(env.prefs.goalCaloriesIntake, 1800); // trước đó chưa đặt
    });

    test('bản ghi đã xóa (tombstone) được khôi phục khi gộp', () async {
      final env = await _Env.create();
      final text = jsonEncode(_v1File());
      await env.import(await env.sync.previewImportJson(text), ImportMode.merge);
      final r = env.records.get('rec_hr_1')!;
      await env.records.put(r.id, r.copyWith(isDeleted: true));

      final res = await env.import(
        await env.sync.previewImportJson(text),
        ImportMode.merge,
      );
      expect(res.updated[ImportSections.healthRecords], 1);
      expect(env.records.get('rec_hr_1')!.isDeleted, isFalse);
    });
  });

  group('Ghi đè (replace)', () {
    Future<void> seedLocal(_Env env) async {
      final uid = env.uid;
      final now = DateTime.now();
      final old = now.subtract(const Duration(days: 10));
      await env.records.put(
        'local_rec',
        HealthRecord(
          id: 'local_rec',
          userId: uid,
          type: HealthMetricType.weight,
          value: 60,
          unit: 'kg',
          measuredAt: old,
          createdAt: old,
          updatedAt: old,
          isSynced: true,
        ),
      );
      await env.meals.put(
        'local_meal',
        MealLog(
          id: 'local_meal',
          userId: uid,
          date: DateTime(old.year, old.month, old.day),
          mealType: 'sáng',
          name: 'Bánh mì',
          calories: 350,
          createdAt: old,
          updatedAt: old,
          isSynced: true,
        ),
      );
      final actId = DailyActivity.buildId(uid, old);
      await env.activities.put(
        actId,
        DailyActivity(
          id: actId,
          userId: uid,
          date: DateTime(old.year, old.month, old.day),
          steps: 8000,
          caloriesBurned: 320,
          caloriesEaten: 350,
          updatedAt: old,
        ),
      );
      await env.alerts.put(
        'local_alert',
        Alert(
          id: 'local_alert',
          userId: uid,
          recordId: 'local_rec',
          type: HealthMetricType.weight,
          level: 'high',
          message: 'x',
          value: 60,
          createdAt: old,
        ),
      );
      // Dữ liệu của tài khoản KHÁC trên cùng máy: không được đụng tới.
      await env.records.put(
        'other_rec',
        HealthRecord(
          id: 'other_rec',
          userId: 'someone_else',
          type: HealthMetricType.heartRate,
          value: 80,
          unit: 'bpm',
          measuredAt: old,
          createdAt: old,
          updatedAt: old,
        ),
      );
    }

    test('xóa dữ liệu cũ (tombstone records/meals) và nạp bản sao lưu', () async {
      final env = await _Env.create();
      await seedLocal(env);
      final uid = env.uid;
      final p = await env.sync.previewImportJson(jsonEncode(_v1File()));
      final r = await env.import(p, ImportMode.replace);

      expect(r.removed[ImportSections.healthRecords], 1);
      expect(r.removed[ImportSections.meals], 1);
      expect(r.removed[ImportSections.dailyActivities], 1);
      expect(r.removed[ImportSections.alerts], 1);
      expect(r.remoteCleanupComplete, isTrue); // local mode: không có cloud

      final tomb = env.records.get('local_rec')!;
      expect(tomb.isDeleted, isTrue);
      expect(tomb.isSynced, isFalse);
      expect(env.meals.get('local_meal')!.isDeleted, isTrue);
      expect(env.records.get('rec_bp_1')!.userId, uid);
      expect(env.records.get('other_rec')!.isDeleted, isFalse);
      expect(env.records.get('other_rec')!.userId, 'someone_else');

      final acts = env.activities.values.where((a) => a.userId == uid).toList();
      expect(acts.length, 1);
      expect(acts.single.steps, 3000);
      expect(env.alerts.containsKey('local_alert'), isFalse);
      expect(env.alerts.containsKey('alert_1'), isTrue);
      // Bản ghi hiển thị (không tính tombstone) khớp đúng tệp.
      final visible = env.records.values
          .where((x) => x.userId == uid && !x.isDeleted)
          .map((x) => x.id)
          .toSet();
      expect(visible, {'rec_bp_1', 'rec_hr_1'});
    });

    test('lỗi giữa chừng => rollback toàn bộ về trạng thái trước khi nhập', () async {
      final env = await _Env.create();
      await seedLocal(env);
      final uid = env.uid;
      await env.prefs.setGoalSteps(4321);
      final f = _v1File()
        ..['gamification'] = {
          'version': 1,
          'challenges': [
            {'id': 'c1', 'definitionId': 'steps_7d', 'progress': 10},
          ],
          'achievements': {},
        };
      final before = env.records.values.map((x) => x.toMap()).toList();
      final p = await env.sync.previewImportJson(jsonEncode(f));

      await expectLater(
        env.import(
          p,
          ImportMode.replace,
          importGamification: (data, replace) async {
            throw StateError('boom');
          },
        ),
        throwsA(isA<DataImportException>()),
      );

      expect(env.records.values.map((x) => x.toMap()).toList(), before);
      expect(env.records.get('local_rec')!.isDeleted, isFalse);
      expect(env.records.containsKey('rec_bp_1'), isFalse);
      expect(env.meals.get('local_meal')!.isDeleted, isFalse);
      expect(env.alerts.containsKey('local_alert'), isTrue);
      expect(env.activities.values.where((a) => a.userId == uid).single.steps, 8000);
      expect(env.prefs.goalSteps, 4321); // hồ sơ cũng được khôi phục
    });

    test('Ghi đè thay hồ sơ bằng giá trị trong tệp', () async {
      final env = await _Env.create();
      await env.recommendations.setHeightCm(180);
      await env.prefs.setGender('Nam');
      final p = await env.sync.previewImportJson(jsonEncode(_v1File()));
      await env.import(p, ImportMode.replace);
      expect(env.recommendations.heightCm, 165);
      expect(env.prefs.gender, 'Nữ');

      final env2 = await _Env.create();
      await env2.prefs.setGender('Nam');
      final p2 = await env2.sync.previewImportJson(jsonEncode(_v1File()));
      await env2.import(p2, ImportMode.replace, includeProfile: false);
      expect(env2.prefs.gender, 'Nam');
    });
  });

  group('Xuất v2 ↔ nhập', () {
    test('xuất giữ khóa v1 + thêm schemaVersion/gamification; nhập vòng tròn', () async {
      final src = await _Env.create();
      final p0 = await src.sync.previewImportJson(jsonEncode(_v1File()));
      await src.import(p0, ImportMode.merge);
      final uid = src.uid;
      final yesterday = DateTime.now().subtract(const Duration(days: 1));
      final actId = DailyActivity.buildId(uid, yesterday);
      await src.activities.put(
        actId,
        src.activities.get(actId)!.copyWith(distanceKm: 2.2, activeMinutes: 33),
      );
      await src.metaBox.put(
        GamificationMetaCodec.challengesKey(uid),
        jsonEncode([
          {'id': 'steps_7d_x', 'definitionId': 'steps_7d', 'progress': 1200},
        ]),
      );
      await src.metaBox.put(
        GamificationMetaCodec.achievementsKey(uid),
        jsonEncode({
          'first_1k': {'unlockedAt': '2026-01-01T08:00:00.000', 'value': 1000},
        }),
      );

      final export = src.sync.buildPersonalDataExport(
        prefs: src.prefs,
        recommendationService: src.recommendations,
        metaBox: src.metaBox,
      );
      for (final k in [
        'app',
        'exportedAt',
        'account',
        'profile',
        'healthRecords',
        'meals',
        'dailyActivities',
        'thresholds',
        'alerts',
        'recommendations',
      ]) {
        expect(export.containsKey(k), isTrue, reason: k);
      }
      expect(export['schemaVersion'], 2);
      expect(export['gamification'], isNotNull);
      final text = jsonEncode(export);

      final dst = await _Env.create();
      final p = await dst.sync.previewImportJson(text);
      expect(p.isValid, isTrue);
      expect(p.schemaVersion, 2);
      expect(p.hasGamification, isTrue);
      expect(p.warnings, isEmpty);
      await dst.import(p, ImportMode.replace);

      expect(dst.records.length, src.records.length);
      expect(dst.meals.length, src.meals.length);
      expect(dst.alerts.length, src.alerts.length);
      expect(dst.recs.length, src.recs.length);
      final dAct = dst.activities.get(DailyActivity.buildId(dst.uid, yesterday))!;
      expect(dAct.distanceKm, 2.2);
      expect(dAct.activeMinutes, 33);
      final gam = GamificationMetaCodec.read(dst.metaBox, dst.uid)!;
      expect((gam['challenges'] as List).single['progress'], 1200);
      expect((gam['achievements'] as Map).containsKey('first_1k'), isTrue);
    });

    test('gộp huy chương giữ thời điểm mở khóa sớm hơn', () async {
      final env = await _Env.create();
      final uid = env.uid;
      await env.metaBox.put(
        GamificationMetaCodec.achievementsKey(uid),
        jsonEncode({
          'a': {'unlockedAt': '2026-03-01T00:00:00.000'},
          'b': {'unlockedAt': '2026-03-01T00:00:00.000'},
        }),
      );
      await GamificationMetaCodec.write(env.metaBox, uid, {
        'version': 1,
        'challenges': [],
        'achievements': {
          'a': {'unlockedAt': '2026-01-01T00:00:00.000'},
          'b': {'unlockedAt': '2026-05-01T00:00:00.000'},
          'c': {'unlockedAt': '2026-02-01T00:00:00.000'},
        },
      }, replace: false);
      final m = GamificationMetaCodec.read(env.metaBox, uid)!['achievements'] as Map;
      expect(m['a']['unlockedAt'], '2026-01-01T00:00:00.000');
      expect(m['b']['unlockedAt'], '2026-03-01T00:00:00.000');
      expect(m.containsKey('c'), isTrue);
    });
  });

  group('An toàn & làm mới', () {
    test('tài khoản đổi sau khi xem trước => từ chối nhập', () async {
      final env = await _Env.create();
      final p = await env.sync.previewImportJson(jsonEncode(_v1File()));
      final stale = ImportPreview(
        isValid: true,
        schemaVersion: p.schemaVersion,
        targetUserId: 'another_uid',
        bundle: p.bundle,
      );
      await expectLater(
        env.import(stale, ImportMode.merge),
        throwsA(isA<DataImportException>()),
      );
      expect(env.records.isEmpty, isTrue);
    });

    test('nhập phát notifyLocalChanges qua remoteChanges để app làm mới', () async {
      final env = await _Env.create();
      final got = <String>[];
      final sub = env.sync.remoteChanges.listen(got.add);
      final p = await env.sync.previewImportJson(jsonEncode(_v1File()));
      await env.import(p, ImportMode.merge);
      await Future<void>.delayed(Duration.zero);
      await sub.cancel();
      expect(
        got.toSet(),
        containsAll(<String>[
          'health_records',
          'meals',
          'activities',
          'thresholds',
          'alerts',
          'recommendations',
          'profile',
        ]),
      );
    });

    test('syncAll không lỗi khi chưa cấu hình Firebase', () async {
      final env = await _Env.create();
      await expectLater(env.sync.syncAll(), completes);
      expect(env.sync.isSyncing, isFalse);
    });
  });
}
