import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/dao/search_repository.dart';
import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/models/search_result_data.dart';
import 'package:modu_reader/page/search/search_page.dart';
import 'package:modu_reader/providers/search.dart';
import 'package:modu_reader/service/plugins/plugin_host.dart';
import 'package:modu_reader/utils/env_var.dart';
import 'package:modu_reader/utils/platform_utils.dart';
import 'package:modu_reader/utils/settings_search/settings_search_index.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _EmptyRepository extends SearchRepository {
  _EmptyRepository({this.fail = false});
  final bool fail;

  @override
  Future<SearchResultData> search(String keyword,
      {int? bookId,
      DateTime? from,
      DateTime? to,
      int? limit,
      bool includeBooks = true,
      bool includeNotes = true,
      bool bookmarksOnly = false}) async {
    if (fail) throw StateError('Database unavailable');
    return SearchResultData.empty;
  }
}

void main() {
  group('settings search index', () {
    test('matches continuous substrings in labels and aliases', () {
      for (final term in [
        '纯进度同步',
        '同步书籍文件',
        '同步范围',
        '完整同步',
        '阅读记录同步',
        '轻量同步',
        'Lightweight sync'
      ]) {
        expect(searchSettings(term).map((e) => e.id), contains('sync-scope'));
      }
      for (final term in ['朗读单位', '逐句朗读', '按段朗读', 'Reading unit']) {
        expect(searchSettings(term).map((e) => e.id),
            contains('tts-buffer-sentenceMode'));
      }
      // The user's exact example: 关联微信读书 is found by 微信 and by 关联.
      expect(
          searchSettings('微信').map((e) => e.id), contains('weread-connection'));
      expect(
          searchSettings('关联').map((e) => e.id), contains('weread-connection'));
      expect(searchSettings('微信读书').map((e) => e.id),
          contains('weread-connection'));
      // English alias also matches.
      expect(searchSettings('weread').map((e) => e.id),
          contains('weread-connection'));
    });

    test('matching is case-insensitive and skips non-contiguous chars', () {
      expect(
          searchSettings('THEME').map((e) => e.id), contains('cat-appearance'));
      // A continuous substring is required; scattered characters are not a hit.
      final scattered = searchSettings('微读').map((e) => e.id).toList();
      expect(scattered, isNot(contains('weread-connection')));
    });

    test('empty query yields no results', () {
      expect(searchSettings(''), isEmpty);
      expect(searchSettings('   '), isEmpty);
    });

    test('every entry carries a valid category and a resolvable target', () {
      for (final entry in settingsSearchIndex) {
        expect(entry.categoryId, isNotEmpty);
        expect(entry.labelZh, isNotEmpty);
        expect(entry.labelEn, isNotEmpty);
        expect(entry.path(const Locale('en'), null), isNotEmpty);
        if (entry.subpage != null) {
          expect(entry.parent?.categoryId, entry.categoryId, reason: entry.id);
        }
      }
    });

    test('rank visible exact matches first and resolve nested destinations',
        () {
      expect(
          searchSettings('  目 标 语言 ').first.id, 'translation-target-language');
      expect(searchSettings('OCR 超时').first.id, 'ocr-timeout');
      expect(searchSettings('导入字体').first.subpage, SettingsSubpage.fonts);
      expect(searchSettings('忽略空白段落').first.categoryId, 'reading');
      expect(
          searchSettings('文言文翻译').first.id, 'translation-settings-classical');
      expect(searchSettings('开发者选项'), isEmpty);
      expect(
          searchSettings('开发者选项', developer: true).first.id, 'cat-developer');
    });

    test('does not advertise platform-specific or compiled-out settings', () {
      bool visible(String id) {
        final entry =
            settingsSearchIndex.singleWhere((entry) => entry.id == id);
        return searchSettings(entry.labelZh).contains(entry);
      }

      expect(visible('cat-plugins'), PluginHost.isEnabled);
      expect(visible('cat-ai'), EnvVar.enableAIFeature);
      expect(visible('storage-location'), AnxPlatform.isWindows);
      expect(visible('tap-only-page-turn'), AnxPlatform.isMobile);
      expect(visible('narrate-allow-mixing'), AnxPlatform.isIOS);
      expect(visible('narrate-notifications'), AnxPlatform.isAndroid);
    });

    test('finds cost control and tokenizer storage by their setting keys', () {
      expect(searchSettings('插件与词表').map((e) => e.id),
          contains('storage-plugins'));
      if (!EnvVar.enableAIFeature) return;
      expect(
          searchSettings('估算来源').map((e) => e.id), contains('ai-cost-control'));
      expect(searchSettings('AI 调用记录').map((e) => e.id),
          contains('ai-usage-center'));
    });

    test('entry ids are unique', () {
      final ids = settingsSearchIndex.map((e) => e.id).toList();
      expect(ids.toSet().length, ids.length);
    });

    test('deep sub-menu items are searchable by their own keywords', () {
      // The reported bug: 供应商配置中心 under AI settings could not be found
      // with 供应商 / 配置 / 中心 — only 微信/关联-style top-level items worked.
      if (!EnvVar.enableAIFeature) {
        expect(searchSettings('供应商配置中心'), isEmpty);
        return;
      }
      for (final keyword in ['供应商', '供應商', '配置', '中心', 'provider']) {
        expect(searchSettings(keyword).map((e) => e.id),
            contains('ai-provider-center'),
            reason: 'keyword "$keyword" should find 供应商配置中心');
      }
    });

    test('catalog covers all first-level settings categories', () {
      final categories = settingsSearchIndex.map((e) => e.categoryId).toSet();
      for (final category in [
        'appearance',
        'reading',
        'selectionToolbar',
        'ai',
        'models',
        'narrate',
        'sync',
        'remoteLibrary',
        'translate',
        'plugins',
        'advanced',
        'developer',
        'about',
      ]) {
        expect(categories, contains(category), reason: 'missing $category');
      }
    });
  });

  group('settings search results in the search page', () {
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      await Prefs().initPrefs();
    });

    Future<void> pumpSearch(WidgetTester tester, {bool fail = false}) async {
      settingsJumpNotifier.value = null;
      await tester.pumpWidget(ProviderScope(
        overrides: [
          searchRepositoryProvider
              .overrideWithValue(_EmptyRepository(fail: fail))
        ],
        child: MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: L10n.supportedLocales,
          localizationsDelegates: const [
            L10n.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          home: const SearchPage(),
        ),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('a failed library query still shows local settings',
        (tester) async {
      await pumpSearch(tester, fail: true);
      await tester.enterText(find.byType(TextField), '微信');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(
          find
              .byKey(const ValueKey('settings-result-weread-connection'))
              .hitTestable(),
          findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('typing a keyword shows matching settings with a 设置 section',
        (tester) async {
      await pumpSearch(tester);
      expect(
          find.byKey(const ValueKey('search-scope-settings')), findsOneWidget);

      await tester.enterText(find.byType(TextField), '微信');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('search-section-settings')),
          findsOneWidget);
      expect(find.byKey(const ValueKey('settings-result-weread-connection')),
          findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('tapping a result requests navigation without editing a value',
        (tester) async {
      await pumpSearch(tester);
      await tester.enterText(find.byType(TextField), '关联');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();

      final result =
          find.byKey(const ValueKey('settings-result-weread-connection'));
      expect(result, findsOneWidget);
      await tester.tap(result);
      await tester.pumpAndSettle();

      final target = settingsJumpNotifier.value;
      expect(target, isNotNull);
      expect(target!.categoryId, 'appearance');
      expect(target.tileKey, 'weread-connection');
      expect(tester.takeException(), isNull);
    });

    testWidgets('unchecking 设置 hides settings results', (tester) async {
      await pumpSearch(tester);
      await tester.tap(find.byKey(const ValueKey('search-scope-settings')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '微信');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();

      expect(
          find.byKey(const ValueKey('search-section-settings')), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}
