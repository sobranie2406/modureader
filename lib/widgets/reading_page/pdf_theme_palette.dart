import 'package:flutter/material.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/dao/theme.dart';
import 'package:modu_reader/l10n/modu_strings.dart';
import 'package:modu_reader/models/pdf_page_theme.dart';
import 'package:modu_reader/models/read_theme.dart';
import 'package:modu_reader/models/theme_preset.dart';

// Previously offered palettes keep their stored colors and book subtitle.
const _legacyNames = {
  'Light': '亮白',
  'Dark': '暗夜',
  'Sepia': '暖黄',
  'Slate': '岩灰',
  'OLED': 'OLED',
  'Natural White': '自然白',
  'Retina': '细木纹',
  'Veneer': '浅木色',
  'Grey Wash': '灰染',
  'Fabric': '织物',
  'Retro': '复古',
};

String pdfPaletteLabel(BuildContext context, PdfPageTheme theme) {
  final id = theme.palette?.id;
  if (theme.preset == PdfThemePreset.episteme) {
    final name = _legacyNames[id];
    if (name != null) {
      return ModuStrings.text(
          context, name, id == 'Sepia' ? 'Warm yellow' : id!);
    }
  }
  for (final preset in [
    ...builtInThemePresets,
    ...Prefs().customThemePresets
  ]) {
    if (preset.id == id) {
      final variant = theme.palette!.dark
          ? ModuStrings.text(context, '深色', 'Dark')
          : ModuStrings.text(context, '浅色', 'Light');
      return '${preset.label(Localizations.localeOf(context))} · $variant';
    }
  }
  return ModuStrings.text(context, '本书配色', 'Book palette');
}

typedef _Swatch = (String, PdfPageTheme);

class PdfThemePalette extends StatefulWidget {
  const PdfThemePalette({
    super.key,
    required this.theme,
    required this.onChanged,
    required this.labels,
  });

  final PdfPageTheme theme;
  final ValueChanged<PdfPageTheme>? onChanged;
  final Map<PdfThemePreset, String> labels;

  @override
  State<PdfThemePalette> createState() => _PdfThemePaletteState();
}

class _PdfThemePaletteState extends State<PdfThemePalette> {
  late final _readingThemes = themeDao.selectThemes();
  bool? _dark;

  @override
  Widget build(BuildContext context) {
    String text(String zh, String en) => ModuStrings.text(context, zh, en);
    final theme = widget.theme;
    final onChanged = widget.onChanged;
    final prefs = Prefs();
    final dark = _dark ??
        (theme.preset == PdfThemePreset.modu ? theme.palette?.dark : null) ??
        (Theme.of(context).brightness == Brightness.dark);

    _Swatch option(PdfThemePreset preset) =>
        (widget.labels[preset]!, theme.copyWith(preset: preset));

    _Swatch presetSwatch(ThemePreset preset) {
      final canvas = prefs.canvasForPreset(
          preset, dark ? Brightness.dark : Brightness.light);
      return (
        preset.label(Localizations.localeOf(context)),
        theme.copyWith(preset: PdfThemePreset.modu, palette: (
          id: preset.id,
          dark: dark,
          paper: canvas.background.toARGB32() & 0xffffff,
          ink: canvas.text.toARGB32() & 0xffffff,
        ))
      );
    }

    Color rgb(int value) => Color(0xff000000 | value);

    Widget swatch(String label, PdfPageTheme option) {
      final colors = Theme.of(context).colorScheme;
      final selected =
          theme.preset == option.preset && theme.palette == option.palette;
      final ink = rgb(option.ink);
      return Semantics(
        selected: selected,
        button: true,
        enabled: onChanged != null,
        child: Material(
          color: rgb(option.paper),
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(
                color: selected ? colors.primary : colors.outlineVariant,
                width: selected ? 2 : 0.7),
          ),
          child: InkWell(
            onTap: onChanged == null ? null : () => onChanged(option),
            child: Container(
              constraints: const BoxConstraints(minHeight: 48),
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
              alignment: Alignment.center,
              child:
                  Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                if (selected) ...[
                  Icon(Icons.check_rounded, size: 16, color: ink),
                  const SizedBox(width: 3)
                ],
                Flexible(
                    child: Text(label,
                        textAlign: TextAlign.center,
                        style: Theme.of(context)
                            .textTheme
                            .labelLarge
                            ?.copyWith(color: ink))),
              ]),
            ),
          ),
        ),
      );
    }

    Widget grid(List<_Swatch> options) {
      return LayoutBuilder(builder: (context, box) {
        final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
        final columns = box.maxWidth >= 600 * scale
            ? 5
            : box.maxWidth >= 264 * scale
                ? 3
                : 2;
        final width = (box.maxWidth - 8 * (columns - 1)) / columns;
        return Wrap(spacing: 8, runSpacing: 8, children: [
          for (final (label, option) in options)
            SizedBox(width: width, child: swatch(label, option)),
        ]);
      });
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(
          spacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(text('默读主题', 'Modu themes'),
                style: Theme.of(context).textTheme.titleSmall),
            Wrap(spacing: 6, children: [
              for (final value in [false, true])
                ChoiceChip(
                  label: Text(value ? text('深色', 'Dark') : text('浅色', 'Light')),
                  selected: dark == value,
                  onSelected: (_) => setState(() => _dark = value),
                ),
            ]),
          ]),
      const SizedBox(height: 8),
      grid([
        option(PdfThemePreset.original),
        ...builtInThemePresets.map(presetSwatch),
        option(PdfThemePreset.gray),
        option(PdfThemePreset.black),
        option(PdfThemePreset.custom),
      ]),
      FutureBuilder<List<ReadTheme>>(
        future: _readingThemes,
        builder: (context, snapshot) {
          final own = prefs.customThemePresets.map(presetSwatch).toList();
          var index = 0;
          for (final item in snapshot.data ?? const <ReadTheme>[]) {
            final paper = int.tryParse(item.backgroundColor, radix: 16);
            final ink = int.tryParse(item.textColor, radix: 16);
            if (paper == null || ink == null) continue;
            // Skip the two stock reader colors, but keep either if edited.
            if ((item.id == 1 && paper == 0xfffbfbf3 && ink == 0xff343434) ||
                (item.id == 2 && paper == 0xff040404 && ink == 0xfffeffeb)) {
              continue;
            }
            index++;
            own.add((
              text('配色 $index', 'Palette $index'),
              theme.copyWith(
                preset: PdfThemePreset.modu,
                palette: (
                  id: 'reading-${item.id}',
                  dark: false,
                  paper: paper & 0xffffff,
                  ink: ink & 0xffffff
                ),
              )
            ));
          }
          if (own.isEmpty) return const SizedBox.shrink();
          return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 12),
                Text(text('我的配色', 'My palettes'),
                    style: Theme.of(context).textTheme.titleSmall),
                const SizedBox(height: 8),
                grid(own),
              ]);
        },
      ),
    ]);
  }
}
