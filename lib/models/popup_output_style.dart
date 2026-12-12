import 'dart:convert';

import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/models/font_model.dart';
import 'package:modu_reader/service/installed_fonts.dart';

/// Empty values preserve each output's own defaults, including per-chat sizes.
class PopupOutputStyle {
  const PopupOutputStyle({this.font = '', this.size});
  static const key = 'readerPopupOutputStyle';
  final String font;
  final double? size;

  static PopupOutputStyle read() {
    if (!Prefs.isReady) return const PopupOutputStyle();
    final raw = Prefs().prefs.get(key);
    if (raw is! String) return const PopupOutputStyle();
    try {
      final data = jsonDecode(raw);
      if (data is Map) {
        final font = data['font'];
        final size = data['size'];
        return PopupOutputStyle(
          font: font is String &&
                  (FontModel.deviceFamily(font) != null ||
                      isLocalFontFilename(font))
              ? font
              : '',
          size: size is num && size.isFinite
              ? size.roundToDouble().clamp(10.0, 24.0)
              : null,
        );
      }
    } on FormatException {
      // Leave a malformed preference untouched until the user saves a choice.
    }
    return const PopupOutputStyle();
  }

  Future<bool> save() async {
    final prefs = Prefs();
    final previous = prefs.prefs.get(key);
    final value = font.isEmpty && size == null
        ? null
        : jsonEncode({'font': font, 'size': size});
    if (previous == value) return true;
    try {
      final saved = value == null
          ? await prefs.prefs.remove(key)
          : await prefs.prefs.setString(key, value);
      if (saved) {
        prefs.notifyExternalChange();
        return true;
      }
    } on Object {
      // SharedPreferences updates the memory cache before the platform write.
    }
    try {
      if (previous is String) {
        await prefs.prefs.setString(key, previous);
      } else {
        await prefs.prefs.remove(key);
      }
    } on Object {
      return false;
    }
    return false;
  }
}
