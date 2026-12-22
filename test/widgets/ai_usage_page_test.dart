import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/models/ai_provider.dart';
import 'package:modu_reader/page/settings_page/ai_usage_page.dart';
import 'package:modu_reader/service/ai/ai_pricing.dart';
import 'package:modu_reader/service/ai/ai_provider_usage.dart';
import 'package:modu_reader/service/ai/ai_usage_collector.dart';
import 'package:modu_reader/service/ai/ai_usage_record.dart';
import 'package:modu_reader/service/ai/ai_usage_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _app(Widget home) => MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: L10n.supportedLocales,
      localizationsDelegates: const [
        L10n.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: home,
    );

AiUsageRecord _record({
  required String id,
  required DateTime time,
  required String providerTitle,
  required String model,
  required String purpose,
  required int prompt,
  required int completion,
  required int total,
  required bool estimated,
  required bool success,
  AiModelPricing? pricing,
}) {
  return AiUsageRecord.fromSnapshot(
    startedAt: time,
    finishedAt: time.add(const Duration(milliseconds: 1200)),
    usage: AiUsageSnapshot(
      promptTokens: prompt,
      completionTokens: completion,
      totalTokens: total,
      promptEstimated: estimated,
      completionEstimated: estimated,
      requestCount: 1,
    ),
    providerId: providerTitle.toLowerCase(),
    providerTitle: providerTitle,
    protocol: 'openai',
    model: model,
    purpose: purpose,
    success: success,
    cancelled: false,
    pricing: pricing,
    id: id,
  );
}

