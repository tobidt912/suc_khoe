import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:provider/provider.dart';

import '../../../app/app_dependencies.dart';
import '../../../app/app_shell.dart';
import '../../../app/theme/app_theme.dart';
import '../../../core/constants/foods.dart';
import '../../../shared/widgets/common_widgets.dart';
import '../../activity/domain/activity_cubit.dart';
import '../../records/domain/record_cubit.dart';
import '../data/food_suggestion.dart';
import '../data/food_suggestion_service.dart';
import 'ai_nutrition_chat_screen.dart';
import 'food_suggestion_sheet.dart';

/// Khởi tạo hoặc lấy [FoodSuggestionService] từ tham số truyền vào, Provider,
/// hoặc tự dựng từ [AppDependencies] hiện có.
FoodSuggestionService resolveFoodSuggestionService(
  BuildContext context,
  FoodSuggestionService? explicit,
) {
  if (explicit != null) return explicit;
  try {
    final provided = Provider.of<FoodSuggestionService?>(
      context,
      listen: false,
    );
    if (provided != null) return provided;
  } catch (_) {}

  final deps = Provider.of<AppDependencies>(context, listen: false);
  return FoodSuggestionService(
    records: deps.records,
    meals: deps.meals,
    prefs: deps.prefs,
    heightCm: () => deps.recommendations.heightCm,
    thresholds: deps.thresholds,
  );
}

String mealSlotDisplayLabel(String mealType) {
  switch (mealType) {
    case 'sáng':
      return 'Sáng';
    case 'trưa':
      return 'Trưa';
    case 'tối':
      return 'Tối';
    case 'phụ':
    default:
      return 'Phụ';
  }
}

/// Ghi nhanh 1 món ăn vào nhật ký bữa ăn qua [ActivityCubit.addMeal] và hiện SnackBar xác nhận.
Future<bool> quickLogSuggestedMeal(
  BuildContext context, {
  required String mealType,
  required FoodSuggestion suggestion,
  Future<void> Function(String mealType, String name, double calories)?
  onQuickLogMeal,
}) async {
  final food = suggestion.food;
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    if (onQuickLogMeal != null) {
      await onQuickLogMeal(mealType, food.displayName, food.kcal);
    } else {
      final cubit = Provider.of<ActivityCubit>(context, listen: false);
      await cubit.addMeal(
        mealType: mealType,
        name: food.displayName,
        calories: food.kcal,
      );
    }
    if (messenger != null) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 2),
            behavior: SnackBarBehavior.floating,
            content: Text(
              'Đã ghi ${food.displayName} vào bữa $mealType (+${food.kcal.round()} kcal)',
            ),
          ),
        );
    }
    return true;
  } catch (_) {
    if (messenger != null) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('Không thể ghi bữa ăn lúc này')),
        );
    }
    return false;
  }
}

/// Thẻ hiển thị 1 món ăn đề xuất (dùng chung cho cả Compact Card ngang, Section dọc và BottomSheet).
class MealSuggestionTile extends StatefulWidget {
  const MealSuggestionTile({
    super.key,
    required this.suggestion,
    required this.mealType,
    this.compact = false,
    this.onQuickLogMeal,
    this.onLogged,
  });

  final FoodSuggestion suggestion;
  final String mealType;
  final bool compact;
  final Future<void> Function(String mealType, String name, double calories)?
  onQuickLogMeal;
  final VoidCallback? onLogged;

  @override
  State<MealSuggestionTile> createState() => _MealSuggestionTileState();
}

class _MealSuggestionTileState extends State<MealSuggestionTile> {
  bool _justLogged = false;
  bool _submitting = false;
  Timer? _resetTimer;

  @override
  void dispose() {
    _resetTimer?.cancel();
    super.dispose();
  }

