import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:hive/hive.dart';

import '../../features/activity/data/daily_activity.dart';
import '../../features/activity/data/meal_log.dart';
import '../../features/alerts/data/alert.dart';
import '../../features/alerts/data/threshold.dart';
import '../../features/auth/data/auth_service.dart';
import '../../features/recommendations/data/recommendation.dart';
import '../../features/records/data/health_record.dart';

/// Đồng bộ Hive <-> Firestore (offline-first). Chỉ chạy khi Firebase đã cấu hình và đã đăng nhập.
/// Hive là nguồn chính; lỗi mạng KHÔNG làm app dừng, bản ghi giữ isSynced=false và thử lại lần sau.
class SyncService {
  SyncService({
    required this.auth,
    required this.records,
    required this.thresholds,
    required this.alerts,
    required this.activities,
    required this.meals,
    required this.recommendations,
  });

  final AuthService auth;
  final Box<HealthRecord> records;
  final Box<Threshold> thresholds;
  final Box<Alert> alerts;
  final Box<DailyActivity> activities;
  final Box<MealLog> meals;
  final Box<Recommendation> recommendations;

  static const Duration _timeout = Duration(seconds: 8);
  bool _running = false;
  bool _rerunRequested = false;
  Future<void>? _inFlight;

  bool get canSync => auth.isFirebaseConfigured && auth.currentUserId != null;

  /// `true` khi một lượt [syncAll] đang chạy.
  bool get isSyncing => _running;

  FirebaseFirestore get _db => FirebaseFirestore.instance;

  /// Đồng bộ 2 chiều. Nếu được gọi khi đang có lượt chạy, yêu cầu được XẾP HÀNG:
  /// lượt hiện tại sẽ chạy lại thêm đúng 1 vòng sau khi xong (để dữ liệu mới ghi
  /// trong lúc đang sync — vd. vừa nhập file — không bị bỏ sót), và Future trả về
  /// chỉ hoàn tất sau vòng chạy lại đó.
  Future<void> syncAll() {
    if (!canSync) return Future<void>.value();
    if (_running) {
      _rerunRequested = true;
      return _inFlight ?? Future<void>.value();
    }
    _running = true;
    final future = _runSyncLoop();
    _inFlight = future;
    return future;
  }

  Future<void> _runSyncLoop() async {
    try {
      do {
        _rerunRequested = false;
        final uid = auth.currentUserId;
        if (uid == null || !canSync) break;
        try {
          await _pullRecords(uid);
          await _pullMeals(uid);
          await _pushRecords(uid);
          await _pushMeals(uid);
          await _pushActivities(uid);
          await _pushThresholds(uid);
          await _pushAlerts(uid);
          await _pushRecommendations(uid);
        } catch (_) {
          // Offline hoặc lỗi quyền: giữ nguyên dữ liệu local, lần sau thử lại.
        }
      } while (_rerunRequested);
    } finally {
      _running = false;
      _rerunRequested = false;
      _inFlight = null;
    }
  }

  /// Phát tên collection đã thay đổi do thao tác LOCAL hàng loạt (vd. nhập dữ liệu)
  /// qua cùng luồng [remoteChanges] để app làm mới cubit/provider như khi có thay đổi remote.
  /// Ngoài 6 collection thật còn hỗ trợ pseudo-collection `'profile'` và `'gamification'`.
  void notifyLocalChanges(Iterable<String> collections) {
    if (_remoteChanges.isClosed) return;
    for (final c in collections.toSet()) {
      _remoteChanges.add(c);
    }
  }

  Timestamp _ts(DateTime d) => Timestamp.fromDate(d);

  Future<void> _pushRecords(String uid) async {
    for (final r
        in records.values
            .where((r) => r.userId == uid && !r.isSynced)
            .toList()) {
      await _db
          .collection('health_records')
          .doc(r.id)
          .set({
            'userId': r.userId,
            'type': r.type.name,
            'value': r.value,
            'systolic': r.systolic,
            'diastolic': r.diastolic,
            'unit': r.unit,
            'measuredAt': _ts(r.measuredAt),
            'note': r.note,
            'isDeleted': r.isDeleted,
            'updatedAt': _ts(r.updatedAt),
            'source': r.source,
          })
          .timeout(_timeout);
      await records.put(r.id, r.copyWith(isSynced: true));
    }
  }

