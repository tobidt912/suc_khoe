import 'dart:convert';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:hive/hive.dart';

import '../../features/activity/data/daily_activity.dart';
import '../../features/recommendations/data/recommendation_service.dart';
import '../../features/records/data/health_record.dart';
import '../utils/user_prefs.dart';
import 'sync_service.dart';

extension SyncDataManagement on SyncService {
  /// Gom toàn bộ dữ liệu local của tài khoản đang đăng nhập thành chuỗi JSON có định dạng.
  Map<String, dynamic> buildPersonalDataExport({
    required UserPrefs prefs,
    required RecommendationService recommendationService,
  }) {
    final uid = auth.currentUserId ?? '';
    final now = DateTime.now();

    final userRecords = records.values
        .where((r) => r.userId == uid && !r.isDeleted)
        .toList()
      ..sort((a, b) => b.measuredAt.compareTo(a.measuredAt));

    final userMeals = meals.values
        .where((m) => m.userId == uid && !m.isDeleted)
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

    final userActivities = activities.values
        .where((a) => a.userId == uid)
        .toList()
      ..sort((a, b) => b.date.compareTo(a.date));

    final userThresholds = thresholds.values
        .where((t) => t.userId == uid)
        .toList();

    final userAlerts = alerts.values.where((a) => a.userId == uid).toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

    final userRecs = recommendations.values
        .where((r) => r.userId == uid)
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

    return {
      'app': 'Sức Khỏe Tại Nhà',
      'exportedAt': now.toIso8601String(),
      'account': {
        'userId': uid,
        'email': auth.currentEmail ?? 'local_mode',
        'displayName': auth.currentDisplayName ?? '',
      },
      'profile': {
        'heightCm': recommendationService.heightCm,
        'gender': prefs.gender,
        'birthdate': prefs.birthdate,
        'activityLevel': prefs.activityLevel,
        'units': {
          'weight': prefs.weightUnit,
          'distance': prefs.distanceUnit,
          'temperature': prefs.tempUnit,
        },
        'goals': {
          'steps': prefs.goalSteps,
          'activeMinutes': prefs.goalActiveMinutes,
          'caloriesBurned': prefs.goalCaloriesBurned,
          'caloriesIntake': prefs.goalCaloriesIntake,
        },
      },
      'healthRecords': [
        for (final r in userRecords)
          {
            'id': r.id,
            'type': r.type.name,
            'label': r.type.label,
            'value': r.value,
            'systolic': r.systolic,
            'diastolic': r.diastolic,
            'unit': r.unit,
            'measuredAt': r.measuredAt.toIso8601String(),
            'note': r.note,
            'source': r.source,
          },
      ],
      'meals': [
        for (final m in userMeals)
          {
            'id': m.id,
            'date': DailyActivity.dateKey(m.date),
            'mealType': m.mealType,
            'name': m.name,
            'calories': m.calories,
            'createdAt': m.createdAt.toIso8601String(),
          },
      ],
      'dailyActivities': [
        for (final a in userActivities)
          {
            'id': a.id,
            'date': DailyActivity.dateKey(a.date),
            'steps': a.steps,
            'caloriesBurned': a.caloriesBurned,
            'caloriesEaten': a.caloriesEaten,
          },
      ],
      'thresholds': [
        for (final t in userThresholds)
          {
            'type': t.type.name,
            'min': t.min,
            'max': t.max,
            'enabled': t.enabled,
          },
      ],
      'alerts': [
        for (final a in userAlerts)
          {
            'id': a.id,
            'type': a.type.name,
            'level': a.level,
            'message': a.message,
            'value': a.value,
            'isRead': a.isRead,
            'createdAt': a.createdAt.toIso8601String(),
          },
      ],
      'recommendations': [
        for (final r in userRecs)
          {
            'id': r.id,
            'type': r.type,
            'title': r.title,
            'message': r.message,
            'isRead': r.isRead,
            'createdAt': r.createdAt.toIso8601String(),
          },
      ],
    };
  }

  /// Ghi dữ liệu xuất ra file JSON tạm trong thư mục hệ thống để chia sẻ hoặc kiểm chứng.
  Future<File> writePersonalDataExportFile({
    required UserPrefs prefs,
    required RecommendationService recommendationService,
  }) async {
    final map = buildPersonalDataExport(
      prefs: prefs,
      recommendationService: recommendationService,
    );
    final jsonString = const JsonEncoder.withIndent('  ').convert(map);
    final file = File(
      '${Directory.systemTemp.path}${Platform.pathSeparator}suc_khoe_du_lieu_ca_nhan.json',
    );
    await file.writeAsString(jsonString, flush: true);
    return file;
  }

  /// Xóa vĩnh viễn toàn bộ dữ liệu trên máy (7 Hive box) và dữ liệu Firestore của tài khoản hiện tại.
  Future<void> eraseAllPersonalData({required Box<dynamic> metaBox}) async {
    stopRealtime();
    final uid = auth.currentUserId;
    if (auth.isFirebaseConfigured && uid != null) {
      final db = FirebaseFirestore.instance;
      const cols = [
        'health_records',
        'meals',
        'activities',
        'thresholds',
        'alerts',
        'recommendations',
      ];
      for (final c in cols) {
        try {
          final snap = await db
              .collection(c)
              .where('userId', isEqualTo: uid)
              .get()
              .timeout(const Duration(seconds: 8));
          for (final doc in snap.docs) {
            await doc.reference.delete();
          }
        } catch (_) {
          // Bỏ qua lỗi mạng đơn lẻ để vẫn xóa sạch dữ liệu trên máy.
        }
        try {
          final subSnap = await db
              .collection('users')
              .doc(uid)
              .collection(c)
              .get()
              .timeout(const Duration(seconds: 8));
          for (final doc in subSnap.docs) {
            await doc.reference.delete();
          }
        } catch (_) {}
      }
    }
    await records.clear();
    await thresholds.clear();
    await alerts.clear();
    await activities.clear();
    await meals.clear();
    await recommendations.clear();
    await metaBox.clear();
  }
}
