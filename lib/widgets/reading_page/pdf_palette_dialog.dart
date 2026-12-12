import 'package:flutter/material.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/dao/theme.dart';
import 'package:modu_reader/l10n/modu_strings.dart';
import 'package:modu_reader/models/pdf_page_theme.dart';
import 'package:modu_reader/models/read_theme.dart';
import 'package:modu_reader/models/theme_preset.dart';

// Paper and ink only. No texture assets or rendering code from Episteme Reader.
// github.com/Aryan-Raj3112/episteme — shared/ReaderAppearanceModels.kt
const _solid = {
  'Light': ('亮白', 0xffffff, 0x000000),
  'Dark': ('暗夜', 0x121212, 0xe0e0e0),
  'Sepia': ('暖黄', 0xfbf0d9, 0x5f4b32),
  'Slate': ('岩灰', 0x2e3440, 0xeceff4),
  'OLED': ('OLED', 0x000000, 0xb0b0b0),
};
const _paper = {
  'Natural White': ('自然白', 0xf7f1e5, 0x1d1b18),
  'Retina': ('细木纹', 0xf1e4cd, 0x2a2119),
  'Veneer': ('浅木色', 0xf4e7cf, 0x2a2119),
  'Grey Wash': ('灰染', 0x202124, 0xffffff),
  'Fabric': ('织物', 0x262626, 0xe8e2d8),
  'Retro': ('复古', 0xf6ecd8, 0x2f2118),
};

String pdfPaletteLabel(BuildContext context, PdfPageTheme theme) {
  final id = theme.palette?.id;
  if (theme.preset == PdfThemePreset.episteme) {
    final entry = _solid[id] ?? _paper[id];
    return entry == null
        ? 'Episteme Reader'
        : 'Episteme Reader · ${ModuStrings.text(context, entry.$1, id!)}';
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

class PdfPaletteDialog extends StatefulWidget {
  const PdfPaletteDialog(
      {super.key, required this.source, required this.theme});
  final PdfThemePreset source;
  final PdfPageTheme theme;

  @override
  State<PdfPaletteDialog> createState() => _PdfPaletteDialogState();
}

class _PdfPaletteDialogState extends State<PdfPaletteDialog> {
  late final _readingThemes = themeDao.selectThemes();
  bool? _dark;

  @override
  Widget build(BuildContext context) {
    String text(String zh, String en) => ModuStrings.text(context, zh, en);
    final selected =
        widget.source == widget.theme.preset ? widget.theme.palette : null;
    final dark = _dark ??
        selected?.dark ??
        (Theme.of(context).brightness == Brightness.dark);
    final prefs = Prefs();
    final custom = prefs.customThemePresets;
    final modu = widget.source == PdfThemePreset.modu;
    Widget option(String label, PdfPalette palette) => ChoiceChip(
          label: Text(label),
          avatar: ExcludeSemantics(
              child: CircleAvatar(
            backgroundColor: Color(0xff000000 | palette.paper),
            foregroundColor: Color(0xff000000 | palette.ink),
            child: const FittedBox(child: Text('A')),
          )),
          selected: selected == palette,
          onSelected: (_) => Navigator.pop(context, palette),
        );

    Widget presetChip(ThemePreset preset) {
      final canvas = prefs.canvasForPreset(
          preset, dark ? Brightness.dark : Brightness.light);
      return option(preset.label(Localizations.localeOf(context)), (
        id: preset.id,
        dark: dark,
        paper: canvas.background.toARGB32() & 0xffffff,
        ink: canvas.text.toARGB32() & 0xffffff,
      ));
    }

    Widget group(String label, Iterable<Widget> items) => Padding(
          padding: const EdgeInsets.only(top: 14),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 6),
            Wrap(spacing: 8, runSpacing: 4, children: items.toList()),
          ]),
        );
    Widget colors(String label, Map<String, (String, int, int)> entries) =>
        group(
            label,
            entries.entries.map((e) => option(text(e.value.$1, e.key),
                (id: e.key, dark: false, paper: e.value.$2, ink: e.value.$3))));

    return SimpleDialog(
      title: Text(modu ? text('默读主题', 'Modu themes') : 'Episteme Reader'),
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      contentPadding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
      children: [
        Text(
            text('选择后仅将背景色和文字色用于当前 PDF。',
                'Copy just the paper and text colors to this PDF.'),
            style: Theme.of(context).textTheme.bodySmall),
        if (modu) ...[
          const SizedBox(height: 10),
          Wrap(spacing: 8, children: [
            for (final value in [false, true])
              ChoiceChip(
                label: Text(value ? text('深色', 'Dark') : text('浅色', 'Light')),
                selected: dark == value,
                onSelected: (_) => setState(() => _dark = value),
              ),
          ]),
          group(
              text('阅读场景', 'Reading scene'),
              builtInThemePresets
                  .take(builtInScenePresetCount)
                  .map(presetChip)),
          group(
              text('色彩风格', 'Colour style'),
              builtInThemePresets
                  .skip(builtInScenePresetCount)
                  .map(presetChip)),
          if (custom.isNotEmpty)
            group(text('我的主题', 'My themes'), custom.map(presetChip)),
          FutureBuilder<List<ReadTheme>>(
            future: _readingThemes,
            builder: (context, snapshot) {
              final colors = <Widget>[];
              for (final theme in snapshot.data ?? const <ReadTheme>[]) {
                final paper = int.tryParse(theme.backgroundColor, radix: 16);
                final ink = int.tryParse(theme.textColor, radix: 16);
                if (paper == null || ink == null) continue;
                colors.add(option(
                    text('配色 ${colors.length + 1}',
                        'Palette ${colors.length + 1}'),
                    (
                      id: 'reading-${theme.id}',
                      dark: false,
                      paper: paper & 0xffffff,
                      ink: ink & 0xffffff
                    )));
              }
              return colors.isEmpty
                  ? const SizedBox.shrink()
                  : group(text('阅读配色', 'Reader palettes'), colors);
            },
          ),
        ] else ...[
          colors(text('纯色', 'Solid colors'), _solid),
          colors(text('纸张配色', 'Paper colors'), _paper),
        ],
        Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
            )),
      ],
    );
  }
}
