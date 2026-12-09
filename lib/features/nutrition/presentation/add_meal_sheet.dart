import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../app/app_dependencies.dart';
import '../../../app/theme/app_theme.dart';
import '../../../core/constants/foods.dart';
import '../../../core/constants/vn_food_catalog.dart';
import '../../activity/domain/activity_cubit.dart';
import '../data/calorie_calculator.dart';
import '../data/food_suggestion_service.dart';

/// Mở sheet ghi bữa ăn nâng cao:
/// - Chọn từ 100+ món Việt & món tự lưu (tìm kiếm không dấu, chỉnh khẩu phần, ghép nhiều món).
/// - Tự tính calo theo nguyên liệu (gram / đơn vị quen thuộc) hoặc theo Đạm · Tinh bột · Béo.
/// - Nhập nhanh theo tên + calo nếu đã biết sẵn.
Future<void> showAddMealSheet(
  BuildContext context, {
  String? initialMealType,
}) {
  final cubit = context.read<ActivityCubit>();
  CustomFoodStore? customStore;
  try {
    customStore = CustomFoodStore(context.read<AppDependencies>().metaBox);
  } catch (_) {
    customStore = CustomFoodStore(null);
  }
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: AppTheme.cardBg(context),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (ctx) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.90,
      minChildSize: 0.58,
      maxChildSize: 0.96,
      builder: (sheetCtx, scrollController) => _AddMealSheet(
        cubit: cubit,
        customStore: customStore!,
        initialMealType: initialMealType,
        scrollController: scrollController,
      ),
    ),
  );
}

enum _MealInputTab { catalog, calculator, manual }

enum _CalcMode { ingredients, macros }

class _SelectedCatalogItem {
  _SelectedCatalogItem({
    required this.id,
    required this.name,
    required this.serving,
    required this.baseKcal,
  });

  final String id;
  final String name;
  final String serving;
  final double baseKcal;
  double portions = 1.0;

  double get totalKcal => baseKcal * portions;
}

class _SelectedIngredient {
  _SelectedIngredient({required this.ingredient, required this.grams});

  final FoodIngredient ingredient;
  double grams;

  double get kcal => ingredient.kcalForGrams(grams);
}

class _AddMealSheet extends StatefulWidget {
  const _AddMealSheet({
    required this.cubit,
    required this.customStore,
    this.initialMealType,
    required this.scrollController,
  });

  final ActivityCubit cubit;
  final CustomFoodStore customStore;
  final String? initialMealType;
  final ScrollController scrollController;

  @override
  State<_AddMealSheet> createState() => _AddMealSheetState();
}

class _AddMealSheetState extends State<_AddMealSheet> {
  late String _mealType;
  _MealInputTab _tab = _MealInputTab.catalog;

  // Tab 1: Chọn từ 100+ món Việt + món tự lưu
  final _searchCtrl = TextEditingController();
  FoodGroup? _selectedGroup; // null = tất cả
  bool _onlyCustom = false;
  late List<CustomFoodItem> _customFoods;
  final Map<String, _SelectedCatalogItem> _picked = {};

  // Tab 2: Bộ tính calo (nguyên liệu hoặc macro)
  _CalcMode _calcMode = _CalcMode.ingredients;
  final _ingSearchCtrl = TextEditingController();
  IngredientCategory? _ingCategory;
  final Map<String, _SelectedIngredient> _pickedIngredients = {};
  final _calcNameCtrl = TextEditingController();
  bool _calcSaveAsCustom = true;

  // Macro inputs
  final _proteinCtrl = TextEditingController();
  final _carbsCtrl = TextEditingController();
  final _fatCtrl = TextEditingController();

