import 'package:hive/hive.dart';

import '../../records/data/health_record.dart';

class Alert {
  /// Tiền tố chuẩn để nhận diện cảnh báo sớm (trong 10% sát ngưỡng),
  /// vẫn giữ [level] là `'high'` | `'low'` để tương thích Firestore rules hiện có.
  static const String earlyWarningPrefix = 'Cảnh báo sớm: ';

  final String id;
  final String userId;
  final String recordId;
  final HealthMetricType type;
  final String level; // 'high' | 'low'
  final String message;
  final double value;
  final bool isRead;
  final DateTime createdAt;

  const Alert({
    required this.id,
    required this.userId,
    required this.recordId,
    required this.type,
    required this.level,
    required this.message,
    required this.value,
    this.isRead = false,
    required this.createdAt,
  });

  /// `true` nếu đây là cảnh báo sớm (chỉ số gần chạm ngưỡng, chưa vượt ngưỡng).
  bool get isEarlyWarning => message.startsWith(earlyWarningPrefix);

  Alert copyWith({bool? isRead}) => Alert(
    id: id,
    userId: userId,
    recordId: recordId,
    type: type,
    level: level,
    message: message,
    value: value,
    isRead: isRead ?? this.isRead,
    createdAt: createdAt,
  );

  Map<String, dynamic> toMap() => {
    'id': id,
    'userId': userId,
    'recordId': recordId,
    'type': type.name,
    'level': level,
    'message': message,
    'value': value,
    'isRead': isRead,
    'createdAt': createdAt.millisecondsSinceEpoch,
  };

  factory Alert.fromMap(Map<dynamic, dynamic> m) => Alert(
    id: m['id'] as String,
    userId: m['userId'] as String,
    recordId: m['recordId'] as String,
    type: healthMetricTypeFromName(m['type'] as String),
    level: m['level'] as String,
    message: m['message'] as String,
    value: (m['value'] as num).toDouble(),
    isRead: (m['isRead'] as bool?) ?? false,
    createdAt: DateTime.fromMillisecondsSinceEpoch(m['createdAt'] as int),
  );
}

class AlertAdapter extends TypeAdapter<Alert> {
  @override
  final int typeId = 2;

  @override
  Alert read(BinaryReader reader) => Alert.fromMap(reader.readMap());

  @override
  void write(BinaryWriter writer, Alert obj) => writer.writeMap(obj.toMap());
}
