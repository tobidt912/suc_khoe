import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart' hide Threshold;
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:suc_khoe/app/theme/app_theme.dart';
import 'package:suc_khoe/core/utils/user_prefs.dart';
import 'package:suc_khoe/features/activity/data/daily_activity.dart';
import 'package:suc_khoe/features/activity/data/meal_log.dart';
import 'package:suc_khoe/features/activity/data/meal_service.dart';
import 'package:suc_khoe/features/alerts/data/alert.dart';
import 'package:suc_khoe/features/alerts/data/alert_service.dart';
import 'package:suc_khoe/features/alerts/data/threshold.dart';
import 'package:suc_khoe/features/alerts/data/threshold_service.dart';
import 'package:suc_khoe/features/auth/data/auth_service.dart';
import 'package:suc_khoe/features/nutrition/nutrition.dart';
import 'package:suc_khoe/features/recommendations/data/recommendation.dart';
import 'package:suc_khoe/features/records/data/health_record.dart';
import 'package:suc_khoe/features/records/data/record_repository.dart';

void _ensureAdapters() {
  if (!Hive.isAdapterRegistered(0)) Hive.registerAdapter(HealthRecordAdapter());
  if (!Hive.isAdapterRegistered(1)) Hive.registerAdapter(ThresholdAdapter());
  if (!Hive.isAdapterRegistered(2)) Hive.registerAdapter(AlertAdapter());
  if (!Hive.isAdapterRegistered(3)) Hive.registerAdapter(DailyActivityAdapter());
  if (!Hive.isAdapterRegistered(4)) Hive.registerAdapter(MealLogAdapter());
  if (!Hive.isAdapterRegistered(5)) {
    Hive.registerAdapter(RecommendationAdapter());
  }
}

/// Box lưu RAM thuần cho `testWidgets` để tránh xung đột FakeAsync với file lock của Hive.
class _MemoryBox extends Fake implements Box<dynamic> {
  final Map<dynamic, dynamic> _data = {};

  @override
  dynamic get(dynamic key, {dynamic defaultValue}) =>
      _data.containsKey(key) ? _data[key] : defaultValue;

  @override
  Future<void> put(dynamic key, dynamic value) async {
    _data[key] = value;
  }

  @override
  Future<void> delete(dynamic key) async {
    _data.remove(key);
  }
}

String _sampleAiJson({String dishName = 'Ức gà áp chảo sốt chanh'}) {
  return jsonEncode({
    'summary': 'Thực đơn giàu đạm, ít muối phù hợp ngân sách calo hôm nay.',
    'tip': 'Nêm nhạt bằng chanh và tiêu thay vì nước mắm mặn.',
    'modelUsed': 'gemini-3.8-flash',
    'remainingQuotaToday': 24,
    'items': [
      {
        'name': dishName,
        'mealType': 'trưa',
        'portion': '1 đĩa 250g',
        'kcal': 410,
        'proteinG': 38,
        'carbG': 28,
        'fatG': 12,
        'reason': 'Giàu đạm nạc, ít muối, vừa mức calo còn lại.',
        'prepNote': 'Áp chảo 10 phút với 1 thìa dầu ô liu',
      },
      {
        'name': 'Canh bí đao tôm tươi',
        'mealType': 'tối',
        'portion': '1 tô vừa',
        'kcal': 185,
        'proteinG': 16,
        'carbG': 14,
        'fatG': 4,
        'reason': 'Thanh mát, nhẹ bụng cho bữa tối.',
        'prepNote': 'Nấu nhanh 12 phút',
      },
    ],
  });
}