  // Tab 3: Nhập nhanh
  final _manualNameCtrl = TextEditingController();
  final _manualKcalCtrl = TextEditingController();
  bool _manualSaveAsCustom = false;

  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _mealType =
        (widget.initialMealType != null &&
            kMealTypes.contains(widget.initialMealType))
        ? widget.initialMealType!
        : FoodSuggestionService.mealTypeForHour(DateTime.now().hour);
    _customFoods = widget.customStore.load();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _ingSearchCtrl.dispose();
    _calcNameCtrl.dispose();
    _proteinCtrl.dispose();
    _carbsCtrl.dispose();
    _fatCtrl.dispose();
    _manualNameCtrl.dispose();
    _manualKcalCtrl.dispose();
    super.dispose();
  }

  double _parseNum(String raw) =>
      double.tryParse(raw.trim().replaceAll(',', '.')) ?? 0;

  String _formatPortion(double p) =>
      p == p.roundToDouble() ? '${p.toInt()}x' : '${p.toStringAsFixed(1)}x';

  // ---------------------------------------------------------------------------
  // Lưu bữa ăn
  // ---------------------------------------------------------------------------

  Future<void> _savePickedCatalogMeals() async {
    if (_picked.isEmpty || _saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      final items = _picked.values.toList();
      var total = 0.0;
      for (final item in items) {
        final label = item.portions == 1.0
            ? item.name
            : '${item.name} (${_formatPortion(item.portions)})';
        final kcal = item.totalKcal.roundToDouble().clamp(0.0, 5000.0);
        total += kcal;
        await widget.cubit.addMeal(
          mealType: _mealType,
          name: label,
          calories: kcal,
        );
      }
      if (!mounted) return;
      navigator.pop();
      messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            content: Text(
              'Đã ghi ${items.length} món (${total.round()} kcal) vào bữa $_mealType.',
            ),
          ),
        );
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = 'Không thể lưu bữa ăn. Vui lòng thử lại.';
        });
      }
    }
  }

  Future<void> _saveCalculatedMeal() async {
    if (_saving) return;
    final NutritionTotal total;
    final String autoName;

    if (_calcMode == _CalcMode.ingredients) {
      if (_pickedIngredients.isEmpty) {
        setState(() => _error = 'Hãy chọn ít nhất 1 nguyên liệu để tính calo.');
        return;
      }
      total = calculateIngredientsTotal(
        _pickedIngredients.values.map(
          (e) => (ingredient: e.ingredient, grams: e.grams),
        ),
      );
      final names = _pickedIngredients.values
          .take(3)
          .map((e) => e.ingredient.name)
          .join(' + ');
      autoName = _pickedIngredients.length > 3 ? '$names...' : names;
    } else {
      final p = _parseNum(_proteinCtrl.text);
      final c = _parseNum(_carbsCtrl.text);
      final f = _parseNum(_fatCtrl.text);
      final kcal = calculateMacroCalories(proteinG: p, carbsG: c, fatG: f);
      if (kcal <= 0) {
        setState(
          () => _error = 'Nhập ít nhất 1 chỉ số Đạm, Tinh bột hoặc Chất béo.',
        );
        return;
      }
      total = NutritionTotal(kcal: kcal, proteinG: p, carbsG: c, fatG: f);
      autoName = 'Món tự tính (P${p.round()}·C${c.round()}·F${f.round()})';
    }

    final name = _calcNameCtrl.text.trim().isEmpty
        ? autoName
        : _calcNameCtrl.text.trim();
    final kcal = total.kcal.roundToDouble();
    if (kcal <= 0 || kcal > 5000) {
      setState(() => _error = 'Tổng calo phải trong khoảng 1 đến 5000 kcal.');
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      if (_calcSaveAsCustom) {
        final id = 'custom_${DateTime.now().millisecondsSinceEpoch}';
        _customFoods = await widget.customStore.upsert(
          CustomFoodItem(
            id: id,
            name: name,
            serving: '1 phần tự tính',
            kcal: kcal,
            proteinG: total.proteinG,
            carbsG: total.carbsG,
            fatG: total.fatG,
          ),
        );
      }
      await widget.cubit.addMeal(
        mealType: _mealType,
        name: name,
        calories: kcal,
      );
      if (!mounted) return;
      navigator.pop();
      messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            content: Text('Đã ghi "$name" (${kcal.round()} kcal).'),
          ),
        );
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = 'Không thể lưu bữa ăn. Vui lòng thử lại.';
        });
      }
    }
  }

  Future<void> _saveManualMeal() async {
    if (_saving) return;
    final name = _manualNameCtrl.text.trim();
    final kcal = double.tryParse(
      _manualKcalCtrl.text.trim().replaceAll(',', '.'),
    );
    if (name.isEmpty) {
      setState(() => _error = 'Vui lòng nhập tên món.');
      return;
    }
    if (kcal == null || kcal < 0 || kcal > 5000) {
      setState(() => _error = 'Calo phải là số từ 0 đến 5000.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      if (_manualSaveAsCustom) {
        final id = 'custom_${DateTime.now().millisecondsSinceEpoch}';
        _customFoods = await widget.customStore.upsert(
          CustomFoodItem(
            id: id,
            name: name,
            serving: '1 phần',
            kcal: kcal,
          ),
        );
      }
      await widget.cubit.addMeal(
        mealType: _mealType,
        name: name,
        calories: kcal,
      );
      if (!mounted) return;
      navigator.pop();
      messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            content: Text('Đã ghi "$name" (${kcal.round()} kcal).'),
          ),
        );
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = 'Không thể lưu bữa ăn. Vui lòng thử lại.';
        });
      }
    }
  }

  // ---------------------------------------------------------------------------
  // UI
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final primaryText = AppTheme.primaryTextColor(context);
    final secondaryText = AppTheme.secondaryTextColor(context);
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return SafeArea(
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: () => FocusScope.of(context).unfocus(),
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, 0, 16, bottomInset > 0 ? 8 : 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header có nút Đóng rõ ràng (rất tiện trên iPhone)
              Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: const Color(0xFFFB8C00).withValues(alpha: 0.16),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.restaurant_rounded,
                      color: Color(0xFFFB8C00),
                      size: 21,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Ghi bữa ăn',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            color: primaryText,
                          ),
                        ),
                        Text(
                          '100+ món Việt · Tự tính calo theo nguyên liệu',
                          style: TextStyle(fontSize: 12.5, color: secondaryText),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Đóng',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(Icons.close_rounded, color: secondaryText),
                  ),
                ],
              ),
              const SizedBox(height: 10),

              // Chọn buổi ăn (Sáng / Trưa / Tối / Phụ)
              Row(
                children: kMealTypes.map((t) {
                  final selected = _mealType == t;
                  final label = '${t[0].toUpperCase()}${t.substring(1)}';
                  return Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: ChoiceChip(
                        label: Center(
                          child: Text(
                            label,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: selected ? Colors.white : primaryText,
                            ),
                          ),
                        ),
                        selected: selected,
                        selectedColor: AppTheme.primaryColor,
                        showCheckmark: false,
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        onSelected: (_) => setState(() => _mealType = t),
                      ),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 10),

              // 3 tab chính: Chọn món | Tính calo | Nhập nhanh
              _ModeTabBar(
                current: _tab,
                pickedCount: _picked.length,
                onChanged: (next) => setState(() {
                  _tab = next;
                  _error = null;
                }),
              ),
              const SizedBox(height: 10),

              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    _error!,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.dangerColor,
                    ),
                  ),
                ),

              // Nội dung từng tab
              Expanded(
                child: switch (_tab) {
                  _MealInputTab.catalog => _buildCatalogTab(context),
                  _MealInputTab.calculator => _buildCalculatorTab(context),
                  _MealInputTab.manual => _buildManualTab(context),
                },
              ),

              // Thanh hành động dưới cùng cố định
              if (bottomInset == 0 || _tab != _MealInputTab.catalog)
                Padding(
                  padding: EdgeInsets.only(
                    top: 8,
                    bottom: bottomInset > 0 ? bottomInset : 0,
                  ),
                  child: _buildBottomBar(context),
                ),
            ],
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // TAB 1: Chọn từ 100+ món Việt + món tự lưu + chỉnh khẩu phần
  // ---------------------------------------------------------------------------

  Widget _buildCatalogTab(BuildContext context) {
    final query = normalizeViSearch(_searchCtrl.text);
    final secondaryText = AppTheme.secondaryTextColor(context);

    final filteredCustom = _customFoods.where((item) {
      if (query.isEmpty) return true;
      return normalizeViSearch(item.name).contains(query);
    }).toList();

    final filteredCatalog = _onlyCustom
        ? const <VnFood>[]
        : kVnFoodCatalog.where((f) {
            if (_selectedGroup != null && f.group != _selectedGroup) {
              return false;
            }
            if (query.isEmpty) return true;
            return normalizeViSearch(f.name).contains(query) ||
                normalizeViSearch(f.serving).contains(query);
          }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _searchCtrl,
          onChanged: (_) => setState(() {}),
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: 'Tìm món ăn (vd: cơm tấm, phở, gà, trà sữa...)',
            prefixIcon: const Icon(Icons.search_rounded),
            suffixIcon: _searchCtrl.text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Xóa',
                    icon: const Icon(Icons.clear_rounded),
                    onPressed: () {
                      _searchCtrl.clear();
                      setState(() {});
                    },
                  ),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 12,
            ),
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 38,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              _FilterPill(
                label: 'Tất cả (${kVnFoodCatalog.length + _customFoods.length})',
                selected: !_onlyCustom && _selectedGroup == null,
                onTap: () => setState(() {
                  _onlyCustom = false;
                  _selectedGroup = null;
                }),
              ),
              if (_customFoods.isNotEmpty)
                _FilterPill(
                  label: 'Món của tôi (${_customFoods.length})',
                  selected: _onlyCustom,
                  onTap: () => setState(() {
                    _onlyCustom = true;
                    _selectedGroup = null;
                  }),
                ),
              ...FoodGroup.values.map(
                (g) => _FilterPill(
                  label: _shortGroupLabel(g),
                  selected: !_onlyCustom && _selectedGroup == g,
                  onTap: () => setState(() {
                    _onlyCustom = false;
                    _selectedGroup = g;
                  }),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: (filteredCustom.isEmpty && filteredCatalog.isEmpty)
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Không thấy món này trong danh sách.',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: secondaryText,
                        ),
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: () => setState(() {
                          _calcNameCtrl.text = _searchCtrl.text.trim();
                          _tab = _MealInputTab.calculator;
                        }),
                        icon: const Icon(Icons.calculate_rounded),
                        label: const Text('Tự tính calo món này'),
                      ),
                    ],
                  ),
                )
              : ListView(
                  controller: widget.scrollController,
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.only(bottom: 12),
                  children: [
                    if (filteredCustom.isNotEmpty && _selectedGroup == null) ...[
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Text(
                          'Món của tôi',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            color: secondaryText,
                          ),
                        ),
                      ),
                      ...filteredCustom.map(
                        (c) => _CatalogFoodRow(
                          id: c.id,
                          name: c.name,
                          serving: c.serving,
                          kcal: c.kcal,
                          macroHint: (c.proteinG + c.carbsG + c.fatG) > 0
                              ? 'Đạm ${c.proteinG.round()}g · Bột ${c.carbsG.round()}g · Béo ${c.fatG.round()}g'
                              : 'Món tự lưu',
                          selected: _picked[c.id],
                          onToggle: () => _toggleCatalogPick(
                            id: c.id,
                            name: c.name,
                            serving: c.serving,
                            kcal: c.kcal,
                          ),
                          onStepPortion: (delta) =>
                              _stepCatalogPortion(c.id, delta),
                          onDeleteCustom: () async {
                            _picked.remove(c.id);
                            final next = await widget.customStore.remove(c.id);
                            if (mounted) setState(() => _customFoods = next);
                          },
                        ),
                      ),
                      const SizedBox(height: 6),
                    ],
                    ...filteredCatalog.map(
                      (f) => _CatalogFoodRow(
                        id: f.id,
                        name: f.name,
                        serving: f.serving,
                        kcal: f.kcal,
                        macroHint:
                            'Đạm ${f.proteinG.round()}g · Bột ${f.carbG.round()}g · Béo ${f.fatG.round()}g',
                        selected: _picked[f.id],
                        onToggle: () => _toggleCatalogPick(
                          id: f.id,
                          name: f.name,
                          serving: f.serving,
                          kcal: f.kcal,
                        ),
                        onStepPortion: (delta) =>
                            _stepCatalogPortion(f.id, delta),
                      ),
                    ),
                  ],
                ),
        ),
      ],
    );
  }

  void _toggleCatalogPick({
    required String id,
    required String name,
    required String serving,
    required double kcal,
  }) {
    setState(() {
      if (_picked.containsKey(id)) {
        _picked.remove(id);
      } else {
        _picked[id] = _SelectedCatalogItem(
          id: id,
          name: name,
          serving: serving,
          baseKcal: kcal,
        );
      }
    });
  }

  void _stepCatalogPortion(String id, double delta) {
    final item = _picked[id];
    if (item == null) return;
    final next = ((item.portions + delta) * 2).round() / 2.0;
    setState(() {
      if (next <= 0) {
        _picked.remove(id);
      } else {
        item.portions = next.clamp(0.5, 5.0);
      }
    });
  }

  String _shortGroupLabel(FoodGroup g) {
    switch (g) {
      case FoodGroup.grainAndNoodle:
        return 'Cơm · Phở · Bún';
      case FoodGroup.proteinDish:
        return 'Món đạm';
      case FoodGroup.soupAndVeggie:
        return 'Canh · Rau';
      case FoodGroup.fruit:
        return 'Trái cây';
      case FoodGroup.dairyAndDrink:
        return 'Đồ uống';
      case FoodGroup.healthySnack:
        return 'Ăn nhẹ';
    }
  }

  // ---------------------------------------------------------------------------
  // TAB 2: Bộ tính calo theo nguyên liệu (gram/đơn vị) hoặc theo Macro
  // ---------------------------------------------------------------------------

  Widget _buildCalculatorTab(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final primaryText = AppTheme.primaryTextColor(context);
    final secondaryText = AppTheme.secondaryTextColor(context);

    final NutritionTotal total;
    if (_calcMode == _CalcMode.ingredients) {
      total = calculateIngredientsTotal(
        _pickedIngredients.values.map(
          (e) => (ingredient: e.ingredient, grams: e.grams),
        ),
      );
    } else {
      final p = _parseNum(_proteinCtrl.text);
      final c = _parseNum(_carbsCtrl.text);
      final f = _parseNum(_fatCtrl.text);
      total = NutritionTotal(
        kcal: calculateMacroCalories(proteinG: p, carbsG: c, fatG: f),
        proteinG: p,
        carbsG: c,
        fatG: f,
      );
    }

    final ingQuery = normalizeViSearch(_ingSearchCtrl.text);
    final filteredIngredients = kCommonIngredients.where((ing) {
      if (_ingCategory != null && ing.category != _ingCategory) return false;
      if (ingQuery.isEmpty) return true;
      return normalizeViSearch(ing.name).contains(ingQuery);
    }).toList();

    return ListView(
      controller: widget.scrollController,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.only(bottom: 16),
      children: [
        // Hộp tổng kết calo realtime
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppTheme.primaryColor.withValues(alpha: isDark ? 0.18 : 0.10),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: AppTheme.primaryColor.withValues(alpha: 0.35),
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Calo ước tính',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: secondaryText,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${total.kcal.round()} kcal',
                      style: TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.w900,
                        color: isDark
                            ? const Color(0xFF69F0AE)
                            : const Color(0xFF007A3D),
                      ),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    'Đạm: ${total.proteinG.toStringAsFixed(0)}g',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: primaryText,
                    ),
                  ),
                  Text(
                    'Tinh bột: ${total.carbsG.toStringAsFixed(0)}g',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: primaryText,
                    ),
                  ),
                  Text(
                    'Chất béo: ${total.fatG.toStringAsFixed(0)}g',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: primaryText,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // Chuyển giữa 2 cách tính: Theo nguyên liệu | Theo nhãn (Đạm/Bột/Béo)
        Row(
          children: [
            Expanded(
              child: ChoiceChip(
                label: const Center(
                  child: Text(
                    'Ghép nguyên liệu',
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                  ),
                ),
                selected: _calcMode == _CalcMode.ingredients,
                showCheckmark: false,
                onSelected: (_) => setState(() {
                  _calcMode = _CalcMode.ingredients;
                  _error = null;
                }),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: ChoiceChip(
                label: const Center(
                  child: Text(
                    'Theo Đạm · Bột · Béo',
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                  ),
                ),
                selected: _calcMode == _CalcMode.macros,
                showCheckmark: false,
                onSelected: (_) => setState(() {
                  _calcMode = _CalcMode.macros;
                  _error = null;
                }),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),

        // Tên món + tùy chọn lưu món quen dùng
        TextField(
          controller: _calcNameCtrl,
          decoration: const InputDecoration(
            labelText: 'Tên món (để trống sẽ tự đặt theo nguyên liệu)',
            hintText: 'VD: Cơm gà xối mỡ, Ức gà áp chảo...',
          ),
        ),
        CheckboxListTile(
          value: _calcSaveAsCustom,
          onChanged: (v) => setState(() => _calcSaveAsCustom = v ?? true),
          dense: true,
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          title: const Text(
            'Lưu vào "Món của tôi" để lần sau chọn 1 chạm',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
          ),
        ),

        if (_calcMode == _CalcMode.macros) ...[
          const SizedBox(height: 6),
          Text(
            'Nhập số gram từ bảng dinh dưỡng (công thức: Đạm×4 + Tinh bột×4 + Béo×9):',
            style: TextStyle(fontSize: 13.5, color: secondaryText),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _proteinCtrl,
                  onChanged: (_) => setState(() {}),
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Đạm (g)',
                    hintText: '25',
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _carbsCtrl,
                  onChanged: (_) => setState(() {}),
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Tinh bột (g)',
                    hintText: '45',
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _fatCtrl,
                  onChanged: (_) => setState(() {}),
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Béo (g)',
                    hintText: '12',
                  ),
                ),
              ),
            ],
          ),
        ] else ...[
          // Danh sách nguyên liệu đã chọn để chỉnh nhanh số gram
          if (_pickedIngredients.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              'Nguyên liệu trong món (${_pickedIngredients.length}):',
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w800,
                color: primaryText,
              ),
            ),
            const SizedBox(height: 6),
            ..._pickedIngredients.values.map((sel) {
              final ing = sel.ingredient;
              final step = ing.unitGrams <= 25 ? ing.unitGrams : 50.0;
              return Container(
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: AppTheme.subtleSurfaceColor(context),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            ing.name,
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                              color: primaryText,
                            ),
                          ),
                          Text(
                            '${sel.grams.round()}g · ${sel.kcal.round()} kcal',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.primaryColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: 'Giảm',
                      icon: const Icon(Icons.remove_circle_outline_rounded),
                      onPressed: () => setState(() {
                        final next = sel.grams - step;
                        if (next <= 0) {
                          _pickedIngredients.remove(ing.id);
                        } else {
                          sel.grams = next;
                        }
                      }),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: 'Tăng',
                      icon: const Icon(
                        Icons.add_circle_outline_rounded,
                        color: AppTheme.primaryColor,
                      ),
                      onPressed: () => setState(() {
                        sel.grams = (sel.grams + step).clamp(5, 2000);
                      }),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: 'Bỏ',
                      icon: Icon(
                        Icons.close_rounded,
                        size: 18,
                        color: secondaryText,
                      ),
                      onPressed: () =>
                          setState(() => _pickedIngredients.remove(ing.id)),
                    ),
                  ],
                ),
              );
            }),
            const SizedBox(height: 6),
          ],

          // Tìm & thêm nguyên liệu
          TextField(
            controller: _ingSearchCtrl,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              hintText: 'Tìm nguyên liệu (cơm, gà, trứng, dầu ăn, rau...)',
              prefixIcon: Icon(Icons.search_rounded),
              contentPadding: EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 10,
              ),
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 36,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                _FilterPill(
                  label: 'Tất cả',
                  selected: _ingCategory == null,
                  onTap: () => setState(() => _ingCategory = null),
                ),
                ...IngredientCategory.values.map(
                  (c) => _FilterPill(
                    label: c.label,
                    selected: _ingCategory == c,
                    onTap: () => setState(() => _ingCategory = c),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          ...filteredIngredients.map((ing) {
            final added = _pickedIngredients.containsKey(ing.id);
            final unitKcal = ing.kcalForGrams(ing.unitGrams).round();
            return Container(
              margin: const EdgeInsets.only(bottom: 6),
              decoration: BoxDecoration(
                color: added
                    ? AppTheme.primaryColor.withValues(alpha: 0.10)
                    : AppTheme.subtleSurfaceColor(context),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: added
                      ? AppTheme.primaryColor
                      : AppTheme.cardBorderColor(context),
                ),
              ),
              child: ListTile(
                dense: true,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 2,
                ),
                title: Text(
                  ing.name,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: primaryText,
                  ),
                ),
                subtitle: Text(
                  '${ing.unitLabel} (~${ing.unitGrams.round()}g) ≈ $unitKcal kcal · ${ing.kcalPer100g.round()} kcal/100g',
                  style: TextStyle(fontSize: 12, color: secondaryText),
                ),
                trailing: FilledButton.tonal(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 34),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  onPressed: () => setState(() {
                    final existing = _pickedIngredients[ing.id];
                    if (existing != null) {
                      existing.grams = (existing.grams + ing.unitGrams).clamp(
                        5,
                        2000,
                      );
                    } else {
                      _pickedIngredients[ing.id] = _SelectedIngredient(
                        ingredient: ing,
                        grams: ing.unitGrams,
                      );
                    }
                  }),
                  child: Text(added ? '+ ${ing.unitLabel}' : '+ Thêm'),
                ),
              ),
            );
          }),
        ],
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // TAB 3: Nhập nhanh (khi đã biết sẵn calo)
  // ---------------------------------------------------------------------------

  Widget _buildManualTab(BuildContext context) {
    final secondaryText = AppTheme.secondaryTextColor(context);
    const presets = <(String, int)>[
      ('Bữa nhẹ ~150', 150),
      ('Bữa vừa ~350', 350),
      ('Đầy đặn ~550', 550),
      ('Thịnh soạn ~750', 750),
    ];

    return ListView(
      controller: widget.scrollController,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.only(bottom: 16),
      children: [
        TextField(
          controller: _manualNameCtrl,
          decoration: const InputDecoration(
            labelText: 'Tên món ăn',
            hintText: 'VD: Cơm sườn bì chả',
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _manualKcalCtrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
            labelText: 'Calo (kcal)',
            hintText: 'VD: 450',
          ),
        ),
        const SizedBox(height: 12),
        Text(
          'Ước lượng nhanh nếu chưa nhớ chính xác:',
          style: TextStyle(fontSize: 13.5, color: secondaryText),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: presets
              .map(
                (p) => ActionChip(
                  label: Text(p.$1, style: const TextStyle(fontSize: 13.5)),
                  onPressed: () =>
                      setState(() => _manualKcalCtrl.text = '${p.$2}'),
                ),
              )
              .toList(),
        ),
        const SizedBox(height: 8),
        CheckboxListTile(
          value: _manualSaveAsCustom,
          onChanged: (v) => setState(() => _manualSaveAsCustom = v ?? false),
          dense: true,
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          title: const Text(
            'Lưu vào "Món của tôi" để lần sau chọn nhanh',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Thanh nút Lưu ở đáy
  // ---------------------------------------------------------------------------

  Widget _buildBottomBar(BuildContext context) {
    switch (_tab) {
      case _MealInputTab.catalog:
        final count = _picked.length;
        final totalKcal = _picked.values.fold<double>(
          0,
          (sum, e) => sum + e.totalKcal,
        );
        return ElevatedButton.icon(
          onPressed: (count == 0 || _saving) ? null : _savePickedCatalogMeals,
          icon: const Icon(Icons.check_rounded),
          label: Text(
            count == 0
                ? 'Chọn món ở trên để ghi'
                : 'Lưu $count món (${totalKcal.round()} kcal)',
          ),
        );
      case _MealInputTab.calculator:
        final kcal = _calcMode == _CalcMode.ingredients
            ? calculateIngredientsTotal(
                _pickedIngredients.values.map(
                  (e) => (ingredient: e.ingredient, grams: e.grams),
                ),
              ).kcal
            : calculateMacroCalories(
                proteinG: _parseNum(_proteinCtrl.text),
                carbsG: _parseNum(_carbsCtrl.text),
                fatG: _parseNum(_fatCtrl.text),
              );
        return ElevatedButton.icon(
          onPressed: _saving ? null : _saveCalculatedMeal,
          icon: const Icon(Icons.check_rounded),
          label: Text(
            kcal > 0 ? 'Lưu món (${kcal.round()} kcal)' : 'Lưu món vừa tính',
          ),
        );
      case _MealInputTab.manual:
        return ElevatedButton.icon(
          onPressed: _saving ? null : _saveManualMeal,
          icon: const Icon(Icons.check_rounded),
          label: const Text('Lưu bữa ăn'),
        );
    }
  }
}

class _ModeTabBar extends StatelessWidget {
  const _ModeTabBar({
    required this.current,
    required this.pickedCount,
    required this.onChanged,
  });

  final _MealInputTab current;
  final int pickedCount;
  final ValueChanged<_MealInputTab> onChanged;

  @override
  Widget build(BuildContext context) {
    final bg = AppTheme.subtleSurfaceColor(context);
    final activeBg = AppTheme.cardBg(context);
    final primaryText = AppTheme.primaryTextColor(context);
    final secondaryText = AppTheme.secondaryTextColor(context);

    Widget buildTab(_MealInputTab tab, IconData icon, String label) {
      final selected = current == tab;
      return Expanded(
        child: GestureDetector(
          onTap: () => onChanged(tab),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 6),
            decoration: BoxDecoration(
              color: selected ? activeBg : Colors.transparent,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  icon,
                  size: 16,
                  color: selected ? AppTheme.primaryColor : secondaryText,
                ),
                const SizedBox(width: 5),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                      color: selected ? primaryText : secondaryText,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          buildTab(
            _MealInputTab.catalog,
            Icons.menu_book_rounded,
            pickedCount > 0 ? 'Chọn món ($pickedCount)' : 'Chọn món',
          ),
          buildTab(_MealInputTab.calculator, Icons.calculate_rounded, 'Tính calo'),
          buildTab(_MealInputTab.manual, Icons.edit_rounded, 'Nhập nhanh'),
        ],
      ),
    );
  }
}

class _FilterPill extends StatelessWidget {
  const _FilterPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: ChoiceChip(
        label: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: selected
                ? (isDark ? const Color(0xFF69F0AE) : const Color(0xFF007A3D))
                : AppTheme.secondaryTextColor(context),
          ),
        ),
        selected: selected,
        showCheckmark: false,
        visualDensity: VisualDensity.compact,
        selectedColor: AppTheme.primaryColor.withValues(
          alpha: isDark ? 0.24 : 0.14,
        ),
        onSelected: (_) => onTap(),
      ),
    );
  }
}

