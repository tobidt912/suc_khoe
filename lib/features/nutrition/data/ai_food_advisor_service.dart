import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:hive/hive.dart';

import '../../../core/constants/foods.dart';
import '../../auth/data/auth_service.dart';
import 'calorie_calculator.dart';
import 'food_suggestion.dart';
import 'food_suggestion_service.dart';

/// Khung bữa ăn hỗ trợ bởi Trợ lý thực đơn AI (bao gồm `cả ngày`).
const List<String> kAiMealSlots = ['sáng', 'trưa', 'tối', 'phụ', 'cả ngày'];

/// Các ưu tiên chọn nhanh (có thể chọn kết hợp cùng câu hỏi tự do).
enum AiMealPreset {
  balanced('Theo sức khỏe', 'Cân bằng dinh dưỡng theo tình trạng sức khỏe'),
  weightLoss('Giảm cân', 'Ít dầu mỡ, giàu rau xanh, kiểm soát calo'),
  highProtein('Tăng đạm', 'Giàu đạm nạc, tốt cho cơ bắp'),
  budget('Tiết kiệm < 40k', 'Món bình dân Việt Nam dưới 40.000đ'),
  quickCook('Nấu nhanh 15p', 'Dễ làm hoặc dễ mua trong 15 phút'),
  light('Thanh đạm', 'Nhẹ bụng, ít béo, dễ tiêu hóa');

  const AiMealPreset(this.label, this.promptHint);

  final String label;
  final String promptHint;
}

/// Nguồn kết quả gợi ý thực đơn.
enum AiSuggestionSource { ai, offlineFallback }

/// Một món ăn do AI đề xuất (hoặc quy đổi từ danh mục ngoại tuyến khi fallback).
class AiMealItem {
  const AiMealItem({
    required this.name,
    required this.mealType,
    required this.portion,
    required this.kcal,
    this.proteinG = 0,
    this.carbG = 0,
    this.fatG = 0,
    this.reason = '',
    this.prepNote = '',
  });

  final String name;
  final String mealType;
  final String portion;
  final double kcal;
  final double proteinG;
  final double carbG;
  final double fatG;
  final String reason;
  final String prepNote;

  String get displayName {
    final p = portion.trim();
    if (p.isEmpty || name.toLowerCase().contains(p.toLowerCase())) {
      return name;
    }
    return '$name ($p)';
  }

  CustomFoodItem toCustomFoodItem() {
    final slug = normalizeViSearch(name).replaceAll(RegExp(r'[^a-z0-9]+'), '_');
    return CustomFoodItem(
      id: 'ai_${slug}_${kcal.round()}',
      name: name,
      serving: portion.isEmpty ? '1 phần' : portion,
      kcal: kcal,
      proteinG: proteinG,
      carbsG: carbG,
      fatG: fatG,
    );
  }

  Map<String, dynamic> toJson() => {
    'name': name,
    'mealType': mealType,
    'portion': portion,
    'kcal': kcal,
    'proteinG': proteinG,
    'carbG': carbG,
    'fatG': fatG,
    'reason': reason,
    'prepNote': prepNote,
  };

  static AiMealItem? fromJson(
    Object? raw, {
    String fallbackMealType = 'trưa',
  }) {
    if (raw is! Map) return null;
    final name = (raw['name'] as String?)?.trim() ?? '';
    final kcal = (raw['kcal'] as num?)?.toDouble();
    if (name.isEmpty || kcal == null || !kcal.isFinite) return null;
    if (kcal < 20 || kcal > 2500) return null;

    final rawMeal = (raw['mealType'] as String?)?.trim().toLowerCase() ?? '';
    final mealType = kMealTypes.contains(rawMeal)
        ? rawMeal
        : (kMealTypes.contains(fallbackMealType) ? fallbackMealType : 'trưa');

    double clampMacro(Object? v, double max) {
      final n = (v as num?)?.toDouble() ?? 0;
      if (!n.isFinite || n < 0) return 0;
      return n > max ? max : n;
    }

    return AiMealItem(
      name: name.length > 90 ? name.substring(0, 90) : name,
      mealType: mealType,
      portion: ((raw['portion'] as String?)?.trim().isNotEmpty ?? false)
          ? (raw['portion'] as String).trim()
          : '1 phần',
      kcal: kcal.roundToDouble(),
      proteinG: clampMacro(raw['proteinG'], 200),
      carbG: clampMacro(raw['carbG'], 300),
      fatG: clampMacro(raw['fatG'], 150),
      reason: (raw['reason'] as String?)?.trim() ?? '',
      prepNote: (raw['prepNote'] as String?)?.trim() ?? '',
    );
  }

  factory AiMealItem.fromOfflineSuggestion(
    FoodSuggestion s, {
    required String mealType,
  }) {
    final f = s.food;
    return AiMealItem(
      name: f.name,
      mealType: kMealTypes.contains(mealType) ? mealType : f.mealTypes.first,
      portion: f.serving,
      kcal: f.kcal,
      proteinG: f.proteinG,
      carbG: f.carbG,
      fatG: f.fatG,
      reason: s.primaryReason,
      prepNote: f.benefitBadges.isNotEmpty ? f.benefitBadges.join(' · ') : '',
    );
  }
}

