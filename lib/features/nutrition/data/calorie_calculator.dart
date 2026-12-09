import 'dart:convert';

import 'package:hive/hive.dart';

/// Chuẩn hóa chuỗi tiếng Việt (bỏ dấu, chữ thường) để tìm kiếm không dấu mượt mà.
String normalizeViSearch(String raw) {
  var s = raw.toLowerCase().trim();
  const pairs = <(String, String)>[
    ('àáạảãâầấậẩẫăằắặẳẵ', 'a'),
    ('èéẹẻẽêềếệểễ', 'e'),
    ('ìíịỉĩ', 'i'),
    ('òóọỏõôồốộổỗơờớợởỡ', 'o'),
    ('ùúụủũưừứựửữ', 'u'),
    ('ỳýỵỷỹ', 'y'),
    ('đ', 'd'),
  ];
  for (final (chars, rep) in pairs) {
    for (var i = 0; i < chars.length; i++) {
      s = s.replaceAll(chars[i], rep);
    }
  }
  return s.replaceAll(RegExp(r'\s+'), ' ');
}

/// Nhóm nguyên liệu cơ bản để người dùng tự ghép và tính calo của bất kỳ món nào.
enum IngredientCategory { starch, protein, veggieFruit, fatSauce, drink }

extension IngredientCategoryX on IngredientCategory {
  String get label {
    switch (this) {
      case IngredientCategory.starch:
        return 'Tinh bột';
      case IngredientCategory.protein:
        return 'Thịt · Cá · Trứng';
      case IngredientCategory.veggieFruit:
        return 'Rau · Trái cây';
      case IngredientCategory.fatSauce:
        return 'Dầu · Gia vị';
      case IngredientCategory.drink:
        return 'Đồ uống';
    }
  }
}

/// Một nguyên liệu phổ biến trong bữa ăn Việt (dữ liệu ước tính trên 100g/ml).
class FoodIngredient {
  const FoodIngredient({
    required this.id,
    required this.name,
    required this.category,
    required this.kcalPer100g,
    required this.proteinPer100g,
    required this.carbsPer100g,
    required this.fatPer100g,
    required this.unitLabel,
    required this.unitGrams,
  });

  final String id;
  final String name;
  final IngredientCategory category;
  final double kcalPer100g;
  final double proteinPer100g;
  final double carbsPer100g;
  final double fatPer100g;

  /// Nhãn đơn vị trực quan, vd. `1 chén`, `1 quả`, `1 muỗng`.
  final String unitLabel;

  /// Khối lượng (gram/ml) tương ứng với 1 [unitLabel].
  final double unitGrams;

  double kcalForGrams(double grams) =>
      grams <= 0 ? 0 : (kcalPer100g * grams) / 100.0;
}

/// Tổng hợp dinh dưỡng cho 1 khẩu phần / món vừa tính.
class NutritionTotal {
  const NutritionTotal({
    required this.kcal,
    required this.proteinG,
    required this.carbsG,
    required this.fatG,
  });

  static const zero = NutritionTotal(kcal: 0, proteinG: 0, carbsG: 0, fatG: 0);

  final double kcal;
  final double proteinG;
  final double carbsG;
  final double fatG;
}

/// Tính tổng calo và đa lượng từ danh sách nguyên liệu + khối lượng (gram/ml).
NutritionTotal calculateIngredientsTotal(
  Iterable<({FoodIngredient ingredient, double grams})> entries,
) {
  var kcal = 0.0;
  var p = 0.0;
  var c = 0.0;
  var f = 0.0;
  for (final e in entries) {
    if (e.grams <= 0) continue;
    final ratio = e.grams / 100.0;
    kcal += e.ingredient.kcalPer100g * ratio;
    p += e.ingredient.proteinPer100g * ratio;
    c += e.ingredient.carbsPer100g * ratio;
    f += e.ingredient.fatPer100g * ratio;
  }
  return NutritionTotal(kcal: kcal, proteinG: p, carbsG: c, fatG: f);
}

