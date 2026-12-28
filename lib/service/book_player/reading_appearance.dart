import 'dart:ui' show Color;

import 'package:modu_reader/models/pdf_page_theme.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/enums/bgimg_type.dart';
import 'package:modu_reader/models/read_theme.dart';
import 'package:modu_reader/models/bgimg.dart';

/// Reader-linked backgrounds already have a matching text color.
Color? comicInfoColor(PdfPageTheme theme) {
  if (!theme.comicMode ||
      theme.preset == PdfThemePreset.auto ||
      theme.preset == PdfThemePreset.reader ||
      theme.preset == PdfThemePreset.original) {
    return null;
  }
  final paper = Color(0xff000000 | theme.paper);
  // Use the higher-contrast of black and white for the default page labels.
  return paper.computeLuminance() > .179
      ? const Color(0xff000000)
      : const Color(0xffffffff);
}

ReadTheme defaultNightReadingTheme(Prefs prefs) => ReadTheme(
    backgroundColor: prefs.trueDarkMode ? 'FF000000' : 'FF1C1C1E',
    textColor: 'FFD8D8D8',
    backgroundImagePath: '');

ReadTheme readingThemeForDisplay(Prefs prefs,
    {List<ReadTheme> themes = const [], bool isDarkMode = false}) {
  if (prefs.eInkMode) {
    return ReadTheme(
        backgroundColor: 'FFFFFFFF',
        textColor: 'FF000000',
        backgroundImagePath: '');
  }
  if (prefs.readingNightMode) {
    return prefs.nightReadTheme ?? defaultNightReadingTheme(prefs);
  }
  if (prefs.autoAdjustReadingTheme && themes.length >= 2) {
    return themes[isDarkMode ? 1 : 0];
  }
  return prefs.readTheme;
}

String readingBackgroundForDisplay(Prefs prefs, {required bool isDarkMode}) {
  // A bright image must not cover the night palette. Do not delete it: turning
  // night mode off restores the original image and its day/night selection.
  if (prefs.eInkMode || prefs.readingNightMode) return 'none';
  return prefs.bgimg.getEffectiveUrl(
      isDarkMode: isDarkMode, autoAdjust: prefs.autoAdjustReadingTheme);
}

/// A deliberate solid-colour selection must not stay hidden behind an opaque
/// background image or be replaced by the automatic day/night theme on reopen.
void selectReadingColorTheme(
  ReadTheme theme, {
  required Prefs prefs,
  required void Function(ReadTheme) apply,
  bool clearBackgroundImage = true,
}) {
  if (prefs.readingNightMode && !prefs.eInkMode) {
    prefs.nightReadTheme = theme;
    apply(readingThemeForDisplay(prefs));
    return;
  }
  prefs.autoAdjustReadingTheme = false;
  if (clearBackgroundImage) {
    prefs.bgimg = prefs.bgimg
        .copyWith(type: BgimgType.none, path: 'none', nightPath: null);
  }
  prefs.saveReadThemeToPrefs(theme);
  apply(theme);
}

void selectReadingBackground(
  BgimgModel image, {
  required Prefs prefs,
  required void Function() apply,
}) {
  prefs.autoAdjustReadingTheme = false;
  prefs.bgimg = image;
  apply();
}