/// Kết quả hoàn chỉnh từ Trợ lý thực đơn AI (hoặc fallback ngoại tuyến).
class AiMealPlanResult {
  static const String disclaimer =
      'Gợi ý dinh dưỡng tham khảo, không thay thế tư vấn y khoa.';

  const AiMealPlanResult({
    required this.summary,
    required this.items,
    required this.source,
    required this.mealType,
    required this.generatedAt,
    this.tip = '',
    this.fallbackReason,
    this.modelUsed,
    this.remainingQuotaToday,
    this.flags = const {},
  });

  final String summary;
  final String tip;
  final List<AiMealItem> items;
  final AiSuggestionSource source;
  final String? fallbackReason;
  final String mealType;
  final DateTime generatedAt;
  final String? modelUsed;
  final int? remainingQuotaToday;
  final Set<HealthFlag> flags;

  bool get isFromAi => source == AiSuggestionSource.ai;

  Map<String, dynamic> toJson() => {
    'summary': summary,
    'tip': tip,
    'items': items.map((e) => e.toJson()).toList(),
    'source': source.name,
    'fallbackReason': fallbackReason,
    'mealType': mealType,
    'generatedAt': generatedAt.toIso8601String(),
    'modelUsed': modelUsed,
    'remainingQuotaToday': remainingQuotaToday,
    'flags': flags.map((f) => f.name).toList(),
  };

  static AiMealPlanResult? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final rawItems = raw['items'];
    if (rawItems is! List) return null;
    final mealType = (raw['mealType'] as String?)?.trim() ?? 'trưa';
    final items = rawItems
        .map((e) => AiMealItem.fromJson(e, fallbackMealType: mealType))
        .whereType<AiMealItem>()
        .toList();
    if (items.isEmpty) return null;

    final rawFlags = raw['flags'];
    final flags = <HealthFlag>{};
    if (rawFlags is List) {
      for (final f in rawFlags) {
        if (f is String) {
          for (final v in HealthFlag.values) {
            if (v.name == f) flags.add(v);
          }
        }
      }
    }

    return AiMealPlanResult(
      summary: (raw['summary'] as String?)?.trim() ?? '',
      tip: (raw['tip'] as String?)?.trim() ?? '',
      items: items,
      source: raw['source'] == AiSuggestionSource.ai.name
          ? AiSuggestionSource.ai
          : AiSuggestionSource.offlineFallback,
      fallbackReason: raw['fallbackReason'] as String?,
      mealType: mealType,
      generatedAt:
          DateTime.tryParse((raw['generatedAt'] as String?) ?? '') ??
          DateTime.now(),
      modelUsed: raw['modelUsed'] as String?,
      remainingQuotaToday: (raw['remainingQuotaToday'] as num?)?.toInt(),
      flags: flags,
    );
  }
}

/// Một tin nhắn trong khung Chat Trợ lý dinh dưỡng AI.
class AiChatMessage {
  const AiChatMessage({
    required this.id,
    required this.isUser,
    required this.text,
    required this.createdAt,
    this.items = const [],
    this.tip = '',
    this.isFromAi = false,
    this.fallbackNote,
  });

  final String id;
  final bool isUser;
  final String text;
  final DateTime createdAt;
  final List<AiMealItem> items;
  final String tip;
  final bool isFromAi;
  final String? fallbackNote;

  Map<String, dynamic> toJson() => {
    'id': id,
    'isUser': isUser,
    'text': text,
    'createdAt': createdAt.toIso8601String(),
    'items': items.map((e) => e.toJson()).toList(),
    'tip': tip,
    'isFromAi': isFromAi,
    'fallbackNote': fallbackNote,
  };

  static AiChatMessage? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = (raw['id'] as String?)?.trim() ?? '';
    final text = (raw['text'] as String?)?.trim() ?? '';
    final rawItems = raw['items'];
    final items = rawItems is List
        ? rawItems
              .map((e) => AiMealItem.fromJson(e))
              .whereType<AiMealItem>()
              .toList()
        : const <AiMealItem>[];
    if (id.isEmpty || (text.isEmpty && items.isEmpty)) return null;
    return AiChatMessage(
      id: id,
      isUser: raw['isUser'] == true,
      text: text,
      createdAt:
          DateTime.tryParse((raw['createdAt'] as String?) ?? '') ??
          DateTime.now(),
      items: items,
      tip: (raw['tip'] as String?)?.trim() ?? '',
      isFromAi: raw['isFromAi'] == true,
      fallbackNote: raw['fallbackNote'] as String?,
    );
  }
}

/// Phản hồi HTTP tối giản (cho phép mock 100% trong unit/widget test).
class AiNutritionHttpResponse {
  const AiNutritionHttpResponse(this.statusCode, this.body);

  final int statusCode;
  final String body;
}

typedef AiNutritionPoster =
    Future<AiNutritionHttpResponse> Function(
      Uri uri,
      Map<String, String> headers,
      String body,
    );

typedef IdTokenLoader = Future<String?> Function({bool forceRefresh});

