import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/service/ai/ai_pricing.dart';
import 'package:modu_reader/service/ai/ai_provider_usage.dart';
import 'package:modu_reader/service/ai/ai_usage_record.dart';
import 'package:modu_reader/service/ai/ai_usage_store.dart';
import 'package:modu_reader/widgets/ai/ai_reply_usage_popover.dart';
import 'package:shared_preferences/shared_preferences.dart';

AiUsageRecord _record({
  String id = 'usage-1',
  double inputPrice = 1,
  double outputPrice = 4,
  double cacheReadPrice = 0.1,
  int inputTokens = 60,
  int outputTokens = 45,
  int cacheReadTokens = 0,
  String? timeLabel = '空闲时段',
  bool estimated = false,
  bool priced = true,
  String ruleSource = 'builtin',
  String ruleName = 'DeepSeek',
}) {
  final lines = <AiCostLine>[
    if (priced && inputTokens > 0)
      AiCostLine(
          category: 'input',
          label: 'input',
          tokens: inputTokens,
          unitPricePerMillion: inputPrice,
          cost: inputTokens / 1000000 * inputPrice),
    if (priced && cacheReadTokens > 0)
      AiCostLine(
          category: 'cacheRead',
          label: 'cacheRead',
          tokens: cacheReadTokens,
          unitPricePerMillion: cacheReadPrice,
          cost: cacheReadTokens / 1000000 * cacheReadPrice),
    if (priced && outputTokens > 0)
      AiCostLine(
          category: 'output',
          label: 'output',
          tokens: outputTokens,
          unitPricePerMillion: outputPrice,
          cost: outputTokens / 1000000 * outputPrice),
  ];
  final total = lines.fold<double>(0, (sum, line) => sum + line.cost);
  final cost = priced
      ? AiRequestCost(
          lines: lines,
          total: total,
          currency: 'CNY',
          ruleId: 'builtin:deepseek',
          ruleName: ruleName,
          ruleSource: ruleSource,
          timeLabel: timeLabel,
        )
      : null;
  final tokens = AiTokenBreakdown(
    uncachedInputTokens: inputTokens,
    cacheReadTokens: cacheReadTokens,
    cacheWriteTokens: const {},
    outputTokens: outputTokens,
    reasoningTokens: 0,
    totalTokens: inputTokens + cacheReadTokens + outputTokens,
  );
  // Mid-month so the monthly budget summary always includes this record;
  // a hardcoded date broke the budget test on the first day of a new month.
  final sentAt = DateTime(DateTime.now().year, DateTime.now().month, 15, 10);
  final request = AiRequestUsage(
    tokens: tokens,
    promptTokens: inputTokens + cacheReadTokens,
    completionTokens: outputTokens,
    totalTokens: tokens.totalTokens,
    promptEstimated: estimated,
    completionEstimated: estimated,
    cost: cost,
    sentAt: sentAt.millisecondsSinceEpoch,
  );
  return AiUsageRecord.fromRequests(
    id: id,
    startedAt: sentAt,
    finishedAt: sentAt.add(const Duration(seconds: 2)),
    requests: [request],
    providerId: 'deepseek',
    providerTitle: 'DeepSeek',
    protocol: 'openai',
    model: 'deepseek-flash',
    purpose: 'chat',
    success: true,
    cancelled: false,
  );
}

Widget _app(Widget child) => MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: L10n.supportedLocales,
      localizationsDelegates: const [
        L10n.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: Scaffold(body: Center(child: child)),
    );

