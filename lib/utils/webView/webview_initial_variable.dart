import 'dart:convert';

import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/models/book_style.dart';
import 'package:modu_reader/models/read_theme.dart';
import 'package:modu_reader/service/book_player/reading_appearance.dart';
import 'package:modu_reader/utils/js/convert_dart_color_to_js.dart';
import 'package:modu_reader/utils/platform_utils.dart';
import 'package:modu_reader/widgets/reading_page/more_settings/page_turning/types_and_icons.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

Future<void> webviewInitialVariable(
  InAppWebViewController controller,
  String url,
  String cfi, {
  BookStyle? bookStyle,
  int? textIndent,
  String? textColor,
  String? fontName,
  String? fontPath,
  String? backgroundColor,
  bool? importing,
}) async {
  ReadTheme readTheme = readingThemeForDisplay(Prefs());
  bookStyle ??= Prefs().bookStyle;
  textColor ??= readTheme.textColor;
  fontName ??= Prefs().font.name;
  fontPath ??= Prefs().font.path;
  backgroundColor ??= readTheme.backgroundColor;
  importing ??= false;

  textColor = convertDartColorToJs(textColor);
  backgroundColor = convertDartColorToJs(backgroundColor);

  String replaceSingleQuote(String value) {
    return value.replaceAll("'", "\\'");
  }

  final script = '''
      const importing = $importing
      const url = '${replaceSingleQuote(url)}'
      let initialCfi = '${replaceSingleQuote(cfi)}'
      let style = {
          desktopPageInput: ${AnxPlatform.isDesktop},
          desktopZoomModifier: '${AnxPlatform.isMacOS ? 'meta' : 'ctrl'}',
          keyboardShortcutTurnPage: ${Prefs().keyboardShortcutTurnPage},
          readerShortcuts: ${jsonEncode(readerPageShortcuts())},
          verticalReaderShortcuts: ${jsonEncode(AnxPlatform.isDesktop ? readerPageShortcuts(vertical: true) : null)},
          mobileTouchPaging: ${AnxPlatform.isMobile},
          mobileImageFit: ${AnxPlatform.isMobile},
          readerPlatform: ${jsonEncode(AnxPlatform.type.name)},
          tapOnlyPageTurn: ${Prefs().tapOnlyPageTurn},
          longPressSelectParagraph: ${Prefs().longPressSelectParagraph},
          selectionLocale: ${jsonEncode(Prefs().effectiveLocale.toLanguageTag())},
          eInkMode: ${Prefs().eInkMode},
          eInkDisableAnimations: ${Prefs().eInkDisableAnimations},
          fontSize: ${bookStyle.fontSize},
          fontName: ${jsonEncode(fontName)},
          fontPath: ${jsonEncode(fontPath)},
          englishFontName: ${jsonEncode(Prefs().englishFont?.name)},
          englishFontPath: ${jsonEncode(Prefs().englishFont?.path)},
          fontWeight: ${bookStyle.fontWeight},
          letterSpacing: ${bookStyle.letterSpacing},
          spacing: ${bookStyle.lineHeight},
          paragraphSpacing: ${bookStyle.paragraphSpacing},
          textIndent: ${bookStyle.indent},
          fontColor: '#$textColor',
          backgroundColor: '#$backgroundColor',
          topMargin: ${bookStyle.topMargin},
          bottomMargin: ${bookStyle.bottomMargin},
          sideMargin: ${bookStyle.sideMargin},
          justify: true,
          hyphenate: true,
          pageTurnStyle: '${Prefs().pageTurnStyle.name}',
          pageCurl: ${Prefs().pageCurl},
          maxColumnCount: ${bookStyle.maxColumnCount},
          headingSpacing: ${bookStyle.headingSpacing},
          bgimgAlignment: '${Prefs().bgimg.alignment.name}',
      }
      let readingRules = {
        convertChineseMode: '${Prefs().readingRules.convertChineseMode.name}',
        bionicReadingMode: ${Prefs().readingRules.bionicReading},
      }

      window.loadBook()
  ''';

  await controller.evaluateJavascript(source: script);
}