/// Dịch vụ Trợ lý thực đơn AI gọi Cloudflare Worker Proxy (Gemini API).
///
/// - Không chứa Gemini API key trong app; xác thực bằng Firebase Auth ID Token.
/// - Chỉ gửi dữ liệu ngữ cảnh đã ẩn danh (cờ sức khỏe tổng quát, ngân sách calo,
///   khung bữa và yêu cầu người dùng — không gửi chỉ số y tế thô hay email/tên).
/// - Có cache theo ngày/yêu cầu, cooldown 3 giây, hạn mức 25 lượt/ngày và tự động
///   lùi êm về bộ gợi ý 100 món ngoại tuyến khi offline/chưa cấu hình/chưa đăng nhập.
class AiFoodAdvisorService {
  AiFoodAdvisorService({
    required FoodSuggestionService offlineService,
    required Box<dynamic> metaBox,
    AuthService? auth,
    IdTokenLoader? idTokenLoader,
    bool Function()? isSignedInChecker,
    AiNutritionPoster? poster,
    DateTime Function()? clock,
    String? proxyBaseUrlOverride,
    this.dailyLimit = 25,
    this.cooldown = const Duration(seconds: 3),
    this.timeout = const Duration(seconds: 22),
  }) : _offline = offlineService,
       _meta = metaBox,
       _idTokenLoader =
           idTokenLoader ??
           (({bool forceRefresh = false}) =>
               auth?.getIdToken(forceRefresh: forceRefresh) ??
               Future<String?>.value(null)),
       _isSignedIn =
           isSignedInChecker ??
           (() =>
               auth != null &&
               !auth.isLocalMode &&
               (auth.currentUserId?.isNotEmpty ?? false)),
       _poster = poster,
       _clock = clock ?? DateTime.now,
       _explicitProxyUrl = proxyBaseUrlOverride;

  /// URL Cloudflare Worker nạp lúc build qua `--dart-define=AI_NUTRITION_PROXY_URL=...`.
  static const String compileTimeProxyUrl = String.fromEnvironment(
    'AI_NUTRITION_PROXY_URL',
  );

  static const String keyProxyUrlOverride = 'pref_aiNutritionProxyUrl';
  static const String _keyDailyQuotaPrefix = 'ai_nut_daily_q_';
  static const String _keyLastPlanPrefix = 'ai_nut_last_plan_';
  static const String _keyChatHistoryPrefix = 'ai_nut_chat_v1_';
  static const int maxUserPromptLength = 300;

  final FoodSuggestionService _offline;
  final Box<dynamic> _meta;
  final IdTokenLoader _idTokenLoader;
  final bool Function() _isSignedIn;
  final AiNutritionPoster? _poster;
  final DateTime Function() _clock;
  final String? _explicitProxyUrl;
  final int dailyLimit;
  final Duration cooldown;
  final Duration timeout;

  final Map<String, AiMealPlanResult> _memoryCache = {};
  DateTime? _lastNetworkCallAt;

  /// URL Worker hiệu lực (ưu tiên tham số khởi tạo → cấu hình trong Cài đặt → compile-time).
  String get effectiveProxyUrl {
    final explicit = _explicitProxyUrl?.trim();
    if (explicit != null) return _normalizeBaseUrl(explicit);
    final saved = (_meta.get(keyProxyUrlOverride) as String?)?.trim() ?? '';
    if (saved.isNotEmpty) return _normalizeBaseUrl(saved);
    return _normalizeBaseUrl(compileTimeProxyUrl);
  }

  bool get isProxyConfigured => effectiveProxyUrl.isNotEmpty;

  /// Lưu hoặc xóa URL Cloudflare Worker tùy chỉnh (dùng trong Cài đặt để test/chuyển server).
  Future<String?> setCustomProxyUrl(String? raw) async {
    final trimmed = raw?.trim() ?? '';
    if (trimmed.isEmpty) {
      await _meta.delete(keyProxyUrlOverride);
      return null;
    }
    final uri = Uri.tryParse(trimmed);
    final validScheme =
        uri != null &&
        (uri.scheme == 'https' ||
            (uri.scheme == 'http' &&
                (uri.host == 'localhost' || uri.host == '127.0.0.1')));
    if (!validScheme || uri.host.isEmpty) {
      return 'Địa chỉ máy chủ AI phải bắt đầu bằng https://';
    }
    await _meta.put(keyProxyUrlOverride, _normalizeBaseUrl(trimmed));
    return null;
  }

  static String _normalizeBaseUrl(String raw) {
    var s = raw.trim();
    while (s.endsWith('/')) {
      s = s.substring(0, s.length - 1);
    }
    if (s.endsWith('/v1/meal-suggestions')) {
      s = s.substring(0, s.length - '/v1/meal-suggestions'.length);
    }
    return s;
  }

  static String _dayKey(DateTime dt) =>
      '${dt.year.toString().padLeft(4, '0')}-'
      '${dt.month.toString().padLeft(2, '0')}-'
      '${dt.day.toString().padLeft(2, '0')}';

  int usedQuotaToday({DateTime? now}) {
    final key = '$_keyDailyQuotaPrefix${_dayKey(now ?? _clock())}';
    final raw = _meta.get(key);
    return raw is int && raw > 0 ? raw : 0;
  }

  int remainingQuotaToday({DateTime? now}) =>
      (dailyLimit - usedQuotaToday(now: now)).clamp(0, dailyLimit);

