import 'package:hive/hive.dart';

enum HealthMetricType {
  bloodPressure,
  heartRate,
  bloodGlucose,
  temperature,
  weight,
}

extension HealthMetricTypeX on HealthMetricType {
  String get label {
    switch (this) {
      case HealthMetricType.bloodPressure:
        return 'Huyết áp';
      case HealthMetricType.heartRate:
        return 'Nhịp tim';
      case HealthMetricType.bloodGlucose:
        return 'Đường huyết';
      case HealthMetricType.temperature:
        return 'Nhiệt độ';
      case HealthMetricType.weight:
        return 'Cân nặng';
    }
  }

  String get unit {
    switch (this) {
      case HealthMetricType.bloodPressure:
        return 'mmHg';
      case HealthMetricType.heartRate:
        return 'bpm';
      case HealthMetricType.bloodGlucose:
        return 'mg/dL';
      case HealthMetricType.temperature:
        return '°C';
      case HealthMetricType.weight:
        return 'kg';
    }
  }

  /// Huyết áp: "120/80" (chưa kèm đơn vị). Các loại khác: giá trị + đơn vị, VD "72 bpm".
  String displayValue(HealthRecord r) {
    if (this == HealthMetricType.bloodPressure) {
      return '${r.systolic ?? '-'}/${r.diastolic ?? '-'}';
    }
    final v = r.value;
    if (v == null) return '-';
    final text =
        v == v.roundToDouble() &&
            this != HealthMetricType.temperature &&
            this != HealthMetricType.weight
        ? v.toStringAsFixed(0)
        : v.toStringAsFixed(1);
    return '$text $unit';
  }
}

HealthMetricType healthMetricTypeFromName(String name) {
  return HealthMetricType.values.firstWhere(
    (t) => t.name == name,
    orElse: () => HealthMetricType.heartRate,
  );
}

class HealthRecord {
  final String id;
  final String userId;
  final HealthMetricType type;
  final double? value;
  final int? systolic;
  final int? diastolic;
  final String unit;
  final DateTime measuredAt;
  final String? note;
  final DateTime createdAt;
  final DateTime updatedAt;
  final bool isDeleted;
  final bool isSynced;
  final String source; // 'ocr' | 'manual' | 'sensor'

  const HealthRecord({
    required this.id,
    required this.userId,
    required this.type,
    this.value,
    this.systolic,
    this.diastolic,
    required this.unit,
    required this.measuredAt,
    this.note,
    required this.createdAt,
    required this.updatedAt,
    this.isDeleted = false,
    this.isSynced = false,
    this.source = 'manual',
  });

  HealthRecord copyWith({
    double? value,
    int? systolic,
    int? diastolic,
    String? note,
    DateTime? updatedAt,
    bool? isDeleted,
    bool? isSynced,
    String? source,
  }) {
    return HealthRecord(
      id: id,
      userId: userId,
      type: type,
      value: value ?? this.value,
      systolic: systolic ?? this.systolic,
      diastolic: diastolic ?? this.diastolic,
      unit: unit,
      measuredAt: measuredAt,
      note: note ?? this.note,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      isDeleted: isDeleted ?? this.isDeleted,
      isSynced: isSynced ?? this.isSynced,
      source: source ?? this.source,
    );
  }

  Map<String, dynamic> toMap() => {
    'id': id,
    'userId': userId,
    'type': type.name,
    'value': value,
    'systolic': systolic,
    'diastolic': diastolic,
    'unit': unit,
    'measuredAt': measuredAt.millisecondsSinceEpoch,
    'note': note,
    'createdAt': createdAt.millisecondsSinceEpoch,
    'updatedAt': updatedAt.millisecondsSinceEpoch,
    'isDeleted': isDeleted,
    'isSynced': isSynced,
    'source': source,
  };

  factory HealthRecord.fromMap(Map<dynamic, dynamic> m) => HealthRecord(
    id: m['id'] as String,
    userId: m['userId'] as String,
    type: healthMetricTypeFromName(m['type'] as String),
    value: (m['value'] as num?)?.toDouble(),
    systolic: (m['systolic'] as num?)?.toInt(),
    diastolic: (m['diastolic'] as num?)?.toInt(),
    unit: m['unit'] as String,
    measuredAt: DateTime.fromMillisecondsSinceEpoch(m['measuredAt'] as int),
    note: m['note'] as String?,
    createdAt: DateTime.fromMillisecondsSinceEpoch(m['createdAt'] as int),
    updatedAt: DateTime.fromMillisecondsSinceEpoch(m['updatedAt'] as int),
    isDeleted: (m['isDeleted'] as bool?) ?? false,
    isSynced: (m['isSynced'] as bool?) ?? false,
    source: (m['source'] as String?) ?? 'manual',
  );
}

class HealthRecordAdapter extends TypeAdapter<HealthRecord> {
  @override
  final int typeId = 0;

  @override
  HealthRecord read(BinaryReader reader) =>
      HealthRecord.fromMap(reader.readMap());

  @override
  void write(BinaryWriter writer, HealthRecord obj) =>
      writer.writeMap(obj.toMap());
}