/// Công thức chuẩn dinh dưỡng từ nhãn thực phẩm: 4×Đạm + 4×Tinh bột + 9×Chất béo.
double calculateMacroCalories({
  required double proteinG,
  required double carbsG,
  required double fatG,
}) {
  final p = proteinG < 0 ? 0.0 : proteinG;
  final c = carbsG < 0 ? 0.0 : carbsG;
  final f = fatG < 0 ? 0.0 : fatG;
  return p * 4.0 + c * 4.0 + f * 9.0;
}

/// Danh mục 34 nguyên liệu phổ biến ở Việt Nam (giá trị ước tính trên 100g/ml).
const List<FoodIngredient> kCommonIngredients = [
  // Tinh bột
  FoodIngredient(
    id: 'ing_com_trang',
    name: 'Cơm trắng',
    category: IngredientCategory.starch,
    kcalPer100g: 130,
    proteinPer100g: 2.7,
    carbsPer100g: 28.2,
    fatPer100g: 0.3,
    unitLabel: '1 chén',
    unitGrams: 150,
  ),
  FoodIngredient(
    id: 'ing_com_gao_lut',
    name: 'Cơm gạo lứt',
    category: IngredientCategory.starch,
    kcalPer100g: 112,
    proteinPer100g: 2.6,
    carbsPer100g: 23.5,
    fatPer100g: 0.9,
    unitLabel: '1 chén',
    unitGrams: 150,
  ),
  FoodIngredient(
    id: 'ing_bun_tuoi',
    name: 'Bún tươi',
    category: IngredientCategory.starch,
    kcalPer100g: 110,
    proteinPer100g: 1.7,
    carbsPer100g: 25.0,
    fatPer100g: 0.2,
    unitLabel: '1 chén',
    unitGrams: 150,
  ),
  FoodIngredient(
    id: 'ing_banh_pho',
    name: 'Bánh phở / hủ tiếu tươi',
    category: IngredientCategory.starch,
    kcalPer100g: 140,
    proteinPer100g: 2.5,
    carbsPer100g: 31.0,
    fatPer100g: 0.4,
    unitLabel: '1 phần',
    unitGrams: 150,
  ),
  FoodIngredient(
    id: 'ing_banh_mi',
    name: 'Bánh mì ổ trắng',
    category: IngredientCategory.starch,
    kcalPer100g: 265,
    proteinPer100g: 8.5,
    carbsPer100g: 50.0,
    fatPer100g: 3.0,
    unitLabel: '1 ổ',
    unitGrams: 80,
  ),
  FoodIngredient(
    id: 'ing_mi_goi',
    name: 'Mì gói (chưa tính topping)',
    category: IngredientCategory.starch,
    kcalPer100g: 460,
    proteinPer100g: 9.5,
    carbsPer100g: 62.0,
    fatPer100g: 18.0,
    unitLabel: '1 gói',
    unitGrams: 75,
  ),
  FoodIngredient(
    id: 'ing_khoai_lang',
    name: 'Khoai lang luộc',
    category: IngredientCategory.starch,
    kcalPer100g: 86,
    proteinPer100g: 1.6,
    carbsPer100g: 20.1,
    fatPer100g: 0.1,
    unitLabel: '1 củ vừa',
    unitGrams: 150,
  ),
  FoodIngredient(
    id: 'ing_yen_mach',
    name: 'Yến mạch khô',
    category: IngredientCategory.starch,
    kcalPer100g: 380,
    proteinPer100g: 13.0,
    carbsPer100g: 66.0,
    fatPer100g: 6.5,
    unitLabel: '1 phần',
    unitGrams: 40,
  ),
  FoodIngredient(
    id: 'ing_bap_luoc',
    name: 'Bắp / ngô luộc',
    category: IngredientCategory.starch,
    kcalPer100g: 96,
    proteinPer100g: 3.4,
    carbsPer100g: 21.0,
    fatPer100g: 1.2,
    unitLabel: '1 trái',
    unitGrams: 150,
  ),

  // Thịt · Cá · Trứng · Đậu
  FoodIngredient(
    id: 'ing_uc_ga',
    name: 'Ức gà không da',
    category: IngredientCategory.protein,
    kcalPer100g: 165,
    proteinPer100g: 31.0,
    carbsPer100g: 0,
    fatPer100g: 3.6,
    unitLabel: '1 miếng',
    unitGrams: 100,
  ),
  FoodIngredient(
    id: 'ing_dui_ga',
    name: 'Thịt đùi gà (có da)',
    category: IngredientCategory.protein,
    kcalPer100g: 210,
    proteinPer100g: 24.0,
    carbsPer100g: 0,
    fatPer100g: 12.0,
    unitLabel: '1 cái',
    unitGrams: 120,
  ),
  FoodIngredient(
    id: 'ing_heo_nac',
    name: 'Thịt heo nạc',
    category: IngredientCategory.protein,
    kcalPer100g: 145,
    proteinPer100g: 21.0,
    carbsPer100g: 0,
    fatPer100g: 6.5,
    unitLabel: '1 phần',
    unitGrams: 100,
  ),
  FoodIngredient(
    id: 'ing_ba_chi',
    name: 'Thịt ba chỉ / sườn heo',
    category: IngredientCategory.protein,
    kcalPer100g: 300,
    proteinPer100g: 16.0,
    carbsPer100g: 0,
    fatPer100g: 26.0,
    unitLabel: '1 phần',
    unitGrams: 100,
  ),
  FoodIngredient(
    id: 'ing_thit_bo',
    name: 'Thịt bò nạc',
    category: IngredientCategory.protein,
    kcalPer100g: 220,
    proteinPer100g: 26.0,
    carbsPer100g: 0,
    fatPer100g: 12.0,
    unitLabel: '1 phần',
    unitGrams: 100,
  ),
  FoodIngredient(
    id: 'ing_ca_trang',
    name: 'Cá lóc / cá basa / cá điêu hồng',
    category: IngredientCategory.protein,
    kcalPer100g: 110,
    proteinPer100g: 20.0,
    carbsPer100g: 0,
    fatPer100g: 3.0,
    unitLabel: '1 khúc',
    unitGrams: 100,
  ),
  FoodIngredient(
    id: 'ing_ca_hoi',
    name: 'Cá hồi / cá thu',
    category: IngredientCategory.protein,
    kcalPer100g: 205,
    proteinPer100g: 22.0,
    carbsPer100g: 0,
    fatPer100g: 13.0,
    unitLabel: '1 khúc',
    unitGrams: 100,
  ),
  FoodIngredient(
    id: 'ing_tom_muc',
    name: 'Tôm / mực tươi',
    category: IngredientCategory.protein,
    kcalPer100g: 95,
    proteinPer100g: 20.0,
    carbsPer100g: 0.5,
    fatPer100g: 1.2,
    unitLabel: '1 phần',
    unitGrams: 100,
  ),
  FoodIngredient(
    id: 'ing_trung_ga',
    name: 'Trứng gà',
    category: IngredientCategory.protein,
    kcalPer100g: 142,
    proteinPer100g: 12.5,
    carbsPer100g: 0.7,
    fatPer100g: 9.8,
    unitLabel: '1 quả',
    unitGrams: 55,
  ),
  FoodIngredient(
    id: 'ing_dau_hu',
    name: 'Đậu hũ trắng',
    category: IngredientCategory.protein,
    kcalPer100g: 76,
    proteinPer100g: 8.0,
    carbsPer100g: 1.9,
    fatPer100g: 4.5,
    unitLabel: '1 miếng',
    unitGrams: 100,
  ),
  FoodIngredient(
    id: 'ing_cha_lua',
    name: 'Chả lụa / xúc xích',
    category: IngredientCategory.protein,
    kcalPer100g: 230,
    proteinPer100g: 15.0,
    carbsPer100g: 4.0,
    fatPer100g: 17.0,
    unitLabel: '1 lát',
    unitGrams: 50,
  ),

  // Rau củ & Trái cây
  FoodIngredient(
    id: 'ing_rau_luoc',
    name: 'Rau xanh luộc (cải, muống, bí)',
    category: IngredientCategory.veggieFruit,
    kcalPer100g: 25,
    proteinPer100g: 2.0,
    carbsPer100g: 4.0,
    fatPer100g: 0.2,
    unitLabel: '1 đĩa nhỏ',
    unitGrams: 150,
  ),
  FoodIngredient(
    id: 'ing_dua_ca',
    name: 'Dưa leo / cà chua / xà lách',
    category: IngredientCategory.veggieFruit,
    kcalPer100g: 18,
    proteinPer100g: 0.9,
    carbsPer100g: 3.6,
    fatPer100g: 0.2,
    unitLabel: '1 phần',
    unitGrams: 100,
  ),
  FoodIngredient(
    id: 'ing_canh_rau',
    name: 'Canh rau nấu nhạt',
    category: IngredientCategory.veggieFruit,
    kcalPer100g: 25,
    proteinPer100g: 1.5,
    carbsPer100g: 3.5,
    fatPer100g: 0.5,
    unitLabel: '1 chén',
    unitGrams: 200,
  ),
  FoodIngredient(
    id: 'ing_chuoi',
    name: 'Chuối chín',
    category: IngredientCategory.veggieFruit,
    kcalPer100g: 89,
    proteinPer100g: 1.1,
    carbsPer100g: 22.8,
    fatPer100g: 0.3,
    unitLabel: '1 quả',
    unitGrams: 115,
  ),
  FoodIngredient(
    id: 'ing_tao_oi',
    name: 'Táo / ổi / thanh long',
    category: IngredientCategory.veggieFruit,
    kcalPer100g: 52,
    proteinPer100g: 0.6,
    carbsPer100g: 13.0,
    fatPer100g: 0.2,
    unitLabel: '1 quả',
    unitGrams: 150,
  ),
  FoodIngredient(
    id: 'ing_bo',
    name: 'Quả bơ',
    category: IngredientCategory.veggieFruit,
    kcalPer100g: 160,
    proteinPer100g: 2.0,
    carbsPer100g: 8.5,
    fatPer100g: 14.7,
    unitLabel: '1/2 quả',
    unitGrams: 100,
  ),

  // Dầu mỡ & Gia vị (thường làm tăng calo đáng kể khi chiên/xào)
  FoodIngredient(
    id: 'ing_dau_an',
    name: 'Dầu ăn / mỡ (chiên, xào)',
    category: IngredientCategory.fatSauce,
    kcalPer100g: 900,
    proteinPer100g: 0,
    carbsPer100g: 0,
    fatPer100g: 100.0,
    unitLabel: '1 muỗng canh',
    unitGrams: 10,
  ),
  FoodIngredient(
    id: 'ing_duong',
    name: 'Đường cát / đường phèn',
    category: IngredientCategory.fatSauce,
    kcalPer100g: 400,
    proteinPer100g: 0,
    carbsPer100g: 100.0,
    fatPer100g: 0,
    unitLabel: '1 muỗng canh',
    unitGrams: 10,
  ),
  FoodIngredient(
    id: 'ing_sua_dac',
    name: 'Sữa đặc có đường',
    category: IngredientCategory.fatSauce,
    kcalPer100g: 325,
    proteinPer100g: 8.0,
    carbsPer100g: 55.0,
    fatPer100g: 8.5,
    unitLabel: '1 muỗng canh',
    unitGrams: 20,
  ),
  FoodIngredient(
    id: 'ing_mayo',
    name: 'Sốt mayonnaise / bơ thực vật',
    category: IngredientCategory.fatSauce,
    kcalPer100g: 680,
    proteinPer100g: 1.0,
    carbsPer100g: 2.0,
    fatPer100g: 74.0,
    unitLabel: '1 muỗng canh',
    unitGrams: 15,
  ),
  FoodIngredient(
    id: 'ing_pho_mai',
    name: 'Phô mai lát / con bò cười',
    category: IngredientCategory.fatSauce,
    kcalPer100g: 340,
    proteinPer100g: 18.0,
    carbsPer100g: 3.0,
    fatPer100g: 28.0,
    unitLabel: '1 miếng',
    unitGrams: 20,
  ),

  // Đồ uống
  FoodIngredient(
    id: 'ing_sua_khong_duong',
    name: 'Sữa tươi không đường',
    category: IngredientCategory.drink,
    kcalPer100g: 45,
    proteinPer100g: 3.2,
    carbsPer100g: 4.8,
    fatPer100g: 1.5,
    unitLabel: '1 hộp',
    unitGrams: 180,
  ),
  FoodIngredient(
    id: 'ing_sua_co_duong',
    name: 'Sữa tươi có đường',
    category: IngredientCategory.drink,
    kcalPer100g: 75,
    proteinPer100g: 3.0,
    carbsPer100g: 10.5,
    fatPer100g: 2.2,
    unitLabel: '1 hộp',
    unitGrams: 180,
  ),
  FoodIngredient(
    id: 'ing_ca_phe_sua',
    name: 'Cà phê sữa đá',
    category: IngredientCategory.drink,
    kcalPer100g: 95,
    proteinPer100g: 2.0,
    carbsPer100g: 15.0,
    fatPer100g: 2.8,
    unitLabel: '1 ly vừa',
    unitGrams: 200,
  ),
  FoodIngredient(
    id: 'ing_tra_sua',
    name: 'Trà sữa trân châu',
    category: IngredientCategory.drink,
    kcalPer100g: 110,
    proteinPer100g: 1.5,
    carbsPer100g: 20.0,
    fatPer100g: 2.8,
    unitLabel: '1 ly vừa',
    unitGrams: 350,
  ),
];