  Future<void> _pushMeals(String uid) async {
    for (final m
        in meals.values.where((m) => m.userId == uid && !m.isSynced).toList()) {
      await _db
          .collection('meals')
          .doc(m.id)
          .set({
            'userId': m.userId,
            'date': DailyActivity.dateKey(m.date),
            'mealType': m.mealType,
            'name': m.name,
            'calories': m.calories,
            'createdAt': _ts(m.createdAt),
            'isDeleted': m.isDeleted,
            'updatedAt': _ts(m.updatedAt),
          })
          .timeout(_timeout);
      await meals.put(
        m.id,
        MealLog(
          id: m.id,
          userId: m.userId,
          date: m.date,
          mealType: m.mealType,
          name: m.name,
          calories: m.calories,
          createdAt: m.createdAt,
          updatedAt: m.updatedAt,
          isDeleted: m.isDeleted,
          isSynced: true,
        ),
      );
    }
  }

  Future<void> _pushActivities(String uid) async {
    for (final a
        in activities.values
            .where((a) => a.userId == uid && !a.isSynced)
            .toList()) {
      await _db
          .collection('activities')
          .doc(a.id)
          .set({
            'userId': a.userId,
            'date': DailyActivity.dateKey(a.date),
            'steps': a.steps,
            'caloriesBurned': a.caloriesBurned,
            'caloriesEaten': a.caloriesEaten,
            'updatedAt': _ts(a.updatedAt),
          })
          .timeout(_timeout);
      await activities.put(a.id, a.copyWith(isSynced: true));
    }
  }

  Future<void> _pushThresholds(String uid) async {
    for (final t in thresholds.values.where((t) => t.userId == uid)) {
      await _db
          .collection('thresholds')
          .doc(t.id)
          .set({
            'userId': t.userId,
            'type': t.type.name,
            'min': t.min,
            'max': t.max,
            'enabled': t.enabled,
          })
          .timeout(_timeout);
    }
  }

  Future<void> _pushAlerts(String uid) async {
    for (final a in alerts.values.where((a) => a.userId == uid)) {
      await _db
          .collection('alerts')
          .doc(a.id)
          .set({
            'userId': a.userId,
            'recordId': a.recordId,
            'type': a.type.name,
            'level': a.level,
            'message': a.message,
            'value': a.value,
            'isRead': a.isRead,
            'createdAt': _ts(a.createdAt),
          })
          .timeout(_timeout);
    }
  }

  Future<void> _pushRecommendations(String uid) async {
    for (final r in recommendations.values.where((r) => r.userId == uid)) {
      await _db
          .collection('recommendations')
          .doc(r.id)
          .set({
            'userId': r.userId,
            'type': r.type,
            'title': r.title,
            'message': r.message,
            'createdAt': _ts(r.createdAt),
            'isRead': r.isRead,
          })
          .timeout(_timeout);
    }
  }

  Future<void> _pullRecords(String uid) async {
    final snap = await _db
        .collection('health_records')
        .where('userId', isEqualTo: uid)
        .get()
        .timeout(_timeout);
    for (final doc in snap.docs) {
      final d = doc.data();
      final remoteUpdated = (d['updatedAt'] as Timestamp).toDate();
      final local = records.get(doc.id);
      if (local != null && !local.updatedAt.isBefore(remoteUpdated)) continue;
      await records.put(
        doc.id,
        HealthRecord(
          id: doc.id,
          userId: uid,
          type: healthMetricTypeFromName(d['type'] as String),
          value: (d['value'] as num?)?.toDouble(),
          systolic: (d['systolic'] as num?)?.toInt(),
          diastolic: (d['diastolic'] as num?)?.toInt(),
          unit: d['unit'] as String,
          measuredAt: (d['measuredAt'] as Timestamp).toDate(),
          note: d['note'] as String?,
          createdAt: (d['measuredAt'] as Timestamp).toDate(),
          updatedAt: remoteUpdated,
          isDeleted: (d['isDeleted'] as bool?) ?? false,
          isSynced: true,
          source: (d['source'] as String?) ?? 'manual',
        ),
      );
    }
  }

