import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/page/settings_page/ai.dart';
import 'package:modu_reader/page/settings_page/ai_cost_control_page.dart';
import 'package:modu_reader/providers/ai_providers.dart';
import 'package:modu_reader/service/ai/ai_estimate_calibrator.dart';
import 'package:modu_reader/service/ai/ai_tokenizer_registry.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('live estimate mode switches between tokens and cost',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await Prefs().initPrefs();
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.read(aiProvidersProvider);
    tester.view.physicalSize = const Size(1100, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: L10n.supportedLocales,
        localizationsDelegates: const [
          L10n.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        home: const Scaffold(body: AiCostControlPage()),
      ),
    ));
    await tester.pumpAndSettle();
    final mode = find.byKey(const ValueKey('ai-live-estimate-mode'));
    expect(Prefs().aiLiveEstimateMode, 'tokens');
    await tester.tap(find.descendant(of: mode, matching: find.text('花销')));
    await tester.pumpAndSettle();
    expect(Prefs().aiLiveEstimateMode, 'cost');
    await tester
        .tap(find.descendant(of: mode, matching: find.text('Token 用量')));
    await tester.pumpAndSettle();
    expect(Prefs().aiLiveEstimateMode, 'tokens');
    expect(tester.takeException(), isNull);
  });

  testWidgets('learned estimate data can be viewed and reset', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await Prefs().initPrefs();
    final calibrator = AiEstimateCalibrator.inMemory();
    await calibrator.learn(const AiCalibrationSample(
      providerId: 'deepseek',
      protocol: 'openai',
      model: 'deepseek-flash',
      promptTokens: 1400,
      completionTokens: 80,
      reasoningTokens: 20,
      cacheReadTokens: 900,
      baseInputTokens: 1000,
      baseReplyTokens: 40,
      baseReasoningTokens: 10,
      previousPromptTokens: 1000,
      timestamp: 2000000,
      promptEstimated: false,
      completionEstimated: false,
    ));
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.read(aiProvidersProvider);
    tester.view.physicalSize = const Size(1100, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: L10n.supportedLocales,
        localizationsDelegates: const [
          L10n.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        home: Scaffold(body: AiCostControlPage(estimateCalibrator: calibrator)),
      ),
    ));
    await tester.pumpAndSettle();
    final details = find.byKey(const ValueKey('ai-calibration-details'));
    expect(find.textContaining('已学习 1 个模型'), findsOneWidget);
    await tester.tap(details);
    await tester.pumpAndSettle();
    expect(find.text('估算学习数据'), findsOneWidget);
    expect(find.text('deepseek · deepseek-flash'), findsOneWidget);
    expect(find.textContaining('缓存命中 90%'), findsOneWidget);
    final reset = find.byKey(const ValueKey('ai-calibration-reset'));
    await tester.tap(reset);
    await tester.pumpAndSettle();
    expect(find.text('再点一次确认重置'), findsOneWidget);
    expect(calibrator.snapshots, isNotEmpty);
    await tester.tap(reset);
    await tester.pumpAndSettle();
    expect(calibrator.snapshots, isEmpty);
    expect(find.text('估算学习数据'), findsNothing);
    expect(find.text('暂无学习数据'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('AI settings opens the dedicated cost control page',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await Prefs().initPrefs();
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.read(aiProvidersProvider);
    tester.view.physicalSize = const Size(1100, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: L10n.supportedLocales,
        localizationsDelegates: const [
          L10n.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        home: const Scaffold(body: AISettings()),
      ),
    ));
    await tester.pumpAndSettle();
    final entry = find.byKey(const ValueKey('ai-cost-control'));
    await tester.scrollUntilVisible(entry, 300,
        scrollable: find.byType(Scrollable).first, maxScrolls: 30);
    await tester.tap(entry);
    await tester.pumpAndSettle();
    expect(find.byType(AiCostControlPage), findsOneWidget);
    expect(find.byKey(const ValueKey('ai-estimate-source')), findsOneWidget);
  });

  testWidgets(
      'estimate source switches between built-in and external tokenizer',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await Prefs().initPrefs();
    AiTokenizerRegistry.instance.resetForTest();
    addTearDown(() => AiTokenizerRegistry.instance.resetForTest());
    tester.view.physicalSize = const Size(1100, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: L10n.supportedLocales,
      localizationsDelegates: const [
        L10n.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: const Scaffold(body: AiCostControlPage()),
    ));
    await tester.pumpAndSettle();
    Future<void> select(String label) async {
      await tester.tap(find.byKey(const ValueKey('ai-estimate-source')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label).last);
      await tester.pumpAndSettle();
    }

    expect(Prefs().aiEstimateSource, 'builtin');
    expect(find.textContaining('安装 Tokenizer 插件'), findsOneWidget);
    await select('自动匹配（未安装词表）');
    expect(Prefs().aiEstimateSource, 'auto');
    expect(
        find.byKey(const ValueKey('ai-estimate-source-hint')), findsOneWidget);
    AiTokenizerRegistry.instance.registerPluginTokenizers('p1', [
      const AiTokenizerRule(
        id: 'p1/a',
        name: 'A 模型 Tokenizer',
        pluginId: 'p1',
        models: ['model-a-*'],
        vocabPath: 'a.tiktoken',
      ),
    ]);
    AiTokenizerRegistry.instance.registerPluginTokenizers('p2', [
      const AiTokenizerRule(
        id: 'p2/b',
        name: 'B 模型 Tokenizer',
        pluginId: 'p2',
        models: ['model-b-*'],
        vocabPath: 'b.tiktoken',
      ),
    ]);
    await tester.pumpAndSettle();
    await select('A 模型 Tokenizer');
    expect(Prefs().aiEstimateSource, 'p1/a');
    expect(find.byKey(const ValueKey('ai-estimate-source-hint')), findsNothing);
    await select('内置');
    expect(Prefs().aiEstimateSource, 'builtin');
    expect(tester.takeException(), isNull);
  });
}