/// Món ăn người dùng tự lưu để chọn lại 1 chạm trong các bữa sau.
class CustomFoodItem {
  const CustomFoodItem({
    required this.id,
    required this.name,
    required this.serving,
    required this.kcal,
    this.proteinG = 0,
    this.carbsG = 0,
    this.fatG = 0,
  });

  final String id;
  final String name;
  final String serving;
  final double kcal;
  final double proteinG;
  final double carbsG;
  final double fatG;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'serving': serving,
    'kcal': kcal,
    'proteinG': proteinG,
    'carbsG': carbsG,
    'fatG': fatG,
  };

  static CustomFoodItem? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = (raw['id'] as String?)?.trim() ?? '';
    final name = (raw['name'] as String?)?.trim() ?? '';
    final kcal = (raw['kcal'] as num?)?.toDouble();
    if (id.isEmpty || name.isEmpty || kcal == null || kcal < 0) return null;
    return CustomFoodItem(
      id: id,
      name: name,
      serving: ((raw['serving'] as String?)?.trim().isNotEmpty ?? false)
          ? (raw['serving'] as String).trim()
          : '1 phần',
      kcal: kcal,
      proteinG: (raw['proteinG'] as num?)?.toDouble() ?? 0,
      carbsG: (raw['carbsG'] as num?)?.toDouble() ?? 0,
      fatG: (raw['fatG'] as num?)?.toDouble() ?? 0,
    );
  }
}