  Future<void> _pullMeals(String uid) async {
    final snap = await _db
        .collection('meals')
        .where('userId', isEqualTo: uid)
        .get()
        .timeout(_timeout);
    for (final doc in snap.docs) {
      final d = doc.data();
      final remoteUpdated = (d['updatedAt'] as Timestamp).toDate();
      final local = meals.get(doc.id);
      if (local != null && !local.updatedAt.isBefore(remoteUpdated)) continue;
      final parts = (d['date'] as String).split('-').map(int.parse).toList();
      await meals.put(
        doc.id,
        MealLog(
          id: doc.id,
          userId: uid,
          date: DateTime(parts[0], parts[1], parts[2]),
          mealType: d['mealType'] as String,
          name: d['name'] as String,
          calories: (d['calories'] as num).toDouble(),
          createdAt: (d['createdAt'] as Timestamp).toDate(),
          updatedAt: remoteUpdated,
          isDeleted: (d['isDeleted'] as bool?) ?? false,
          isSynced: true,
        ),
      );
    }
  }

  // ---------------------------------------------------------------------------
  // Realtime (Firestore -> Hive). Chiều đẩy vẫn do syncAll() đảm nhiệm.
  // ---------------------------------------------------------------------------

  static const Duration _retryDelay = Duration(seconds: 10);
  static const List<String> _collections = [
    'health_records',
    'meals',
    'activities',
    'thresholds',
    'alerts',
    'recommendations',
  ];

  final Map<String, StreamSubscription<QuerySnapshot<Map<String, dynamic>>>>
  _subs = {};
  final Map<String, Timer> _retryTimers = {};
  final StreamController<String> _remoteChanges =
      StreamController<String>.broadcast();
  String? _realtimeUid;

  /// Phát tên collection (vd. 'health_records') sau khi đã áp xong một đợt thay đổi remote vào Hive.
  Stream<String> get remoteChanges => _remoteChanges.stream;

  String? get realtimeUid => _realtimeUid;

  /// Mở 1 listener cho mỗi collection, lọc theo uid hiện tại. Gọi lại nhiều lần an toàn:
  /// cùng uid thì giữ nguyên, khác uid thì hủy bộ cũ rồi mở bộ mới.
  void startRealtime() {
    if (!canSync) {
      stopRealtime();
      return;
    }
    final uid = auth.currentUserId!;
    if (_realtimeUid == uid && _subs.length == _collections.length) return;
    stopRealtime();
    _realtimeUid = uid;
    for (final c in _collections) {
      _listen(c, uid);
    }
  }

  /// Hủy toàn bộ listener (đăng xuất / dispose / đổi tài khoản).
  void stopRealtime() {
    for (final s in _subs.values) {
      s.cancel();
    }
    _subs.clear();
    for (final t in _retryTimers.values) {
      t.cancel();
    }
    _retryTimers.clear();
    _realtimeUid = null;
  }

  Future<void> dispose() async {
    stopRealtime();
    await _remoteChanges.close();
  }

  void _listen(String collection, String uid) {
    _retryTimers.remove(collection)?.cancel();
    var first = true;
    try {
      _subs[collection] = _db
          .collection(collection)
          .where('userId', isEqualTo: uid)
          .snapshots()
          .listen(
            (snap) async {
              // Bỏ qua nếu listener này đã thuộc về uid cũ.
              if (_realtimeUid != uid || auth.currentUserId != uid) return;
              final isFirst = first;
              first = false;
              var changed = false;
              for (final change in snap.docChanges) {
                if (change.doc.metadata.hasPendingWrites) {
                  continue; // echo của ghi local
                }
                try {
                  if (change.type == DocumentChangeType.removed) {
                    changed |= await _applyRemoved(collection, change.doc.id);
                  } else {
                    final d = change.doc.data();
                    if (d == null) continue;
                    changed |= await _applyRemote(
                      collection,
                      change.doc.id,
                      d,
                      uid,
                      isFirst,
                    );
                  }
                } catch (_) {
                  // Document hỏng/thiếu field: bỏ qua, giữ dữ liệu local.
                }
              }
              if (changed && !_remoteChanges.isClosed && _realtimeUid == uid) {
                _remoteChanges.add(collection);
              }
            },
            onError: (_) => _scheduleRetry(collection, uid),
            cancelOnError: true,
          );
    } catch (_) {
      _scheduleRetry(collection, uid);
    }
  }

