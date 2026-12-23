import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/service/ai/ai_usage_record.dart';
import 'package:modu_reader/service/ai/ai_usage_store.dart';
import 'package:modu_reader/widgets/ai/ai_budget_progress_bar.dart';
import 'package:shared_preferences/shared_preferences.dart';

AiUsageRecord _record({required String id, required double cost}) {
  final now = DateTime.now();
  return AiUsageRecord(
    id: id,
    timestamp: now.millisecondsSinceEpoch,
    providerId: 'deepseek',
    providerTitle: 'DeepSeek',
    protocol: 'openai',
    model: 'deepseek-flash',
    purpose: 'chat',
    promptTokens: 1000,
    completionTokens: 0,
    totalTokens: 1000,
    promptEstimated: false,
    completionEstimated: false,
    requestCount: 1,
    durationMs: 100,
    success: true,
    cancelled: false,
    cost: cost,
    currency: 'CNY',
  );
}

Widget _app(Widget child) => MaterialApp(
      home: Scaffold(body: child),
    );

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

  testWidgets('renders nothing until a monthly limit is configured',
      (tester) async {
    await tester.pumpWidget(_app(AiBudgetProgressBar(store: store)));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ai-budget-progress-bar')), findsNothing);

    Prefs().aiBudgetEnabled = true;
    Prefs().aiBudgetAmount = 10;
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ai-budget-progress-bar')), findsOneWidget);
    expect(find.textContaining('¥0.00 / ¥10.00'), findsOneWidget);
  });

  testWidgets('shows usage, turns orange at the warning threshold and red at the limit',
      (tester) async {
    Prefs().aiBudgetEnabled = true;
    Prefs().aiBudgetAmount = 10;
    Prefs().aiBudgetCurrency = 'CNY';
    store.add(_record(id: 'a', cost: 8.5));
    await tester.pumpWidget(_app(AiBudgetProgressBar(store: store)));
    await tester.pumpAndSettle();

    expect(store.isLoaded, isTrue);
    expect(find.textContaining('¥8.50 / ¥10.00'), findsOneWidget);
    var bar = tester.widget<LinearProgressIndicator>(
        find.byKey(const ValueKey('ai-budget-progress')));
    expect(bar.value, closeTo(0.85, 1e-9));
    expect(bar.color, Colors.orange);

    store.add(_record(id: 'b', cost: 2));
    await tester.pumpAndSettle();
    bar = tester.widget<LinearProgressIndicator>(
        find.byKey(const ValueKey('ai-budget-progress')));
    expect(bar.value, 1.0);
    final theme = Theme.of(tester.element(
        find.byKey(const ValueKey('ai-budget-progress-bar'))));
    expect(bar.color, theme.colorScheme.error);
    expect(tester.takeException(), isNull);
  });
}
