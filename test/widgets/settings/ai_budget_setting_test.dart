import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/page/settings_page/ai_cost_control_page.dart';
import 'package:modu_reader/providers/ai_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('monthly budget settings save amount, currency and enforcement',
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

    final enabled = find.byKey(const ValueKey('ai-budget-enabled'));
    await tester.scrollUntilVisible(enabled, 300,
        scrollable: find.byType(Scrollable).first, maxScrolls: 30);
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(enabled).value, isFalse);
    await tester.tap(enabled);
    await tester.pumpAndSettle();
    expect(Prefs().aiBudgetEnabled, isTrue);
    expect(find.text('请输入金额'), findsOneWidget);

    final amount = find.byKey(const ValueKey('ai-budget-amount'));
    await tester.ensureVisible(amount);
    await tester.pumpAndSettle();
    await tester.enterText(amount, '10');
    await tester.pumpAndSettle();
    expect(Prefs().aiBudgetAmount, 10);
    expect(find.text('请输入金额'), findsNothing);

    await tester.tap(find.text('USD · \$'));
    await tester.pumpAndSettle();
    expect(Prefs().aiBudgetCurrency, 'USD');

    final enforce = find.byKey(const ValueKey('ai-budget-enforce'));
    await tester.ensureVisible(enforce);
    await tester.pumpAndSettle();
    await tester.tap(enforce);
    await tester.pumpAndSettle();
    expect(Prefs().aiBudgetEnforce, isFalse);
    expect(find.textContaining('费用为本地估算'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
