import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../app/app_dependencies.dart';
import '../../../app/theme/app_theme.dart';
import '../../../core/constants/foods.dart';
import '../../../shared/widgets/clean_controls.dart';
import '../../activity/domain/activity_cubit.dart';
import '../data/ai_food_advisor_service.dart';
import '../data/calorie_calculator.dart';
import '../data/food_suggestion_service.dart';
import 'meal_suggestion_widgets.dart';

/// Lấy [AiFoodAdvisorService] từ tham số truyền vào, Provider, hoặc tự dựng từ [AppDependencies].
AiFoodAdvisorService? resolveAiFoodAdvisorService(
  BuildContext context,
  AiFoodAdvisorService? explicit,
) {
  if (explicit != null) return explicit;
  try {
    final provided = Provider.of<AiFoodAdvisorService?>(context, listen: false);
    if (provided != null) return provided;
  } catch (_) {}
  try {
    return Provider.of<AppDependencies>(context, listen: false).aiFoodAdvisor;
  } catch (_) {
    return null;
  }
}

/// Mở BottomSheet Trợ lý thực đơn AI (hỗ trợ chọn bữa + Cả ngày, 6 chip yêu cầu kết hợp,
/// ô hỏi tự do theo nguyên liệu/mục tiêu, ghi bữa 1 chạm và lưu vào "Món của tôi").
Future<void> showFoodSuggestionSheet(
  BuildContext context, {
  String? mealType,
  FoodSuggestionService? service,
  AiFoodAdvisorService? aiService,
  bool autoTriggerAi = false,
  Future<void> Function(String mealType, String name, double calories)?
  onQuickLogMeal,
}) {
  final resolvedOffline = resolveFoodSuggestionService(context, service);
  final resolvedAi = resolveAiFoodAdvisorService(context, aiService);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: AppTheme.cardBg(context),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.88,
        minChildSize: 0.55,
        maxChildSize: 0.95,
        builder: (sheetCtx, scrollController) => _FoodSuggestionSheetBody(
          offlineService: resolvedOffline,
          aiService: resolvedAi,
          initialMealType: mealType,
          autoTriggerAi: autoTriggerAi,
          onQuickLogMeal: onQuickLogMeal,
          scrollController: scrollController,
        ),
      ),
    ),
  );
}

class _FoodSuggestionSheetBody extends StatefulWidget {
  const _FoodSuggestionSheetBody({
    required this.offlineService,
    required this.aiService,
    required this.scrollController,
    this.initialMealType,
    this.autoTriggerAi = false,
    this.onQuickLogMeal,
  });

  final FoodSuggestionService offlineService;
  final AiFoodAdvisorService? aiService;
  final String? initialMealType;
  final bool autoTriggerAi;
  final Future<void> Function(String mealType, String name, double calories)?
  onQuickLogMeal;
  final ScrollController scrollController;

  @override
  State<_FoodSuggestionSheetBody> createState() =>
      _FoodSuggestionSheetBodyState();
}

class _FoodSuggestionSheetBodyState extends State<_FoodSuggestionSheetBody> {
  late String _mealType;
  final Set<AiMealPreset> _selectedPresets = {};
  final TextEditingController _promptCtrl = TextEditingController();

  AiMealPlanResult? _plan;
  bool _loading = true;
  bool _callingAi = false;
  int _variationSeed = 0;

