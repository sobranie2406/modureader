import 'dart:convert';
import 'package:modu_reader/models/reading_info.dart';
import 'package:modu_reader/models/custom_css_profile.dart';
import 'package:flutter_colorpicker/flutter_colorpicker.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/widgets/common/app_scroll_behavior.dart';
import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/widgets/reading_page/more_settings/custom_css_editor.dart';
import 'package:modu_reader/widgets/reading_page/more_settings/more_settings.dart';
import 'package:modu_reader/widgets/reading_page/more_settings/other_settings.dart';
import 'package:modu_reader/widgets/reading_page/reader_popup.dart';
import 'package:modu_reader/service/ocr/document_text_style.dart';
import 'package:modu_reader/enums/text_alignment.dart';
import 'package:modu_reader/enums/reading_info.dart';
import 'package:modu_reader/enums/page_turning_type.dart';
import 'package:modu_reader/widgets/reading_page/more_settings/page_turning/types_and_icons.dart';
import 'package:modu_reader/widgets/reading_page/more_settings/style_settings.dart';
import 'package:modu_reader/widgets/reading_page/more_settings/reader_setting_availability.dart';
import 'package:modu_reader/widgets/reading_page/more_settings/reading_settings.dart';
import 'package:modu_reader/widgets/reading_page/reader_menu_group.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Prefs().initPrefs();
  });

  for (final readerMenu in [false, true]) {
    for (final section in ['reading', 'style', 'other']) {
      testWidgets('$section groups are reader-only: $readerMenu',
          (tester) async {
        await tester.pumpWidget(MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: L10n.localizationsDelegates,
          supportedLocales: L10n.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(
              child: switch (section) {
                'reading' => ReadingMoreSettings(readerMenu: readerMenu),
                'style' => StyleSettings(readerMenu: readerMenu),
                _ => OtherSettings(readerMenu: readerMenu),
              },
            ),
          ),
        ));
        await tester.pumpAndSettle();
        expect(find.byType(ReaderMenuGroup),
            readerMenu ? findsWidgets : findsNothing);
        if (!readerMenu && section != 'other') {
          expect(find.byType(Divider), findsWidgets);
        }
        if (section == 'reading') {
          expect(find.text('翻译模式'), readerMenu ? findsNothing : findsOneWidget);
          final lastReadingTimeTile = find.ancestor(
              of: find.text('显示最后阅读时间'), matching: find.byType(ListTile));
          final toggle = find.descendant(
              of: lastReadingTimeTile, matching: find.byType(Switch));
          expect(tester.widget<Switch>(toggle).value, isTrue);
          await tester.ensureVisible(toggle);
          await tester.tap(toggle);
          await tester.pumpAndSettle();
          expect(Prefs().showLastReadingTime, isFalse);
          expect(tester.widget<Switch>(toggle).value, isFalse);
        }
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('writing direction preserves automatic and explicit columns',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      localizationsDelegates: L10n.localizationsDelegates,
      supportedLocales: L10n.supportedLocales,
      home: const Scaffold(
          body: SingleChildScrollView(child: ReadingMoreSettings())),
    ));
    await tester.pumpAndSettle();

    Future<void> select(String label) async {
      final segment = find.text(label);
      await tester.ensureVisible(segment);
      await tester.tap(segment);
      await tester.pumpAndSettle();
    }

    for (final count in [0, 2, 1]) {
      if (count != 0) await select(count == 2 ? '双列' : '单列');
      expect(Prefs().bookStyle.maxColumnCount, count);
      await select('竖排');
      expect(Prefs().bookStyle.maxColumnCount, count);
      await select('横排');
      expect(Prefs().bookStyle.maxColumnCount, count);
    }
  });

  testWidgets('blank paragraphs can be ignored in every writing direction',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      localizationsDelegates: L10n.localizationsDelegates,
      supportedLocales: L10n.supportedLocales,
      home: const Scaffold(
          body: SingleChildScrollView(child: ReadingMoreSettings())),
    ));
    await tester.pumpAndSettle();
    final frame = find.widgetWithText(SwitchListTile, '竖排红色边框');
    final blanks = find.widgetWithText(SwitchListTile, '忽略空白段落');
    expect(frame, findsNothing);
    expect(tester.widget<SwitchListTile>(blanks).value, isFalse);

    Future<void> select(String direction) async {
      final segment = find.text(direction);
      await tester.ensureVisible(segment);
      await tester.tap(segment);
      await tester.pumpAndSettle();
    }

    await select('横排');
    expect(frame, findsNothing);
    await tester.ensureVisible(blanks);
    await tester.tap(find.descendant(of: blanks, matching: find.byType(Switch)));
    await tester.pumpAndSettle();
    expect(Prefs().ignoreBlankParagraphs, isTrue);
    await select('竖排');
    expect(frame, findsOneWidget);
    expect(tester.widget<SwitchListTile>(blanks).value, isTrue);
  });

  testWidgets(
      'custom tap grid preserves saved regions and edits only the tapped cell',
      (tester) async {
    final prefs = Prefs();
    const saved = '2,3,1,0,4,2,1,0,3';
    await prefs.prefs.setString('customPageTurnConfig', saved);
    prefs.pageTurnMode = 'custom';
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      localizationsDelegates: L10n.localizationsDelegates,
      supportedLocales: L10n.supportedLocales,
      home: const Scaffold(body: SingleChildScrollView(child: OtherSettings())),
    ));
    await tester.pumpAndSettle();

    final cells = find.byType(PopupMenuButton<PageTurningType>);
    const icons = [
      Icons.block,
      Icons.arrow_forward,
      Icons.arrow_back,
      Icons.menu,
      Icons.menu_book_outlined
    ];
    final expected = saved.split(',').map(int.parse).toList();
    expect(cells, findsNWidgets(9));
    for (var i = 0; i < 9; i++) {
      final cell = cells.at(i);
      await tester.ensureVisible(cell);
      expect(
          find.descendant(of: cell, matching: find.byIcon(icons[expected[i]])),
          findsOneWidget);
      await tester.tapAt(tester.getTopLeft(cell) + const Offset(5, 5));
      await tester.pumpAndSettle();
      final items = find.byType(PopupMenuItem<PageTurningType>);
      expect(items, findsNWidgets(5));
      final selected =
          find.ancestor(of: find.byIcon(Icons.check), matching: items);
      expect(
          tester.widget<PopupMenuItem<PageTurningType>>(selected).value?.index,
          expected[i]);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(prefs.prefs.getString('customPageTurnConfig'), saved);
    }

    await tester.tap(cells.last);
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(
        of: find.byType(PopupMenuItem<PageTurningType>),
        matching: find.text('打开目录')));
    await tester.pumpAndSettle();
    expected[8] = PageTurningType.contents.index;
    expect(
        find.descendant(
            of: cells.last, matching: find.byIcon(Icons.menu_book_outlined)),
        findsOneWidget);
    await prefs.initPrefs();
    expect(prefs.customPageTurnConfig, expected);
    expect(List.generate(9, (i) => readerTapAction(i).index), expected);
  });

  testWidgets('footer can select whole-book page numbers for a single book',
      (tester) async {
    final prefs = Prefs.forReading('independent');
    await prefs.setUseBookReadingStyle(true);
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      localizationsDelegates: L10n.localizationsDelegates,
      supportedLocales: L10n.supportedLocales,
      home: const Scaffold(
          body: SingleChildScrollView(
              child: ReadingMoreSettings(
                  bookKey: 'independent', readerMenu: true))),
    ));
    await tester.pumpAndSettle();

    final footerRight = find.byType(DropdownButton<ReadingInfoEnum>).last;
    await tester.ensureVisible(footerRight);
    await tester.tap(footerRight);
    await tester.pumpAndSettle();
    await tester.tap(find.text('全书页码').last);
    await tester.pumpAndSettle();

    expect(prefs.readingInfo.footer.right, ReadingInfoEnum.bookPageProgress);
    expect(Prefs().readingInfo.footer.right, ReadingInfoEnum.bookProgress);
    expect(
        tester.widget<DropdownButton<ReadingInfoEnum>>(footerRight).value,
        ReadingInfoEnum.bookPageProgress);
  });

  testWidgets('resetting a book CSS selection copies the current default',
      (tester) async {
    final shared = Prefs();
    final prefs = Prefs.forReading('independent');
    await prefs.setUseBookReadingStyle(true);
    await shared.saveCustomCssSelection(
        const CustomCssSelection(index: 1, enabled: true));
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      localizationsDelegates: L10n.localizationsDelegates,
      supportedLocales: L10n.supportedLocales,
      home: const Scaffold(
          body: CustomCSSEditor(bookKey: 'independent')),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('恢复为默认模板'));
    await tester.pumpAndSettle();
    await shared.saveCustomCssSelection(
        const CustomCssSelection(index: 2, enabled: false));
    expect(shared.customCssSelection('independent').index, 1);
    expect(shared.customCssSelection('independent').enabled, isTrue);
  });

  for (final menu in [false, true]) {
    testWidgets('header/footer typography controls are independent: menu=$menu',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: L10n.localizationsDelegates,
        supportedLocales: L10n.supportedLocales,
        home: Scaffold(
            body: SingleChildScrollView(
                child: ReadingMoreSettings(readerMenu: menu))),
      ));
      await tester.pumpAndSettle();
      final fontTile = find.ancestor(
          of: find.text('字体').first, matching: find.byType(ListTile));
      await tester.ensureVisible(fontTile);
      await tester.tap(fontTile);
      await tester.pumpAndSettle();
      await tester.tap(find.text('系统字体').last);
      await tester.pumpAndSettle();
      expect(Prefs().readingInfo.header.font, 'system');
      expect(Prefs().readingInfo.footer.font, '');
      final colorTile = find.byKey(const ValueKey('reading-info-color-页眉设置'));
      await tester.ensureVisible(colorTile);
      await tester.tap(colorTile);
      await tester.pumpAndSettle();
      tester
          .widget<ColorPicker>(find.byType(ColorPicker))
          .onColorChanged(const Color(0xff123456));
      await tester.tap(find
          .text(L10n.of(tester.element(find.byType(ColorPicker))).commonOk)
          .last);
      await tester.pumpAndSettle();
      expect(Prefs().readingInfo.header.color, '#123456');
      expect(Prefs().readingInfo.footer.color, '');
      final opacityRow = find
          .ancestor(of: find.text('不透明度 (%)').last, matching: find.byType(Row))
          .first;
      tester
          .widget<Slider>(
              find.descendant(of: opacityRow, matching: find.byType(Slider)))
          .onChanged!(80);
      await tester.pumpAndSettle();
      expect(Prefs().readingInfo.footer.opacity, .8);
      expect(Prefs().readingInfo.header.opacity, isNull);
      final saved = ReadingInfoModel.fromJson(
          jsonDecode(jsonEncode(Prefs().readingInfo)));
      expect(saved, Prefs().readingInfo);
      final marginRow =
          find.ancestor(of: find.text('上边距'), matching: find.byType(Row)).first;
      tester
          .widget<Slider>(
              find.descendant(of: marginRow, matching: find.byType(Slider)))
          .onChanged!(24);
      await tester.pumpAndSettle();
      final reset = find.byKey(const ValueKey('reading-info-reset-页眉设置'));
      await tester.ensureVisible(reset);
      await tester.tap(reset);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('cancel-color-reset')));
      await tester.pumpAndSettle();
      expect(Prefs().readingInfo.header.color, '#123456');
      await tester.tap(reset);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('confirm-color-reset')));
      await tester.pumpAndSettle();
      expect(Prefs().readingInfo.header.font, '');
      expect(Prefs().readingInfo.header.color, '');
      expect(Prefs().readingInfo.header.opacity, isNull);
      expect(Prefs().readingInfo.header.fontSize, 10);
      expect(Prefs().readingInfo.header.verticalMargin, 24);
      expect(Prefs().readingInfo.footer, saved.footer);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('header and footer margins name their actual edges',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      localizationsDelegates: L10n.localizationsDelegates,
      supportedLocales: L10n.supportedLocales,
      home: const Scaffold(
          body: ReaderMoreSettings(settings: ReadingSettings.theme)),
    ));
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<ReadingMoreSettings>(find.byType(ReadingMoreSettings))
            .readerMenu,
        isTrue);
    expect(find.text('上边距'), findsOneWidget);
    expect(find.text('下边距'), findsOneWidget);
    expect(find.text('边距'), findsNothing);
    for (final label in ['上边距', '下边距']) {
      final row =
          find.ancestor(of: find.text(label), matching: find.byType(Row)).first;
      tester
          .widget<Slider>(
              find.descendant(of: row, matching: find.byType(Slider)))
          .onChanged!(label == '上边距' ? 24 : 36);
      await tester.pumpAndSettle();
    }
    expect(Prefs().readingInfo.header.verticalMargin, 24);
    expect(Prefs().readingInfo.footer.verticalMargin, 36);
    expect(tester.takeException(), isNull);
  });

  for (final size in [const Size(390, 844), const Size(1440, 900)]) {
    testWidgets(
        'OCR gear enables CSS while retaining unsupported-control guards at $size',
        (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final saved = <DocumentTextStyle>[];
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: L10n.localizationsDelegates,
        supportedLocales: L10n.supportedLocales,
        home: Scaffold(
            body: ReaderMoreSettings(
          settings: ReadingSettings.style,
          documentStyle: const DocumentTextStyle(),
          saveDocumentStyle: (s) async => saved.add(s),
        )),
      ));
      await tester.pumpAndSettle();
      final useBookStyles = Prefs().useBookStyles;
      await tester.tap(find.byType(SwitchListTile), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(Prefs().useBookStyles, useBookStyles);
      final sliders = find.descendant(
          of: find.byType(StyleSettings), matching: find.byType(Slider));
      tester.widget<Slider>(sliders.at(1)).onChanged!(20);
      await tester.pump();
      tester.widget<Slider>(sliders.at(1)).onChangeEnd!(20);
      await tester.pumpAndSettle();
      expect(saved.last.margin, size.width * .2);
      final dropdown = find.byType(DropdownMenu<TextAlignmentEnum>);
      tester
          .widget<DropdownMenu<TextAlignmentEnum>>(dropdown)
          .onSelected!(TextAlignmentEnum.center);
      await tester.pumpAndSettle();
      expect(saved.last.alignment, TextAlign.center);
      expect(saved.last.margin, size.width * .2);
      await tester.tap(find.text('CSS'));
      await tester.pumpAndSettle();
      expect(find.byType(CustomCSSEditor), findsOneWidget);
      expect(
          find.ancestor(
              of: find.byType(CustomCSSEditor),
              matching: find.byType(ReaderSettingAvailability)),
          findsNothing);
      expect(find.byKey(const ValueKey('apply-css-13')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
      'OCR gear recovers from failed save without changing ebook settings',
      (tester) async {
    var attempts = 0;
    DocumentTextStyle? saved;
    final before = Prefs().bookStyle.toMap();
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 900);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      localizationsDelegates: L10n.localizationsDelegates,
      supportedLocales: L10n.supportedLocales,
      home: Scaffold(
          body: ReaderMoreSettings(
        settings: ReadingSettings.style,
        documentStyle: const DocumentTextStyle(),
        saveDocumentStyle: (s) async {
          if (++attempts == 1) throw StateError('save failed');
          saved = s;
        },
      )),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Tab).at(1));
    await tester.pumpAndSettle();
    final sliders = find.descendant(
        of: find.byType(StyleSettings), matching: find.byType(Slider));
    for (var i = 0; i < 2; i++) {
      tester.widget<Slider>(sliders.at(2)).onChanged!(80);
      await tester.pump();
      tester.widget<Slider>(sliders.at(2)).onChangeEnd!(80);
      await tester.pumpAndSettle();
      expect(tester.widget<Slider>(sliders.at(2)).value, i == 0 ? 16 : 80);
    }
    expect(saved!.padding.top, 80);
    expect(saved!.padding.bottom, 16);
    expect(Prefs().bookStyle.toMap(), before);
    expect(tester.takeException(), isNull);
  });

  for (final size in [
    const Size(390, 844),
    const Size(1200, 900),
    const Size(844, 390)
  ]) {
    testWidgets(
        'reader settings match query and CSS remains accessible at $size',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(MaterialApp(
        scrollBehavior: const AppScrollBehavior(),
        locale: const Locale('zh'),
        localizationsDelegates: L10n.localizationsDelegates,
        supportedLocales: L10n.supportedLocales,
        home: Scaffold(
            body: Builder(
                builder: (context) => Column(children: [
                      TextButton(
                          onPressed: () => showReaderPopup(context,
                              builder: (_) => const Text('query body')),
                          child: const Text('query')),
                      TextButton(
                          onPressed: () => showReaderPopup(context,
                              enableDrag: false,
                              builder: (_) => const ReaderMoreSettings(
                                  settings: ReadingSettings.style)),
                          child: const Text('settings')),
                    ]))),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('query'));
      await tester.pumpAndSettle();
      final querySize =
          tester.getSize(find.byKey(const ValueKey('reader-popup-body')));
      Navigator.of(tester.element(find.text('query body'))).pop();
      await tester.pumpAndSettle();
      await tester.tap(find.text('settings'));
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byKey(const ValueKey('reader-popup-body'))),
          querySize);
      expect(find.byType(CustomCSSEditor), findsNothing);
      expect(tester.widgetList<Tab>(find.byType(Tab)).map((t) => t.text),
          ['阅读', '样式', 'CSS', '其他']);
      await tester.tap(find.text('CSS'));
      await tester.pumpAndSettle();
      expect(find.byType(CustomCSSEditor), findsOneWidget);
      expect(find.byKey(const ValueKey('apply-css-8')), findsOneWidget);
      await tester.tap(find.text('其他'));
      await tester.pumpAndSettle();
      expect(find.byType(OtherSettings), findsOneWidget);
      expect(find.text('划词工具栏'), findsNothing);
      expect(find.text('自动总结前文内容'), findsNothing);
      expect(find.text('键盘快捷键翻页'), findsNothing);
      expect(find.text('自定义按键'), findsNothing);
      await tester.tap(find.byType(CloseButton));
      await tester.pumpAndSettle();
      expect(find.byType(ReaderMoreSettings), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
