import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';

/// Bọc Hive box `meta` đã mở sẵn (dùng chung instance với RecommendationService và AuthService).
/// Quản lý toàn bộ tùy chọn giao diện, mục tiêu, mục màn hình chính, hồ sơ và đơn vị đo.
class UserPrefs {
  UserPrefs({required Box<dynamic> metaBox}) : _meta = metaBox;

  final Box<dynamic> _meta;

  /// Cho phép các màn hình lắng nghe thay đổi của bất kỳ tùy chọn nào trong box `meta`.
  ValueListenable<Box<dynamic>> get listenable => _meta.listenable();

  static const String keyThemeMode = 'pref_themeMode';
  static const String keyGoalSteps = 'pref_goalSteps';
  static const String keyGoalActiveMinutes = 'pref_goalActiveMinutes';
  static const String keyGoalCaloriesBurned = 'pref_goalCaloriesBurned';
  static const String keyGoalCaloriesIntake = 'pref_goalCaloriesIntake';
  static const String keyHomeSections = 'pref_homeSections';
  static const String keyGender = 'pref_gender';
  static const String keyBirthdate = 'pref_birthdate';
  static const String keyActivityLevel = 'pref_activityLevel';
  static const String keyWeightUnit = 'pref_weightUnit';
  static const String keyDistanceUnit = 'pref_distanceUnit';
  static const String keyTempUnit = 'pref_tempUnit';
  static const String keyLocalDisplayName = 'pref_localDisplayName';
  static const String keyGpsTrackingEnabled = 'pref_gpsTrackingEnabled';
  static const String keyCalibratedStrideM = 'pref_calibratedStrideM';

  /// Khóa mục màn hình chính. Mục mới thêm vào đây sẽ mặc định BẬT
  /// (kể cả với người dùng đã lưu `pref_homeSections` từ phiên bản cũ).
  static const List<String> allHomeSectionKeys = [
    'today',
    'quickActions',
    'gamification',
    'meals',
    'mealSuggestions',
    'metrics',
    'alerts',
    'recommendations',
  ];

  // --- Giao diện ('system' | 'light' | 'dark') ---
  String get themeMode => (_meta.get(keyThemeMode) as String?) ?? 'system';
  Future<void> setThemeMode(String value) => _meta.put(keyThemeMode, value);

  // --- Mục tiêu mỗi ngày ---
  int get goalSteps => (_meta.get(keyGoalSteps) as num?)?.toInt() ?? 6000;
  Future<void> setGoalSteps(int value) => _meta.put(keyGoalSteps, value);

  int get goalActiveMinutes =>
      (_meta.get(keyGoalActiveMinutes) as num?)?.toInt() ?? 90;
  Future<void> setGoalActiveMinutes(int value) =>
      _meta.put(keyGoalActiveMinutes, value);

  int get goalCaloriesBurned =>
      (_meta.get(keyGoalCaloriesBurned) as num?)?.toInt() ?? 500;
  Future<void> setGoalCaloriesBurned(int value) =>
      _meta.put(keyGoalCaloriesBurned, value);

  int get goalCaloriesIntake =>
      (_meta.get(keyGoalCaloriesIntake) as num?)?.toInt() ?? 1730;
  Future<void> setGoalCaloriesIntake(int value) =>
      _meta.put(keyGoalCaloriesIntake, value);

  // --- Tùy chỉnh mục màn hình chính ---
  Map<String, bool> get homeSections {
    final raw = _meta.get(keyHomeSections);
    final result = <String, bool>{
      for (final k in allHomeSectionKeys) k: true,
    };
    if (raw is Map) {
      for (final entry in raw.entries) {
        final k = entry.key.toString();
        if (result.containsKey(k) && entry.value is bool) {
          result[k] = entry.value as bool;
        }
      }
    }
    return result;
  }

  bool isSectionEnabled(String key) => homeSections[key] ?? true;

  Future<void> setHomeSection(String key, bool enabled) async {
    final map = Map<String, bool>.from(homeSections);
    map[key] = enabled;
    await _meta.put(keyHomeSections, map);
  }

  Future<void> setHomeSections(Map<String, bool> sections) async {
    await _meta.put(keyHomeSections, Map<String, bool>.from(sections));
  }

  // --- Hồ sơ cá nhân ---
  String? get gender => _meta.get(keyGender) as String?;
  Future<void> setGender(String? value) =>
      value == null ? _meta.delete(keyGender) : _meta.put(keyGender, value);

  /// Lưu dạng `yyyy-MM-dd`.
  String? get birthdate => _meta.get(keyBirthdate) as String?;
  Future<void> setBirthdate(String? value) => value == null
      ? _meta.delete(keyBirthdate)
      : _meta.put(keyBirthdate, value);

  String? get activityLevel => _meta.get(keyActivityLevel) as String?;
  Future<void> setActivityLevel(String? value) => value == null
      ? _meta.delete(keyActivityLevel)
      : _meta.put(keyActivityLevel, value);

  String? get localDisplayName => _meta.get(keyLocalDisplayName) as String?;
  Future<void> setLocalDisplayName(String? value) =>
      (value == null || value.trim().isEmpty)
          ? _meta.delete(keyLocalDisplayName)
          : _meta.put(keyLocalDisplayName, value.trim());

  // --- Theo dõi vận động (GPS & sải chân) ---
  /// Bật đo quãng đường bằng GPS khi app đang mở. Mặc định TẮT.
  bool get gpsTrackingEnabled =>
      (_meta.get(keyGpsTrackingEnabled) as bool?) ?? false;
  Future<void> setGpsTrackingEnabled(bool value) =>
      _meta.put(keyGpsTrackingEnabled, value);

  /// Sải chân (mét) đã hiệu chỉnh bằng GPS; null = chưa hiệu chỉnh.
  /// Chỉ chấp nhận giá trị hợp lý trong khoảng 0.40–1.20 m.
  double? get calibratedStrideM {
    final v = (_meta.get(keyCalibratedStrideM) as num?)?.toDouble();
    if (v == null || v.isNaN || v < 0.40 || v > 1.20) return null;
    return v;
  }

  Future<void> setCalibratedStrideM(double? value) =>
      (value == null || value.isNaN || value < 0.40 || value > 1.20)
      ? _meta.delete(keyCalibratedStrideM)
      : _meta.put(keyCalibratedStrideM, value);

  // --- Đơn vị đo ---
  String get weightUnit => (_meta.get(keyWeightUnit) as String?) ?? 'kg';
  Future<void> setWeightUnit(String value) => _meta.put(keyWeightUnit, value);

  String get distanceUnit => (_meta.get(keyDistanceUnit) as String?) ?? 'km';
  Future<void> setDistanceUnit(String value) =>
      _meta.put(keyDistanceUnit, value);

  String get tempUnit => (_meta.get(keyTempUnit) as String?) ?? 'C';
  Future<void> setTempUnit(String value) => _meta.put(keyTempUnit, value);

  String get unitsSummary {
    final w = weightUnit == 'lb' ? 'lb' : 'kg';
    final d = distanceUnit == 'mi' ? 'dặm' : 'km';
    final t = tempUnit == 'F' ? '°F' : '°C';
    return '$w · $d · $t';
  }
}

