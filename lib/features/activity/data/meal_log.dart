import 'package:hive/hive.dart';

class MealLog {
  final String id;
  final String userId;
  final DateTime date;
  final String mealType; // 'sáng' | 'trưa' | 'tối' | 'phụ'
  final String name;
  final double calories;
  final DateTime createdAt;
  final DateTime updatedAt;
  final bool isDeleted;
  final bool isSynced;

  const MealLog({
    required this.id,
    required this.userId,
    required this.date,
    required this.mealType,
    required this.name,
    required this.calories,
    required this.createdAt,
    required this.updatedAt,
    this.isDeleted = false,
    this.isSynced = false,
  });

  Map<String, dynamic> toMap() => {
    'id': id,
    'userId': userId,
    'date': date.millisecondsSinceEpoch,
    'mealType': mealType,
    'name': name,
    'calories': calories,
    'createdAt': createdAt.millisecondsSinceEpoch,
    'updatedAt': updatedAt.millisecondsSinceEpoch,
    'isDeleted': isDeleted,
    'isSynced': isSynced,
  };

  factory MealLog.fromMap(Map<dynamic, dynamic> m) => MealLog(
    id: m['id'] as String,
    userId: m['userId'] as String,
    date: DateTime.fromMillisecondsSinceEpoch(m['date'] as int),
    mealType: m['mealType'] as String,
    name: m['name'] as String,
    calories: (m['calories'] as num).toDouble(),
    createdAt: DateTime.fromMillisecondsSinceEpoch(m['createdAt'] as int),
    updatedAt: DateTime.fromMillisecondsSinceEpoch(m['updatedAt'] as int),
    isDeleted: (m['isDeleted'] as bool?) ?? false,
    isSynced: (m['isSynced'] as bool?) ?? false,
  );
}

class MealLogAdapter extends TypeAdapter<MealLog> {
  @override
  final int typeId = 4;

  @override
  MealLog read(BinaryReader reader) => MealLog.fromMap(reader.readMap());

  @override
  void write(BinaryWriter writer, MealLog obj) => writer.writeMap(obj.toMap());
}
