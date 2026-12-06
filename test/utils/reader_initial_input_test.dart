import 'dart:convert';

import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/enums/convert_chinese_mode.dart';
import 'package:modu_reader/models/custom_css_profile.dart';
import 'package:modu_reader/models/font_model.dart';
import 'package:modu_reader/service/book_player/book_player_server.dart';
import 'package:modu_reader/utils/platform_utils.dart';
import 'package:modu_reader/utils/webView/gererate_url.dart';
import 'package:modu_reader/widgets/reading_page/more_settings/page_turning/types_and_icons.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({'lastServerPort': 0});
    await Prefs().initPrefs();
    await Server().start();
  });
  tearDown(() => Server().stop());

  test(
      'initial render loads the book style snapshot and preserves global settings',
      () async {
    final shared = Prefs();
    shared.font = FontModel.device('Shared');
    final a = Prefs.forReading('A');
    final b = Prefs.forReading('B');
    await a.setUseBookReadingStyle(true);
    a.font = FontModel.device('First book');
    a.verticalRedFrame = true;
    a.scrollPagePercent = 95;
    a.readingRules =
        a.readingRules.copyWith(convertChineseMode: ConvertChineseMode.s2t);
    a.tapOnlyPageTurn = true;
    a.longPressSelectParagraph = true;
    a.swapPageTurnArea = true;
    final titleSize = shared.bookStyle.fontSize + 0.3;
    await a.saveBookStyleToPrefs(a.bookStyle.copyWith(fontSize: titleSize));
    shared.englishFont = FontModel.device('Latin');
    shared.pageCurl = true;
    Map<String, dynamic> initial(String book) => jsonDecode(Uri.parse(
            generateUrl('https://example.test/book.epub', '', cssBookKey: book))
        .queryParameters['style']!);
    expect(initial('A'), containsPair('fontPath', 'device:First book'));
    expect(initial('A'), containsPair('fontSize', titleSize));
    expect(initial('A'), containsPair('hyphenate', true));
    expect(initial('A')['scrollPagePercent'], 95);
    expect(initial('A')['verticalRedFrame'], isTrue);
    expect(initial('A')['englishFontPath'], isNull);
    expect(initial('A')['pageCurl'], isFalse);
    expect(initial('A')['tapOnlyPageTurn'], isTrue);
    expect(initial('A')['longPressSelectParagraph'], isTrue);
    expect(initial('B')['tapOnlyPageTurn'], isFalse);
    expect(readerTapAction(3, stylePrefs: a), readerTapAction(5));
    final aUrl = Uri.parse(
        generateUrl('https://example.test/book.epub', '', cssBookKey: 'A'));
    expect(jsonDecode(aUrl.queryParameters['readingRules']!),
        containsPair('convertChineseMode', 's2t'));
    expect(initial('B')['englishFontPath'], 'device:Latin');
    expect(initial('B')['pageCurl'], isTrue);
    expect(b.font.path, 'device:Shared');
    final backup = await shared.buildPrefsBackupMap();
    expect(
        backup.keys.any((key) => key.startsWith(Prefs.bookReadingStylePrefix)),
        isFalse);
    await a.setUseBookReadingStyle(false);
    expect(initial('A'), initial('B'));
    await a.setUseBookReadingStyle(true);
    await shared.prefs.reload();
    expect(initial('A')['fontPath'], 'device:First book');
  });

  test('existing book styles snapshot newly scoped settings once', () async {
    final shared = Prefs();
    final a = Prefs.forReading('legacy');
    final key = '${Prefs.bookReadingStylePrefix}legacy';
    await shared.prefs.setString(key, '{"enabled":true,"pageCurl":true}');
    shared.autoScrollSpeed = 1.4;
    shared.awakeTime = 12;
    await shared.saveCustomCssSelection(
        const CustomCssSelection(index: 2, enabled: true));
    await shared.initPrefs();

    shared.autoScrollSpeed = 2.4;
    shared.awakeTime = 22;
    await shared.saveCustomCssSelection(
        const CustomCssSelection(index: 4, enabled: false));
    await shared.initPrefs();
    expect(a.autoScrollSpeed, 1.4);
    expect(a.awakeTime, 12);
    expect(a.pageCurl, isTrue);
    expect(shared.customCssSelection('legacy').index, 2);
    expect(shared.customCssSelection('legacy').enabled, isTrue);
    a.autoScrollSpeed = 1.8;
    await a.setUseBookReadingStyle(false);
    expect(a.autoScrollSpeed, 2.4);
    expect(shared.customCssSelection('legacy').index, 4);
    await a.setUseBookReadingStyle(true);
    expect(a.autoScrollSpeed, 1.8);
    expect(shared.customCssSelection('legacy').index, 2);
  });

  test('body classification is only requested by explicit import metadata work',
      () {
    Map<String, String> params(
            {bool importing = false, bool inspect = false}) =>
        Uri.parse(generateUrl('https://example.test/book.epub', '',
                fontName: 'serif',
                fontPath: '',
                importing: importing,
                inspectDocumentOnImport: inspect))
            .queryParameters;
    expect(
        params(inspect: true).containsKey('inspectDocumentOnImport'), isFalse);
    expect(params(importing: true)['inspectDocumentOnImport'], 'false');
    expect(params(importing: true, inspect: true)['inspectDocumentOnImport'],
        'true');
  });

  test('night palette is present on first load and saved palette is restored',
      () {
    final original = Prefs().readTheme;
    for (final night in [true, false]) {
      Prefs().readingNightMode = night;
      final uri = Uri.parse(generateUrl('https://example.test/book.epub', '',
          fontName: 'serif', fontPath: ''));
      final style = jsonDecode(uri.queryParameters['style']!);
      expect(style['readingNightMode'], night);
      expect(
          style['backgroundColor'],
          night
              ? '#1C1C1EFF'
              : '#${original.backgroundColor.substring(2)}${original.backgroundColor.substring(0, 2)}');
      if (night) {
        expect(style['fontColor'], '#D8D8D8FF');
        expect(style['backgroundImage'], 'none');
      }
      expect(Prefs().readTheme.toJson(), original.toJson());
    }
  });

  test('fresh reader URL uses the selected book profile, not another book',
      () async {
    const css = r'p::after { content: "${value}`\\中文"; }';
    await Prefs().saveCustomCssProfile(6, const CustomCssProfile(css: css));
    await Prefs().saveCustomCssSelection(
        const CustomCssSelection(index: 6, enabled: true),
        bookKey: 'A');
    final a = Uri.parse(generateUrl('https://example.test/book.epub', '',
        fontName: 'serif', fontPath: '', cssBookKey: 'A'));
    final b = Uri.parse(generateUrl('https://example.test/other.epub', '',
        fontName: 'serif', fontPath: '', cssBookKey: 'B'));
    expect(jsonDecode(a.queryParameters['style']!)['customCSS'], css);
    expect(jsonDecode(a.queryParameters['style']!)['customCSSEnabled'], isTrue);
    expect(
        jsonDecode(b.queryParameters['style']!)['customCSSEnabled'], isFalse);
    expect(jsonDecode(b.queryParameters['style']!)['customCSS'], isEmpty);
  });

  test('fresh book URL enables platform input before any style change', () {
    for (final tapOnly in [false, true]) {
      Prefs().tapOnlyPageTurn = tapOnly;
      final uri = Uri.parse(generateUrl('https://example.test/book.epub', '',
          fontName: 'serif', fontPath: ''));
      final style = jsonDecode(uri.queryParameters['style']!);
      expect(style['desktopPageInput'], AnxPlatform.isDesktop);
      expect(style['mobileTouchPaging'], AnxPlatform.isMobile);
      expect(style['mobileImageFit'], AnxPlatform.isMobile);
      expect(style['tapOnlyPageTurn'], tapOnly);
    }
  });

  test('scroll alignment preference is applied on first open', () {
    for (final enabled in [true, false]) {
      Prefs().scrollAutoAlign = enabled;
      final uri = Uri.parse(generateUrl('https://example.test/book.epub', '',
          fontName: 'serif', fontPath: ''));
      expect(jsonDecode(uri.queryParameters['style']!)['scrollAutoAlign'],
          enabled);
    }
  });

  test('page curl defaults off and follows the saved choice on first open', () {
    bool pageCurl() {
      final uri = Uri.parse(generateUrl('https://example.test/book.epub', '',
          fontName: 'serif', fontPath: ''));
      return jsonDecode(uri.queryParameters['style']!)['pageCurl'] as bool;
    }

    expect(pageCurl(), isFalse);
    for (final enabled in [true, false]) {
      Prefs().pageCurl = enabled;
      expect(pageCurl(), enabled);
    }
  });

  test('selection handles receive safe insets without changing text margins',
      () {
    final uri = Uri.parse(generateUrl('https://example.test/book.epub', '',
        fontName: 'serif',
        fontPath: '',
        selectionSafeInsets: {'left': 0, 'top': 62, 'right': 0, 'bottom': 34}));
    final style = jsonDecode(uri.queryParameters['style']!);
    expect(style['selectionSafeInsets'],
        {'left': 0, 'top': 62, 'right': 0, 'bottom': 34});
    expect(style['topMargin'], Prefs().bookStyle.topMargin);
    expect(style['bottomMargin'], Prefs().bookStyle.bottomMargin);
  });

  test('scroll page percentage is applied on first open', () {
    for (final percent in [80, 91, 100]) {
      Prefs().scrollPagePercent = percent;
      final uri = Uri.parse(generateUrl('https://example.test/book.epub', '',
          fontName: 'serif', fontPath: ''));
      expect(jsonDecode(uri.queryParameters['style']!)['scrollPagePercent'],
          percent);
    }
  });

  test('chapter scrolling choice is applied on first open', () {
    for (final enabled in [false, true]) {
      Prefs().continuousScroll = enabled;
      final uri = Uri.parse(generateUrl('https://example.test/book.epub', '',
          fontName: 'serif', fontPath: ''));
      expect(jsonDecode(uri.queryParameters['style']!)['continuousScroll'],
          enabled);
    }
  });

  test('simulated bold and its weight are supplied on first open', () async {
    for (final enabled in [false, true]) {
      await Prefs().saveBookStyleToPrefs(
          Prefs().bookStyle.copyWith(fontWeight: 640, simulateBold: enabled));
      final uri = Uri.parse(generateUrl('https://example.test/book.epub', '',
          fontName: 'body', fontPath: '/body.ttf'));
      final style = jsonDecode(uri.queryParameters['style']!);
      expect(style['simulateBold'], enabled);
      expect(style['fontWeight'], 640);
    }
  });

  test('long-press mode and app language are applied on first open', () async {
    for (final paragraph in [false, true]) {
      Prefs().longPressSelectParagraph = paragraph;
      await Prefs().saveLocaleToPrefs('zh-CN');
      final uri = Uri.parse(generateUrl('https://example.test/book.epub', '',
          fontName: 'serif', fontPath: ''));
      final style = jsonDecode(uri.queryParameters['style']!);
      expect(style['longPressSelectParagraph'], paragraph);
      expect(style['selectionLocale'], 'zh-CN');
    }
  });

  test('reader receives e-ink mode without changing the saved page style', () {
    final savedStyle = Prefs().pageTurnStyle;
    for (final eInk in [true, false]) {
      Prefs().eInkMode = eInk;
      for (final disable in [true, false]) {
        Prefs().eInkDisableAnimations = disable;
        final uri = Uri.parse(generateUrl('https://example.test/book.epub', '',
            fontName: 'serif', fontPath: ''));
        final style = jsonDecode(uri.queryParameters['style']!);
        expect(style['eInkMode'], eInk);
        expect(style['eInkDisableAnimations'], disable);
        expect(style['pageTurnStyle'], savedStyle.name);
        expect(Prefs().pageTurnStyle, savedStyle);
      }
    }
  });

  test('independent English face is included on first open and can follow body',
      () {
    Map<String, dynamic> style() =>
        jsonDecode(Uri.parse(generateUrl('https://example.test/book.epub', '',
                fontName: 'body', fontPath: '/body.ttf'))
            .queryParameters['style']!);
    expect(style()['englishFontName'], isNull);
    Prefs().englishFont =
        FontModel(label: 'Latin', name: 'latin', path: 'latin.ttf');
    expect(style()['englishFontName'], 'latin');
    expect(style()['englishFontPath'], contains('latin.ttf'));
    expect(style()['fontName'], 'body');
    Prefs().englishFont = null;
    expect(style()['englishFontName'], isNull);
  });
}
