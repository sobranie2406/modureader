import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/page/settings_page/ai_provider_detail_page.dart';
import 'package:modu_reader/providers/ai_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('model prices auto-save, switch currency and can be cleared',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await Prefs().initPrefs();
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.read(aiProvidersProvider);

    tester.view.physicalSize = const Size(1100, 1600);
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
        home: const AiProviderDetailPage(providerId: 'openai'),
      ),
    ));
    await tester.pumpAndSettle();

    // Before entering custom prices the matching built-in rule is shown.
    expect(find.textContaining('GPT-6.2 Sol · 内置规则'), findsOneWidget);

    final input = find.byKey(const ValueKey('ai-provider-input-price'));
    final output = find.byKey(const ValueKey('ai-provider-output-price'));
    await tester.ensureVisible(input);
    await tester.pumpAndSettle();
    await tester.enterText(input, '2.5');
    await tester.pumpAndSettle();
    await tester.ensureVisible(output);
    await tester.pumpAndSettle();
    await tester.enterText(output, '8');
    await tester.pumpAndSettle();

    var provider = container
        .read(aiProvidersProvider)
        .firstWhere((candidate) => candidate.id == 'openai');
    expect(provider.pricing?.inputPerMillion, 2.5);
    expect(provider.pricing?.outputPerMillion, 8);
    expect(provider.pricing?.currency, 'CNY');
    expect(find.textContaining('正在使用自定义价格'), findsOneWidget);

    await tester.ensureVisible(find.text('USD · \$'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('USD · \$'));
    await tester.pumpAndSettle();
    provider = container
        .read(aiProvidersProvider)
        .firstWhere((candidate) => candidate.id == 'openai');
    expect(provider.pricing?.currency, 'USD');

    await tester.ensureVisible(input);
    await tester.pumpAndSettle();
    await tester.enterText(input, '');
    await tester.pumpAndSettle();
    await tester.ensureVisible(output);
    await tester.pumpAndSettle();
    await tester.enterText(output, '');
    await tester.pumpAndSettle();
    provider = container
        .read(aiProvidersProvider)
        .firstWhere((candidate) => candidate.id == 'openai');
    expect(provider.pricing, isNull);
    expect(find.textContaining('GPT-6.2 Sol · 内置规则'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('manually selects a built-in rule and can return to auto match',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await Prefs().initPrefs();
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.read(aiProvidersProvider);

    tester.view.physicalSize = const Size(1100, 1800);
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
        home: const AiProviderDetailPage(providerId: 'openai'),
      ),
    ));
    await tester.pumpAndSettle();

    final selector = find.byKey(const ValueKey('ai-provider-rule-selector'));
    await tester.ensureVisible(selector);
    await tester.pumpAndSettle();
    await tester.tap(selector);
    await tester.pumpAndSettle();
    expect(find.text('选择计费规则'), findsOneWidget);

    final deepseekOption =
        find.byKey(const ValueKey('ai-rule-option-builtin:deepseek-flash'));
    await tester.ensureVisible(deepseekOption);
    await tester.pumpAndSettle();
    await tester.tap(deepseekOption);
    await tester.pumpAndSettle();

    var provider = container
        .read(aiProvidersProvider)
        .firstWhere((candidate) => candidate.id == 'openai');
    expect(provider.pricingRuleId, 'builtin:deepseek-flash');
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('ai-provider-rule-selector')),
        matching: find.textContaining('DeepSeek Flash'),
      ),
      findsOneWidget,
    );

    await tester.ensureVisible(selector);
    await tester.pumpAndSettle();
    await tester.tap(selector);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('ai-rule-option-auto')));
    await tester.pumpAndSettle();
    provider = container
        .read(aiProvidersProvider)
        .firstWhere((candidate) => candidate.id == 'openai');
    expect(provider.pricingRuleId, isNull);
    expect(find.textContaining('GPT-6.2 Sol'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
