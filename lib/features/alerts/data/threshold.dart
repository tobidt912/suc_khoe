import 'package:hive/hive.dart';

import '../../records/data/health_record.dart';

class Threshold {
  final String id; // "userId_type"
  final String userId;
  final HealthMetricType type;
  final double min;
  final double max;
  final bool enabled;

  const Threshold({
    required this.id,
    required this.userId,
    required this.type,
    required this.min,
    required this.max,
    required this.enabled,
  });

  static String buildId(String userId, HealthMetricType type) =>
      '${userId}_${type.name}';

  Threshold copyWith({double? min, double? max, bool? enabled}) => Threshold(
    id: id,
    userId: userId,
    type: type,
    min: min ?? this.min,
    max: max ?? this.max,
    enabled: enabled ?? this.enabled,
  );

  Map<String, dynamic> toMap() => {
    'id': id,
    'userId': userId,
    'type': type.name,
    'min': min,
    'max': max,
    'enabled': enabled,
  };

  factory Threshold.fromMap(Map<dynamic, dynamic> m) => Threshold(
    id: m['id'] as String,
    userId: m['userId'] as String,
    type: healthMetricTypeFromName(m['type'] as String),
    min: (m['min'] as num).toDouble(),
    max: (m['max'] as num).toDouble(),
    enabled: (m['enabled'] as bool?) ?? true,
  );
}

class ThresholdAdapter extends TypeAdapter<Threshold> {
  @override
  final int typeId = 1;

  @override
  Threshold read(BinaryReader reader) => Threshold.fromMap(reader.readMap());

  @override
  void write(BinaryWriter writer, Threshold obj) =>
      writer.writeMap(obj.toMap());
}