/// Kho lưu món tự tạo trong Hive `meta` box (không ảnh hưởng schema đồng bộ cũ).
class CustomFoodStore {
  CustomFoodStore(this._meta);

  static const String storageKey = 'pref_customFoods_v1';

  final Box<dynamic>? _meta;

  List<CustomFoodItem> load() {
    final box = _meta;
    if (box == null) return const [];
    final raw = box.get(storageKey);
    if (raw is! String || raw.isEmpty) return const [];
    try {
      final list = jsonDecode(raw);
      if (list is! List) return const [];
      return list
          .map(CustomFoodItem.fromJson)
          .whereType<CustomFoodItem>()
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<List<CustomFoodItem>> upsert(CustomFoodItem item) async {
    final current = load().where((e) => e.id != item.id).toList();
    current.insert(0, item);
    final trimmed = current.length > 50 ? current.sublist(0, 50) : current;
    await _save(trimmed);
    return trimmed;
  }

  Future<List<CustomFoodItem>> remove(String id) async {
    final next = load().where((e) => e.id != id).toList();
    await _save(next);
    return next;
  }

  Future<void> _save(List<CustomFoodItem> items) async {
    final box = _meta;
    if (box == null) return;
    await box.put(
      storageKey,
      jsonEncode(items.map((e) => e.toJson()).toList()),
    );
  }
}
