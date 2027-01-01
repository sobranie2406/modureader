import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/main.dart' show navigatorKey;
import 'package:modu_reader/page/search/search_page.dart';
import 'package:modu_reader/widgets/home_navigation_shell.dart';
import 'package:modu_reader/page/settings_page/developer/developer_options_page.dart';
import 'package:modu_reader/page/settings_page/more_settings_page.dart';
import 'package:modu_reader/utils/env_var.dart';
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

  Future<void> pumpSettings(WidgetTester tester,
      {required bool wide, bool fromShelf = false}) async {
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
      home: fromShelf
          ? HomeNavigationShell(
              pageBuilder: (id, _) => id == HomeNavigationDestination.settings
                  ? const SubMoreSettings(embedded: true)
                  : Builder(
                      builder: (context) => Scaffold(
                            body: Center(
                                child: TextButton(
                              onPressed: () => Navigator.of(context).push(
                                  MaterialPageRoute(
                                      builder: (_) => const SearchPage())),
                              child: const Text('Search shelf'),
                            )),
                          )),
            )
          : const SubMoreSettings(),
    )));
    await tester.pumpAndSettle();
  }

  void jump(String id) {
    settingsJumpNotifier.value =
        settingsSearchIndex.singleWhere((e) => e.id == id);
  }

  Future<void> checkPosition(WidgetTester tester, String id) async {
    await tester.pumpAndSettle();
    final tile = find.byKey(ValueKey(id));
    expect(tile.hitTestable(), findsOneWidget, reason: id);
    expect(
        tester.getRect(find.byKey(const ValueKey('settings-search-highlight'))),
        tester.getRect(tile));
    expect(settingsJumpNotifier.value, isNull);
    await tester.pump(const Duration(seconds: 2));
    expect(
        find.byKey(const ValueKey('settings-search-highlight')), findsNothing);
    expect(tester.takeException(), isNull);
  }

  for (final wide in [false, true]) {
    testWidgets('shelf search reaches the actual language control: wide=$wide',
        (tester) async {
      await pumpSettings(tester, wide: wide, fromShelf: true);
      await tester.tap(find.text('Search shelf'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('search-scope-books')));
      await tester.tap(find.byKey(const ValueKey('search-scope-notes')));
      await tester.tap(find.byKey(const ValueKey('search-scope-bookmarks')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '目标语言');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(
          const ValueKey('settings-result-translation-target-language')));
      await checkPosition(tester, 'translation-target-language');
      expect(find.byType(SearchPage), findsNothing);
    });

    testWidgets(
        'hidden controls point to the prerequisite without changing it: wide=$wide',
        (tester) async {
      await pumpSettings(tester, wide: wide);
      expect(Prefs().scheduledTheme, isFalse);
      jump('scheduled-theme-hours');
      await checkPosition(tester, 'scheduled-theme-enabled');
      expect(Prefs().scheduledTheme, isFalse);
    });

    for (final id in [
      'ignore-blank-paragraphs',
      'css-template',
      'backup-import-link',
      'classical-style-size',
      if (EnvVar.enableAIFeature) ...[
        'ai-tool-calculator',
        'ai-provider-list-tile-litellm'
      ],
      'ocr-timeout',
      'theme-preset-ink',
      'toolbar-item-query',
      'font-import',
      'reader-page-turning',
      'chapter-split-rule-case-sensitive',
      'classical-engine'
    ]) {
      testWidgets('reveals $id without running its action: wide=$wide',
          (tester) async {
        await pumpSettings(tester, wide: wide);
        jump(id);
        await checkPosition(tester, id);
      });
    }

    testWidgets('jumping to developer options opens that page: wide=$wide',
        (tester) async {
      await pumpSettings(tester, wide: wide);
      expect(find.byType(DeveloperOptionsPage), findsNothing);
      jump('cat-developer');
      await tester.pumpAndSettle();
      expect(find.byType(DeveloperOptionsPage), findsNothing);
      Prefs().developerOptionsEnabled = true;
      jump('cat-developer');
      await tester.pumpAndSettle();
      expect(find.byType(DeveloperOptionsPage), findsOneWidget);
      expect(settingsJumpNotifier.value, isNull);
    });

    testWidgets('jumping to about opens the about settings: wide=$wide',
        (tester) async {
      await pumpSettings(tester, wide: wide);
      expect(find.byType(AboutSettings), findsNothing);
      jump('cat-about');
      await tester.pumpAndSettle();
      expect(find.byType(AboutSettings), findsOneWidget);
      expect(settingsJumpNotifier.value, isNull);
    });
  }

  testWidgets('log actions point to the menu without exporting or deleting',
      (tester) async {
    await pumpSettings(tester, wide: false);
    jump('log-clear');
    await checkPosition(tester, 'log-menu');
    expect(find.byType(PopupMenuItem), findsNothing);
  });

  testWidgets('jumping to a normal category scrolls to its tile',
      (tester) async {
    await pumpSettings(tester, wide: true);
    jump('weread-connection');
    await checkPosition(tester, 'weread-connection');
  });
}