  Future<void> _handleLog() async {
    if (_submitting) return;
    setState(() => _submitting = true);
    final ok = await quickLogSuggestedMeal(
      context,
      mealType: widget.mealType,
      suggestion: widget.suggestion,
      onQuickLogMeal: widget.onQuickLogMeal,
    );
    if (!mounted) return;
    setState(() {
      _submitting = false;
      if (ok) _justLogged = true;
    });
    if (ok) {
      widget.onLogged?.call();
      _resetTimer?.cancel();
      _resetTimer = Timer(const Duration(milliseconds: 1500), () {
        if (mounted) {
          setState(() => _justLogged = false);
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final primaryText = AppTheme.primaryTextColor(context);
    final secondaryText = AppTheme.secondaryTextColor(context);
    final food = widget.suggestion.food;

    const kcalAccent = Color(0xFFFB8C00);
    final kcalTextColor = isDark
        ? const Color(0xFFFFB74D)
        : const Color(0xFFE65100);
    final chipBg = AppTheme.primaryColor.withValues(
      alpha: isDark ? 0.18 : 0.10,
    );
    final chipText = AppTheme.accentTextColor(context);

    final badges = food.benefitBadges.take(widget.compact ? 2 : 3).toList();

    return Container(
      decoration: BoxDecoration(
        color: widget.compact
            ? AppTheme.subtleSurfaceColor(context)
            : AppTheme.cardBg(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: AppTheme.cardBorderColor(context),
          width: 1,
        ),
      ),
      padding: EdgeInsets.all(widget.compact ? 14 : 15),
      child: Column(
        mainAxisSize: widget.compact ? MainAxisSize.max : MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Hàng 1: Tên món + Khẩu phần & Pill Calo
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  food.displayName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: widget.compact ? 15.5 : 16.5,
                    fontWeight: FontWeight.w800,
                    height: 1.25,
                    color: primaryText,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: kcalAccent.withValues(alpha: isDark ? 0.22 : 0.14),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  '${food.kcal.round()} kcal',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: kcalTextColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),

          // Hàng 2: Chip lợi ích ngắn + chỉ số muối / đạm
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final badge in badges)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: chipBg,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    badge,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: chipText,
                    ),
                  ),
                ),
              if (!widget.compact)
                Text(
                  'Đạm ${food.proteinG.toStringAsFixed(0)}g · Na ${food.sodiumMg}mg',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: secondaryText,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),

          // Hàng 3: Lý do cá nhân hóa theo sức khỏe
          Text(
            widget.suggestion.primaryReason,
            maxLines: widget.compact ? 2 : 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              height: 1.3,
              color: secondaryText,
            ),
          ),

          if (widget.compact) const Spacer() else const SizedBox(height: 12),

          // Hàng 4: Nút 1 chạm "+ Ghi bữa này"
          SizedBox(
            width: double.infinity,
            height: 44,
            child: Material(
              color: _justLogged
                  ? AppTheme.primaryColor
                  : AppTheme.primaryColor.withValues(
                      alpha: isDark ? 0.22 : 0.12,
                    ),
              borderRadius: BorderRadius.circular(16),
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: _handleLog,
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: AppTheme.primaryColor.withValues(
                        alpha: _justLogged ? 1.0 : 0.45,
                      ),
                      width: 1.2,
                    ),
                  ),
                  alignment: Alignment.center,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _justLogged
                            ? Icons.check_rounded
                            : Icons.add_circle_outline_rounded,
                        size: 19,
                        color: _justLogged ? Colors.white : chipText,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        _justLogged ? 'Đã ghi' : '+ Ghi bữa này',
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w800,
                          color: _justLogged ? Colors.white : chipText,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Hàng chọn khung bữa ăn (Sáng / Trưa / Tối / Phụ) đồng bộ Light & Dark Mode.
class MealSlotSelectorRow extends StatelessWidget {
  const MealSlotSelectorRow({
    super.key,
    required this.selectedMealType,
    required this.onSelected,
    this.compact = false,
  });

  final String selectedMealType;
  final ValueChanged<String> onSelected;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final primaryText = AppTheme.primaryTextColor(context);
    final secondaryText = AppTheme.secondaryTextColor(context);
    final subtleBg = AppTheme.subtleSurfaceColor(context);

    return Row(
      children: [
        for (var i = 0; i < kMealTypes.length; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(
            child: _SlotPill(
              label: mealSlotDisplayLabel(kMealTypes[i]),
              selected: selectedMealType == kMealTypes[i],
              compact: compact,
              isDark: isDark,
              primaryText: primaryText,
              secondaryText: secondaryText,
              subtleBg: subtleBg,
              onTap: () => onSelected(kMealTypes[i]),
            ),
          ),
        ],
      ],
    );
  }
}

class _SlotPill extends StatelessWidget {
  const _SlotPill({
    required this.label,
    required this.selected,
    required this.compact,
    required this.isDark,
    required this.primaryText,
    required this.secondaryText,
    required this.subtleBg,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final bool compact;
  final bool isDark;
  final Color primaryText;
  final Color secondaryText;
  final Color subtleBg;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final activeBg = AppTheme.primaryColor.withValues(
      alpha: isDark ? 0.20 : 0.12,
    );
    final activeText = AppTheme.accentTextColor(context);

    return Material(
      color: selected ? activeBg : subtleBg,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          constraints: BoxConstraints(minHeight: compact ? 38 : 42),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected
                  ? AppTheme.primaryColor.withValues(alpha: 0.65)
                  : Colors.transparent,
              width: 1.2,
            ),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
              fontSize: compact ? 13.5 : 14.5,
              fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
              color: selected ? activeText : secondaryText,
            ),
          ),
        ),
      ),
    );
  }
}

