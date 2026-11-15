import 'package:hive/hive.dart';

class DailyActivity {
  final String id; // "userId_yyyy-MM-dd"
  final String userId;
  final DateTime date;
  final int steps;
  final double caloriesBurned; // ước tính = steps x 0.04 kcal
  final double caloriesEaten;
  final DateTime updatedAt;
  final bool isSynced;

  const DailyActivity({
    required this.id,
    required this.userId,
    required this.date,
    required this.steps,
    required this.caloriesBurned,
    required this.caloriesEaten,
    required this.updatedAt,
    this.isSynced = false,
  });

  static String dateKey(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  static String buildId(String userId, DateTime d) => '${userId}_${dateKey(d)}';

  DailyActivity copyWith({
    int? steps,
    double? caloriesBurned,
    double? caloriesEaten,
    DateTime? updatedAt,
    bool? isSynced,
  }) => DailyActivity(
    id: id,
    userId: userId,
    date: date,
    steps: steps ?? this.steps,
    caloriesBurned: caloriesBurned ?? this.caloriesBurned,
    caloriesEaten: caloriesEaten ?? this.caloriesEaten,
    updatedAt: updatedAt ?? this.updatedAt,
    isSynced: isSynced ?? this.isSynced,
  );

  Map<String, dynamic> toMap() => {
    'id': id,
    'userId': userId,
    'date': date.millisecondsSinceEpoch,
    'steps': steps,
    'caloriesBurned': caloriesBurned,
    'caloriesEaten': caloriesEaten,
    'updatedAt': updatedAt.millisecondsSinceEpoch,
    'isSynced': isSynced,
  };

  factory DailyActivity.fromMap(Map<dynamic, dynamic> m) => DailyActivity(
    id: m['id'] as String,
    userId: m['userId'] as String,
    date: DateTime.fromMillisecondsSinceEpoch(m['date'] as int),
    steps: (m['steps'] as num).toInt(),
    caloriesBurned: (m['caloriesBurned'] as num).toDouble(),
    caloriesEaten: (m['caloriesEaten'] as num).toDouble(),
    updatedAt: DateTime.fromMillisecondsSinceEpoch(m['updatedAt'] as int),
    isSynced: (m['isSynced'] as bool?) ?? false,
  );
}

class DailyActivityAdapter extends TypeAdapter<DailyActivity> {
  @override
  final int typeId = 3;

  @override
  DailyActivity read(BinaryReader reader) =>
      DailyActivity.fromMap(reader.readMap());

  @override
  void write(BinaryWriter writer, DailyActivity obj) =>
      writer.writeMap(obj.toMap());
}
