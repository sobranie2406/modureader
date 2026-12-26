import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/page/settings_page/ai.dart';
import 'package:modu_reader/providers/ai_providers.dart';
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
}
