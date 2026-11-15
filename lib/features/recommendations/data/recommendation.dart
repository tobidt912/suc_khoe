import 'package:hive/hive.dart';

class Recommendation {
  final String id;
  final String userId;
  final String type; // 'diet' | 'activity' | 'warning' | 'general'
  final String title;
  final String message;
  final DateTime createdAt;
  final bool isRead;

  const Recommendation({
    required this.id,
    required this.userId,
    required this.type,
    required this.title,
    required this.message,
    required this.createdAt,
    this.isRead = false,
  });

  Recommendation copyWith({bool? isRead}) => Recommendation(
    id: id,
    userId: userId,
    type: type,
    title: title,
    message: message,
    createdAt: createdAt,
    isRead: isRead ?? this.isRead,
  );

  Map<String, dynamic> toMap() => {
    'id': id,
    'userId': userId,
    'type': type,
    'title': title,
    'message': message,
    'createdAt': createdAt.millisecondsSinceEpoch,
    'isRead': isRead,
  };

  factory Recommendation.fromMap(Map<dynamic, dynamic> m) => Recommendation(
    id: m['id'] as String,
    userId: m['userId'] as String,
    type: m['type'] as String,
    title: m['title'] as String,
    message: m['message'] as String,
    createdAt: DateTime.fromMillisecondsSinceEpoch(m['createdAt'] as int),
    isRead: (m['isRead'] as bool?) ?? false,
  );
}

class RecommendationAdapter extends TypeAdapter<Recommendation> {
  @override
  final int typeId = 5;

  @override
  Recommendation read(BinaryReader reader) =>
      Recommendation.fromMap(reader.readMap());

  @override
  void write(BinaryWriter writer, Recommendation obj) =>
      writer.writeMap(obj.toMap());
}
