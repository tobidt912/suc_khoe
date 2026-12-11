import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../app/app_dependencies.dart';
import '../../../app/theme/app_theme.dart';
import '../../../shared/widgets/home_nav_button.dart';
import '../../../shared/widgets/smooth_page_route.dart';
import '../../activity/domain/activity_cubit.dart';
import '../data/ai_food_advisor_service.dart';
import '../data/calorie_calculator.dart';
import 'food_suggestion_sheet.dart';
import 'meal_suggestion_widgets.dart';

/// Mở màn hình khung Chat Trợ lý dinh dưỡng AI (full-screen, hỗ trợ vuốt back iOS).
Future<void> openAiNutritionChat(
  BuildContext context, {
  String? initialPrompt,
  String? mealType,
  AiFoodAdvisorService? aiService,
  Future<void> Function(String mealType, String name, double calories)?
  onQuickLogMeal,
}) {
  final resolvedAi = resolveAiFoodAdvisorService(context, aiService);
  return Navigator.of(context).push<void>(
    buildSmoothRoute<void>(
      AiNutritionChatScreen(
        aiService: resolvedAi,
        initialPrompt: initialPrompt,
        mealType: mealType,
        onQuickLogMeal: onQuickLogMeal,
      ),
    ),
  );
}

/// Màn hình khung Chat AI dinh dưỡng kiểu trò chuyện 2 chiều, đính kèm thẻ món ghi 1 chạm.
class AiNutritionChatScreen extends StatefulWidget {
  const AiNutritionChatScreen({
    super.key,
    this.aiService,
    this.initialPrompt,
    this.mealType,
    this.onQuickLogMeal,
  });

  final AiFoodAdvisorService? aiService;
  final String? initialPrompt;
  final String? mealType;
  final Future<void> Function(String mealType, String name, double calories)?
  onQuickLogMeal;

  @override
  State<AiNutritionChatScreen> createState() => _AiNutritionChatScreenState();
}

class _AiNutritionChatScreenState extends State<AiNutritionChatScreen> {
  static const List<String> _starterPrompts = [
    'Gợi ý bữa ăn tiếp theo hợp sức khỏe của tôi',
    'Lên thực đơn cả ngày Sáng – Trưa – Tối',
    'Món giàu đạm, ít dầu mỡ dễ nấu trong 15 phút',
    'Món Việt bình dân tiết kiệm dưới 40k',
  ];

  final TextEditingController _inputCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();