/// Mixin tự động lắng nghe thay đổi của bữa ăn, chỉ số sức khỏe và mục tiêu
/// để làm mới danh sách đề xuất món ăn realtime không cần reload.
mixin _ReactiveSuggestionLoader<T extends StatefulWidget> on State<T> {
  FoodSuggestionService? get explicitService;
  String? get initialMealType;
  int get suggestionLimit;

  late String selectedMealType;
  FoodSuggestionService? _service;
  FoodSuggestionResult? result;
  bool loading = true;

  StreamSubscription<ActivityState>? _activitySub;
  StreamSubscription<RecordState>? _recordSub;
  ValueListenable<dynamic>? _prefsListenable;
  bool _bound = false;

  FoodSuggestionService get resolvedService => _service!;

  @override
  void initState() {
    super.initState();
    selectedMealType =
        (initialMealType != null && kMealTypes.contains(initialMealType))
        ? initialMealType!
        : FoodSuggestionService.mealTypeForHour(DateTime.now().hour);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _service = resolveFoodSuggestionService(context, explicitService);
    if (!_bound) {
      _bound = true;
      _bindListeners();
      reloadSuggestions();
    }
  }

  void _bindListeners() {
    try {
      final actCubit = Provider.of<ActivityCubit?>(context, listen: false);
      if (actCubit != null) {
        _activitySub = actCubit.stream.listen((state) {
          if (state is ActivityLoaded) {
            reloadSuggestions();
          }
        });
      }
    } catch (_) {}

    try {
      final recCubit = Provider.of<RecordCubit?>(context, listen: false);
      if (recCubit != null) {
        _recordSub = recCubit.stream.listen((_) => reloadSuggestions());
      }
    } catch (_) {}

    try {
      final deps = Provider.of<AppDependencies?>(context, listen: false);
      if (deps != null) {
        _prefsListenable = deps.prefs.listenable;
        _prefsListenable?.addListener(_onPrefsChanged);
      }
    } catch (_) {}
  }

  void _onPrefsChanged() {
    reloadSuggestions();
  }

  Future<void> reloadSuggestions() async {
    final svc = _service;
    if (svc == null) return;
    try {
      final res = await svc.suggest(
        mealType: selectedMealType,
        limit: suggestionLimit,
      );
      if (mounted) {
        setState(() {
          result = res;
          loading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => loading = false);
      }
    }
  }

  void selectMealSlot(String mealType) {
    if (selectedMealType == mealType) return;
    setState(() {
      selectedMealType = mealType;
      loading = true;
    });
    reloadSuggestions();
  }

  @override
  void dispose() {
    _activitySub?.cancel();
    _recordSub?.cancel();
    _prefsListenable?.removeListener(_onPrefsChanged);
    super.dispose();
  }
}

/// Thẻ đề xuất bữa ăn gọn trên `DashboardScreen` (đặt dưới `_MealSummaryCard`,
/// điều khiển ẩn/hiện bởi khóa `mealSuggestions` trong `UserPrefs`).
class MealSuggestionCompactCard extends StatefulWidget {
  const MealSuggestionCompactCard({
    super.key,
    this.service,
    this.initialMealType,
    this.onSeeAllTap,
    this.onQuickLogMeal,
    this.itemCount = 3,
  });

  final FoodSuggestionService? service;
  final String? initialMealType;
  final VoidCallback? onSeeAllTap;
  final Future<void> Function(String mealType, String name, double calories)?
  onQuickLogMeal;
  final int itemCount;

  @override
  State<MealSuggestionCompactCard> createState() =>
      _MealSuggestionCompactCardState();
}

class _MealSuggestionCompactCardState extends State<MealSuggestionCompactCard>
    with _ReactiveSuggestionLoader<MealSuggestionCompactCard> {
  @override
  FoodSuggestionService? get explicitService => widget.service;

  @override
  String? get initialMealType => widget.initialMealType;

  @override
  int get suggestionLimit => widget.itemCount;

  void _handleSeeAll() {
    if (widget.onSeeAllTap != null) {
      widget.onSeeAllTap!();
      return;
    }
    showFoodSuggestionSheet(
      context,
      mealType: selectedMealType,
      service: _service,
    );
  }

  void _handleAskAi() {
    openAiNutritionChat(
      context,
      mealType: selectedMealType,
      onQuickLogMeal: widget.onQuickLogMeal,
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final primaryText = AppTheme.primaryTextColor(context);
    final secondaryText = AppTheme.secondaryTextColor(context);
    final accentText = AppTheme.accentTextColor(context);
    const headerAccent = Color(0xFFEA580C);
    final summaryBg = AppTheme.primaryColor.withValues(
      alpha: isDark ? 0.14 : 0.08,
    );

    final items = result?.items ?? const <FoodSuggestion>[];

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 5),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTheme.cardBg(context),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: AppTheme.cardBorderColor(context),
          width: 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header: Icon + "Gợi ý bữa ăn" + nút "Hỏi AI"
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: headerAccent.withValues(alpha: isDark ? 0.18 : 0.10),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Center(
                  child: FaIcon(
                    FontAwesomeIcons.bowlFood,
                    color: headerAccent,
                    size: 17,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Gợi ý bữa ăn',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: primaryText,
                  ),
                ),
              ),
              Material(
                color: AppTheme.primaryColor.withValues(
                  alpha: isDark ? 0.20 : 0.12,
                ),
                borderRadius: BorderRadius.circular(10),
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: _handleAskAi,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.auto_awesome_rounded,
                          size: 15,
                          color: accentText,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          'Hỏi AI',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: accentText,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: _handleSeeAll,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 6,
                  ),
                  child: Icon(
                    Icons.chevron_right_rounded,
                    size: 20,
                    color: secondaryText,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // 4 chip chọn bữa Sáng / Trưa / Tối / Phụ
          MealSlotSelectorRow(
            selectedMealType: selectedMealType,
            onSelected: selectMealSlot,
            compact: true,
          ),
          const SizedBox(height: 10),

          // Dòng lý do tổng quan màu xanh lá nhẹ
          if (result != null)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: summaryBg,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                result!.summary,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: accentText,
                ),
              ),
            ),
          const SizedBox(height: 12),

          // Danh sách ngang 3 món phù hợp nhất
          if (loading && result == null)
            const SizedBox(
              height: 180,
              child: Center(child: CircularProgressIndicator()),
            )
          else if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Text(
                'Chưa có gợi ý phù hợp cho khung bữa này.',
                style: TextStyle(fontSize: 14.5, color: secondaryText),
              ),
            )
          else
            SizedBox(
              height: 208,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                physics: const BouncingScrollPhysics(),
                itemCount: items.length,
                separatorBuilder: (context, index) => const SizedBox(width: 12),
                itemBuilder: (context, index) {
                  return SizedBox(
                    width: 272,
                    child: MealSuggestionTile(
                      suggestion: items[index],
                      mealType: selectedMealType,
                      compact: true,
                      onQuickLogMeal: widget.onQuickLogMeal,
                      onLogged: reloadSuggestions,
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

/// Khu vực gợi ý thực đơn đầy đủ trên `ActivityScreen`
/// (đặt ngay trên `SectionTitle('Bữa ăn hôm nay')`).
class MealSuggestionSection extends StatefulWidget {
  const MealSuggestionSection({
    super.key,
    this.service,
    this.initialMealType,
    this.onQuickLogMeal,
    this.itemCount = 4,
    this.showSectionTitle = true,
  });

  final FoodSuggestionService? service;
  final String? initialMealType;
  final Future<void> Function(String mealType, String name, double calories)?
  onQuickLogMeal;
  final int itemCount;
  final bool showSectionTitle;

  @override
  State<MealSuggestionSection> createState() => _MealSuggestionSectionState();
}

class _MealSuggestionSectionState extends State<MealSuggestionSection>
    with _ReactiveSuggestionLoader<MealSuggestionSection> {
  @override
  FoodSuggestionService? get explicitService => widget.service;

  @override
  String? get initialMealType => widget.initialMealType;

  @override
  int get suggestionLimit => widget.itemCount;

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final secondaryText = AppTheme.secondaryTextColor(context);
    final bannerBg = AppTheme.primaryColor.withValues(
      alpha: isDark ? 0.14 : 0.08,
    );
    final bannerText = AppTheme.accentTextColor(context);

    final items = result?.items ?? const <FoodSuggestion>[];
    final flags = result?.flags ?? const <HealthFlag>{};

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.showSectionTitle)
          SectionTitle(
            'Gợi ý thực đơn cho bạn',
            trailing: Material(
              color: AppTheme.primaryColor.withValues(
                alpha: isDark ? 0.20 : 0.12,
              ),
              borderRadius: BorderRadius.circular(10),
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => openAiNutritionChat(
                  context,
                  mealType: selectedMealType,
                  onQuickLogMeal: widget.onQuickLogMeal,
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 6,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.auto_awesome_rounded,
                        size: 15,
                        color: bannerText,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        'Hỏi AI thực đơn',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: bannerText,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),

        // Banner ngữ cảnh sức khỏe + lựa chọn bữa Sáng/Trưa/Tối/Phụ
        Container(
          margin: const EdgeInsets.symmetric(vertical: 4),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppTheme.cardBg(context),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: AppTheme.cardBorderColor(context),
              width: 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              MealSlotSelectorRow(
                selectedMealType: selectedMealType,
                onSelected: selectMealSlot,
              ),
              if (result != null) ...[
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: bannerBg,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.tips_and_updates_rounded,
                            size: 18,
                            color: bannerText,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              result!.summary,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: bannerText,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (flags.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final f in flags)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: AppTheme.cardBg(context).withValues(
                                    alpha: isDark ? 0.55 : 0.85,
                                  ),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  f.shortLabel,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: bannerText,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),

        const SizedBox(height: 6),

        if (loading && result == null)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (items.isEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                'Chưa có món ăn phù hợp trong khung bữa này.',
                style: TextStyle(fontSize: 15, color: secondaryText),
              ),
            ),
          )
        else
          for (final item in items)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: MealSuggestionTile(
                suggestion: item,
                mealType: selectedMealType,
                onQuickLogMeal: widget.onQuickLogMeal,
                onLogged: reloadSuggestions,
              ),
            ),

        Padding(
          padding: const EdgeInsets.only(left: 4, top: 4, bottom: 6),
          child: Text(
            FoodSuggestionResult.disclaimer,
            style: TextStyle(
              fontSize: 12,
              fontStyle: FontStyle.italic,
              color: secondaryText,
            ),
          ),
        ),
      ],
    );
  }
}

/// Tiện ích điều hướng sang khu thực đơn ở Tab Vận động (hoặc mở Sheet nếu không có AppShell).
void navigateToNutritionOrShowSheet(
  BuildContext context, {
  String? mealType,
  FoodSuggestionService? service,
}) {
  final hasShell = context.findAncestorWidgetOfExactType<AppShell>() != null;
  if (hasShell) {
    AppShell.switchTab(context, 2);
  } else {
    showFoodSuggestionSheet(context, mealType: mealType, service: service);
  }
}