class _CatalogFoodRow extends StatelessWidget {
  const _CatalogFoodRow({
    required this.id,
    required this.name,
    required this.serving,
    required this.kcal,
    required this.macroHint,
    required this.selected,
    required this.onToggle,
    required this.onStepPortion,
    this.onDeleteCustom,
  });

  final String id;
  final String name;
  final String serving;
  final double kcal;
  final String macroHint;
  final _SelectedCatalogItem? selected;
  final VoidCallback onToggle;
  final ValueChanged<double> onStepPortion;
  final VoidCallback? onDeleteCustom;

  @override
  Widget build(BuildContext context) {
    final isSelected = selected != null;
    final primaryText = AppTheme.primaryTextColor(context);
    final secondaryText = AppTheme.secondaryTextColor(context);
    final isDark = AppTheme.isDark(context);

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: isSelected
            ? AppTheme.primaryColor.withValues(alpha: isDark ? 0.18 : 0.09)
            : AppTheme.subtleSurfaceColor(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isSelected
              ? AppTheme.primaryColor
              : AppTheme.cardBorderColor(context),
          width: isSelected ? 1.4 : 1,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onToggle,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Icon(
                isSelected
                    ? Icons.check_circle_rounded
                    : Icons.add_circle_outline_rounded,
                color: isSelected ? AppTheme.primaryColor : secondaryText,
                size: 24,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: primaryText,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '$serving · $macroHint',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: secondaryText),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (isSelected) ...[
                IconButton(
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                  icon: const Icon(Icons.remove_rounded, size: 18),
                  onPressed: () => onStepPortion(-0.5),
                ),
                Column(
                  children: [
                    Text(
                      selected!.portions == selected!.portions.roundToDouble()
                          ? '${selected!.portions.toInt()}x'
                          : '${selected!.portions.toStringAsFixed(1)}x',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.primaryColor,
                      ),
                    ),
                    Text(
                      '${selected!.totalKcal.round()} kcal',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: primaryText,
                      ),
                    ),
                  ],
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                  icon: const Icon(
                    Icons.add_rounded,
                    size: 18,
                    color: AppTheme.primaryColor,
                  ),
                  onPressed: () => onStepPortion(0.5),
                ),
              ] else ...[
                Text(
                  '${kcal.round()} kcal',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: primaryText,
                  ),
                ),
                if (onDeleteCustom != null)
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Xóa món tự lưu',
                    icon: Icon(
                      Icons.delete_outline_rounded,
                      size: 18,
                      color: secondaryText,
                    ),
                    onPressed: onDeleteCustom,
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
