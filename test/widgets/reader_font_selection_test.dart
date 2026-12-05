import 'dart:io';
import 'package:flutter/services.dart';
import 'package:modu_reader/service/ocr/document_text_style.dart';
import 'package:modu_reader/widgets/settings/desktop_font_picker.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/main.dart';
import 'package:modu_reader/models/font_model.dart';
import 'package:modu_reader/widgets/reading_page/more_settings/continuous_scroll_tile.dart';
import 'package:modu_reader/widgets/reading_page/more_settings/scroll_page_percent_tile.dart';
import 'package:modu_reader/page/book_player/epub_player.dart';
import 'package:modu_reader/utils/get_path/get_base_path.dart';
import 'package:modu_reader/widgets/reading_page/style_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late Directory temporary;
  late String oldPath;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Prefs().initPrefs();
    oldPath = documentPath;
    temporary = await Directory.systemTemp.createTemp('modu-font-menu-');
    documentPath = temporary.path;
    await getFontDir().create();
  });
  tearDown(() async {
    documentPath = oldPath;
    await temporary.delete(recursive: true);
  });
  Future<void> show(WidgetTester tester,
      {double scale = 1, String? bookKey}) async {
    await tester.pumpWidget(MaterialApp(
      navigatorKey: navigatorKey,
      locale: const Locale('en'),
      localizationsDelegates: L10n.localizationsDelegates,
      supportedLocales: L10n.supportedLocales,
      builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!),
      home: Scaffold(
          body: SizedBox(
              height: 420,
              child: StyleWidget(
                themes: const [],
                bookKey: bookKey,
                epubPlayerKey: GlobalKey<EpubPlayerState>(),
                setCurrentPage: (_) {},
                hideAppBarAndBottomBar: (_) {},
              ))),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets(
      'installed fonts are searchable, persist by family, and need no imported files',
      (tester) async {
    const channel = MethodChannel('com.modu.reader/desktop_fonts');
    final messenger = tester.binding.defaultBinaryMessenger;
    var lists = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'listFamilies');
      lists++;
      return ['Example Serif', 'Example Mono', 'Example Serif'];
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await show(tester);
    expect(lists, 0);
    Future<void> open(Finder button) async {
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
    }

    final buttons = find.byType(DesktopFontButton);
    await open(buttons.first);
    await tester.enterText(
        find.descendant(
            of: find.byType(AlertDialog), matching: find.byType(TextField)),
        'sErIf');
    await tester.pump();
    expect(find.text('Example Mono'), findsNothing);
    await tester.tap(find.text('Example Serif'));
    await tester.pumpAndSettle();
    expect(Prefs().font.path, 'device:Example Serif');
    expect(Prefs().englishFont, isNull);
    await open(buttons.last);
    await tester.tap(find.text('Example Mono'));
    await tester.pumpAndSettle();
    expect(Prefs().englishFont?.path, 'device:Example Mono');
    expect(Prefs().font.path, 'device:Example Serif');
    expect(lists, 2);
    final reflow = DocumentTextStyle.fromJson({'font': Prefs().font.path});
    await reflow.loadFont();
    expect(reflow.textStyle.fontFamily, 'Example Serif');
    expect(getFontDir().listSync(), isEmpty);
  });

  testWidgets('English selection changes only English and can return to body',
      (tester) async {
    await show(tester);
    final body = Prefs().font.toJson();
    var menu = tester.widget<DropdownMenu<FontModel>>(
        find.byKey(const ValueKey('english-font-follow')));
    menu.onSelected!(
        FontModel(label: 'System', name: 'system', path: 'system'));
    await tester.pumpAndSettle();
    expect(Prefs().englishFont!.name, 'system');
    expect(Prefs().font.toJson(), body);
    menu = tester.widget<DropdownMenu<FontModel>>(
        find.byKey(const ValueKey('english-font-system')));
    menu.onSelected!(menu.dropdownMenuEntries.first.value);
    await tester.pumpAndSettle();
    expect(Prefs().englishFont, isNull);
    expect(Prefs().font.toJson(), body);
    expect(tester.takeException(), isNull);
  });

  testWidgets('English can follow publisher fonts in a book-specific style',
      (tester) async {
    final prefs = Prefs.forReading('publisher');
    Prefs().font = FontModel(label: 'System', name: 'system', path: 'system');
    Prefs().useBookStyles = true;
    await prefs.setUseBookReadingStyle(true);
    await show(tester, bookKey: 'publisher');

    final menu = tester.widget<DropdownMenu<FontModel>>(
        find.byKey(const ValueKey('english-font-follow')));
    final bookFont = menu.dropdownMenuEntries
        .singleWhere((entry) => entry.value.name == 'book');
    menu.onSelected!(bookFont.value);
    await tester.pumpAndSettle();
    expect(prefs.englishFont?.path, 'book');
    expect(prefs.font.path, 'system');
    expect(Prefs().englishFont, isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await Prefs().initPrefs();
    await show(tester, bookKey: 'publisher');
    final reopened = tester.widget<DropdownMenu<FontModel>>(
        find.byKey(const ValueKey('english-font-book')));
    expect(reopened.initialSelection?.name, 'book');
  });
  testWidgets(
      'font controls remain reachable on narrow screens with large text',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await show(tester, scale: 1.5);
    await tester
        .ensureVisible(find.byKey(const ValueKey('english-font-follow')));
    expect(tester.takeException(), isNull);
  });

  for (final mode in PageTurn.values) {
    testWidgets('$mode keeps font and scroll controls separated',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      Prefs().pageTurnStyle = mode;
      await show(tester, scale: 1.5);
      final pageTurn = find.byKey(const ValueKey('reader-page-turn'));
      final pageCurl = find.byKey(const ValueKey('reader-page-curl'));
      expect(pageCurl, mode == PageTurn.slide ? findsOneWidget : findsNothing);
      final fonts = find.byType(DropdownMenu<FontModel>);
      final body = fonts.first;
      final english = fonts.last;
      expect(tester.getTopLeft(body).dy - tester.getBottomLeft(pageTurn).dy,
          greaterThanOrEqualTo(20));
      if (mode == PageTurn.scroll) {
        expect(
            tester.getTopLeft(find.byType(ContinuousScrollTile)).dy -
                tester.getBottomLeft(body).dy,
            greaterThanOrEqualTo(16));
        expect(
            tester.getTopLeft(english).dy -
                tester.getBottomLeft(find.byType(ScrollPagePercentTile)).dy,
            greaterThanOrEqualTo(20));
      } else {
        expect(find.byType(ContinuousScrollTile), findsNothing);
        expect(tester.getTopLeft(english).dy - tester.getBottomLeft(body).dy,
            greaterThanOrEqualTo(20));
      }
      await tester.ensureVisible(english);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('page curl can be turned on and off without changing page style',
      (tester) async {
    await show(tester);
    final tile = find.byKey(const ValueKey('reader-page-curl'));
    await tester.ensureVisible(tile);
    expect(tester.widget<SwitchListTile>(tile).value, isFalse);
    for (final enabled in [true, false]) {
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(Prefs().pageCurl, enabled);
      expect(Prefs().pageTurnStyle, PageTurn.slide);
      expect(tester.widget<SwitchListTile>(tile).value, enabled);
    }
  });
}