  /// Đọc kết quả AI đã lưu trong ngày cho một khung bữa (không gọi mạng, không tốn quota).
  AiMealPlanResult? getCachedPlanForMeal(String mealType, {DateTime? now}) {
    final clock = now ?? _clock();
    final day = _dayKey(clock);
    final slot = kAiMealSlots.contains(mealType) ? mealType : 'trưa';

    for (final entry in _memoryCache.entries) {
      if (entry.key.startsWith('$day|$slot|') && entry.value.isFromAi) {
        return entry.value;
      }
    }

    final raw = _meta.get('$_keyLastPlanPrefix${day}_$slot');
    if (raw is! String || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      final parsed = AiMealPlanResult.fromJson(decoded);
      if (parsed != null && parsed.isFromAi) return parsed;
    } catch (_) {}
    return null;
  }

  /// Dựng payload JSON **đã ẩn danh hoàn toàn** để gửi sang Cloudflare Worker.
  ///
  /// Tuyệt đối không đưa số đo y tế thô (huyết áp, đường huyết, BMI), tên hay email.
  static Map<String, dynamic> buildAnonymizedPayload({
    required NutritionContext context,
    required Set<HealthFlag> flags,
    required String mealType,
    Set<AiMealPreset> presets = const {},
    String userPrompt = '',
    int variationSeed = 0,
  }) {
    final cleanPrompt = userPrompt.trim();
    final clippedPrompt = cleanPrompt.length > maxUserPromptLength
        ? cleanPrompt.substring(0, maxUserPromptLength)
        : cleanPrompt;

    return {
      'mealType': kAiMealSlots.contains(mealType) ? mealType : context.mealType,
      'goalKcal': context.goalKcal.round(),
      'eatenKcal': context.eatenKcal.round(),
      'remainingKcal': context.remainingKcal.round(),
      'healthFlags': flags.map((f) => f.name).toList()..sort(),
      'recentMeals': context.recentMealNames
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .take(8)
          .toList(),
      'presets': presets.map((p) => p.label).toList()..sort(),
      'userPrompt': clippedPrompt,
      'variationSeed': variationSeed,
    };
  }

  /// Gợi ý ngoại tuyến nhanh (không gọi mạng, không tiêu quota) — dùng khi mở màn hoặc đổi tab.
  Future<AiMealPlanResult> buildOfflinePlan({
    required String mealType,
    String? fallbackReason,
    DateTime? now,
  }) async {
    final clock = now ?? _clock();
    final resolvedSlot = kAiMealSlots.contains(mealType)
        ? mealType
        : FoodSuggestionService.mealTypeForHour(clock.hour);

    if (resolvedSlot == 'cả ngày') {
      final slots = const ['sáng', 'trưa', 'tối', 'phụ'];
      final items = <AiMealItem>[];
      var summary = 'Thực đơn gợi ý trọn ngày theo ngân sách calo của bạn';
      Set<HealthFlag> flags = const {};
      for (final s in slots) {
        final res = await _offline.suggest(mealType: s, limit: 2, now: clock);
        flags = res.flags;
        summary = res.summary;
        if (res.items.isNotEmpty) {
          items.add(
            AiMealItem.fromOfflineSuggestion(res.items.first, mealType: s),
          );
        }
      }
      return AiMealPlanResult(
        summary: summary,
        tip: 'Bạn có thể chạm từng món để ghi nhanh vào đúng khung bữa.',
        items: items,
        source: AiSuggestionSource.offlineFallback,
        fallbackReason: fallbackReason,
        mealType: resolvedSlot,
        generatedAt: clock,
        remainingQuotaToday: remainingQuotaToday(now: clock),
        flags: flags,
      );
    }

    final offline = await _offline.suggest(
      mealType: resolvedSlot,
      limit: 8,
      now: clock,
    );
    return AiMealPlanResult(
      summary: offline.summary,
      items: offline.items
          .map(
            (s) => AiMealItem.fromOfflineSuggestion(s, mealType: resolvedSlot),
          )
          .toList(),
      source: AiSuggestionSource.offlineFallback,
      fallbackReason: fallbackReason,
      mealType: resolvedSlot,
      generatedAt: clock,
      remainingQuotaToday: remainingQuotaToday(now: clock),
      flags: offline.flags,
    );
  }

