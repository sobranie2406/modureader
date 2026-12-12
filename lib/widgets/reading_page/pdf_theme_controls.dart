import 'package:flutter/material.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/l10n/modu_strings.dart';
import 'package:modu_reader/models/pdf_page_theme.dart';
import 'package:modu_reader/widgets/common/color_picker_sheet.dart';
import 'package:modu_reader/widgets/reading_page/document_panel_widgets.dart';
import 'package:modu_reader/widgets/reading_page/reader_menu_group.dart';
import 'package:modu_reader/widgets/reading_page/pdf_palette_dialog.dart';
import 'package:modu_reader/widgets/reading_page/reader_menu_appearance.dart';

class PdfThemeControls extends StatelessWidget {
  const PdfThemeControls(
      {super.key, required this.theme, required this.onChanged});

  final PdfPageTheme theme;
  final ValueChanged<PdfPageTheme>? onChanged;

  @override
  Widget build(BuildContext context) {
    String text(String zh, String en) => ModuStrings.text(context, zh, en);
    final labels = {
      PdfThemePreset.auto: text('跟随夜间模式', 'Follow night mode'),
      PdfThemePreset.reader: text('跟随阅读配色', 'Follow reader colors'),
      PdfThemePreset.original: text('原色', 'Original'),
      PdfThemePreset.sepia: text('米黄', 'Sepia'),
      PdfThemePreset.green: text('护眼绿', 'Soft green'),
      PdfThemePreset.gray: text('浅灰', 'Light gray'),
      PdfThemePreset.dark: text('深灰', 'Dark gray'),
      PdfThemePreset.black: text('纯黑', 'Black'),
      PdfThemePreset.custom: text('自定义', 'Custom'),
      PdfThemePreset.reverse: text('反色', 'Invert'),
    };
    final modes = {
      PdfInversion.rgb: text('反转颜色', 'Invert colors'),
      PdfInversion.lightness: text('反转明度', 'Invert lightness'),
      PdfInversion.luma: text('反转亮度（sRGB 线性）', 'Invert luma (sRGB linear)'),
      PdfInversion.symmetric: text('反转亮度（对称）', 'Invert luma (symmetric)'),
    };

    Color rgb(int value) => Color(0xff000000 | value);
    Widget pickColor(String label, int value, {required bool paper}) =>
        OutlinedButton.icon(
          icon: CircleAvatar(backgroundColor: rgb(value), radius: 10),
          label: Text(label),
          onPressed: onChanged == null
              ? null
              : () async {
                  final color = await showRgbColorPicker(
                      context: context,
                      initialColor: rgb(value),
                      allowAlpha: false);
                  if (!context.mounted || color == null) return;
                  final selected = color.toARGB32() & 0xffffff;
                  onChanged!(paper
                      ? theme.copyWith(customPaper: selected)
                      : theme.copyWith(customInk: selected));
                },
        );

    Widget presetChip(PdfThemePreset preset) => ChoiceChip(
          avatar: Icon(
              switch (preset) {
                PdfThemePreset.auto => Icons.brightness_auto_outlined,
                PdfThemePreset.reader => Icons.menu_book_outlined,
                _ => Icons.invert_colors,
              },
              size: 19),
          label: Text(labels[preset]!),
          selected: theme.preset == preset,
          onSelected: onChanged == null
              ? null
              : (_) => onChanged!(theme.copyWith(preset: preset)),
        );

    Widget colorGroup(String title, List<PdfPageTheme> options) {
      final colors = Theme.of(context).colorScheme;
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const SizedBox(height: 12),
        Text(title, style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 8),
        LayoutBuilder(builder: (context, box) {
          final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
          final columns = box.maxWidth >= 600 * scale
              ? 6
              : box.maxWidth >= 264 * scale
                  ? 3
                  : 2;
          return Wrap(spacing: 8, runSpacing: 8, children: [
            for (final option in options)
              Builder(builder: (context) {
                final selected = theme.preset == option.preset &&
                    theme.palette?.id == option.palette?.id;
                final ink = rgb(option.ink);
                final label =
                    labels[option.preset] ?? pdfPaletteLabel(context, option);
                return SizedBox(
                  width: (box.maxWidth - 8 * (columns - 1)) / columns,
                  child: Semantics(
                    selected: selected,
                    button: true,
                    enabled: onChanged != null,
                    child: Material(
                      color: rgb(option.paper),
                      clipBehavior: Clip.antiAlias,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(
                            color: selected
                                ? colors.primary
                                : colors.outlineVariant,
                            width: selected ? 2 : 0.7),
                      ),
                      child: InkWell(
                        onTap:
                            onChanged == null ? null : () => onChanged!(option),
                        child: Container(
                          constraints: const BoxConstraints(minHeight: 48),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 4, vertical: 6),
                          alignment: Alignment.center,
                          child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                if (selected) ...[
                                  Icon(Icons.check_rounded,
                                      size: 16, color: ink),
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
                  ),
                );
              }),
          ]);
        }),
      ]);
    }

    PdfPageTheme extra(String id) {
      final value = pdfSolidColors[id] ?? pdfPaperColors[id]!;
      return theme.copyWith(
          preset: PdfThemePreset.episteme,
          palette: (id: id, dark: false, paper: value.$2, ink: value.$3));
    }

    final follow = theme.preset == PdfThemePreset.auto;
    return ReaderMenuGroup(
        child: ExpansionTile(
      leading: const Icon(Icons.palette_outlined),
      title: Text(text('阅读主题', 'Reading theme')),
      subtitle: Text(labels[theme.preset] ?? pdfPaletteLabel(context, theme)),
      tilePadding: const EdgeInsets.symmetric(horizontal: 16),
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(text('仅对本书原页生效', 'Applies only to original pages in this book'),
            style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 4, children: [
          presetChip(PdfThemePreset.auto),
          presetChip(PdfThemePreset.reader),
        ]),
        colorGroup(text('纯色', 'Solid colors'), [
          theme.copyWith(preset: PdfThemePreset.original),
          extra('Light'),
          theme.copyWith(preset: PdfThemePreset.gray),
          theme.copyWith(preset: PdfThemePreset.sepia),
          extra('Sepia'),
          theme.copyWith(preset: PdfThemePreset.green),
          extra('Slate'),
          theme.copyWith(preset: PdfThemePreset.dark),
          extra('Dark'),
          theme.copyWith(preset: PdfThemePreset.black),
          extra('OLED'),
          theme.copyWith(preset: PdfThemePreset.custom),
        ]),
        colorGroup(text('纸张配色', 'Paper colors'),
            pdfPaperColors.keys.map(extra).toList()),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 4, children: [
          OutlinedButton.icon(
            icon: Icon(
                theme.preset == PdfThemePreset.modu
                    ? Icons.check
                    : Icons.palette_outlined,
                size: 18),
            label: Text(text('默读主题', 'Modu themes')),
            onPressed: onChanged == null
                ? null
                : () async {
                    final palette = await showReaderDialog<PdfPalette>(
                        context: context,
                        builder: (_) => PdfPaletteDialog(theme: theme));
                    if (context.mounted && palette != null) {
                      onChanged!(theme.copyWith(
                          preset: PdfThemePreset.modu, palette: palette));
                    }
                  },
          ),
          presetChip(PdfThemePreset.reverse),
        ]),
        if (theme.preset == PdfThemePreset.reader)
          Text(
              text('随本书阅读配色及夜间模式更新',
                  'Follows the book’s reading colors and night mode.'),
              style: Theme.of(context).textTheme.bodySmall),
        if (theme.preset == PdfThemePreset.custom)
          Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Wrap(spacing: 8, children: [
                pickColor(text('纸张颜色', 'Paper color'), theme.customPaper,
                    paper: true),
                pickColor(text('文字颜色', 'Text color'), theme.customInk,
                    paper: false),
              ])),
        if (follow || theme.preset == PdfThemePreset.reverse)
          DocumentControlRow(
            label: follow
                ? text('夜间反色方式', 'Night inversion')
                : text('反色方式', 'Inversion'),
            child: Wrap(spacing: 8, runSpacing: 6, children: [
              for (final entry in modes.entries)
                ChoiceChip(
                  label: Text(entry.value),
                  selected: theme.inversion == entry.key,
                  onSelected: onChanged == null
                      ? null
                      : (_) => onChanged!(theme.copyWith(inversion: entry.key)),
                ),
            ]),
          ),
        if (follow)
          Text(
              Prefs().eInkMode
                  ? text('墨水屏模式下跟随原色', 'Uses original colors in e-ink mode')
                  : text('在「书籍亮度」中开启夜间模式后生效',
                      'Turn on night mode in Book brightness to apply inversion.'),
              style: Theme.of(context).textTheme.bodySmall),
        if (theme.preset != PdfThemePreset.original)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(text('保留彩色插图', 'Preserve color illustrations')),
            subtitle: Text(text('整页扫描图仍会调整纸张和文字的颜色',
                'Paper and text on full-page scans still change color.')),
            value: theme.preserveImages,
            onChanged: onChanged == null
                ? null
                : (value) => onChanged!(theme.copyWith(preserveImages: value)),
          ),
      ],
    ));
  }
}
