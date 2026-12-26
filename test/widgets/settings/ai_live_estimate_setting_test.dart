import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/page/settings_page/ai.dart';
import 'package:modu_reader/providers/ai_providers.dart';
import 'package:modu_reader/service/ai/ai_estimate_calibrator.dart';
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
        home: const Scaffold(body: AISettings()),
      ),
    ));
    await tester.pumpAndSettle();
    final mode = find.byKey(const ValueKey('ai-live-estimate-mode'));
    await tester.scrollUntilVisible(mode, 300,
        scrollable: find.byType(Scrollable).first, maxScrolls: 30);
    await tester.pumpAndSettle();
    expect(Prefs().aiLiveEstimateMode, 'tokens');
    await tester.tap(find.descendant(of: mode, matching: find.text('花销')));
    await tester.pumpAndSettle();
    expect(Prefs().aiLiveEstimateMode, 'cost');
    await tester.tap(
        find.descendant(of: mode, matching: find.text('Token 用量')));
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
        home: Scaffold(body: AISettings(estimateCalibrator: calibrator)),
      ),
    ));
    await tester.pumpAndSettle();
    final details = find.byKey(const ValueKey('ai-calibration-details'));
    await tester.scrollUntilVisible(details, 300,
        scrollable: find.byType(Scrollable).first, maxScrolls: 30);
    await tester.pumpAndSettle();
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
}