  /// Gọi Trợ lý thực đơn AI; tự động dùng cache nếu trùng ngữ cảnh và fallback ngoại tuyến khi gặp sự cố.
  Future<AiMealPlanResult> recommend({
    required String mealType,
    Set<AiMealPreset> presets = const {},
    String userPrompt = '',
    bool forceRefresh = false,
    int variationSeed = 0,
    DateTime? now,
  }) async {
    final clock = now ?? _clock();
    final resolvedSlot = kAiMealSlots.contains(mealType)
        ? mealType
        : FoodSuggestionService.mealTypeForHour(clock.hour);
    final baseMealForOffline = resolvedSlot == 'cả ngày'
        ? 'trưa'
        : resolvedSlot;
    final offlineProbe = await _offline.suggest(
      mealType: baseMealForOffline,
      limit: 6,
      now: clock,
    );

    final day = _dayKey(clock);
    final presetKey = (presets.map((p) => p.name).toList()..sort()).join(',');
    final promptKey = normalizeViSearch(userPrompt);
    final eatenBucket = (offlineProbe.context.eatenKcal / 50).round();
    final cacheKey = '$day|$resolvedSlot|$presetKey|$promptKey|$eatenBucket';

    if (!forceRefresh && variationSeed == 0) {
      final cached = _memoryCache[cacheKey];
      if (cached != null) return cached;
      if (presets.isEmpty && promptKey.isEmpty) {
        final persisted = getCachedPlanForMeal(resolvedSlot, now: clock);
        if (persisted != null) {
          _memoryCache[cacheKey] = persisted;
          return persisted;
        }
      }
    }

    if (!isProxyConfigured) {
      return buildOfflinePlan(
        mealType: resolvedSlot,
        fallbackReason:
            'Trợ lý AI hiện chưa sẵn sàng. Đang hiển thị thực đơn ngoại tuyến.',
        now: clock,
      );
    }

    final lastCall = _lastNetworkCallAt;
    if (lastCall != null) {
      final elapsed = clock.difference(lastCall);
      if (!elapsed.isNegative && elapsed < cooldown) {
        final existing = getCachedPlanForMeal(resolvedSlot, now: clock);
        if (existing != null) return existing;
        return buildOfflinePlan(
          mealType: resolvedSlot,
          fallbackReason:
              'Bạn thao tác hơi nhanh, vui lòng đợi vài giây rồi thử lại.',
          now: clock,
        );
      }
    }

    if (remainingQuotaToday(now: clock) <= 0) {
      return buildOfflinePlan(
        mealType: resolvedSlot,
        fallbackReason:
            'Bạn đã dùng hết $dailyLimit lượt gợi ý AI hôm nay. Đang hiển thị gợi ý ngoại tuyến.',
        now: clock,
      );
    }

    final idToken = await _idTokenLoader(forceRefresh: false);
    if (idToken == null || idToken.trim().isEmpty) {
      return buildOfflinePlan(
        mealType: resolvedSlot,
        fallbackReason: _isSignedIn()
            ? 'Không xác thực được phiên đăng nhập (kiểm tra kết nối mạng). Đang hiển thị gợi ý ngoại tuyến.'
            : 'Đăng nhập tài khoản để dùng Trợ lý thực đơn AI. Đang hiển thị gợi ý ngoại tuyến.',
        now: clock,
      );
    }

    final payload = buildAnonymizedPayload(
      context: offlineProbe.context,
      flags: offlineProbe.flags,
      mealType: resolvedSlot,
      presets: presets,
      userPrompt: userPrompt,
      variationSeed: variationSeed,
    );

    final uri = Uri.parse('$effectiveProxyUrl/v1/meal-suggestions');
    _lastNetworkCallAt = clock;

    try {
      var res = await _postJson(uri, idToken, payload);
      if (res.statusCode == 401) {
        final refreshed = await _idTokenLoader(forceRefresh: true);
        if (refreshed != null && refreshed.trim().isNotEmpty) {
          res = await _postJson(uri, refreshed, payload);
        }
      }

      if (res.statusCode == 401) {
        return await buildOfflinePlan(
          mealType: resolvedSlot,
          fallbackReason:
              'Phiên đăng nhập đã hết hạn. Đăng nhập lại để dùng AI.',
          now: clock,
        );
      }
      if (res.statusCode == 429) {
        return await buildOfflinePlan(
          mealType: resolvedSlot,
          fallbackReason:
              'Đã chạm giới hạn lượt AI hôm nay. Đang hiển thị gợi ý ngoại tuyến.',
          now: clock,
        );
      }
      if (res.statusCode != 200) {
        return await buildOfflinePlan(
          mealType: resolvedSlot,
          fallbackReason:
              'Máy chủ AI đang bận (${res.statusCode}). Đang hiển thị gợi ý ngoại tuyến.',
          now: clock,
        );
      }

      final parsed = _parseAiResponse(
        res.body,
        mealType: resolvedSlot,
        flags: offlineProbe.flags,
        now: clock,
      );
      if (parsed == null) {
        return await buildOfflinePlan(
          mealType: resolvedSlot,
          fallbackReason:
              'Phản hồi AI không hợp lệ. Đang hiển thị gợi ý ngoại tuyến.',
          now: clock,
        );
      }

      final nextUsed = usedQuotaToday(now: clock) + 1;
      await _meta.put('$_keyDailyQuotaPrefix$day', nextUsed);
      final effectiveRemaining =
          parsed.remainingQuotaToday ??
          (dailyLimit - nextUsed).clamp(0, dailyLimit);
      final finalResult = AiMealPlanResult(
        summary: parsed.summary,
        tip: parsed.tip,
        items: parsed.items,
        source: AiSuggestionSource.ai,
        mealType: resolvedSlot,
        generatedAt: clock,
        modelUsed: parsed.modelUsed,
        remainingQuotaToday: effectiveRemaining,
        flags: offlineProbe.flags,
      );

      _memoryCache[cacheKey] = finalResult;
      await _persistLastPlan(day, resolvedSlot, finalResult);
      return finalResult;
    } on TimeoutException {
      return buildOfflinePlan(
        mealType: resolvedSlot,
        fallbackReason:
            'AI phản hồi quá lâu. Đang hiển thị thực đơn ngoại tuyến.',
        now: clock,
      );
    } on SocketException {
      return buildOfflinePlan(
        mealType: resolvedSlot,
        fallbackReason:
            'Không có kết nối mạng. Đang hiển thị thực đơn ngoại tuyến.',
        now: clock,
      );
    } on HttpException {
      return buildOfflinePlan(
        mealType: resolvedSlot,
        fallbackReason:
            'Không kết nối được máy chủ AI. Đang hiển thị thực đơn ngoại tuyến.',
        now: clock,
      );
    } catch (_) {
      return buildOfflinePlan(
        mealType: resolvedSlot,
        fallbackReason:
            'Không thể gọi Trợ lý AI lúc này. Đang hiển thị thực đơn ngoại tuyến.',
        now: clock,
      );
    }
  }

