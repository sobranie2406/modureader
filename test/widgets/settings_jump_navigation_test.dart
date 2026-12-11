import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/main.dart' show navigatorKey;
import 'package:modu_reader/page/settings_page/developer/developer_options_page.dart';
import 'package:modu_reader/page/settings_page/more_settings_page.dart';
import 'package:modu_reader/utils/settings_search/settings_search_index.dart';
import 'package:modu_reader/widgets/settings/about.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Prefs().initPrefs();
    await Prefs().saveLocaleToPrefs('en');
  });

  Future<void> pumpSettings(WidgetTester tester, {required bool wide}) async {
    settingsJumpNotifier.value = null;
    tester.view.physicalSize = Size(wide ? 1200 : 390, wide ? 800 : 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(ProviderScope(
        child: MaterialApp(
      navigatorKey: navigatorKey,
      locale: const Locale('en'),
      supportedLocales: L10n.supportedLocales,
      localizationsDelegates: const [
        L10n.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: const SubMoreSettings(),
    )));
    await tester.pumpAndSettle();
  }

  for (final wide in [false, true]) {
    testWidgets('jumping to developer options opens that page: wide=$wide',
        (tester) async {
      await pumpSettings(tester, wide: wide);
      expect(find.byType(DeveloperOptionsPage), findsNothing);
      settingsJumpNotifier.value =
          const SettingsJumpTarget(categoryId: 'developer');
      await tester.pumpAndSettle();
      expect(find.byType(DeveloperOptionsPage), findsOneWidget);
      expect(settingsJumpNotifier.value, isNull);
    });

    testWidgets('jumping to about opens the about settings: wide=$wide',
        (tester) async {
      await pumpSettings(tester, wide: wide);
      expect(find.byType(AboutSettings), findsNothing);
      settingsJumpNotifier.value = const SettingsJumpTarget(categoryId: 'about');
      await tester.pumpAndSettle();
      expect(find.byType(AboutSettings), findsOneWidget);
      expect(settingsJumpNotifier.value, isNull);
    });
  }

  testWidgets('jumping to a normal category scrolls to its tile', (tester) async {
    await pumpSettings(tester, wide: true);
    settingsJumpNotifier.value = const SettingsJumpTarget(
        categoryId: 'appearance', tileKey: 'weread-connection');
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('weread-connection')), findsOneWidget);
    expect(settingsJumpNotifier.value, isNull);
    expect(tester.takeException(), isNull);
  });
}
