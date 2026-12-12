import 'dart:io';
import 'package:flutter/material.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/l10n/modu_strings.dart';
import 'package:modu_reader/models/font_model.dart';
import 'package:modu_reader/models/popup_output_style.dart';
import 'package:modu_reader/service/installed_fonts.dart';
import 'package:modu_reader/utils/get_path/get_base_path.dart';
import 'package:modu_reader/utils/platform_utils.dart';
import 'package:modu_reader/widgets/reading_page/popup_output.dart';
import 'package:modu_reader/widgets/settings/desktop_font_picker.dart';

String _fontName(BuildContext context, String font) => switch (font) {
      '' => ModuStrings.text(context, '默认字体', 'Default font'),
      bundledFontFilename =>
        ModuStrings.text(context, '思源宋体', 'Source Han Serif'),
      _ => FontModel.deviceFamily(font) ?? installedFontDisplayName(font),
    };

class PopupOutputTile extends StatelessWidget {
  const PopupOutputTile({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Prefs(),
        builder: (context, _) {
          final style = PopupOutputStyle.read();
          final size = style.size?.round().toString() ??
              ModuStrings.text(context, '默认字号', 'Default size');
          return ListTile(
            key: const ValueKey('reader-popup-output'),
            title: Text(ModuStrings.text(
                context, '弹窗输出字体与字号', 'Popup result font and size')),
            subtitle: Text('${_fontName(context, style.font)} · $size',
                maxLines: 1, overflow: TextOverflow.ellipsis),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => showPopupOutputSettings(context),
          );
        },
      );
}

Future<void> showPopupOutputSettings(BuildContext context) => showDialog<void>(
    context: context, builder: (_) => const _PopupOutputDialog());

class _PopupOutputDialog extends StatefulWidget {
  const _PopupOutputDialog();
  @override
  State<_PopupOutputDialog> createState() => _PopupOutputDialogState();
}

class _PopupOutputDialogState extends State<_PopupOutputDialog> {
  final initial = PopupOutputStyle.read();
  final fonts = {'', bundledFontFilename};
  final names = <String, String>{};
  late String font;
  late double? size = initial.size;
  bool saving = false, error = false;
  String t(String zh, String en) => ModuStrings.text(context, zh, en);

  @override
  void initState() {
    super.initState();
    try {
      fonts.addAll(
          installedFontFiles(getFontDir()).map((f) => f.uri.pathSegments.last));
    } on FileSystemException {
      // The default and bundled font remain available without the font folder.
    }
    if (FontModel.deviceFamily(initial.font) != null) fonts.add(initial.font);
    font = fonts.contains(initial.font) ? initial.font : '';
  }

  Future<void> save(PopupOutputStyle style) async {
    setState(() => saving = true);
    final saved = await style.save();
    if (!mounted) return;
    if (saved) {
      Navigator.pop(context);
    } else {
      setState(() {
        saving = false;
        error = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final sizeLabel = size?.round().toString() ?? t('默认', 'Default');
    return AlertDialog(
      title: Text(t('弹窗输出字体与字号', 'Popup result font and size')),
      scrollable: true,
      content: SizedBox(
          width: 360,
          child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                    t('用于字典释义、百科摘要、译文和 AI 回复。只在本机生效。',
                        'Applies to definitions, encyclopedia excerpts, translations and AI replies on this device.'),
                    style: Theme.of(context).textTheme.bodySmall),
                const SizedBox(height: 18),
                Row(children: [
                  Expanded(
                      child: DropdownButtonFormField<String>(
                    key: ValueKey('popup-font-$font'),
                    initialValue: font,
                    decoration: InputDecoration(
                        labelText: t('字体', 'Font'),
                        border: const OutlineInputBorder()),
                    isExpanded: true,
                    items: [
                      for (final value in fonts)
                        DropdownMenuItem(
                            value: value,
                            child: Text(
                                names.putIfAbsent(
                                    value, () => _fontName(context, value)),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis))
                    ],
                    onChanged: saving
                        ? null
                        : (value) => setState(() => font = value ?? ''),
                  )),
                  if (AnxPlatform.isDesktop)
                    DesktopFontButton(
                        onSelected: saving
                            ? null
                            : (value) => setState(() {
                                  font = value.path;
                                  fonts.add(font);
                                })),
                ]),
                const SizedBox(height: 14),
                Text('${t("字号", "Size")} · $sizeLabel'),
                Slider(
                  key: const ValueKey('popup-output-size'),
                  value: size ?? 14,
                  min: 10,
                  max: 24,
                  divisions: 14,
                  label: sizeLabel,
                  onChanged: saving
                      ? null
                      : (value) => setState(() => size = value.roundToDouble()),
                ),
                DecoratedBox(
                  decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.surfaceContainerHigh,
                      borderRadius: BorderRadius.circular(12)),
                  child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: popupFontBuilder(
                          font,
                          (family) => Text(
                              t('匠（jiàng）指有专门技术的人。',
                                  'Artisan · a person skilled in a craft.'),
                              key: const ValueKey('popup-output-preview'),
                              style: TextStyle(
                                  fontFamily: family,
                                  fontSize: size ?? 14,
                                  height: 1.5)))),
                ),
                if (error)
                  Text(t('保存失败，请重试', 'Save failed. Please retry.'),
                      style: TextStyle(
                          color: Theme.of(context).colorScheme.error)),
              ])),
      actions: [
        TextButton(
            onPressed: saving ? null : () => save(const PopupOutputStyle()),
            child: Text(t('恢复默认', 'Reset to defaults'))),
        TextButton(
            onPressed: saving ? null : () => Navigator.pop(context),
            child: Text(t('取消', 'Cancel'))),
        FilledButton(
            onPressed: saving
                ? null
                : () => save(PopupOutputStyle(font: font, size: size)),
            child: Text(t('保存', 'Save'))),
      ],
    );
  }
}
