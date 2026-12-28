import 'package:modu_reader/models/pdf_page_theme.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/enums/bgimg_alignment.dart';
import 'package:modu_reader/enums/bgimg_theme_mode.dart';
import 'package:modu_reader/enums/bgimg_type.dart';
import 'package:modu_reader/models/bgimg.dart';
import 'package:modu_reader/models/read_theme.dart';
import 'package:modu_reader/service/book_player/reading_appearance.dart';
import 'package:modu_reader/widgets/reading_page/style_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter_colorpicker/flutter_colorpicker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

ReadTheme theme() => ReadTheme(
    id: 3,
    backgroundColor: 'fffafafa',
    textColor: 'ff123456',
    backgroundImagePath: '');
const image = BgimgModel(
    type: BgimgType.assets,
    path: 'assets/images/bgimg/bg1.jpg',
    nightPath: 'assets/images/bgimg/bg6.jpg',
    alignment: BgimgAlignment.center);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Prefs().initPrefs();
    Prefs().saveReadThemeToPrefs(theme());
    Prefs().bgimg = image;
    Prefs().autoAdjustReadingTheme = true;
  });

  test(
      'comic labels contrast with fixed paper and follow normal reader colors otherwise',
      () {
    const black = PdfPageTheme(preset: PdfThemePreset.black);
    expect(comicInfoColor(black), isNull);
    final comic = black.copyWith(comicMode: true);
    expect(comicInfoColor(comic), Colors.white);
    expect(comicInfoColor(comic.copyWith(preset: PdfThemePreset.green)),
        Colors.black);
    expect(
        comicInfoColor(comic.copyWith(preset: PdfThemePreset.reader)), isNull);
    expect(comicInfoColor(comic.copyWith(preset: PdfThemePreset.original)),
        isNull);
    expect(
        comicInfoColor(comic.copyWith(
            preset: PdfThemePreset.custom, customPaper: 0x181818)),
        Colors.white);
  });

  test(
      'a book can select colours without changing the shared background or night mode',
      () async {
    final shared = Prefs();
    final local = Prefs.forReading('local');
    await local.setUseBookReadingStyle(true);
    shared.readingNightMode = true;
    final palette = theme()..textColor = 'ff543210';
    selectReadingColorTheme(palette, prefs: local, apply: (_) {});
    expect(shared.readingNightMode, isTrue);
    expect(readingThemeForDisplay(local).textColor, 'ff543210');
    expect(readingThemeForDisplay(shared).textColor, 'FFD8D8D8');
    expect(local.bgimg, image);
    expect(shared.bgimg, image);
    expect(shared.autoAdjustReadingTheme, isTrue);
    shared.readingNightMode = false;
    expect(readingThemeForDisplay(local).textColor, 'ff123456');
    expect(shared.readTheme.textColor, 'ff123456');
  });

  test('obsolete body override cannot replace the existing style palette',
      () async {
    final prefs = Prefs();
    final original = prefs.readTheme.toJson();
    await prefs.prefs.setString('readingFontColor', '#287D75');
    await prefs.initPrefs();
    expect(readingThemeForDisplay(prefs).toJson(), original);
    expect(prefs.bgimg, image);
    prefs.readingNightMode = true;
    expect(readingThemeForDisplay(prefs).textColor, 'FFD8D8D8');
    prefs.eInkMode = true;
    expect(readingThemeForDisplay(prefs).textColor, 'FF000000');
  });

  test(
      'solid colour removes covering image, exits auto mode and survives reload',
      () async {
    final selected = theme()..backgroundColor = 'ffaabbcc';
    var applied = false;
    selectReadingColorTheme(selected, prefs: Prefs(), apply: (value) {
      expect(Prefs().bgimg.type, BgimgType.none);
      expect(value.backgroundColor, 'ffaabbcc');
      applied = true;
    });
    expect(applied, isTrue);
    await Prefs().initPrefs();
    expect(Prefs().readTheme.backgroundColor, 'ffaabbcc');
    expect(Prefs().autoAdjustReadingTheme, isFalse);
    expect(Prefs().bgimg.type, BgimgType.none);
  });

  test('E-Ink locks pure white/black even with dark and night preferences',
      () async {
    final prefs = Prefs();
    final original = prefs.readTheme.toJson();
    await prefs.saveThemeModeToPrefs('dark');
    prefs.readingNightMode = true;
    prefs.eInkMode = true;
    expect(prefs.themeMode, ThemeMode.dark);
    expect(prefs.readingNightMode, true);
    for (final dark in [false, true]) {
      final visible = readingThemeForDisplay(prefs,
          themes: [theme(), theme()], isDarkMode: dark);
      expect(visible.backgroundColor, 'FFFFFFFF');
      expect(visible.textColor, 'FF000000');
      expect(readingBackgroundForDisplay(prefs, isDarkMode: dark), 'none');
    }
    prefs.readingNightMode = true;
    expect(readingThemeForDisplay(prefs).backgroundColor, 'FFFFFFFF');
    await prefs.saveThemeModeToPrefs('dark');
    prefs.eInkMode = true;
    await prefs.initPrefs();
    expect(prefs.themeMode, ThemeMode.dark);
    expect(prefs.readingNightMode, true);
    prefs.eInkMode = false;
    prefs.readingNightMode = false;
    prefs.autoAdjustReadingTheme = false;
    expect(readingThemeForDisplay(prefs).toJson(), original);
    expect(prefs.bgimg, image);
  });

  test(
      'night override persists but never overwrites the saved reading appearance',
      () async {
    final prefs = Prefs();
    final original = prefs.readTheme.toJson();
    prefs.readingNightMode = true;
    await prefs.initPrefs();
    expect(prefs.readingNightMode, isTrue);
    for (final dark in [false, true]) {
      final visible = readingThemeForDisplay(prefs,
          themes: [theme(), theme()], isDarkMode: dark);
      expect(visible.backgroundColor, 'FF1C1C1E');
      expect(visible.textColor, 'FFD8D8D8');
      expect(readingBackgroundForDisplay(prefs, isDarkMode: dark), 'none');
    }
    expect(prefs.readTheme.toJson(), original);
    expect(prefs.bgimg, image);
    expect(prefs.autoAdjustReadingTheme, isTrue);
    prefs.readingNightMode = false;
    final day = theme();
    final night = theme()..backgroundColor = 'ff222222';
    expect(readingThemeForDisplay(prefs, themes: [day, night]), same(day));
    expect(
        readingThemeForDisplay(prefs, themes: [day, night], isDarkMode: true),
        same(night));
    prefs.autoAdjustReadingTheme = false;
    expect(readingThemeForDisplay(prefs).toJson(), original);
    expect(prefs.bgimg, image);
  });

  for (final scheduled in [false, true]) {
    for (final perBook in [false, true]) {
      test(
          'OLED night palette survives reload scheduled=$scheduled perBook=$perBook',
          () async {
        final shared = Prefs();
        await shared.saveThemeModeToPrefs('dark');
        shared.trueDarkMode = true;
        shared.readingNightMode = !scheduled;
        final now = DateTime.now();
        final minute = now.hour * 60 + now.minute;
        if (scheduled) {
          await shared.saveThemeSchedule(
              enabled: true,
              start: (minute + 1380) % 1440,
              end: (minute + 60) % 1440);
        }
        final prefs = Prefs.forReading('oled-test');
        if (perBook) await prefs.setUseBookReadingStyle(true);
        expect(readingThemeForDisplay(prefs).backgroundColor, 'FF000000');
        final selected = ReadTheme(
            backgroundColor: 'FF000000',
            textColor: 'FFADADAD',
            backgroundImagePath: '');
        selectReadingColorTheme(selected,
            prefs: prefs,
            apply: (theme) => expect(theme.textColor, 'FFADADAD'));
        await shared.initPrefs();
        final local = Prefs.forReading('oled-test');
        expect(shared.themeMode, ThemeMode.dark);
        expect(local.readingNightMode, isTrue);
        expect(local.scheduledTheme, scheduled);
        expect(
            readingThemeForDisplay(local,
                isDarkMode: true, themes: [theme(), theme()]).toJson(),
            selected.toJson());
        expect(readingBackgroundForDisplay(local, isDarkMode: true), 'none');
        expect(local.autoAdjustReadingTheme, isTrue);
        expect(local.bgimg, image);
        expect(local.readTheme.toJson(), theme().toJson());
        if (perBook) expect(shared.nightReadTheme, isNull);
        shared.trueDarkMode = false;
        expect(readingThemeForDisplay(local).backgroundColor, 'FF000000');
        local.nightReadTheme = null;
        expect(readingThemeForDisplay(local).backgroundColor, 'FF1C1C1E');
        await shared.saveThemeSchedule(enabled: false);
        shared.readingNightMode = false;
        expect(readingThemeForDisplay(local).toJson(), theme().toJson());
      });
    }
  }

  testWidgets(
      'night editor restores OLED defaults without editing the day preset',
      (tester) async {
    final prefs = Prefs();
    prefs.trueDarkMode = true;
    prefs.readingNightMode = true;
    final day = theme();
    ReadTheme? applied;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: ThemeChangeWidget(
                readTheme: day,
                setCurrentPage: (_) {},
                saveTheme: (_) async => fail('modified day preset'),
                applyTheme: (value) => applied = value))));
    await tester.tap(find.byIcon(Icons.text_fields));
    await tester.pumpAndSettle();
    tester
        .widget<ColorPicker>(find.byType(ColorPicker))
        .onColorChanged(const Color(0xFFADADAD));
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(applied!.textColor.toUpperCase(), 'FFADADAD');
    expect(day.textColor, 'ff123456');
    await tester.tap(find.byKey(const ValueKey('reset-night-reading-theme')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('confirm-color-reset')));
    await tester.pumpAndSettle();
    expect(applied!.backgroundColor, 'FF000000');
    expect(applied!.textColor, 'FFD8D8D8');
    expect(prefs.nightReadTheme, isNull);
    expect(prefs.readingNightMode, isTrue);
    expect(prefs.bgimg, image);
  });

  test(
      'explicit night background persists without being overridden by auto mode',
      () async {
    var applied = false;
    selectReadingBackground(image.copyWith(selectedMode: BgimgThemeMode.night),
        prefs: Prefs(), apply: () => applied = true);
    await Prefs().initPrefs();
    expect(applied, isTrue);
    expect(Prefs().bgimg.selectedMode, BgimgThemeMode.night);
    expect(Prefs().autoAdjustReadingTheme, isFalse);
    expect(Prefs().readTheme.backgroundColor, 'fffafafa');
  });

  for (final dismiss in ['cancel', 'back', 'barrier']) {
    testWidgets('$dismiss does not persist or apply a changed colour',
        (tester) async {
      var saved = 0;
      var applied = 0;
      final current = theme();
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: ThemeChangeWidget(
        readTheme: current,
        setCurrentPage: (_) {},
        saveTheme: (_) async => saved++,
        applyTheme: (_) => applied++,
      ))));
      await tester.tap(find.byIcon(Icons.circle));
      await tester.pumpAndSettle();
      tester
          .widget<ColorPicker>(find.byType(ColorPicker))
          .onColorChanged(Colors.red);
      if (dismiss == 'cancel') {
        await tester.tap(find.text('Cancel'));
      } else if (dismiss == 'back') {
        await tester.binding.handlePopRoute();
      } else {
        await tester.tapAt(const Offset(5, 5));
      }
      await tester.pumpAndSettle();
      expect(saved, 0);
      expect(applied, 0);
      expect(current.backgroundColor, 'fffafafa');
      expect(Prefs().bgimg.type, BgimgType.assets);
      expect(Prefs().autoAdjustReadingTheme, isTrue);
      expect(tester.takeException(), isNull);
    });
  }

  for (final background in [true, false]) {
    testWidgets(
        '${background ? 'background' : 'text'} reset requires confirmation and preserves the other colour',
        (tester) async {
      var saves = 0;
      ReadTheme? applied;
      final current = theme();
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: ThemeChangeWidget(
        readTheme: current,
        setCurrentPage: (_) {},
        saveTheme: (_) async => saves++,
        applyTheme: (value) => applied = value,
      ))));
      for (final key in ['reading-background-color', 'reading-text-color']) {
        final button = find.byKey(ValueKey(key));
        expect(tester.widget(button), isA<OutlinedButton>());
        expect(find.descendant(of: button, matching: find.byType(Text)),
            findsOneWidget);
      }
      await tester.tap(find.byKey(ValueKey(
          background ? 'reading-background-color' : 'reading-text-color')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('reset-reading-color')));
      await tester.pumpAndSettle();
      expect(saves, 0);
      await tester.tap(find.byKey(const ValueKey('cancel-color-reset')));
      await tester.pumpAndSettle();
      expect(saves, 0);
      expect(current.backgroundColor, 'fffafafa');
      expect(current.textColor, 'ff123456');
      await tester.tap(find.byKey(const ValueKey('reset-reading-color')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('confirm-color-reset')));
      await tester.pumpAndSettle();
      expect(saves, 1);
      expect(applied!.backgroundColor,
          background ? ReadTheme.defaultBackgroundColor : 'fffafafa');
      expect(applied!.textColor,
          background ? 'ff123456' : ReadTheme.defaultTextColor);
      expect(
          Prefs().bgimg.type, background ? BgimgType.none : BgimgType.assets);
      expect(find.byType(AlertDialog), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'confirmed ${background ? 'background' : 'text'} colour is saved and applied immediately',
        (tester) async {
      ReadTheme? saved;
      ReadTheme? applied;
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: ThemeChangeWidget(
        readTheme: theme(),
        setCurrentPage: (_) {},
        saveTheme: (value) async => saved = value,
        applyTheme: (value) => applied = value,
      ))));
      await tester
          .tap(find.byIcon(background ? Icons.circle : Icons.text_fields));
      await tester.pumpAndSettle();
      tester
          .widget<ColorPicker>(find.byType(ColorPicker))
          .onColorChanged(const Color(0x00123456));
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(
          background ? saved!.backgroundColor : saved!.textColor, '00123456');
      expect(applied, same(saved));
      expect(
          background
              ? Prefs().readTheme.backgroundColor
              : Prefs().readTheme.textColor,
          '00123456');
      expect(
          Prefs().bgimg.type, background ? BgimgType.none : BgimgType.assets);
      expect(Prefs().autoAdjustReadingTheme, isFalse);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('database failure preserves previous theme and reports failure',
      (tester) async {
    var applied = false;
    final current = theme();
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: ThemeChangeWidget(
      readTheme: current,
      setCurrentPage: (_) {},
      saveTheme: (_) async => throw StateError('database unavailable'),
      applyTheme: (_) => applied = true,
    ))));
    await tester.tap(find.byIcon(Icons.circle));
    await tester.pumpAndSettle();
    tester
        .widget<ColorPicker>(find.byType(ColorPicker))
        .onColorChanged(Colors.red);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(applied, isFalse);
    expect(current.backgroundColor, 'fffafafa');
    expect(find.text('Could not save the theme. Please try again.'),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
