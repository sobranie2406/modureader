import 'package:flutter/material.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/models/popup_output_style.dart';
import 'package:modu_reader/service/installed_fonts.dart';
import 'package:modu_reader/widgets/settings/font_name_preview.dart';

/// Apply only at the result text, never around a whole popup or input field.
class PopupOutput extends StatelessWidget {
  const PopupOutput({super.key, required this.builder});
  final Widget Function(TextStyle) builder;

  @override
  Widget build(BuildContext context) {
    if (!Prefs.isReady) return builder(const TextStyle());
    return ListenableBuilder(
        listenable: Prefs(),
        builder: (context, _) {
          final output = PopupOutputStyle.read();
          return popupFontBuilder(
              output.font,
              (family) => builder(
                  TextStyle(fontSize: output.size, fontFamily: family)));
        });
  }
}

Widget popupFontBuilder(String font, Widget Function(String?) builder) =>
    font == bundledFontFilename
        ? builder('SourceHanSerif')
        : fontPreviewBuilder(font, builder);