void main() {
  late AiUsageStore store;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Prefs().initPrefs();
    store = AiUsageStore.inMemory();
  });

  tearDown(() => store.dispose());

  testWidgets('shows input and output unit prices, token usage and amounts',
      (tester) async {
    final record = _record();
    await store.add(record);
    await tester
        .pumpWidget(_app(AiReplyUsageCard(recordId: record.id, store: store)));
    await tester.pumpAndSettle();
    expect(find.text('本轮消耗额度'), findsOneWidget);
    expect(find.text('¥0.00024'), findsOneWidget);
    expect(find.text('按「空闲时段」价格计算'), findsOneWidget);
    expect(find.text('缓存未命中'), findsOneWidget);
    expect(find.text('¥1 / 百万 tokens'), findsOneWidget);
    expect(find.text('¥4 / 百万 tokens'), findsOneWidget);
    expect(find.text('60 tokens'), findsOneWidget);
    expect(find.text('45 tokens'), findsOneWidget);
    expect(find.text('¥0.00006'), findsOneWidget);
    expect(find.text('¥0.00018'), findsOneWidget);
    expect(find.text('免费'), findsNothing);
    expect(find.text('未定价'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('cached input has its own line and estimated usage is labelled',
      (tester) async {
    final record = _record(cacheReadTokens: 1000, estimated: true);
    await store.add(record);
    await tester
        .pumpWidget(_app(AiReplyUsageCard(recordId: record.id, store: store)));
    await tester.pumpAndSettle();
    expect(find.text('缓存命中'), findsOneWidget);
    expect(find.text('1,000 tokens'), findsOneWidget);
    expect(find.text('¥0.1 / 百万 tokens'), findsOneWidget);
    expect(find.text('¥0.0001'), findsOneWidget);
    expect(find.text('估算'), findsOneWidget);
  });

  testWidgets('free replies get the free badge', (tester) async {
    final record = _record(inputPrice: 0, outputPrice: 0);
    await store.add(record);
    await tester
        .pumpWidget(_app(AiReplyUsageCard(recordId: record.id, store: store)));
    await tester.pumpAndSettle();
    expect(find.text('免费'), findsOneWidget);
    final total =
        tester.widget<Text>(find.byKey(const ValueKey('ai-reply-usage-total')));
    expect(total.data, '¥0.00');
  });

  testWidgets('unpriced replies show tokens only', (tester) async {
    final record = _record(priced: false);
    await store.add(record);
    await tester
        .pumpWidget(_app(AiReplyUsageCard(recordId: record.id, store: store)));
    await tester.pumpAndSettle();
    expect(find.text('未定价'), findsOneWidget);
    expect(find.text('未匹配到计费规则，仅显示用量'), findsOneWidget);
    expect(find.text('60 tokens'), findsOneWidget);
    expect(find.text('45 tokens'), findsOneWidget);
    expect(find.text('单价'), findsNothing);
  });

  testWidgets('missing usage record is explained', (tester) async {
    await tester.pumpWidget(_app(AiReplyUsageCard(store: store)));
    await tester.pumpAndSettle();
    expect(find.text('这条回复没有保存用量记录。'), findsOneWidget);
  });

  testWidgets('monthly budget progress includes the reply cost',
      (tester) async {
    Prefs().aiBudgetEnabled = true;
    Prefs().aiBudgetAmount = 0.001;
    Prefs().aiBudgetCurrency = 'CNY';
    final record = _record();
    await store.add(record);
    await tester
        .pumpWidget(_app(AiReplyUsageCard(recordId: record.id, store: store)));
    await tester.pumpAndSettle();
    expect(find.text('截至本轮，本月额度已用 24%'), findsOneWidget);
    final bar = tester
        .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator));
    expect(bar.value, closeTo(0.24, 1e-9));
  });

  testWidgets('button opens the breakdown card', (tester) async {
    final record = _record();
    await store.add(record);
    await tester.pumpWidget(
        _app(AiReplyUsageButton(recordId: record.id, store: store)));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.storage_outlined), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('ai-reply-usage-button')));
    await tester.pumpAndSettle();
    expect(find.text('本轮消耗额度'), findsOneWidget);
    expect(find.text('¥0.00024'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('narrow screens open a bottom sheet that stays on screen',
      (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final record = _record();
    await store.add(record);
    await tester.pumpWidget(
        _app(AiReplyUsageButton(recordId: record.id, store: store)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('ai-reply-usage-button')));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    final panel = find
        .ancestor(
            of: find.byType(AiReplyUsageCard),
            matching: find.byType(SingleChildScrollView))
        .first;
    final rect = tester.getRect(panel);
    expect(rect.left, greaterThanOrEqualTo(0));
    expect(rect.right, lessThanOrEqualTo(360));
    expect(rect.top, greaterThanOrEqualTo(0));
    expect(rect.bottom, lessThanOrEqualTo(640));
    expect(rect.width, greaterThan(320));
    expect(find.text('本轮消耗额度'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('wide screens anchor the card and keep it inside the window',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final record = _record();
    await store.add(record);
    await tester.pumpWidget(
        _app(AiReplyUsageButton(recordId: record.id, store: store)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('ai-reply-usage-button')));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    final panel = find
        .ancestor(
            of: find.byType(AiReplyUsageCard),
            matching: find.byType(SingleChildScrollView))
        .first;
    final rect = tester.getRect(panel);
    expect(rect.left, greaterThanOrEqualTo(0));
    expect(rect.right, lessThanOrEqualTo(1000));
    expect(rect.top, greaterThanOrEqualTo(0));
    expect(rect.bottom, lessThanOrEqualTo(500));
    expect(rect.width, 296);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a bottom-anchored wide button flips the card above itself',
      (tester) async {
    tester.view.physicalSize = const Size(700, 520);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final record = _record();
    await store.add(record);
    await tester.pumpWidget(_app(SizedBox.expand(
        child: Align(
            alignment: Alignment.bottomRight,
            child: Padding(
                padding: const EdgeInsets.all(12),
                child:
                    AiReplyUsageButton(recordId: record.id, store: store))))));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('ai-reply-usage-button')));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    final panel = find
        .ancestor(
            of: find.byType(AiReplyUsageCard),
            matching: find.byType(SingleChildScrollView))
        .first;
    final rect = tester.getRect(panel);
    expect(rect.left, greaterThanOrEqualTo(0));
    expect(rect.right, lessThanOrEqualTo(700));
    expect(rect.top, greaterThanOrEqualTo(0));
    expect(rect.bottom, lessThanOrEqualTo(520));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'a popup with a shrunk MediaQuery still anchors inside the window',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final record = _record();
    await store.add(record);
    await tester.pumpWidget(_app(Builder(
      builder: (context) => MediaQuery(
        data: MediaQuery.of(context).copyWith(size: const Size(360, 460)),
        child: SizedBox.expand(
          child: Align(
            alignment: Alignment.bottomRight,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: AiReplyUsageButton(recordId: record.id, store: store),
            ),
          ),
        ),
      ),
    )));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('ai-reply-usage-button')));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    final panel = find
        .ancestor(
            of: find.byType(AiReplyUsageCard),
            matching: find.byType(SingleChildScrollView))
        .first;
    final rect = tester.getRect(panel);
    expect(rect.left, greaterThanOrEqualTo(0));
    expect(rect.right, lessThanOrEqualTo(1000));
    expect(rect.top, greaterThanOrEqualTo(0));
    expect(rect.bottom, lessThanOrEqualTo(700));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'the panel stands out from the page and its title stays on one line',
      (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final record = _record();
    await store.add(record);
    await tester.pumpWidget(
        _app(AiReplyUsageButton(recordId: record.id, store: store)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('ai-reply-usage-button')));
    await tester.pumpAndSettle();
    final panel = find
        .ancestor(
            of: find.byType(AiReplyUsageCard), matching: find.byType(Material))
        .first;
    final material = tester.widget<Material>(panel);
    final theme = Theme.of(tester.element(panel));
    expect(material.color, theme.colorScheme.surfaceContainerHigh);
    expect(material.color, isNot(theme.colorScheme.surface));
    expect(material.shape, isA<RoundedRectangleBorder>());
    final shape = material.shape! as RoundedRectangleBorder;
    expect(shape.side.style, BorderStyle.solid);
    final title = tester.widget<Text>(find.text('本轮消耗额度'));
    expect(title.maxLines, 1);
    expect(tester.takeException(), isNull);
  });
}