void main() {
  group('AiFoodAdvisorService — ẩn danh dữ liệu & parser phòng thủ', () {
    test('buildAnonymizedPayload chỉ gửi cờ sức khỏe tổng quát, không gửi số đo thô', () {
      const ctx = NutritionContext(
        goalKcal: 1800,
        eatenKcal: 650,
        mealType: 'trưa',
        bmi: 27.8,
        systolic: 158,
        diastolic: 96,
        glucoseMgDl: 215,
        recentMealNames: ['Phở bò', 'Cơm tấm'],
      );
      final payload = AiFoodAdvisorService.buildAnonymizedPayload(
        context: ctx,
        flags: const {HealthFlag.highBloodPressure, HealthFlag.overweight},
        mealType: 'trưa',
        presets: const {AiMealPreset.weightLoss, AiMealPreset.quickCook},
        userPrompt: 'a' * 400,
      );

      expect(payload['mealType'], 'trưa');
      expect(payload['goalKcal'], 1800);
      expect(payload['remainingKcal'], 1150);
      expect(
        payload['healthFlags'],
        equals(['highBloodPressure', 'overweight']),
      );
      expect((payload['userPrompt'] as String).length, 300);

      // Tuyệt đối không chứa các trường dữ liệu thô nhạy cảm
      final encoded = jsonEncode(payload);
      expect(payload.containsKey('systolic'), isFalse);
      expect(payload.containsKey('diastolic'), isFalse);
      expect(payload.containsKey('glucoseMgDl'), isFalse);
      expect(payload.containsKey('bmi'), isFalse);
      expect(encoded.contains('158'), isFalse);
      expect(encoded.contains('215'), isFalse);
      expect(encoded.contains('27.8'), isFalse);
    });

    test('parseAiJsonResponse xử lý cả JSON bọc markdown fence và bỏ qua món lỗi', () {
      final wrapped =
          '```json\n'
          '{"summary":"OK","tip":"Mẹo","items":['
          '{"name":"Trứng hấp cà chua","mealType":"trưa","portion":"1 phần","kcal":240,"proteinG":16,"carbG":8,"fatG":14,"reason":"Nhanh gọn"},'
          '{"name":"","kcal":300},'
          '{"name":"Món lỗi calo","kcal":9999}'
          ']}\n```';
      final res = AiFoodAdvisorService.parseAiJsonResponse(
        wrapped,
        mealType: 'trưa',
      );
      expect(res, isNotNull);
      expect(res!.items.length, 1);
      expect(res.items.first.name, 'Trứng hấp cà chua');
      expect(res.items.first.kcal, 240);
    });
    test('parseAiChatResponse: hỏi calo đơn thuần ("coca bao nhiu kcal") chỉ trả lời text, không nhồi thẻ món', () {
      expect(AiFoodAdvisorService.wantsMealCards('coca bao nhiu kcal'), isFalse);
      expect(
        AiFoodAdvisorService.wantsMealCards('Tủ lạnh có trứng và cà chua'),
        isTrue,
      );
      expect(
        AiFoodAdvisorService.wantsMealCards('Gợi ý bữa tối ít béo'),
        isTrue,
      );

      // Kể cả Worker bản cũ trả summary + tip + items: khi includeMealCards = false vẫn lấy đúng câu trả lời & bỏ items
      final legacyBody = jsonEncode({
        'summary': 'Gợi ý các món phụ lành mạnh...',
        'tip': 'Coca-Cola có khoảng 140 kcal mỗi lon 330ml.',
        'items': [
          {'name': 'Sữa hạt', 'mealType': 'phụ', 'portion': '1 ly', 'kcal': 120},
        ],
      });
      final msg = AiFoodAdvisorService.parseAiChatResponse(
        legacyBody,
        mealType: 'phụ',
        includeMealCards: false,
      );
      expect(msg, isNotNull);
      expect(msg!.text, contains('140 kcal'));
      expect(msg.items, isEmpty);
      expect(msg.tip, isEmpty);
    });
  });

  group('AiFoodAdvisorService — luồng gọi mạng, cache, retry 401 & fallback', () {
    late Directory tempDir;
    late Box<dynamic> metaBox;
    late FoodSuggestionService offlineService;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('ai_food_test_');
      Hive.init(tempDir.path);
      _ensureAdapters();

      final recordBox = await Hive.openBox<HealthRecord>('ai_records');
      final thresholdBox = await Hive.openBox<Threshold>('ai_thresholds');
      final alertBox = await Hive.openBox<Alert>('ai_alerts');
      metaBox = await Hive.openBox<dynamic>('ai_meta');
      final mealBox = await Hive.openBox<MealLog>('ai_meals');

      final auth = AuthService(metaBox: metaBox, isFirebaseConfigured: false);
      final prefs = UserPrefs(metaBox: metaBox);
      final thresholds = ThresholdService(box: thresholdBox, auth: auth);
      final alerts = AlertService(
        box: alertBox,
        auth: auth,
        thresholds: thresholds,
      );
      final records = RecordRepository(
        box: recordBox,
        auth: auth,
        alerts: alerts,
      );
      final meals = MealService(box: mealBox, auth: auth);
      offlineService = FoodSuggestionService(
        records: records,
        meals: meals,
        prefs: prefs,
        heightCm: () => 170,
        thresholds: thresholds,
      );
    });

    tearDown(() async {
      await Hive.close();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('gọi AI thành công, cache theo ngữ cảnh và tự retry 1 lần khi 401', () async {
      var calls = 0;
      var refreshedCount = 0;
      var now = DateTime(2026, 12, 11, 11, 30);

      final service = AiFoodAdvisorService(
        offlineService: offlineService,
        metaBox: metaBox,
        proxyBaseUrlOverride: 'https://suc-khoe-ai.example.workers.dev',
        clock: () => now,
        idTokenLoader: ({bool forceRefresh = false}) async {
          if (forceRefresh) {
            refreshedCount++;
            return 'fresh-token';
          }
          return 'old-token';
        },
        poster: (uri, headers, body) async {
          calls++;
          expect(uri.path, '/v1/meal-suggestions');
          if (headers['Authorization'] == 'Bearer old-token') {
            return const AiNutritionHttpResponse(401, '{"error":"expired"}');
          }
          return AiNutritionHttpResponse(200, _sampleAiJson());
        },
      );

      final first = await service.recommend(mealType: 'trưa');
      expect(first.isFromAi, isTrue);
      expect(first.items.first.name, 'Ức gà áp chảo sốt chanh');
      expect(refreshedCount, 1);
      expect(calls, 2); // 1 lần 401 + 1 lần retry với fresh-token
      expect(service.usedQuotaToday(now: now), 1);

      // Lần gọi 2 cùng ngữ cảnh → trả từ cache, không bắn HTTP thêm
      final second = await service.recommend(mealType: 'trưa');
      expect(second.isFromAi, isTrue);
      expect(calls, 2);

      // Đọc lại bản đã lưu trong Hive cho bữa trưa
      final cached = service.getCachedPlanForMeal('trưa', now: now);
      expect(cached, isNotNull);
      expect(cached!.items.first.name, 'Ức gà áp chảo sốt chanh');
    });

    test('chưa cấu hình proxy / chưa đăng nhập / hết quota đều fallback ngoại tuyến êm', () async {
      final now = DateTime(2026, 12, 11, 12, 0);

      // 1. Chưa cấu hình URL Worker
      final unconfigured = AiFoodAdvisorService(
        offlineService: offlineService,
        metaBox: metaBox,
        proxyBaseUrlOverride: '',
        clock: () => now,
      );
      final r1 = await unconfigured.recommend(mealType: 'cả ngày');
      expect(r1.isFromAi, isFalse);
      expect(r1.items.length, 4); // Sáng, Trưa, Tối, Phụ
      expect(r1.fallbackReason, contains('ngoại tuyến'));

      // 2. Chưa đăng nhập Firebase (token null)
      final noAuth = AiFoodAdvisorService(
        offlineService: offlineService,
        metaBox: metaBox,
        proxyBaseUrlOverride: 'https://suc-khoe-ai.example.workers.dev',
        idTokenLoader: ({bool forceRefresh = false}) async => null,
        clock: () => now,
      );
      final r2 = await noAuth.recommend(mealType: 'trưa');
      expect(r2.isFromAi, isFalse);
      expect(r2.fallbackReason, contains('Đăng nhập'));

      // 3. Hết lượt hôm nay
      final quotaExhausted = AiFoodAdvisorService(
        offlineService: offlineService,
        metaBox: metaBox,
        proxyBaseUrlOverride: 'https://suc-khoe-ai.example.workers.dev',
        idTokenLoader: ({bool forceRefresh = false}) async => 'tok',
        dailyLimit: 1,
        clock: () => now,
        poster: (_, _, _) async => AiNutritionHttpResponse(200, _sampleAiJson()),
      );
      final first = await quotaExhausted.recommend(mealType: 'trưa');
      expect(first.isFromAi, isTrue);

      final later = now.add(const Duration(seconds: 10));
      final second = await quotaExhausted.recommend(
        mealType: 'tối',
        forceRefresh: true,
        now: later,
      );
      expect(second.isFromAi, isFalse);
      expect(second.fallbackReason, contains('hết 1 lượt'));
    });
  });

  group('UI Widget: FoodSuggestionSheet (Trợ lý thực đơn AI)', () {
    testWidgets(
      'không gọi AI khi đổi tab bữa, chỉ gọi khi bấm Gợi ý AI và ghi bữa 1 chạm',
      (tester) async {
        tester.view.physicalSize = const Size(430, 932);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        late Directory tempDir;
        late Box<dynamic> metaBox;
        late FoodSuggestionService offlineService;

        await tester.runAsync(() async {
          tempDir = await Directory.systemTemp.createTemp('ai_sheet_ui_test_');
          Hive.init(tempDir.path);
          _ensureAdapters();

          final recordBox = await Hive.openBox<HealthRecord>('ui_ai_records');
          final thresholdBox = await Hive.openBox<Threshold>('ui_ai_thresh');
          final alertBox = await Hive.openBox<Alert>('ui_ai_alerts');
          final hiveMeta = await Hive.openBox<dynamic>('ui_ai_meta_disk');
          metaBox = _MemoryBox();
          final mealBox = await Hive.openBox<MealLog>('ui_ai_meals');

          final auth = AuthService(
            metaBox: hiveMeta,
            isFirebaseConfigured: false,
          );
          final prefs = UserPrefs(metaBox: hiveMeta);
          final thresholds = ThresholdService(box: thresholdBox, auth: auth);
          await thresholds.getAllThresholds();
          final alerts = AlertService(
            box: alertBox,
            auth: auth,
            thresholds: thresholds,
          );
          final records = RecordRepository(
            box: recordBox,
            auth: auth,
            alerts: alerts,
          );
          final meals = MealService(box: mealBox, auth: auth);
          offlineService = FoodSuggestionService(
            records: records,
            meals: meals,
            prefs: prefs,
            heightCm: () => 170,
            thresholds: thresholds,
          );
        });

        try {
          var aiCalls = 0;
          String? lastCapturedPrompt;
          String? loggedDish;

          final aiService = AiFoodAdvisorService(
            offlineService: offlineService,
            metaBox: metaBox,
            proxyBaseUrlOverride: 'https://suc-khoe-ai.example.workers.dev',
            idTokenLoader: ({bool forceRefresh = false}) async => 'valid-token',
            poster: (uri, headers, body) async {
              aiCalls++;
              final decoded = jsonDecode(body) as Map<String, dynamic>;
              lastCapturedPrompt = decoded['userPrompt'] as String?;
              return AiNutritionHttpResponse(
                200,
                _sampleAiJson(dishName: 'Trứng đúc cà chua ít dầu'),
              );
            },
          );

          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.lightTheme,
              home: Scaffold(
                body: Builder(
                  builder: (ctx) => Center(
                    child: ElevatedButton(
                      onPressed: () => showFoodSuggestionSheet(
                        ctx,
                        mealType: 'trưa',
                        service: offlineService,
                        aiService: aiService,
                        autoTriggerAi: false,
                        onQuickLogMeal: (mealType, name, calories) async {
                          loggedDish = '$mealType:$name:${calories.round()}';
                        },
                      ),
                      child: const Text('Mở AI'),
                    ),
                  ),
                ),
              ),
            ),
          );

          await tester.tap(find.text('Mở AI'));
          await tester.pumpAndSettle();

          // Mở sheet với autoTriggerAi: false → chưa gọi AI
          expect(find.text('Trợ lý thực đơn AI'), findsOneWidget);
          expect(aiCalls, 0);

          // Chuyển tab sang Cả ngày → vẫn không gọi AI thừa
          await tester.tap(find.text('Cả ngày'));
          await tester.pumpAndSettle();
          expect(aiCalls, 0);

          // Chọn chip "Giảm cân" + nhập nguyên liệu + bấm "Gợi ý AI"
          await tester.tap(find.text('Giảm cân'));
          await tester.enterText(
            find.byType(TextField),
            'có trứng và cà chua',
          );
          await tester.tap(find.text('Gợi ý AI'));
          await tester.pumpAndSettle();

          expect(aiCalls, 1);
          expect(lastCapturedPrompt, 'có trứng và cà chua');
          expect(find.text('AI Gemini'), findsOneWidget);
          expect(
            find.text('Trứng đúc cà chua ít dầu (1 đĩa 250g)'),
            findsOneWidget,
          );

          // Ghi bữa 1 chạm
          final logBtn = find.text('Ghi bữa này').first;
          await tester.ensureVisible(logBtn);
          await tester.pumpAndSettle();
          await tester.tap(logBtn);
          await tester.pump();
          expect(loggedDish, 'trưa:Trứng đúc cà chua ít dầu (1 đĩa 250g):410');
          expect(find.text('Đã ghi'), findsOneWidget);

          await tester.pump(const Duration(seconds: 2));

          // Đóng sheet bằng nút X rồi mở lại với autoTriggerAi: true và đóng lại -> không crash _dependents.isEmpty
          await tester.tap(find.byTooltip('Đóng'));
          await tester.pumpAndSettle();
          expect(find.text('Trợ lý thực đơn AI'), findsNothing);

          // Regression test: mở trực tiếp autoTriggerAi: true (từ nút Hỏi AI) rồi bấm X đóng ngay
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.lightTheme,
              home: Scaffold(
                body: Builder(
                  builder: (ctx) => Center(
                    child: ElevatedButton(
                      onPressed: () => showFoodSuggestionSheet(
                        ctx,
                        mealType: 'tối',
                        service: offlineService,
                        aiService: aiService,
                        autoTriggerAi: true,
                      ),
                      child: const Text('Hỏi AI ngay'),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.tap(find.text('Hỏi AI ngay'));
          await tester.pumpAndSettle();
          expect(find.text('Trợ lý thực đơn AI'), findsOneWidget);
          await tester.tap(find.byTooltip('Đóng'));
          await tester.pumpAndSettle();
          expect(find.text('Trợ lý thực đơn AI'), findsNothing);
        } finally {
          await tester.runAsync(() async {
            await Hive.close();
            if (await tempDir.exists()) {
              await tempDir.delete(recursive: true);
            }
          });
        }
      },
    );

    testWidgets(
      'AiChatFloatingOverlay hiển thị nút pop tròn AI, mở khung Chat 2 chiều và ghi bữa 1 chạm',
      (tester) async {
        tester.view.physicalSize = const Size(430, 932);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        late Directory tempDir;
        late Box<dynamic> metaBox;
        late FoodSuggestionService offlineService;

        await tester.runAsync(() async {
          tempDir = await Directory.systemTemp.createTemp('ai_chat_ui_test_');
          Hive.init(tempDir.path);
          _ensureAdapters();

          final recordBox = await Hive.openBox<HealthRecord>('chat_records');
          final thresholdBox = await Hive.openBox<Threshold>('chat_thresh');
          final alertBox = await Hive.openBox<Alert>('chat_alerts');
          final hiveMeta = await Hive.openBox<dynamic>('chat_meta_disk');
          metaBox = _MemoryBox();
          final mealBox = await Hive.openBox<MealLog>('chat_meals');

          final auth = AuthService(
            metaBox: hiveMeta,
            isFirebaseConfigured: false,
          );
          final prefs = UserPrefs(metaBox: hiveMeta);
          final thresholds = ThresholdService(box: thresholdBox, auth: auth);
          await thresholds.getAllThresholds();
          final alerts = AlertService(
            box: alertBox,
            auth: auth,
            thresholds: thresholds,
          );
          final records = RecordRepository(
            box: recordBox,
            auth: auth,
            alerts: alerts,
          );
          final meals = MealService(box: mealBox, auth: auth);
          offlineService = FoodSuggestionService(
            records: records,
            meals: meals,
            prefs: prefs,
            heightCm: () => 170,
            thresholds: thresholds,
          );
        });

        try {
          String? capturedMode;
          String? loggedDish;

          final aiService = AiFoodAdvisorService(
            offlineService: offlineService,
            metaBox: metaBox,
            proxyBaseUrlOverride: 'https://suc-khoe-ai.example.workers.dev',
            idTokenLoader: ({bool forceRefresh = false}) async => 'valid-token',
            poster: (uri, headers, body) async {
              final decoded = jsonDecode(body) as Map<String, dynamic>;
              capturedMode = decoded['mode'] as String?;
              return AiNutritionHttpResponse(
                200,
                jsonEncode({
                  'reply':
                      'Với trứng và cà chua, bạn có thể làm món trứng sốt cà ít dầu rất ngon và gọn.',
                  'tip': 'Dùng 1 thìa cà phê dầu ăn là đủ.',
                  'items': [
                    {
                      'name': 'Trứng sốt cà chua ít dầu',
                      'mealType': 'trưa',
                      'portion': '1 đĩa vừa',
                      'kcal': 260,
                      'proteinG': 17,
                      'carbG': 10,
                      'fatG': 16,
                      'reason': 'Nhanh gọn 10 phút, đủ đạm.',
                    },
                  ],
                }),
              );
            },
          );

          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.lightTheme,
              home: Scaffold(
                body: AiChatFloatingOverlay(
                  child: Center(
                    child: Builder(
                      builder: (ctx) => ElevatedButton(
                        onPressed: () => openAiNutritionChat(
                          ctx,
                          aiService: aiService,
                          onQuickLogMeal: (mealType, name, calories) async {
                            loggedDish = '$mealType:$name:${calories.round()}';
                          },
                        ),
                        child: const Text('Mở khung chat'),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );

          // Kiểm tra nút pop tròn AI hiển thị trên màn hình
          expect(find.text('AI'), findsOneWidget);
          expect(
            find.byTooltip('Chat với Trợ lý dinh dưỡng AI'),
            findsOneWidget,
          );

          // Mở khung chat AI
          await tester.tap(find.text('Mở khung chat'));
          await tester.pumpAndSettle();
          expect(find.text('Trợ lý dinh dưỡng AI'), findsOneWidget);
          expect(find.text('Hôm nay bạn muốn ăn gì?'), findsOneWidget);

          // Nhập tin nhắn và gửi
          await tester.enterText(
            find.byType(TextField),
            'Tủ lạnh có trứng và cà chua',
          );
          await tester.pump();
          await tester.tap(find.byIcon(Icons.arrow_upward_rounded));
          await tester.pumpAndSettle();

          expect(capturedMode, 'chat');
          expect(find.text('Tủ lạnh có trứng và cà chua'), findsOneWidget);
          expect(find.textContaining('trứng sốt cà ít dầu'), findsOneWidget);
          expect(
            find.text('Trứng sốt cà chua ít dầu (1 đĩa vừa)'),
            findsOneWidget,
          );

          // Ghi bữa 1 chạm ngay trong khung chat
          final logBtn = find.text('Ghi bữa này').first;
          await tester.ensureVisible(logBtn);
          await tester.pumpAndSettle();
          await tester.tap(logBtn);
          await tester.pump();
          expect(loggedDish, 'trưa:Trứng sốt cà chua ít dầu (1 đĩa vừa):260');
          expect(find.text('Đã ghi'), findsOneWidget);
          await tester.pump(const Duration(seconds: 2));

          // Làm mới cuộc trò chuyện
          await tester.tap(find.byTooltip('Cuộc trò chuyện mới'));
          await tester.pumpAndSettle();
          expect(find.text('Hôm nay bạn muốn ăn gì?'), findsOneWidget);
        } finally {
          await tester.runAsync(() async {
            await Hive.close();
            if (await tempDir.exists()) {
              await tempDir.delete(recursive: true);
            }
          });
        }
      },
    );
  });
}
