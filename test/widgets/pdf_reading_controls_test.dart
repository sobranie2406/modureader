import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/models/pdf_page_theme.dart';
import 'package:modu_reader/models/theme_preset.dart';
import 'package:flutter_colorpicker/flutter_colorpicker.dart';
import 'dart:async';
import 'package:modu_reader/service/book_player/pdf_reading_state_store.dart';
import 'package:modu_reader/widgets/reading_page/more_settings/page_turning/types_and_icons.dart';
import 'package:modu_reader/enums/page_turning_type.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/widgets/reading_page/reader_menu_group.dart';
import 'package:modu_reader/models/pdf_reading_view.dart';
import 'package:modu_reader/models/document_display_options.dart';
import 'package:modu_reader/widgets/reading_page/pdf_reading_controls.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Prefs().initPrefs();
  });

  test(
      'document display options round trip, defaults and mutually exclusive gestures',
      () {
    expect(
        PdfReadingView.fromJson({'zoom': 1, 'fit': 'screen', 'rotation': 0})
            .display
            .autoSeconds,
        0);
    const display = DocumentDisplayOptions(
        border: true, autoSeconds: 30, swipe: 'vertical', swipeMenu: true);
    final view = PdfReadingView.fromJson(
        const PdfReadingView(display: display).toJson());
    expect(view.display.border, isTrue);
    expect(view.display.swipeMenu, isFalse);
    for (final bad in [1, -1, 601, double.nan]) {
      expect(() => DocumentDisplayOptions.fromJson({'autoSeconds': bad}),
          throwsFormatException);
    }
    expect(() => DocumentDisplayOptions.fromJson({'border': 'yes'}),
        throwsFormatException);
  });
  test('manga reverses only page actions without double swapping', () {
    final prefs = Prefs();
    prefs.pageTurningType = 0;
    expect(readerTapAction(3), PageTurningType.prev);
    expect(readerTapAction(3, reverse: true), PageTurningType.next);
    expect(readerTapAction(4, reverse: true), PageTurningType.menu);
    expect(readerTapAction(5, reverse: true), PageTurningType.prev);
    prefs.swapPageTurnArea = true;
    expect(readerTapAction(3, reverse: true), PageTurningType.next);
    prefs.keyboardShortcutTurnPage = true;
    expect(readerTapAction(5, reverse: true), PageTurningType.none);
  });

  testWidgets('PDF and scanned EPUB save single-page direction independently',
      (tester) async {
    final store = PdfReadingStateStore(Prefs().prefs);
    for (final pdf in [true, false]) {
      final book = pdf ? 'comic.pdf' : 'comic.epub';
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: SingleChildScrollView(
                  child: PdfReadingControls(
        key: ValueKey(book),
        isPdf: pdf,
        initial: store.readView(book),
        save: (v) => store.saveView(book, v, enabled: true),
      )))));
      Future<void> tap(String label) async {
        final item = find.text(label).last;
        await tester.ensureVisible(item);
        await tester.pumpAndSettle();
        await tester.tap(item);
        await tester.pumpAndSettle();
      }

      expect(store.readView(book).display.swipe, 'horizontal');
      await tap('Page turning and options');
      await tap('Right to left (manga)');
      expect(store.readView(book).display.swipe, 'reverse');
      await tap('Continuous scroll');
      expect(find.text('Reading direction'), findsNothing);
      await tap('Single page');
      expect(store.readView(book).display.swipe, 'reverse');
      if (!pdf) await tap('Left to right');
    }
    expect(store.readView('comic.pdf').display.swipe, 'reverse');
    expect(store.readView('comic.epub').display.swipe, 'horizontal');
  });

  testWidgets('PDF theme presets, custom colors, inversion and fit reset',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final saved = <PdfReadingView>[];
    final night = Prefs().readingNightMode;
    await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: L10n.localizationsDelegates,
        supportedLocales: L10n.supportedLocales,
        home: Scaffold(
            body: SingleChildScrollView(
                child: PdfReadingControls(
                    isPdf: true,
                    initial: const PdfReadingView(zoom: 2, mode: 'scroll'),
                    save: (v) async => saved.add(v))))));
    await tester.pumpAndSettle();
    Future<void> tap(String label) async {
      final item = find.text(label).last;
      await tester.ensureVisible(item);
      await tester.pumpAndSettle();
      await tester.tapAt(tester.getCenter(item));
      await tester.pumpAndSettle();
    }

    await tap('阅读主题');
    for (final name in ['原色', '浅灰', '纯黑', '自定义']) {
      await tap(name);
    }
    expect(saved.map((v) => v.theme.preset), [
      PdfThemePreset.original,
      PdfThemePreset.gray,
      PdfThemePreset.black,
      PdfThemePreset.custom
    ]);
    for (final pair in {'纸张颜色': 0xfef4de, '文字颜色': 0x333333}.entries) {
      await tap(pair.key);
      final picker = tester.widget<ColorPicker>(find.byType(ColorPicker));
      expect(picker.enableAlpha, isFalse);
      picker.onColorChanged(Color(0xff000000 | pair.value));
      await tap(L10n.of(tester.element(find.byType(ColorPicker))).commonOk);
    }
    expect(saved.last.theme.paper, 0xfef4de);
    expect(saved.last.theme.ink, 0x333333);
    final prefs = Prefs();
    final ink = builtInThemePresetById('ink')!;
    await prefs.savePresetCanvasOverride(
        ink,
        Brightness.dark,
        ink.canvasFor(Brightness.dark).copyWith(
            background: const Color(0xff231917),
            text: const Color(0xffeeddcc)));
    await prefs.saveCustomThemePreset(const ThemePreset(
        id: 'test-purple',
        name: '我的淡紫',
        nameEn: 'Own violet',
        colorValue: 0xff774488));
    final active = prefs.themePresetId;
    final global = prefs.readTheme.toJson();
    await tap('跟随阅读配色');
    expect(saved.last.theme.preset, PdfThemePreset.reader);
    expect(find.byType(SimpleDialog), findsNothing);
    for (final preset in builtInThemePresets) {
      expect(find.text(preset.name), findsOneWidget);
    }
    await tap('水墨书香');
    expect(saved.last.theme.palette?.dark, isFalse);
    await tap('清新护眼');
    expect(saved.last.theme.palette?.id, 'green');
    expect(saved.last.theme.paper, 0xe2f4e5);
    final beforeVariant = saved.length;
    await tap('深色');
    expect(saved.length, beforeVariant);
    expect(find.byIcon(Icons.check_rounded), findsNothing);
    await tap('水墨书香');
    expect(saved.last.theme.preset, PdfThemePreset.modu);
    expect(saved.last.theme.palette,
        (id: 'ink', dark: true, paper: 0x231917, ink: 0xeeddcc));
    expect(find.text('水墨书香 · 深色'), findsOneWidget);
    expect(find.byIcon(Icons.check_rounded), findsOneWidget);
    await tap('浅色');
    expect(find.byIcon(Icons.check_rounded), findsNothing);
    await tap('我的淡紫');
    expect(saved.last.theme.palette?.id, 'test-purple');
    expect(find.textContaining('Episteme'), findsNothing);
    for (final name in [
      '纯色',
      '纸张配色',
      '米黄',
      '护眼绿',
      '深灰',
      '亮白',
      '暗夜',
      '暖黄',
      '岩灰',
      'OLED',
      '自然白',
      '细木纹',
      '浅木色',
      '灰染',
      '织物',
      '复古'
    ]) {
      expect(find.text(name), findsNothing);
    }
    expect(prefs.themePresetId, active);
    expect(prefs.readTheme.toJson(), global);
    await tap('反色');
    expect(saved.last.theme.palette, isNull);
    await tap('反转亮度（sRGB 线性）');
    await tap('保留彩色插图');
    expect(saved.last.theme.preset, PdfThemePreset.reverse);
    expect(saved.last.theme.inversion, PdfInversion.luma);
    expect(saved.last.theme.preserveImages, isTrue);
    expect(saved.last.zoom, 2);
    expect(saved.last.theme.comicMode, isFalse);
    await tap('漫画模式');
    expect(saved.last.theme.comicMode, isTrue);
    expect(find.text('反色'), findsNothing);
    expect(find.text('保留彩色插图'), findsNothing);
    await tap('跟随阅读配色');
    expect(saved.last.theme.preset, PdfThemePreset.reader);
    expect(saved.last.theme.comicMode, isTrue);
    await tap('漫画模式');
    expect(saved.last.theme.comicMode, isFalse);
    expect(saved.last.theme.preserveImages, isTrue);
    expect(find.text('保留彩色插图'), findsOneWidget);
    await tap('旋转');
    await tap('恢复适屏');
    expect(saved.last.zoom, 1);
    expect(saved.last.mode, 'scroll');
    expect(saved.last.theme.inversion, PdfInversion.luma);
    expect(saved.last.theme.customPaper, 0xfef4de);
    expect(Prefs().readingNightMode, night);
    expect(tester.takeException(), isNull);
  });

  testWidgets('existing PDF colors remain readable until the user changes them',
      (tester) async {
    final saved = <PdfReadingView>[];
    final legacy = PdfPageTheme.fromJson({
      'preset': 'episteme',
      'paletteId': 'Fabric',
      'paper': 0x262626,
      'ink': 0xe8e2d8,
      'preserveImages': true,
    });
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
                child: PdfReadingControls(
                    isPdf: true,
                    initial: PdfReadingView(theme: legacy),
                    save: (v) async => saved.add(v))))));
    await tester.tap(find.text('Reading theme'));
    await tester.pumpAndSettle();
    expect(find.text('Fabric'), findsOneWidget);
    expect(find.textContaining('Episteme'), findsNothing);
    expect(saved, isEmpty);
    await tester.ensureVisible(find.text('Fresh green'));
    await tester.tap(find.text('Fresh green'));
    await tester.pumpAndSettle();
    expect(saved.single.theme.palette?.id, 'green');
    expect(saved.single.theme.preserveImages, isTrue);
    expect(find.text('Fabric'), findsNothing);
  });

  testWidgets('PDF theme fits a narrow screen with enlarged text',
      (tester) async {
    tester.view.physicalSize = const Size(320, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: MediaQuery(
                data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
                child: SingleChildScrollView(
                    child: PdfReadingControls(
                        initial: const PdfReadingView(),
                        isPdf: true,
                        save: (_) async {}))))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reading theme'));
    await tester.pumpAndSettle();
    expect(find.text('Invert luma (symmetric)'), findsOneWidget);
    expect(find.text('Modu themes'), findsOneWidget);
    expect(find.byType(SimpleDialog), findsNothing);
    expect(find.text('Fresh green'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'more controls save display options and hide unavailable watermark action',
      (tester) async {
    final saved = <PdfReadingView>[];
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
                child: PdfReadingControls(
                    initial: const PdfReadingView(),
                    save: (v) async => saved.add(v))))));
    expect(find.byType(ReaderMenuGroup), findsNWidgets(3));
    await tester.ensureVisible(find.text('Page turning and options'));
    await tester.tap(find.text('Page turning and options'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Page border'));
    await tester.tap(find.text('Page border'));
    await tester.pumpAndSettle();
    expect(saved.last.display.border, isTrue);
    expect(
        find.text('Hide named watermark layers (display only)'), findsNothing);
    expect(find.text('Automatic page turning'), findsNothing);
    expect(find.text('Move viewport'), findsNothing);
    expect(find.text('Swipe up for menu'), findsNothing);
    expect(find.byType(DropdownButtonFormField<String>), findsNothing);
    expect(find.text('Swipe navigation'), findsNothing);
    expect(find.text('Two pages'), findsNothing);
    expect(tester.takeException(), isNull);
  });
  testWidgets('fit, rotation and reset work without duplicate zoom controls',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final saved = <PdfReadingView>[];
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
                child: PdfReadingControls(
                    initial: const PdfReadingView(),
                    isPdf: true,
                    save: (value) async => saved.add(value))))));
    await tester.tap(find.text('Page fit').first);
    await tester.pumpAndSettle();
    expect(find.byType(Slider), findsNothing);
    expect(find.byTooltip('Zoom in'), findsNothing);
    await tester.tap(find.text('Fit width'));
    await tester.pumpAndSettle();
    expect(saved.last.fit, 'width');
    expect(saved.last.zoom, 1);
    await tester.ensureVisible(find.text('Rotation').first);
    await tester.tap(find.text('Rotation').first);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byTooltip('Rotate left'));
    await tester.tap(find.byTooltip('Rotate left'));
    await tester.pumpAndSettle();
    expect(saved.last.rotation, 270);
    expect(find.text('Page rotation'), findsOneWidget);
    expect(find.text('Screen rotation'), findsNothing);
    for (final angle in [0, 90, 180, 270]) {
      await tester.tap(find.byTooltip('Rotate right'));
      await tester.pumpAndSettle();
      expect(saved.last.rotation, angle);
      expect(saved.last.fit, 'width');
      expect(find.text('$angle°'), findsOneWidget);
    }
    await tester.ensureVisible(find.text('Page turning and options'));
    await tester.tap(find.text('Page turning and options'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Move down'), findsNothing);
    expect(find.byType(Slider), findsNothing);
    await tester.ensureVisible(find.text('Reset view'));
    await tester.tap(find.text('Reset view'));
    await tester.pumpAndSettle();
    expect(saved.last.toJson(), const PdfReadingView().toJson());
    await tester.ensureVisible(find.text('Continuous scroll'));
    await tester.tap(find.text('Continuous scroll'));
    await tester.pumpAndSettle();
    expect(saved.last.mode, 'scroll');
    await tester.ensureVisible(find.text('Reset view'));
    await tester.tap(find.text('Reset view'));
    await tester.pumpAndSettle();
    expect(saved.last.mode, 'scroll');
    await tester.ensureVisible(find.text('Single page'));
    await tester.tap(find.text('Single page'));
    await tester.pumpAndSettle();
    expect(saved.last.mode, 'single');
    await tester.ensureVisible(find.text('Two pages'));
    await tester.tap(find.text('Two pages'));
    await tester.pumpAndSettle();
    expect(saved.last.mode, 'spread');
    await tester.ensureVisible(find.text('Reset view'));
    await tester.tap(find.text('Reset view'));
    await tester.pumpAndSettle();
    expect(saved.last.mode, 'spread');
    expect(tester.takeException(), isNull);
  });
  testWidgets(
      'failed writes restore displayed settings and pending writes disable controls',
      (tester) async {
    final pending = Completer<void>();
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
                child: PdfReadingControls(
                    initial: const PdfReadingView(),
                    save: (_) => pending.future)))));
    await tester.tap(find.text('Page fit').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fit width'));
    await tester.pump();
    expect(
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Fit width'))
            .onSelected,
        isNull);
    pending.completeError(StateError('injected'));
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Fit screen'))
            .selected,
        isTrue);
    expect(find.text('Could not apply. Please retry.'), findsOneWidget);
    expect(
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Fit width'))
            .onSelected,
        isNotNull);
    expect(tester.takeException(), isNull);
  });
}
