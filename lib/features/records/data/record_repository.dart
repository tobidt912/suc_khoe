import 'package:hive/hive.dart';

import '../../alerts/data/alert_service.dart';
import '../../auth/data/auth_service.dart';
import '../../recommendations/data/recommendation_service.dart';
import 'health_record.dart';

enum RecordWriteResult { saved, savedWithWarning }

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

  /// Ghi các chỉ số cùng lần đo trước khi tạo cảnh báo và đề xuất.
  /// Sau khi Hive ghi thành công, lỗi cập nhật không được yêu cầu lưu lại.
  Future<RecordWriteResult> addRecord(
    HealthRecord r, {
    HealthRecord? pulse,
  }) async {
    final entries = [r, ?pulse];
    await _box.putAll({for (final item in entries) item.id: item});
    var result = RecordWriteResult.saved;
    for (final item in entries) {
      try {
        await _alerts.checkRecord(item);
      } catch (_) {
        result = RecordWriteResult.savedWithWarning;
      }
    }
    try {
      await recommendations?.generateRecommendations(r.userId);
    } catch (_) {
      result = RecordWriteResult.savedWithWarning;
    }
    return result;
  }

  /// Một lượt đọc cho các màn chỉ cần số đo gần nhất của từng loại.
  Map<HealthMetricType, HealthRecord> latestByType() {
    final uid = _uid;
    final latest = <HealthMetricType, HealthRecord>{};
    for (final r in _box.values) {
      if (r.userId != uid || r.isDeleted) continue;
      final previous = latest[r.type];
      if (previous == null ||
          r.measuredAt.isAfter(previous.measuredAt) ||
          (r.measuredAt == previous.measuredAt &&
              r.createdAt.isAfter(previous.createdAt))) {
        latest[r.type] = r;
      }
    }
    return latest;
  }

  Stream<Map<HealthMetricType, HealthRecord>> watchLatestByType() async* {
    yield latestByType();
    await for (final _ in _box.watch()) {
      yield latestByType();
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
    if (r == null || r.userId != _uid || r.isDeleted) return;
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