  /// Tóm tắt ngắn ngân sách calo hôm nay cho phụ đề AppBar khung chat.
  Future<String> getChatContextSubtitle({DateTime? now}) async {
    final clock = now ?? _clock();
    final ctx = await _offline.buildContext(now: clock);
    final rem = ctx.remainingKcal.round();
    if (rem > 0) return 'Còn $rem kcal hôm nay';
    if (rem == 0) return 'Đã đủ mục tiêu calo hôm nay';
    return 'Vượt ${rem.abs()} kcal mục tiêu hôm nay';
  }

  /// Đọc lịch sử chat trong ngày (giữ nguyên khi người dùng đóng rồi mở lại khung chat).
  List<AiChatMessage> loadChatHistory({DateTime? now}) {
    final key = '$_keyChatHistoryPrefix${_dayKey(now ?? _clock())}';
    final raw = _meta.get(key);
    if (raw is! String || raw.isEmpty) return const [];
    try {
      final list = jsonDecode(raw);
      if (list is! List) return const [];
      return list
          .map(AiChatMessage.fromJson)
          .whereType<AiChatMessage>()
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> saveChatHistory(
    List<AiChatMessage> messages, {
    DateTime? now,
  }) async {
    final key = '$_keyChatHistoryPrefix${_dayKey(now ?? _clock())}';
    final clipped = messages.length > 30
        ? messages.sublist(messages.length - 30)
        : messages;
    try {
      await _meta.put(
        key,
        jsonEncode(clipped.map((e) => e.toJson()).toList()),
      );
    } catch (_) {}
  }

  Future<void> clearChatHistory({DateTime? now}) async {
    final key = '$_keyChatHistoryPrefix${_dayKey(now ?? _clock())}';
    try {
      await _meta.delete(key);
    } catch (_) {}
  }

  static String _inferMealSlotFromMessage(String text, DateTime clock) {
    final norm = normalizeViSearch(text);
    if (norm.contains('ca ngay') || norm.contains('3 bua')) return 'cả ngày';
    if (norm.contains('bua sang') || norm.contains('an sang')) return 'sáng';
    if (norm.contains('bua trua') || norm.contains('an trua')) return 'trưa';
    if (norm.contains('bua toi') || norm.contains('an toi')) return 'tối';
    if (norm.contains('an vat') ||
        norm.contains('bua phu') ||
        norm.contains('an nhe')) {
      return 'phụ';
    }
    return FoodSuggestionService.mealTypeForHour(clock.hour);
  }

  /// Kiểm tra câu hỏi có đang chủ động yêu cầu gợi ý món ăn / thực đơn hay không.
  /// Nếu người dùng chỉ hỏi thông tin/calo đơn thuần (vd "coca bao nhiu kcal"),
  /// trả về `false` để không tự nhồi danh sách thẻ món gây rối mắt.
  static bool wantsMealCards(String message) {
    final norm = normalizeViSearch(message);
    if (norm.isEmpty) return true;
    const triggers = [
      'goi y',
      'thuc don',
      'an gi',
      'nau gi',
      'mon nao',
      'mon an',
      'mon viet',
      'mon giau',
      'mon binh dan',
      'mon it',
      'doi mon',
      'de xuat',
      'bua sang',
      'bua trua',
      'bua toi',
      'bua phu',
      'ca ngay',
      'tu lanh',
      'tiet kiem',
      'len lich an',
    ];
    for (final k in triggers) {
      if (norm.contains(k)) return true;
    }
    return false;
  }

  /// Gửi 1 tin nhắn trong khung Chat AI (nhớ ngữ cảnh hội thoại gần đây, tự fallback ngoại tuyến).
  Future<AiChatMessage> chat({
    required String message,
    List<AiChatMessage> history = const [],
    String? mealType,
    DateTime? now,
  }) async {
    final clock = now ?? _clock();
    final trimmed = message.trim();
    final expectMeals = wantsMealCards(trimmed);
    final resolvedSlot = (mealType != null && kAiMealSlots.contains(mealType))
        ? mealType
        : _inferMealSlotFromMessage(trimmed, clock);
    final baseMeal = resolvedSlot == 'cả ngày' ? 'trưa' : resolvedSlot;
    final offlineProbe = await _offline.suggest(
      mealType: baseMeal,
      limit: 4,
      now: clock,
    );
    final day = _dayKey(clock);

    Future<AiChatMessage> offlineReply(String note) async {
      final fallback = await buildOfflinePlan(
        mealType: resolvedSlot,
        fallbackReason: note,
        now: clock,
      );
      return AiChatMessage(
        id: 'ai_${clock.microsecondsSinceEpoch}',
        isUser: false,
        text: fallback.summary,
        items: fallback.items.take(4).toList(),
        tip: fallback.tip,
        createdAt: clock,
        isFromAi: false,
        fallbackNote: note,
      );
    }

    if (!isProxyConfigured) {
      return offlineReply(
        'Trợ lý AI hiện chưa sẵn sàng. Mình gợi ý nhanh vài món ngoại tuyến cho bạn nhé.',
      );
    }

    final lastCall = _lastNetworkCallAt;
    if (lastCall != null) {
      final elapsed = clock.difference(lastCall);
      if (!elapsed.isNegative && elapsed < cooldown) {
        return AiChatMessage(
          id: 'ai_${clock.microsecondsSinceEpoch}',
          isUser: false,
          text: 'Bạn gửi hơi nhanh, đợi mình 2–3 giây rồi nhắn lại nhé.',
          createdAt: clock,
          isFromAi: false,
        );
      }
    }

    if (remainingQuotaToday(now: clock) <= 0) {
      return offlineReply(
        'Bạn đã dùng hết $dailyLimit lượt hỏi AI hôm nay. Dưới đây là gợi ý ngoại tuyến thay thế.',
      );
    }

    final idToken = await _idTokenLoader(forceRefresh: false);
    if (idToken == null || idToken.trim().isEmpty) {
      return offlineReply(
        _isSignedIn()
            ? 'Không kết nối được mạng để xác thực tài khoản. Dưới đây là gợi ý ngoại tuyến.'
            : 'Đăng nhập tài khoản để trò chuyện với Trợ lý AI. Dưới đây là gợi ý ngoại tuyến.',
      );
    }

    final payload = buildAnonymizedPayload(
      context: offlineProbe.context,
      flags: offlineProbe.flags,
      mealType: resolvedSlot,
      userPrompt: trimmed,
    );
    payload['mode'] = 'chat';
    if (history.isNotEmpty) {
      final recent = history.length > 6
          ? history.sublist(history.length - 6)
          : history;
      payload['history'] = recent
          .map(
            (m) => {
              'role': m.isUser ? 'user' : 'assistant',
              'text': m.text.length > 260 ? m.text.substring(0, 260) : m.text,
            },
          )
          .toList();
    }

    final uri = Uri.parse('$effectiveProxyUrl/v1/meal-suggestions');
    _lastNetworkCallAt = clock;

    try {
      var res = await _postJson(uri, idToken, payload);
      if (res.statusCode == 401) {
        final refreshed = await _idTokenLoader(forceRefresh: true);
        if (refreshed != null && refreshed.trim().isNotEmpty) {
          res = await _postJson(uri, refreshed, payload);
        }
      }
      if (res.statusCode == 401) {
        return await offlineReply(
          'Phiên đăng nhập đã hết hạn. Đăng nhập lại để tiếp tục chat với AI.',
        );
      }
      if (res.statusCode == 429) {
        return await offlineReply(
          'Bạn đã dùng hết lượt hỏi AI hôm nay. Dưới đây là gợi ý ngoại tuyến.',
        );
      }
      if (res.statusCode != 200) {
        return await offlineReply(
          'Trợ lý AI đang bận (${res.statusCode}). Mình gửi tạm gợi ý ngoại tuyến nhé.',
        );
      }

      final parsed = parseAiChatResponse(
        res.body,
        mealType: resolvedSlot,
        includeMealCards: expectMeals,
        now: clock,
      );
      if (parsed == null) {
        return await offlineReply(
          'AI trả về dữ liệu chưa đúng định dạng. Mình gửi tạm gợi ý ngoại tuyến nhé.',
        );
      }

      final nextUsed = usedQuotaToday(now: clock) + 1;
      await _meta.put('$_keyDailyQuotaPrefix$day', nextUsed);
      return parsed;
    } on TimeoutException {
      return offlineReply(
        'AI phản hồi hơi chậm. Mình gửi tạm thực đơn ngoại tuyến cho bạn nhé.',
      );
    } on SocketException {
      return offlineReply(
        'Không có kết nối mạng. Dưới đây là gợi ý ngoại tuyến.',
      );
    } on HttpException {
      return offlineReply(
        'Không kết nối được máy chủ AI. Dưới đây là gợi ý ngoại tuyến.',
      );
    } catch (_) {
      return offlineReply(
        'Không thể kết nối Trợ lý AI lúc này. Dưới đây là gợi ý ngoại tuyến.',
      );
    }
  }

  /// Parse JSON phản hồi dạng chat (tương thích ngược cả bản Worker mới có `reply` lẫn bản cũ chỉ có `summary`).
  /// Khi [includeMealCards] = false (người dùng chỉ hỏi thông tin/calo đơn thuần),
  /// chỉ hiển thị câu trả lời trực tiếp và ẩn thẻ món ăn thừa.
  static AiChatMessage? parseAiChatResponse(
    String rawBody, {
    required String mealType,
    bool includeMealCards = true,
    DateTime? now,
  }) {
    var cleaned = rawBody.trim();
    if (cleaned.startsWith('```')) {
      cleaned = cleaned
          .replaceFirst(RegExp(r'^```(?:json)?\s*', caseSensitive: false), '')
          .replaceFirst(RegExp(r'\s*```$'), '')
          .trim();
    }
    final decoded = jsonDecode(cleaned);
    if (decoded is! Map) return null;

    final rawItems = decoded['items'];
    final parsedItems = rawItems is List
        ? rawItems
              .map(
                (e) => AiMealItem.fromJson(
                  e,
                  fallbackMealType: mealType == 'cả ngày' ? 'trưa' : mealType,
                ),
              )
              .whereType<AiMealItem>()
              .toList()
        : const <AiMealItem>[];

    final reply = (decoded['reply'] as String?)?.trim() ?? '';
    final summary = (decoded['summary'] as String?)?.trim() ?? '';
    var tip = (decoded['tip'] as String?)?.trim() ?? '';

    String text;
    if (reply.isNotEmpty) {
      text = reply;
    } else if (!includeMealCards && tip.isNotEmpty) {
      // Tương thích ngược với bản Worker cũ: khi người dùng hỏi kiến thức/calo,
      // câu trả lời thực tế nằm ở `tip` còn `summary` chỉ là câu mở bài chung.
      text = tip;
      tip = '';
    } else if (summary.isNotEmpty) {
      text = summary;
    } else if (parsedItems.isNotEmpty) {
      text = 'Mình gợi ý vài món phù hợp với bạn:';
    } else {
      text = '';
    }

    final items = includeMealCards ? parsedItems : const <AiMealItem>[];
    if (text.isEmpty && items.isEmpty) return null;

    final clock = now ?? DateTime.now();
    return AiChatMessage(
      id: 'ai_${clock.microsecondsSinceEpoch}',
      isUser: false,
      text: text,
      items: items,
      tip: includeMealCards ? tip : '',
      createdAt: clock,
      isFromAi: true,
    );
  }

  /// Phân tích phản hồi JSON từ Worker (phòng thủ chống markdown fence / dữ liệu lỗi).
  static AiMealPlanResult? parseAiJsonResponse(
    String rawBody, {
    required String mealType,
    Set<HealthFlag> flags = const {},
    DateTime? now,
  }) {
    var cleaned = rawBody.trim();
    if (cleaned.startsWith('```')) {
      cleaned = cleaned
          .replaceFirst(RegExp(r'^```(?:json)?\s*', caseSensitive: false), '')
          .replaceFirst(RegExp(r'\s*```$'), '')
          .trim();
    }
    final decoded = jsonDecode(cleaned);
    if (decoded is! Map) return null;
    final rawItems = decoded['items'];
    if (rawItems is! List) return null;
    final items = rawItems
        .map(
          (e) => AiMealItem.fromJson(
            e,
            fallbackMealType: mealType == 'cả ngày' ? 'trưa' : mealType,
          ),
        )
        .whereType<AiMealItem>()
        .toList();
    if (items.isEmpty) return null;

    final rawSummary = (decoded['summary'] as String?)?.trim() ?? '';
    return AiMealPlanResult(
      summary: rawSummary.isNotEmpty
          ? rawSummary
          : 'Thực đơn AI cá nhân hóa theo ngân sách calo và sức khỏe của bạn.',
      tip: (decoded['tip'] as String?)?.trim() ?? '',
      items: items,
      source: AiSuggestionSource.ai,
      mealType: mealType,
      generatedAt: now ?? DateTime.now(),
      modelUsed: (decoded['modelUsed'] as String?)?.trim(),
      remainingQuotaToday: (decoded['remainingQuotaToday'] as num?)?.toInt(),
      flags: flags,
    );
  }

  AiMealPlanResult? _parseAiResponse(
    String rawBody, {
    required String mealType,
    required Set<HealthFlag> flags,
    required DateTime now,
  }) {
    try {
      return parseAiJsonResponse(
        rawBody,
        mealType: mealType,
        flags: flags,
        now: now,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _persistLastPlan(
    String day,
    String slot,
    AiMealPlanResult plan,
  ) async {
    try {
      await _meta.put(
        '$_keyLastPlanPrefix${day}_$slot',
        jsonEncode(plan.toJson()),
      );
    } catch (_) {}
  }

  Future<AiNutritionHttpResponse> _postJson(
    Uri uri,
    String idToken,
    Map<String, dynamic> payload,
  ) {
    final headers = {
      'Content-Type': 'application/json; charset=utf-8',
      'Accept': 'application/json',
      'Authorization': 'Bearer $idToken',
    };
    final encoded = jsonEncode(payload);
    final customPoster = _poster;
    if (customPoster != null) {
      return customPoster(uri, headers, encoded).timeout(timeout);
    }
    return _defaultPost(uri, headers, encoded).timeout(timeout);
  }

  Future<AiNutritionHttpResponse> _defaultPost(
    Uri uri,
    Map<String, String> headers,
    String body,
  ) async {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final req = await client.postUrl(uri);
      headers.forEach((k, v) => req.headers.set(k, v));
      final bytes = utf8.encode(body);
      req.headers.contentLength = bytes.length;
      req.add(bytes);
      final res = await req.close();
      final resBody = await res.transform(utf8.decoder).join();
      return AiNutritionHttpResponse(res.statusCode, resBody);
    } finally {
      client.close(force: true);
    }
  }
}