  void _scheduleRetry(String collection, String uid) {
    _subs.remove(collection)?.cancel();
    if (_realtimeUid != uid) return;
    _retryTimers[collection]?.cancel();
    _retryTimers[collection] = Timer(_retryDelay, () {
      _retryTimers.remove(collection);
      if (_realtimeUid == uid && canSync && auth.currentUserId == uid) {
        _listen(collection, uid);
      }
    });
  }

  /// Document bị xóa hẳn trên Firestore: chỉ xóa bản local đã đồng bộ (isSynced == true).
  Future<bool> _applyRemoved(String collection, String id) async {
    switch (collection) {
      case 'health_records':
        final l = records.get(id);
        if (l == null || !l.isSynced) return false;
        await records.delete(id);
        return true;
      case 'meals':
        final l = meals.get(id);
        if (l == null || !l.isSynced) return false;
        await meals.delete(id);
        return true;
      case 'activities':
        final l = activities.get(id);
        if (l == null || !l.isSynced) return false;
        await activities.delete(id);
        return true;
      case 'thresholds':
        if (!thresholds.containsKey(id)) return false;
        await thresholds.delete(id);
        return true;
      case 'alerts':
        if (!alerts.containsKey(id)) return false;
        await alerts.delete(id);
        return true;
      case 'recommendations':
        if (!recommendations.containsKey(id)) return false;
        await recommendations.delete(id);
        return true;
    }
    return false;
  }

  /// Áp 1 document remote vào Hive bằng box.put trực tiếp (không qua cubit/repository).
  Future<bool> _applyRemote(
    String collection,
    String id,
    Map<String, dynamic> d,
    String uid,
    bool isFirstSnapshot,
  ) async {
    switch (collection) {
      case 'health_records':
        return _applyRecord(id, d, uid);
      case 'meals':
        return _applyMeal(id, d, uid);
      case 'activities':
        return _applyActivity(id, d, uid);
      case 'thresholds':
        return _applyThreshold(id, d, uid, isFirstSnapshot);
      case 'alerts':
        return _applyAlert(id, d, uid, isFirstSnapshot);
      case 'recommendations':
        return _applyRecommendation(id, d, uid, isFirstSnapshot);
    }
    return false;
  }

  Future<bool> _applyRecord(
    String id,
    Map<String, dynamic> d,
    String uid,
  ) async {
    final remoteUpdated = (d['updatedAt'] as Timestamp).toDate();
    final local = records.get(id);
    if (local != null &&
        (!local.isSynced || !local.updatedAt.isBefore(remoteUpdated))) {
      return false;
    }
    await records.put(
      id,
      HealthRecord(
        id: id,
        userId: uid,
        type: healthMetricTypeFromName(d['type'] as String),
        value: (d['value'] as num?)?.toDouble(),
        systolic: (d['systolic'] as num?)?.toInt(),
        diastolic: (d['diastolic'] as num?)?.toInt(),
        unit: d['unit'] as String,
        measuredAt: (d['measuredAt'] as Timestamp).toDate(),
        note: d['note'] as String?,
        createdAt: (d['measuredAt'] as Timestamp).toDate(),
        updatedAt: remoteUpdated,
        isDeleted: (d['isDeleted'] as bool?) ?? false,
        isSynced: true,
        source: (d['source'] as String?) ?? 'manual',
      ),
    );
    return true;
  }

  Future<bool> _applyMeal(String id, Map<String, dynamic> d, String uid) async {
    final remoteUpdated = (d['updatedAt'] as Timestamp).toDate();
    final local = meals.get(id);
    if (local != null &&
        (!local.isSynced || !local.updatedAt.isBefore(remoteUpdated))) {
      return false;
    }
    final parts = (d['date'] as String).split('-').map(int.parse).toList();
    await meals.put(
      id,
      MealLog(
        id: id,
        userId: uid,
        date: DateTime(parts[0], parts[1], parts[2]),
        mealType: d['mealType'] as String,
        name: d['name'] as String,
        calories: (d['calories'] as num).toDouble(),
        createdAt: (d['createdAt'] as Timestamp).toDate(),
        updatedAt: remoteUpdated,
        isDeleted: (d['isDeleted'] as bool?) ?? false,
        isSynced: true,
      ),
    );
    return true;
  }

