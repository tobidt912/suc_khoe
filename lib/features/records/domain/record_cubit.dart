import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:uuid/uuid.dart';

import '../../../core/utils/validators.dart';
import '../../auth/data/auth_service.dart';
import '../data/health_record.dart';
import '../data/record_repository.dart';

abstract class RecordState {
  const RecordState();
}

class RecordInitial extends RecordState {
  const RecordInitial();
}

class RecordLoading extends RecordState {
  const RecordLoading();
}

class RecordLoaded extends RecordState {
  final List<HealthRecord> records;
  const RecordLoaded(this.records);
}

class RecordError extends RecordState {
  final String message;
  const RecordError(this.message);
}

class RecordCubit extends Cubit<RecordState> {
  RecordCubit(this._repo, this._auth) : super(const RecordInitial());

  final RecordRepository _repo;
  final AuthService _auth;

  /// Gọi sau khi dữ liệu thay đổi (để Dashboard cập nhật cảnh báo + đề xuất).
  Future<void> Function()? onDataChanged;

  HealthMetricType? _type;
  DateTime? _from;
  DateTime? _to;

  RecordRepository get repository => _repo;

  Future<void> load({
    HealthMetricType? type,
    DateTime? from,
    DateTime? to,
  }) async {
    _type = type;
    _from = from;
    _to = to;
    emit(const RecordLoading());
    await _fetch();
  }

  /// Tải lại theo bộ lọc hiện tại (dùng khi dữ liệu remote vừa được áp vào Hive).
  Future<void> refresh() => _fetch();

  Future<void> _fetch() async {
    try {
      final records = await _repo.getRecords(type: _type, from: _from, to: _to);
      emit(RecordLoaded(records));
    } catch (_) {
      emit(const RecordError('Không thể tải lịch sử chỉ số'));
    }
  }

  Future<({bool saved, String message})> addRecord({
    required HealthMetricType type,
    int? systolic,
    int? diastolic,
    double? value,
    int? pulse,
    String? pulseSource,
    required DateTime measuredAt,
    String? note,
    String source = 'manual',
  }) async {
    final error =
        validateRecord(
          type,
          systolic: systolic,
          diastolic: diastolic,
          value: value,
        ) ??
        (pulse == null
            ? null
            : validateRecord(
                HealthMetricType.heartRate,
                value: pulse.toDouble(),
              ));
    if (error != null) return (saved: false, message: error);
    final uid = _auth.currentUserId;
    if (uid == null) return (saved: false, message: 'Bạn chưa đăng nhập');
    final now = DateTime.now();
    final record = HealthRecord(
      id: const Uuid().v4(),
      userId: uid,
      type: type,
      value: type == HealthMetricType.bloodPressure ? null : value,
      systolic: type == HealthMetricType.bloodPressure ? systolic : null,
      diastolic: type == HealthMetricType.bloodPressure ? diastolic : null,
      unit: type.unit,
      measuredAt: measuredAt,
      note: (note == null || note.trim().isEmpty) ? null : note.trim(),
      createdAt: now,
      updatedAt: now,
      source: source,
    );
    final heartRate = type == HealthMetricType.bloodPressure && pulse != null
        ? HealthRecord(
            id: const Uuid().v4(),
            userId: uid,
            type: HealthMetricType.heartRate,
            value: pulse.toDouble(),
            unit: HealthMetricType.heartRate.unit,
            measuredAt: measuredAt,
            createdAt: now,
            updatedAt: now,
            source: pulseSource ?? source,
          )
        : null;
    RecordWriteResult result;
    try {
      result = await _repo.addRecord(record, pulse: heartRate);
    } catch (_) {
      return (saved: false, message: 'Không thể lưu chỉ số');
    }

    try {
      await _fetch();
      await onDataChanged?.call();
    } catch (_) {
      result = RecordWriteResult.savedWithWarning;
    }
    if (result == RecordWriteResult.savedWithWarning || state is RecordError) {
      return (
        saved: true,
        message: 'Đã lưu chỉ số. Một số dữ liệu liên quan chưa được cập nhật.',
      );
    }
    return (saved: true, message: 'Đã lưu chỉ số');
  }

  Future<void> deleteRecord(String id) async {
    try {
      await _repo.deleteRecord(id);
      await _fetch();
      await onDataChanged?.call();
    } catch (_) {
      emit(const RecordError('Không thể xóa bản ghi'));
    }
  }
}