  AiFoodAdvisorService? _ai;
  final List<AiChatMessage> _messages = [];
  bool _sending = false;
  String _subtitle = 'Tư vấn thực đơn theo calo & sức khỏe';
  bool _initialized = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    _ai = resolveAiFoodAdvisorService(context, widget.aiService);
    final saved = _ai?.loadChatHistory() ?? const <AiChatMessage>[];
    _messages.addAll(saved);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _refreshSubtitle();
      _scrollToBottom(animate: false);
      final initial = widget.initialPrompt?.trim() ?? '';
      if (initial.isNotEmpty) {
        _sendMessage(initial);
      }
    });
  }

  @override
  void dispose() {
    _inputCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  Future<void> _refreshSubtitle() async {
    final ai = _ai;
    if (ai == null) return;
    try {
      final line = await ai.getChatContextSubtitle();
      if (mounted) setState(() => _subtitle = line);
    } catch (_) {}
  }

  void _scrollToBottom({bool animate = true}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollCtrl.hasClients) return;
      final target = _scrollCtrl.position.maxScrollExtent;
      if (animate) {
        _scrollCtrl.animateTo(
          target,
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
        );
      } else {
        _scrollCtrl.jumpTo(target);
      }
    });
  }

  Future<void> _sendMessage(String rawText) async {
    final text = rawText.trim();
    if (text.isEmpty || _sending) return;
    final ai = _ai;
    if (ai == null) return;

    FocusManager.instance.primaryFocus?.unfocus();
    _inputCtrl.clear();

    final now = DateTime.now();
    final userMsg = AiChatMessage(
      id: 'u_${now.microsecondsSinceEpoch}',
      isUser: true,
      text: text,
      createdAt: now,
    );

    final historySnapshot = List<AiChatMessage>.from(_messages);
    setState(() {
      _messages.add(userMsg);
      _sending = true;
    });
    _scrollToBottom();

    try {
      final reply = await ai.chat(
        message: text,
        history: historySnapshot,
        mealType: widget.mealType,
      );
      if (!mounted) return;
      setState(() {
        _messages.add(reply);
        _sending = false;
      });
      await ai.saveChatHistory(_messages);
      _scrollToBottom();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _messages.add(
          AiChatMessage(
            id: 'err_${DateTime.now().microsecondsSinceEpoch}',
            isUser: false,
            text: 'Không thể kết nối Trợ lý AI lúc này. Bạn thử lại sau nhé.',
            createdAt: DateTime.now(),
          ),
        );
        _sending = false;
      });
      _scrollToBottom();
    }
  }

  Future<void> _clearConversation() async {
    if (_messages.isEmpty || _sending) return;
    await _ai?.clearChatHistory();
    if (!mounted) return;
    setState(() => _messages.clear());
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
      unawaited(_refreshSubtitle());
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

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final primaryText = AppTheme.primaryTextColor(context);
    final secondaryText = AppTheme.secondaryTextColor(context);
    final accentText = AppTheme.accentTextColor(context);
    final borderColor = AppTheme.cardBorderColor(context);

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 4,
        title: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: AppTheme.primaryColor.withValues(
                  alpha: isDark ? 0.22 : 0.12,
                ),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.auto_awesome_rounded,
                color: accentText,
                size: 18,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Trợ lý dinh dưỡng AI',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 16.5,
                      fontWeight: FontWeight.w700,
                      color: primaryText,
                    ),
                  ),
                  Text(
                    _subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: secondaryText,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          if (_messages.isNotEmpty)
            IconButton(
              tooltip: 'Cuộc trò chuyện mới',
              onPressed: _sending ? null : _clearConversation,
              icon: Icon(Icons.refresh_rounded, color: secondaryText, size: 22),
            ),
          const HomeActionButton(),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(height: 1, color: borderColor),
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: _messages.isEmpty && !_sending
                ? _EmptyChatWelcome(
                    prompts: _starterPrompts,
                    onPickPrompt: _sendMessage,
                  )
                : ListView.builder(
                    controller: _scrollCtrl,
                    padding: const EdgeInsets.fromLTRB(14, 14, 14, 16),
                    itemCount: _messages.length + (_sending ? 2 : 1),
                    itemBuilder: (context, index) {
                      if (index < _messages.length) {
                        return _ChatBubbleRow(
                          message: _messages[index],
                          onLogMeal: _logMeal,
                          onSaveCustom: _saveToCustomFoods,
                        );
                      }
                      if (_sending && index == _messages.length) {
                        return const _TypingBubble();
                      }
                      return Padding(
                        padding: const EdgeInsets.only(top: 6, bottom: 4),
                        child: Text(
                          AiMealPlanResult.disclaimer,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontStyle: FontStyle.italic,
                            color: secondaryText,
                          ),
                        ),
                      );
                    },
                  ),
          ),

          // Thanh nhập chat cố định ở đáy
          Container(
            decoration: BoxDecoration(
              color: AppTheme.cardBg(context),
              border: Border(top: BorderSide(color: borderColor, width: 1)),
            ),
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _inputCtrl,
                        minLines: 1,
                        maxLines: 4,
                        maxLength: AiFoodAdvisorService.maxUserPromptLength,
                        textInputAction: TextInputAction.send,
                        onSubmitted: _sendMessage,
                        style: TextStyle(fontSize: 15, color: primaryText),
                        decoration: InputDecoration(
                          counterText: '',
                          isDense: true,
                          hintText: 'Hỏi AI về món ăn, calo, nguyên liệu...',
                          hintStyle: TextStyle(
                            fontSize: 14.5,
                            color: secondaryText,
                          ),
                          filled: true,
                          fillColor: AppTheme.subtleSurfaceColor(context),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 11,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(22),
                            borderSide: BorderSide.none,
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(22),
                            borderSide: BorderSide.none,
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(22),
                            borderSide: const BorderSide(
                              color: AppTheme.primaryColor,
                              width: 1.4,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ValueListenableBuilder<TextEditingValue>(
                      valueListenable: _inputCtrl,
                      builder: (context, val, _) {
                        final canSend = val.text.trim().isNotEmpty && !_sending;
                        return SizedBox(
                          width: 44,
                          height: 44,
                          child: Material(
                            color: canSend
                                ? AppTheme.primaryColor
                                : AppTheme.subtleSurfaceColor(context),
                            shape: const CircleBorder(),
                            child: InkWell(
                              customBorder: const CircleBorder(),
                              onTap: canSend
                                  ? () => _sendMessage(_inputCtrl.text)
                                  : null,
                              child: Icon(
                                Icons.arrow_upward_rounded,
                                size: 22,
                                color: canSend
                                    ? (isDark
                                          ? const Color(0xFF062117)
                                          : Colors.white)
                                    : secondaryText,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyChatWelcome extends StatelessWidget {
  const _EmptyChatWelcome({required this.prompts, required this.onPickPrompt});

  final List<String> prompts;
  final ValueChanged<String> onPickPrompt;

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final primaryText = AppTheme.primaryTextColor(context);
    final secondaryText = AppTheme.secondaryTextColor(context);
    final accentText = AppTheme.accentTextColor(context);

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 28, 20, 20),
      children: [
        Center(
          child: Container(
            width: 58,
            height: 58,
            decoration: BoxDecoration(
              color: AppTheme.primaryColor.withValues(
                alpha: isDark ? 0.20 : 0.12,
              ),
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.auto_awesome_rounded,
              color: accentText,
              size: 28,
            ),
          ),
        ),
        const SizedBox(height: 14),
        Text(
          'Hôm nay bạn muốn ăn gì?',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            color: primaryText,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Nhắn nguyên liệu trong tủ lạnh, ngân sách hoặc mục tiêu calo — AI sẽ gợi ý thực đơn phù hợp với chỉ số sức khỏe của bạn.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 14, height: 1.4, color: secondaryText),
        ),
        const SizedBox(height: 22),
        for (final p in prompts)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Material(
              color: AppTheme.cardBg(context),
              borderRadius: BorderRadius.circular(14),
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => onPickPrompt(p),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: AppTheme.cardBorderColor(context),
                      width: 1,
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.chat_bubble_outline_rounded,
                        size: 16,
                        color: accentText,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          p,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: primaryText,
                          ),
                        ),
                      ),
                      Icon(
                        Icons.arrow_forward_ios_rounded,
                        size: 13,
                        color: secondaryText,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _ChatBubbleRow extends StatelessWidget {
  const _ChatBubbleRow({
    required this.message,
    required this.onLogMeal,
    required this.onSaveCustom,
  });

  final AiChatMessage message;
  final Future<bool> Function(AiMealItem item) onLogMeal;
  final Future<void> Function(AiMealItem item) onSaveCustom;

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final primaryText = AppTheme.primaryTextColor(context);
    final secondaryText = AppTheme.secondaryTextColor(context);
    final accentText = AppTheme.accentTextColor(context);

    if (message.isUser) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 12, left: 48),
        child: Align(
          alignment: Alignment.centerRight,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: AppTheme.primaryColor,
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(18),
                topRight: Radius.circular(18),
                bottomLeft: Radius.circular(18),
                bottomRight: Radius.circular(5),
              ),
            ),
            child: Text(
              message.text,
              style: TextStyle(
                fontSize: 14.5,
                height: 1.35,
                fontWeight: FontWeight.w500,
                color: isDark ? const Color(0xFF062117) : Colors.white,
              ),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 14, right: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 30,
            height: 30,
            margin: const EdgeInsets.only(top: 2, right: 8),
            decoration: BoxDecoration(
              color: AppTheme.primaryColor.withValues(
                alpha: isDark ? 0.22 : 0.12,
              ),
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.auto_awesome_rounded,
              size: 15,
              color: accentText,
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 11,
                  ),
                  decoration: BoxDecoration(
                    color: AppTheme.cardBg(context),
                    borderRadius: const BorderRadius.only(
                      topLeft: Radius.circular(5),
                      topRight: Radius.circular(18),
                      bottomLeft: Radius.circular(18),
                      bottomRight: Radius.circular(18),
                    ),
                    border: Border.all(
                      color: AppTheme.cardBorderColor(context),
                      width: 1,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (message.text.isNotEmpty)
                        Text(
                          message.text,
                          style: TextStyle(
                            fontSize: 14.5,
                            height: 1.42,
                            color: primaryText,
                          ),
                        ),
                      if (message.tip.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(
                          'Mẹo: ${message.tip}',
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.35,
                            color: secondaryText,
                          ),
                        ),
                      ],
                      if (message.fallbackNote != null &&
                          message.fallbackNote!.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(
                          message.fallbackNote!,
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
                ),
                if (message.items.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  for (final item in message.items)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: _ChatMealCard(
                        item: item,
                        onLog: () => onLogMeal(item),
                        onSaveCustom: () => onSaveCustom(item),
                      ),
                    ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TypingBubble extends StatelessWidget {
  const _TypingBubble();

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final secondaryText = AppTheme.secondaryTextColor(context);
    final accentText = AppTheme.accentTextColor(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12, right: 48),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 30,
            height: 30,
            margin: const EdgeInsets.only(right: 8),
            decoration: BoxDecoration(
              color: AppTheme.primaryColor.withValues(
                alpha: isDark ? 0.22 : 0.12,
              ),
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.auto_awesome_rounded,
              size: 15,
              color: accentText,
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: AppTheme.cardBg(context),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: AppTheme.cardBorderColor(context),
                width: 1,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: accentText,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  'AI đang suy nghĩ...',
                  style: TextStyle(fontSize: 13.5, color: secondaryText),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ChatMealCard extends StatefulWidget {
  const _ChatMealCard({
    required this.item,
    required this.onLog,
    required this.onSaveCustom,
  });

  final AiMealItem item;
  final Future<bool> Function() onLog;
  final Future<void> Function() onSaveCustom;

  @override
  State<_ChatMealCard> createState() => _ChatMealCardState();
}

class _ChatMealCardState extends State<_ChatMealCard> {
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

  Future<void> _handleSave() async {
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
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.cardBg(context),
        borderRadius: BorderRadius.circular(14),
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
                    Text(
                      item.displayName,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        height: 1.25,
                        color: primaryText,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Bữa ${mealSlotDisplayLabel(item.mealType)}'
                      '${hasMacros ? ' · Đạm ${item.proteinG.round()}g · Carb ${item.carbG.round()}g · Béo ${item.fatG.round()}g' : ''}',
                      style: TextStyle(
                        fontSize: 12,
                        color: secondaryText,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: kcalAccent.withValues(alpha: isDark ? 0.20 : 0.10),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '${item.kcal.round()} kcal',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: kcalTextColor,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
          if (item.reason.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              item.reason,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.35,
                color: secondaryText,
              ),
            ),
          ],
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 36,
                  child: Material(
                    color: _justLogged
                        ? AppTheme.primaryColor
                        : AppTheme.primaryColor.withValues(
                            alpha: isDark ? 0.18 : 0.10,
                          ),
                    borderRadius: BorderRadius.circular(10),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: _handleLog,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            _justLogged
                                ? Icons.check_rounded
                                : Icons.add_rounded,
                            size: 16,
                            color: _justLogged ? Colors.white : accentText,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            _justLogged ? 'Đã ghi' : 'Ghi bữa này',
                            style: TextStyle(
                              fontSize: 13,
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
              const SizedBox(width: 8),
              SizedBox(
                height: 36,
                child: OutlinedButton.icon(
                  onPressed: _handleSave,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 36),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    side: BorderSide(
                      color: AppTheme.cardBorderColor(context),
                      width: 1,
                    ),
                    foregroundColor: _savedCustom ? accentText : secondaryText,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  icon: Icon(
                    _savedCustom
                        ? Icons.bookmark_added_rounded
                        : Icons.bookmark_add_outlined,
                    size: 15,
                  ),
                  label: Text(
                    _savedCustom ? 'Đã lưu' : 'Lưu',
                    style: const TextStyle(
                      fontSize: 12.5,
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