  Future<bool> _applyActivity(
    String id,
    Map<String, dynamic> d,
    String uid,
  ) async {
    final remoteUpdated = (d['updatedAt'] as Timestamp).toDate();
    final local = activities.get(id);
    if (local != null &&
        (!local.isSynced || !local.updatedAt.isBefore(remoteUpdated))) {
      return false;
    }
    final parts = (d['date'] as String).split('-').map(int.parse).toList();
    await activities.put(
      id,
      DailyActivity(
        id: id,
        userId: uid,
        date: DateTime(parts[0], parts[1], parts[2]),
        steps: (d['steps'] as num).toInt(),
        caloriesBurned: (d['caloriesBurned'] as num).toDouble(),
        caloriesEaten: (d['caloriesEaten'] as num).toDouble(),
        updatedAt: remoteUpdated,
        isSynced: true,
        // distanceKm / activeMinutes chỉ có ở Hive (không lên Firestore):
        // giữ giá trị local để remote không ghi đè mất.
        distanceKm: local?.distanceKm ?? 0,
        activeMinutes: local?.activeMinutes ?? 0,
      ),
    );
    return true;
  }

  // thresholds / alerts / recommendations không có updatedAt & isSynced trong model.
  // Để không ghi đè thay đổi local chưa kịp đẩy: ở snapshot đầu tiên chỉ thêm doc còn thiếu;
  // các snapshot sau (thay đổi thật từ nơi khác) ghi đè bản local.

  Future<bool> _applyThreshold(
    String id,
    Map<String, dynamic> d,
    String uid,
    bool isFirst,
  ) async {
    final local = thresholds.get(id);
    if (local != null && isFirst) return false;
    final remote = Threshold(
      id: id,
      userId: uid,
      type: healthMetricTypeFromName(d['type'] as String),
      min: (d['min'] as num).toDouble(),
      max: (d['max'] as num).toDouble(),
      enabled: (d['enabled'] as bool?) ?? true,
    );
    if (local != null &&
        local.min == remote.min &&
        local.max == remote.max &&
        local.enabled == remote.enabled) {
      return false;
    }
    await thresholds.put(id, remote);
    return true;
  }

  Future<bool> _applyAlert(
    String id,
    Map<String, dynamic> d,
    String uid,
    bool isFirst,
  ) async {
    final local = alerts.get(id);
    if (local != null && isFirst) return false;
    final remoteRead = (d['isRead'] as bool?) ?? false;
    // isRead chỉ đi một chiều (chưa đọc -> đã đọc) nên không để remote làm mất trạng thái đã đọc local.
    final isRead = remoteRead || (local?.isRead ?? false);
    if (local != null && local.isRead == isRead) return false;
    await alerts.put(
      id,
      Alert(
        id: id,
        userId: uid,
        recordId: d['recordId'] as String,
        type: healthMetricTypeFromName(d['type'] as String),
        level: d['level'] as String,
        message: d['message'] as String,
        value: (d['value'] as num).toDouble(),
        isRead: isRead,
        createdAt: (d['createdAt'] as Timestamp).toDate(),
      ),
    );
    return true;
  }

  Future<bool> _applyRecommendation(
    String id,
    Map<String, dynamic> d,
    String uid,
    bool isFirst,
  ) async {
    final local = recommendations.get(id);
    if (local != null && isFirst) return false;
    final remoteRead = (d['isRead'] as bool?) ?? false;
    final isRead = remoteRead || (local?.isRead ?? false);
    if (local != null && local.isRead == isRead) return false;
    await recommendations.put(
      id,
      Recommendation(
        id: id,
        userId: uid,
        type: d['type'] as String,
        title: d['title'] as String,
        message: d['message'] as String,
        createdAt: (d['createdAt'] as Timestamp).toDate(),
        isRead: isRead,
      ),
    );
    return true;
  }
}