void main() {
  late AiUsageStore store;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Prefs().initPrefs();
    store = AiUsageStore.inMemory();
  });

  tearDown(() {
    store.dispose();
  });

  testWidgets('shows totals, records, details and clears the history',
      (tester) async {
    final now = DateTime.now();
    await tester.runAsync(() async {
      await store.ensureLoaded();
      await store.add(_record(
        id: 'r1',
        time: now,
        providerTitle: 'DeepSeek',
        model: 'deepseek-v4-flash',
        purpose: 'chat',
        prompt: 1000,
        completion: 500,
        total: 1500,
        estimated: false,
        success: true,
        pricing: const AiModelPricing(
          inputPerMillion: 2,
          outputPerMillion: 8,
          currency: 'CNY',
        ),
      ));
      await store.add(_record(
        id: 'r2',
        time: now,
        providerTitle: 'Claude',
        model: 'claude-sonnet-4-6',
        purpose: 'translation',
        prompt: 200,
        completion: 100,
        total: 300,
        estimated: true,
        success: true,
        pricing: const AiModelPricing(
          inputPerMillion: 1,
          outputPerMillion: 4,
          currency: 'USD',
        ),
      ));
    });

    tester.view.physicalSize = const Size(1100, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_app(AiUsagePage(store: store)));
    await tester.pumpAndSettle();

    expect(find.text('AI 调用记录'), findsOneWidget);
    expect(find.text('调用次数'), findsOneWidget);
    expect(find.text('总 Token'), findsOneWidget);
    expect(find.text('1,800'), findsOneWidget);
    expect(find.text('¥0.006 + \$0.0006'), findsOneWidget);
    expect(find.text('deepseek-v4-flash'), findsOneWidget);
    expect(find.text('claude-sonnet-4-6'), findsOneWidget);
    expect(find.text('估算'), findsWidgets);

    await tester.tap(find.text('deepseek-v4-flash'));
    await tester.pumpAndSettle();
    expect(find.text('提供商返回'), findsOneWidget);
    expect(find.text('合计 Token'), findsWidgets);
    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('ai-usage-clear')));
    await tester.pumpAndSettle();
    expect(find.text('清除调用记录？'), findsOneWidget);
    expect(find.textContaining('本月限额进度不受影响'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, '清除'));
    await tester.pumpAndSettle();
    expect(find.text('还没有 AI 调用记录'), findsOneWidget);
    expect(store.records, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows an empty state without records', (tester) async {
    await tester.pumpWidget(_app(AiUsagePage(store: store)));
    await tester.pumpAndSettle();
    expect(find.text('还没有 AI 调用记录'), findsOneWidget);
    expect(find.byKey(const ValueKey('ai-usage-clear')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('filters records by the current calendar month', (tester) async {
    final now = DateTime.now();
    final lastMonth = DateTime(now.year, now.month - 1, 15, 10);
    await tester.runAsync(() async {
      await store.ensureLoaded();
      await store.add(_record(
        id: 'prev',
        time: lastMonth,
        providerTitle: 'DeepSeek',
        model: 'old-model',
        purpose: 'chat',
        prompt: 100,
        completion: 50,
        total: 150,
        estimated: false,
        success: true,
      ));
      await store.add(_record(
        id: 'cur',
        time: now,
        providerTitle: 'DeepSeek',
        model: 'new-model',
        purpose: 'chat',
        prompt: 100,
        completion: 50,
        total: 150,
        estimated: false,
        success: true,
      ));
    });
    await tester.pumpWidget(_app(AiUsagePage(store: store)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('ai-usage-range-thisMonth')));
    await tester.pumpAndSettle();
    expect(find.text('new-model'), findsOneWidget);
    expect(find.text('old-model'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows per-request pricing details for new records',
      (tester) async {
    final now = DateTime.now();
    await tester.runAsync(() async {
      await store.ensureLoaded();
      await store.add(AiUsageRecord.fromRequests(
        startedAt: now,
        finishedAt: now.add(const Duration(milliseconds: 800)),
        requests: [
          AiRequestUsage(
            tokens: const AiTokenBreakdown(
              uncachedInputTokens: 600,
              cacheReadTokens: 400,
              cacheWriteTokens: {},
              outputTokens: 200,
              reasoningTokens: 300,
              totalTokens: 1500,
            ),
            promptTokens: 1000,
            completionTokens: 500,
            totalTokens: 1500,
            promptEstimated: false,
            completionEstimated: false,
            cost: const AiRequestCost(
              lines: [
                AiCostLine(
                  category: 'input',
                  label: 'input',
                  tokens: 600,
                  unitPricePerMillion: 0.15,
                  cost: 0.00009,
                ),
              ],
              total: 0.00042,
              currency: 'USD',
              ruleId: 'builtin:gpt-4o-mini',
              ruleName: 'GPT-4o mini',
              ruleSource: 'builtin',
              ruleSourceLabel: 'OpenAI official',
            ),
          ),
        ],
        providerId: 'openai',
        providerTitle: 'OpenAI',
        protocol: 'openai',
        model: 'gpt-4o-mini',
        purpose: 'chat',
        success: true,
        cancelled: false,
        id: 'new-record',
      ));
    });
    tester.view.physicalSize = const Size(1100, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_app(AiUsagePage(store: store)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('gpt-4o-mini'));
    await tester.pumpAndSettle();

    expect(find.text('请求明细'), findsOneWidget);
    expect(find.textContaining('缓存读取 400'), findsWidgets);
    expect(find.textContaining('思考 300'), findsWidgets);
    expect(find.textContaining('GPT-4o mini'), findsWidgets);
    expect(find.textContaining('内置规则'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows zero cache read in details and request breakdown',
      (tester) async {
    final now = DateTime.now();
    await tester.runAsync(() async {
      await store.ensureLoaded();
      await store.add(AiUsageRecord.fromRequests(
        startedAt: now,
        finishedAt: now.add(const Duration(milliseconds: 1060)),
        requests: [
          AiRequestUsage(
            tokens: const AiTokenBreakdown(
              uncachedInputTokens: 3366,
              cacheReadTokens: 0,
              cacheWriteTokens: {},
              outputTokens: 104,
              reasoningTokens: 28,
              totalTokens: 3498,
            ),
            promptTokens: 3366,
            completionTokens: 132,
            totalTokens: 3498,
            promptEstimated: false,
            completionEstimated: false,
            cost: const AiRequestCost(
              lines: [
                AiCostLine(
                  category: 'input',
                  label: 'input',
                  tokens: 3366,
                  unitPricePerMillion: 1.0,
                  cost: 0.003366,
                ),
              ],
              total: 0.003894,
              currency: 'CNY',
              ruleId: 'builtin:deepseek-flash',
              ruleName: 'DeepSeek Flash',
              ruleSource: 'builtin',
              ruleSourceLabel: 'DeepSeek official',
            ),
          ),
        ],
        providerId: 'deepseek',
        providerTitle: 'DeepSeek',
        protocol: 'openai',
        model: 'deepseek-flash',
        purpose: 'chat',
        success: true,
        cancelled: false,
        id: 'zero-cache',
      ));
    });
    tester.view.physicalSize = const Size(1100, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_app(AiUsagePage(store: store)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('deepseek-flash'));
    await tester.pumpAndSettle();

    expect(find.text('缓存读取'), findsOneWidget);
    expect(
      find.descendant(of: find.byType(AlertDialog), matching: find.text('0')),
      findsOneWidget,
    );
    expect(find.textContaining('#1 · 普通输入 3,366 · 缓存读取 0'), findsOneWidget);
    expect(find.textContaining('普通输入 3,366'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows monthly budget progress, warning and limit state',
      (tester) async {
    final now = DateTime.now();
    Prefs().aiBudgetEnabled = true;
    Prefs().aiBudgetAmount = 10;
    Prefs().aiBudgetCurrency = 'CNY';
    Prefs().aiBudgetWarnPercent = 80;
    Prefs().aiBudgetEnforce = true;
    await tester.runAsync(() async {
      await store.ensureLoaded();
      await store.add(AiUsageRecord.fromSnapshot(
        startedAt: now,
        finishedAt: now,
        usage: const AiUsageSnapshot(
          promptTokens: 8500,
          completionTokens: 0,
          totalTokens: 8500,
          promptEstimated: false,
          completionEstimated: false,
          requestCount: 1,
        ),
        providerId: 'deepseek',
        providerTitle: 'DeepSeek',
        protocol: 'openai',
        model: 'deepseek-flash',
        purpose: 'chat',
        success: true,
        cancelled: false,
        pricing: const AiModelPricing(
          inputPerMillion: 1000,
          outputPerMillion: 0,
          currency: 'CNY',
        ),
        id: 'budget-warn',
      ));
      await store.add(AiUsageRecord.fromSnapshot(
        startedAt: now,
        finishedAt: now,
        usage: const AiUsageSnapshot(
          promptTokens: 3200,
          completionTokens: 0,
          totalTokens: 3200,
          promptEstimated: false,
          completionEstimated: false,
          requestCount: 1,
        ),
        providerId: 'openai',
        providerTitle: 'OpenAI',
        protocol: 'openai',
        model: 'gpt-6.2-sol',
        purpose: 'chat',
        success: true,
        cancelled: false,
        pricing: const AiModelPricing(
          inputPerMillion: 1000,
          outputPerMillion: 0,
          currency: 'USD',
        ),
        id: 'budget-other-currency',
      ));
    });
    tester.view.physicalSize = const Size(1100, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_app(AiUsagePage(store: store)));
    await tester.pumpAndSettle();
    expect(find.text('本月费用预算'), findsOneWidget);
    expect(find.textContaining('本月已用 ¥8.50 / ¥10.00'), findsOneWidget);
    expect(find.textContaining('另有 \$3.20'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);

    await tester.runAsync(() async {
      await store.add(AiUsageRecord.fromSnapshot(
        startedAt: now,
        finishedAt: now,
        usage: const AiUsageSnapshot(
          promptTokens: 2000,
          completionTokens: 0,
          totalTokens: 2000,
          promptEstimated: false,
          completionEstimated: false,
          requestCount: 1,
        ),
        providerId: 'deepseek',
        providerTitle: 'DeepSeek',
        protocol: 'openai',
        model: 'deepseek-flash',
        purpose: 'chat',
        success: true,
        cancelled: false,
        pricing: const AiModelPricing(
          inputPerMillion: 1000,
          outputPerMillion: 0,
          currency: 'CNY',
        ),
        id: 'budget-limit',
      ));
    });
    await tester.pumpAndSettle();
    expect(find.textContaining('已达限额，AI 调用已暂停'), findsOneWidget);
    expect(find.textContaining('已用 105%'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
