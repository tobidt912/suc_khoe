import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../app/theme/app_theme.dart';
import '../../../core/constants/foods.dart';
import '../data/food_suggestion.dart';
import '../data/food_suggestion_service.dart';
import 'meal_suggestion_widgets.dart';

/// Mở BottomSheet gợi ý món ăn Việt thông minh (xem tới 8 món xếp hạng cao nhất theo bữa,
/// hỗ trợ chọn bữa Sáng/Trưa/Tối/Phụ và ghi bữa ăn 1 chạm).
Future<void> showFoodSuggestionSheet(
  BuildContext context, {
  String? mealType,
  FoodSuggestionService? service,
}) {
  final resolved = resolveFoodSuggestionService(context, service);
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
      initialChildSize: 0.82,
      minChildSize: 0.50,
      maxChildSize: 0.94,
      builder: (sheetCtx, scrollController) => _FoodSuggestionSheetBody(
        service: resolved,
        initialMealType: mealType,
        scrollController: scrollController,
      ),
    ),
  );
}

class _FoodSuggestionSheetBody extends StatefulWidget {
  const _FoodSuggestionSheetBody({
    required this.service,
    this.initialMealType,
    required this.scrollController,
  });

  final FoodSuggestionService service;
  final String? initialMealType;
  final ScrollController scrollController;

  @override
  State<_FoodSuggestionSheetBody> createState() =>
      _FoodSuggestionSheetBodyState();
}

class _FoodSuggestionSheetBodyState extends State<_FoodSuggestionSheetBody> {
  late String _mealType;
  FoodSuggestionResult? _result;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _mealType =
        (widget.initialMealType != null &&
            kMealTypes.contains(widget.initialMealType))
        ? widget.initialMealType!
        : FoodSuggestionService.mealTypeForHour(DateTime.now().hour);
    _load();
  }

  Future<void> _load() async {
    try {
      final res = await widget.service.suggest(mealType: _mealType, limit: 8);
      if (mounted) {
        setState(() {
          _result = res;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  void _onSelectMeal(String type) {
    if (_mealType == type) return;
    setState(() {
      _mealType = type;
      _loading = true;
    });
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final primaryText = AppTheme.primaryTextColor(context);
    final secondaryText = AppTheme.secondaryTextColor(context);
    const accent = Color(0xFFFB8C00);
    final summaryBg = AppTheme.primaryColor.withValues(
      alpha: isDark ? 0.18 : 0.10,
    );
    final summaryText = isDark
        ? const Color(0xFF69F0AE)
        : const Color(0xFF007A3D);

    final items = _result?.items ?? const <FoodSuggestion>[];

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: isDark ? 0.22 : 0.14),
                    shape: BoxShape.circle,
                  ),
                  child: const Center(
                    child: FaIcon(
                      FontAwesomeIcons.bowlFood,
                      color: accent,
                      size: 19,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Thực đơn Việt gợi ý cho bạn',
                        style: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                          color: primaryText,
                        ),
                      ),
                      Text(
                        'Khẩu phần ước tính trung bình · ghi nhanh 1 chạm',
                        style: TextStyle(fontSize: 13, color: secondaryText),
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
            const SizedBox(height: 12),
            MealSlotSelectorRow(
              selectedMealType: _mealType,
              onSelected: _onSelectMeal,
            ),
            if (_result != null) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: summaryBg,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(
                  _result!.summary,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: summaryText,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 10),
            Expanded(
              child: _loading && _result == null
                  ? const Center(child: CircularProgressIndicator())
                  : items.isEmpty
                  ? Center(
                      child: Text(
                        'Chưa có món ăn phù hợp trong khung bữa này.',
                        style: TextStyle(fontSize: 15, color: secondaryText),
                      ),
                    )
                  : ListView.separated(
                      controller: widget.scrollController,
                      padding: const EdgeInsets.only(bottom: 12),
                      itemCount: items.length + 1,
                      separatorBuilder: (context, index) =>
                          const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        if (index == items.length) {
                          return Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: 4,
                            ),
                            child: Text(
                              FoodSuggestionResult.disclaimer,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 12,
                                fontStyle: FontStyle.italic,
                                color: secondaryText,
                              ),
                            ),
                          );
                        }
                        return MealSuggestionTile(
                          suggestion: items[index],
                          mealType: _mealType,
                          onLogged: _load,
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
