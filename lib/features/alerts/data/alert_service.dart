import 'package:hive/hive.dart';
import 'package:uuid/uuid.dart';

import '../../auth/data/auth_service.dart';
import '../../records/data/health_record.dart';
import 'alert.dart';
import 'threshold_service.dart';

class AlertService {
  AlertService({
    required Box<Alert> box,
    required AuthService auth,
    required ThresholdService thresholds,
  }) : _box = box,
       _auth = auth,
       _thresholds = thresholds;

  final Box<Alert> _box;
  final AuthService _auth;
  final ThresholdService _thresholds;
  static const Uuid _uuid = Uuid();

  String get _uid => _auth.currentUserId ?? '';

  String _num(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

  /// So bản ghi với ngưỡng của người dùng; tạo cảnh báo đỏ nếu vượt ngưỡng,
  /// hoặc cảnh báo sớm nếu nằm trong vùng 10% sát ngưỡng trên/dưới.
  Future<List<Alert>> checkRecord(HealthRecord r) async {
    final threshold = await _thresholds.getThreshold(r.type);
    if (threshold == null || !threshold.enabled) return [];

    final created = <Alert>[];

    Alert make(String level, String message, double value) => Alert(
      id: _uuid.v4(),
      userId: r.userId,
      recordId: r.id,
      type: r.type,
      level: level,
      message: message,
      value: value,
      createdAt: DateTime.now(),
    );

    void evaluate({
      required double v,
      required double min,
      required double max,
      required String label,
      required String unit,
      required EarlyWarningRange early,
    }) {
      if (v > max) {
        created.add(
          make('high', '$label ${_num(v)} $unit vượt ngưỡng ${_num(max)}', v),
        );
      } else if (v < min) {
        created.add(
          make(
            'low',
            '$label ${_num(v)} $unit thấp hơn ngưỡng ${_num(min)}',
            v,
          ),
        );
      } else if (early.highWarningAt != null && v >= early.highWarningAt!) {
        created.add(
          make(
            'high',
            '${Alert.earlyWarningPrefix}$label ${_num(v)} $unit gần ngưỡng trên (${_num(max)})',
            v,
          ),
        );
      } else if (early.lowWarningAt != null && v <= early.lowWarningAt!) {
        created.add(
          make(
            'low',
            '${Alert.earlyWarningPrefix}$label ${_num(v)} $unit gần ngưỡng dưới (${_num(min)})',
            v,
          ),
        );
      }
    }

    if (r.type == HealthMetricType.bloodPressure) {
      final sys = r.systolic?.toDouble();
      final dia = r.diastolic?.toDouble();
      if (sys != null) {
        evaluate(
          v: sys,
          min: threshold.min,
          max: threshold.max,
          label: 'Huyết áp tâm thu',
          unit: 'mmHg',
          early: ThresholdService.earlyWarningRange(
            HealthMetricType.bloodPressure,
            min: threshold.min,
            max: threshold.max,
          ),
        );
      }
      if (dia != null) {
        evaluate(
          v: dia,
          min: ThresholdService.diastolicMin,
          max: ThresholdService.diastolicMax,
          label: 'Huyết áp tâm trương',
          unit: 'mmHg',
          early: ThresholdService.earlyWarningRange(
            HealthMetricType.bloodPressure,
            min: ThresholdService.diastolicMin,
            max: ThresholdService.diastolicMax,
          ),
        );
      }
    } else {
      final v = r.value;
      if (v != null) {
        evaluate(
          v: v,
          min: threshold.min,
          max: threshold.max,
          label: r.type.label,
          unit: r.type.unit,
          early: ThresholdService.earlyWarningRange(
            r.type,
            min: threshold.min,
            max: threshold.max,
          ),
        );
      }
    }

    for (final a in created) {
      await _box.put(a.id, a);
    }
    return created;
  }

  List<Alert> _read({bool unreadOnly = false}) {
    final uid = _uid;
    final list =
        _box.values
            .where((a) => a.userId == uid && (!unreadOnly || !a.isRead))
            .toList()
          ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  Future<List<Alert>> getAlerts({bool unreadOnly = false}) async =>
      _read(unreadOnly: unreadOnly);

  Future<void> markRead(String id) async {
    final a = _box.get(id);
    if (a != null && !a.isRead) {
      await _box.put(id, a.copyWith(isRead: true));
    }
  }

  Stream<List<Alert>> watchAlerts() async* {
    yield _read();
    await for (final _ in _box.watch()) {
      yield _read();
    }
  }
}
