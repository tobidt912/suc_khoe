import 'package:hive/hive.dart';

class DailyActivity {
  final String id; // "userId_yyyy-MM-dd"
  final String userId;
  final DateTime date;
  final int steps;
  final double caloriesBurned; // ước tính từ bước chân / quãng đường
  final double caloriesEaten;
  final DateTime updatedAt;
  final bool isSynced;

  /// Quãng đường hôm nay (km), tính theo sải chân và/hoặc GPS.
  /// CHỈ lưu trong Hive — không đẩy lên Firestore (firestore.rules `activities` dùng hasOnly).
  final double distanceKm;

  /// Số phút vận động thực tế trong ngày.
  /// CHỈ lưu trong Hive — không đẩy lên Firestore.
  final int activeMinutes;

  const DailyActivity({
    required this.id,
    required this.userId,
    required this.date,
    required this.steps,
    required this.caloriesBurned,
    required this.caloriesEaten,
    required this.updatedAt,
    this.isSynced = false,
    this.distanceKm = 0,
    this.activeMinutes = 0,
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
    double? distanceKm,
    int? activeMinutes,
  }) => DailyActivity(
    id: id,
    userId: userId,
    date: date,
    steps: steps ?? this.steps,
    caloriesBurned: caloriesBurned ?? this.caloriesBurned,
    caloriesEaten: caloriesEaten ?? this.caloriesEaten,
    updatedAt: updatedAt ?? this.updatedAt,
    isSynced: isSynced ?? this.isSynced,
    distanceKm: distanceKm ?? this.distanceKm,
    activeMinutes: activeMinutes ?? this.activeMinutes,
  );

  /// Dạng lưu Hive (adapter typeId 3). SyncService đẩy Firestore bằng danh sách field
  /// tường minh riêng, nên 2 field mới ở đây không bao giờ lên cloud.
  Map<String, dynamic> toMap() => {
    'id': id,
    'userId': userId,
    'date': date.millisecondsSinceEpoch,
    'steps': steps,
    'caloriesBurned': caloriesBurned,
    'caloriesEaten': caloriesEaten,
    'updatedAt': updatedAt.millisecondsSinceEpoch,
    'isSynced': isSynced,
    'distanceKm': distanceKm,
    'activeMinutes': activeMinutes,
  };

  /// Tương thích ngược: bản ghi Hive cũ không có distanceKm / activeMinutes → 0.
  factory DailyActivity.fromMap(Map<dynamic, dynamic> m) => DailyActivity(
    id: m['id'] as String,
    userId: m['userId'] as String,
    date: DateTime.fromMillisecondsSinceEpoch(m['date'] as int),
    steps: (m['steps'] as num).toInt(),
    caloriesBurned: (m['caloriesBurned'] as num).toDouble(),
    caloriesEaten: (m['caloriesEaten'] as num).toDouble(),
    updatedAt: DateTime.fromMillisecondsSinceEpoch(m['updatedAt'] as int),
    isSynced: (m['isSynced'] as bool?) ?? false,
    distanceKm: (m['distanceKm'] as num?)?.toDouble() ?? 0,
    activeMinutes: (m['activeMinutes'] as num?)?.toInt() ?? 0,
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