  @override
  void initState() {
    super.initState();
    _mealType =
        (widget.initialMealType != null &&
            kAiMealSlots.contains(widget.initialMealType))
        ? widget.initialMealType!
        : FoodSuggestionService.mealTypeForHour(DateTime.now().hour);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _loadInitial(triggerAi: widget.autoTriggerAi);
      }
    });
  }

  @override
  void dispose() {
    _promptCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadInitial({required bool triggerAi}) async {
    final ai = widget.aiService;
    if (ai != null) {
      final cached = ai.getCachedPlanForMeal(_mealType);
      if (cached != null) {
        if (mounted) {
          setState(() {
            _plan = cached;
            _loading = false;
            _callingAi = false;
          });
        }
        return;
      }
      if (triggerAi) {
        await _askAi(forceRefresh: false);
        return;
      }
      final offline = await ai.buildOfflinePlan(mealType: _mealType);
      if (mounted) {
        setState(() {
          _plan = offline;
          _loading = false;
        });
      }
      return;
    }

    await _loadOfflineOnly();
  }

  Future<void> _loadOfflineOnly() async {
    try {
      final slot = kMealTypes.contains(_mealType) ? _mealType : 'trưa';
      final res = await widget.offlineService.suggest(mealType: slot, limit: 8);
      if (!mounted) return;
      setState(() {
        _plan = AiMealPlanResult(
          summary: res.summary,
          items: res.items
              .map((s) => AiMealItem.fromOfflineSuggestion(s, mealType: slot))
              .toList(),
          source: AiSuggestionSource.offlineFallback,
          mealType: _mealType,
          generatedAt: DateTime.now(),
          flags: res.flags,
        );
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Chuyển tab khung bữa: ưu tiên hiện cache AI của bữa đó nếu có,
  /// nếu chưa có thì hiện ngoại tuyến ngay — KHÔNG tự bắn request AI hàng loạt.
  Future<void> _onSelectMeal(String slot) async {
    if (_mealType == slot) return;
    setState(() {
      _mealType = slot;
      _variationSeed = 0;
      _loading = true;
    });
    await _loadInitial(triggerAi: false);
  }

  Future<void> _askAi({
    required bool forceRefresh,
    bool nextVariation = false,
  }) async {
    final ai = widget.aiService;
    if (ai == null) {
      await _loadOfflineOnly();
      return;
    }
    if (_callingAi) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final nextSeed = nextVariation ? _variationSeed + 1 : 0;
    setState(() {
      _callingAi = true;
      _variationSeed = nextSeed;
      if (_plan == null) _loading = true;
    });
    try {
      final res = await ai.recommend(
        mealType: _mealType,
        presets: Set<AiMealPreset>.from(_selectedPresets),
        userPrompt: _promptCtrl.text,
        forceRefresh: forceRefresh || nextVariation,
        variationSeed: nextSeed,
      );
      if (mounted) {
        setState(() {
          _plan = res;
          _loading = false;
          _callingAi = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _callingAi = false;
        });
      }
    }
  }

  Future<bool> _logMeal(AiMealItem item) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      if (widget.onQuickLogMeal != null) {
        await widget.onQuickLogMeal!(item.mealType, item.displayName, item.kcal);
      } else {
        final cubit = Provider.of<ActivityCubit>(context, listen: false);
        await cubit.addMeal(
          mealType: item.mealType,
          name: item.displayName,
          calories: item.kcal,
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
                'Đã ghi ${item.displayName} vào bữa ${item.mealType} (+${item.kcal.round()} kcal)',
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

  Future<void> _saveToCustomFoods(AiMealItem item) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      final deps = Provider.of<AppDependencies?>(context, listen: false);
      if (deps == null) return;
      await CustomFoodStore(deps.metaBox).upsert(item.toCustomFoodItem());
      if (messenger != null) {
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              duration: const Duration(seconds: 2),
              behavior: SnackBarBehavior.floating,
              content: Text('Đã lưu "${item.name}" vào Món của tôi'),
            ),
          );
      }
    } catch (_) {}
  }

  static String _slotLabel(String slot) {
    if (slot == 'cả ngày') return 'Cả ngày';
    return mealSlotDisplayLabel(slot);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final primaryText = AppTheme.primaryTextColor(context);
    final secondaryText = AppTheme.secondaryTextColor(context);
    final accentText = AppTheme.accentTextColor(context);
    final borderColor = AppTheme.cardBorderColor(context);

    final plan = _plan;
    final items = plan?.items ?? const <AiMealItem>[];

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header sạch gọn
            Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: AppTheme.primaryColor.withValues(
                      alpha: isDark ? 0.20 : 0.12,
                    ),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    Icons.auto_awesome_rounded,
                    color: accentText,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Trợ lý thực đơn AI',
                        style: TextStyle(
                          fontSize: 18.5,
                          fontWeight: FontWeight.w700,
                          color: primaryText,
                        ),
                      ),
                      Text(
                        'Gợi ý theo calo, sức khỏe & nguyên liệu sẵn có',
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
            const SizedBox(height: 12),

            // 5 khung bữa ăn (Sáng / Trưa / Tối / Phụ / Cả ngày)
            CleanSegmentedControl<String>(
              compact: true,
              options: [
                for (final slot in kAiMealSlots)
                  CleanOption(value: slot, label: _slotLabel(slot)),
              ],
              selected: _mealType,
              onSelected: _onSelectMeal,
            ),
            const SizedBox(height: 10),

            // 6 chip ưu tiên chọn kết hợp
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              child: Row(
                children: [
                  for (var i = 0; i < AiMealPreset.values.length; i++) ...[
                    if (i > 0) const SizedBox(width: 6),
                    _PresetChip(
                      preset: AiMealPreset.values[i],
                      selected: _selectedPresets.contains(
                        AiMealPreset.values[i],
                      ),
                      onTap: () {
                        setState(() {
                          final p = AiMealPreset.values[i];
                          if (!_selectedPresets.remove(p)) {
                            _selectedPresets.add(p);
                          }
                        });
                      },
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 10),

            // Ô hỏi AI tự do + nút Gợi ý AI
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _promptCtrl,
                    maxLength: AiFoodAdvisorService.maxUserPromptLength,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _askAi(forceRefresh: true),
                    style: TextStyle(fontSize: 14.5, color: primaryText),
                    decoration: InputDecoration(
                      counterText: '',
                      isDense: true,
                      hintText: 'Tủ lạnh có gì, muốn ăn món nào...',
                      hintStyle: TextStyle(fontSize: 14, color: secondaryText),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  height: 44,
                  child: ElevatedButton.icon(
                    onPressed: _callingAi
                        ? null
                        : () => _askAi(forceRefresh: true),
                    style: ElevatedButton.styleFrom(
                      minimumSize: const Size(0, 44),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: _callingAi
                        ? const SizedBox(
                            width: 15,
                            height: 15,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.auto_awesome_rounded, size: 17),
                    label: Text(
                      _callingAi ? 'Đang tạo' : 'Gợi ý AI',
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),

            // Nội dung kết quả
            Expanded(
              child: (_loading && plan == null)
                  ? const Center(child: CircularProgressIndicator())
                  : ListView(
                      controller: widget.scrollController,
                      padding: const EdgeInsets.only(bottom: 12),
                      children: [
                        if (plan != null)
                          _PlanSummaryBanner(
                            plan: plan,
                            isDark: isDark,
                            callingAi: _callingAi,
                            onShuffleTap: () => _askAi(
                              forceRefresh: true,
                              nextVariation: true,
                            ),
                          ),
                        const SizedBox(height: 10),
                        if (items.isEmpty)
                          Container(
                            padding: const EdgeInsets.all(20),
                            decoration: BoxDecoration(
                              color: AppTheme.subtleSurfaceColor(context),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: borderColor, width: 1),
                            ),
                            child: Text(
                              'Chưa có món ăn phù hợp trong khung bữa này. Hãy bấm "Gợi ý AI" để tạo thực đơn mới.',
                              style: TextStyle(
                                fontSize: 14,
                                color: secondaryText,
                              ),
                            ),
                          )
                        else
                          for (final item in items)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: _AiMealItemCard(
                                item: item,
                                showMealBadge: _mealType == 'cả ngày',
                                onLog: () => _logMeal(item),
                                onSaveCustom: () => _saveToCustomFoods(item),
                              ),
                            ),
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 4,
                          ),
                          child: Text(
                            AiMealPlanResult.disclaimer,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12,
                              fontStyle: FontStyle.italic,
                              color: secondaryText,
                            ),
                          ),
                        ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PresetChip extends StatelessWidget {
  const _PresetChip({
    required this.preset,
    required this.selected,
    required this.onTap,
  });

  final AiMealPreset preset;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final activeBg = isDark
        ? AppTheme.primaryColor.withValues(alpha: 0.22)
        : AppTheme.primaryColor.withValues(alpha: 0.12);
    final activeFg = AppTheme.accentTextColor(context);
    final idleBg = AppTheme.subtleSurfaceColor(context);
    final idleFg = AppTheme.secondaryTextColor(context);

    return Material(
      color: selected ? activeBg : idleBg,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected
                  ? AppTheme.primaryColor.withValues(alpha: 0.65)
                  : Colors.transparent,
              width: 1,
            ),
          ),
          child: Text(
            preset.label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
              color: selected ? activeFg : idleFg,
            ),
          ),
        ),
      ),
    );
  }
}

class _PlanSummaryBanner extends StatelessWidget {
  const _PlanSummaryBanner({
    required this.plan,
    required this.isDark,
    required this.callingAi,
    required this.onShuffleTap,
  });

  final AiMealPlanResult plan;
  final bool isDark;
  final bool callingAi;
  final VoidCallback onShuffleTap;

  @override
  Widget build(BuildContext context) {
    final accentText = AppTheme.accentTextColor(context);
    final secondaryText = AppTheme.secondaryTextColor(context);
    final bg = plan.isFromAi
        ? AppTheme.primaryColor.withValues(alpha: isDark ? 0.15 : 0.08)
        : AppTheme.subtleSurfaceColor(context);
    final border = plan.isFromAi
        ? AppTheme.primaryColor.withValues(alpha: 0.30)
        : AppTheme.cardBorderColor(context);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: border, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: plan.isFromAi
                      ? AppTheme.primaryColor.withValues(
                          alpha: isDark ? 0.25 : 0.14,
                        )
                      : AppTheme.cardBg(context),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      plan.isFromAi
                          ? Icons.auto_awesome_rounded
                          : Icons.offline_bolt_outlined,
                      size: 13,
                      color: plan.isFromAi ? accentText : secondaryText,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      plan.isFromAi ? 'AI Gemini' : 'Gợi ý ngoại tuyến',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: plan.isFromAi ? accentText : secondaryText,
                      ),
                    ),
                  ],
                ),
              ),
              if (plan.remainingQuotaToday != null) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Còn ${plan.remainingQuotaToday} lượt',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11.5, color: secondaryText),
                  ),
                ),
              ] else
                const Spacer(),
              InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: callingAi ? null : onShuffleTap,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 3,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.refresh_rounded, size: 15, color: accentText),
                      const SizedBox(width: 3),
                      Text(
                        'Đổi món',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: accentText,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          if (plan.summary.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              plan.summary,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                height: 1.35,
                color: AppTheme.primaryTextColor(context),
              ),
            ),
          ],
          if (plan.tip.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              'Mẹo: ${plan.tip}',
              style: TextStyle(
                fontSize: 12.5,
                height: 1.35,
                color: secondaryText,
              ),
            ),
          ],
          if (plan.fallbackReason != null &&
              plan.fallbackReason!.trim().isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              plan.fallbackReason!,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: isDark
                    ? const Color(0xFFFBBF24)
                    : const Color(0xFFB45309),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _AiMealItemCard extends StatefulWidget {
  const _AiMealItemCard({
    required this.item,
    required this.showMealBadge,
    required this.onLog,
    required this.onSaveCustom,
  });

  final AiMealItem item;
  final bool showMealBadge;
  final Future<bool> Function() onLog;
  final Future<void> Function() onSaveCustom;

  @override
  State<_AiMealItemCard> createState() => _AiMealItemCardState();
}

class _AiMealItemCardState extends State<_AiMealItemCard> {
  bool _submitting = false;
  bool _justLogged = false;
  bool _savedCustom = false;
  Timer? _resetTimer;

  @override
  void dispose() {
    _resetTimer?.cancel();
    super.dispose();
  }

  Future<void> _handleLog() async {
    if (_submitting) return;
    setState(() => _submitting = true);
    final ok = await widget.onLog();
    if (!mounted) return;
    setState(() {
      _submitting = false;
      if (ok) _justLogged = true;
    });
    if (ok) {
      _resetTimer?.cancel();
      _resetTimer = Timer(const Duration(milliseconds: 1500), () {
        if (mounted) setState(() => _justLogged = false);
      });
    }
  }

  Future<void> _handleSaveCustom() async {
    if (_savedCustom) return;
    await widget.onSaveCustom();
    if (mounted) setState(() => _savedCustom = true);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final primaryText = AppTheme.primaryTextColor(context);
    final secondaryText = AppTheme.secondaryTextColor(context);
    final accentText = AppTheme.accentTextColor(context);
    final item = widget.item;

    const kcalAccent = Color(0xFFEA580C);
    final kcalTextColor = isDark
        ? const Color(0xFFFDBA74)
        : const Color(0xFFC2410C);

    final hasMacros = item.proteinG > 0 || item.carbG > 0 || item.fatG > 0;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.cardBg(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.cardBorderColor(context), width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (widget.showMealBadge) ...[
                      Container(
                        margin: const EdgeInsets.only(bottom: 4),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: AppTheme.subtleSurfaceColor(context),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          'Bữa ${mealSlotDisplayLabel(item.mealType)}',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: secondaryText,
                          ),
                        ),
                      ),
                    ],
                    Text(
                      item.displayName,
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        height: 1.25,
                        color: primaryText,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: kcalAccent.withValues(alpha: isDark ? 0.20 : 0.10),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '${item.kcal.round()} kcal',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: kcalTextColor,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
          if (hasMacros) ...[
            const SizedBox(height: 6),
            Text(
              'Đạm ${item.proteinG.round()}g · Tinh bột ${item.carbG.round()}g · Béo ${item.fatG.round()}g',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: secondaryText,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
          if (item.reason.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              item.reason,
              style: TextStyle(
                fontSize: 13,
                height: 1.35,
                color: secondaryText,
              ),
            ),
          ],
          if (item.prepNote.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              item.prepNote,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: accentText,
              ),
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 40,
                  child: Material(
                    color: _justLogged
                        ? AppTheme.primaryColor
                        : AppTheme.primaryColor.withValues(
                            alpha: isDark ? 0.18 : 0.10,
                          ),
                    borderRadius: BorderRadius.circular(12),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: _handleLog,
                      child: Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: AppTheme.primaryColor.withValues(
                              alpha: _justLogged ? 1 : 0.35,
                            ),
                            width: 1,
                          ),
                        ),
                        alignment: Alignment.center,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              _justLogged
                                  ? Icons.check_rounded
                                  : Icons.add_rounded,
                              size: 18,
                              color: _justLogged ? Colors.white : accentText,
                            ),
                            const SizedBox(width: 5),
                            Text(
                              _justLogged ? 'Đã ghi' : 'Ghi bữa này',
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: _justLogged ? Colors.white : accentText,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                height: 40,
                child: OutlinedButton.icon(
                  onPressed: _handleSaveCustom,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 40),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    side: BorderSide(
                      color: AppTheme.cardBorderColor(context),
                      width: 1,
                    ),
                    foregroundColor: _savedCustom ? accentText : secondaryText,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  icon: Icon(
                    _savedCustom
                        ? Icons.bookmark_added_rounded
                        : Icons.bookmark_add_outlined,
                    size: 17,
                  ),
                  label: Text(
                    _savedCustom ? 'Đã lưu' : 'Lưu món',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
