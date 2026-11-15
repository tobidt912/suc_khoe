import 'package:hive/hive.dart';

import '../../alerts/data/alert_service.dart';
import '../../auth/data/auth_service.dart';
import '../../recommendations/data/recommendation_service.dart';
import 'health_record.dart';

class RecordRepository {
  RecordRepository({
    required Box<HealthRecord> box,
    required AuthService auth,
    required AlertService alerts,
  }) : _box = box,
       _auth = auth,
       _alerts = alerts;

  final Box<HealthRecord> _box;
  final AuthService _auth;
  final AlertService _alerts;

  /// Gắn sau khi tạo (RecommendationService cần đọc RecordRepository nên không truyền qua constructor).
  RecommendationService? recommendations;

  String get _uid => _auth.currentUserId ?? '';

  /// Lưu bản ghi (Hive), sau đó UC06: kiểm tra ngưỡng, và UC08: cập nhật đề xuất.
  Future<void> addRecord(HealthRecord r) async {
    await _box.put(r.id, r);
    await _alerts.checkRecord(r);
    final rec = recommendations;
    if (rec != null) {
      await rec.generateRecommendations(r.userId);
    }
  }

  List<HealthRecord> _query({
    HealthMetricType? type,
    DateTime? from,
    DateTime? to,
  }) {
    final uid = _uid;
    final list = _box.values.where((r) {
      if (r.userId != uid || r.isDeleted) return false;
      if (type != null && r.type != type) return false;
      if (from != null && r.measuredAt.isBefore(from)) return false;
      if (to != null && r.measuredAt.isAfter(to)) return false;
      return true;
    }).toList()..sort((a, b) => b.measuredAt.compareTo(a.measuredAt));
    return list;
  }

  Future<List<HealthRecord>> getRecords({
    HealthMetricType? type,
    DateTime? from,
    DateTime? to,
  }) async => _query(type: type, from: from, to: to);

  /// Xóa mềm: isDeleted = true (giữ tombstone để đồng bộ).
  Future<void> deleteRecord(String id) async {
    final r = _box.get(id);
    if (r == null) return;
    await _box.put(
      id,
      r.copyWith(isDeleted: true, isSynced: false, updatedAt: DateTime.now()),
    );
  }

  Stream<List<HealthRecord>> watchRecords({HealthMetricType? type}) async* {
    yield _query(type: type);
    await for (final _ in _box.watch()) {
      yield _query(type: type);
    }
  }
}
