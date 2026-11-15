/// Món ăn có sẵn để chọn khi ghi bữa ăn. Calo là GIÁ TRỊ ƯỚC TÍNH trung bình cho một khẩu phần thông thường.
class FoodItem {
  final String name;
  final double calories;
  const FoodItem(this.name, this.calories);
}

const List<FoodItem> kFoodItems = [
  FoodItem('Cơm trắng (1 chén)', 260),
  FoodItem('Phở bò (1 tô)', 450),
  FoodItem('Bún riêu (1 tô)', 400),
  FoodItem('Bánh mì thịt (1 ổ)', 350),
  FoodItem('Cháo thịt (1 tô)', 280),
  FoodItem('Trứng luộc (1 quả)', 78),
  FoodItem('Cá kho (1 miếng)', 180),
  FoodItem('Thịt kho (1 phần)', 250),
  FoodItem('Canh rau (1 chén)', 40),
  FoodItem('Rau luộc (1 đĩa)', 50),
  FoodItem('Chuối (1 quả)', 105),
  FoodItem('Táo (1 quả)', 95),
  FoodItem('Sữa tươi không đường (1 hộp)', 110),
  FoodItem('Bánh quy (2 cái)', 100),
];

const List<String> kMealTypes = ['sáng', 'trưa', 'tối', 'phụ'];
