import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/service/open_fonts.dart';
import 'package:modu_reader/utils/font_parser.dart';
import 'package:modu_reader/utils/get_path/get_base_path.dart';

const bundledFontFilename = 'SourceHanSerifSC-Regular.otf';
final _removedFonts = StreamController<String>.broadcast(sync: true);
Stream<String> get removedFonts => _removedFonts.stream;

bool isLocalFontFilename(String name) =>
    !name.contains('/') &&
    !name.contains('\\') &&
    !name.contains('\x00') &&
    RegExp(r'\.(ttf|otf)$', caseSensitive: false).hasMatch(name);

String installedFontDisplayName(String filename) {
  if (!isLocalFontFilename(filename)) return filename;
  final openFont = openFonts[filename];
  if (openFont != null) {
    return Prefs().effectiveLocale.languageCode == 'zh'
        ? openFont.zh
        : openFont.en;
  }
  if (filename == bundledFontFilename) {
    final locale = Prefs().effectiveLocale;
    if (locale.languageCode == 'zh') {
      return locale.countryCode == 'CN' ? '思源宋体' : '思源宋體';
    }
  }
  return getFontNameFromFile(File('${getFontDir().path}/$filename'));
}

List<File> installedFontFiles(Directory directory) {
  if (!directory.existsSync()) return [];
  return directory.listSync(followLinks: false).whereType<File>().where((file) {
    return isLocalFontFilename(file.uri.pathSegments.last);
  }).toList()
    ..sort((a, b) => a.path.compareTo(b.path));
}

/// Remove only an app-owned regular font file. Persist fallbacks before deleting
/// it, restoring preferences if either persistence or deletion fails.
Future<Set<String>> removeInstalledFont(String filename,
    {required Directory directory}) async {
  if (!isLocalFontFilename(filename) ||
      filename.toLowerCase() == bundledFontFilename.toLowerCase()) {
    throw ArgumentError('This font cannot be removed');
  }
  final file = File('${directory.path}/$filename');
  if (await FileSystemEntity.type(file.path, followLinks: false) !=
      FileSystemEntityType.file) {
    throw const FileSystemException('Font file unavailable');
  }
  final prefs = Prefs().prefs;
  final previous = <String, String>{};
  final updates = <String, String?>{};
  bool usesFile(Map font) {
    final path = font['path'];
    final leaf = path is String && path.startsWith(RegExp(r'https?://'))
        ? Uri.tryParse(path)?.pathSegments.lastOrNull
        : path;
    return leaf == filename;
  }

  bool clearSectionFonts(Map<String, dynamic> sections) {
    var changed = false;
    for (final style in sections.values.whereType<Map>()) {
      if (style['font'] == filename) {
        style['font'] = '';
        changed = true;
      }
    }
    return changed;
  }

  for (final key in [
    'font',
    'englishFont',
    'excerptShareFont',
    'languageTranslationTextStyle',
    'classicalTranslationTextStyle',
    'readerPopupOutputStyle',
    'documentTextStyles',
    'readingInfo',
    ...prefs
        .getKeys()
        .where((key) => key.startsWith(Prefs.bookReadingStylePrefix)),
  ]) {
    final raw = prefs.getString(key);
    if (raw == null) continue;
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) continue;
    if (key.startsWith(Prefs.bookReadingStylePrefix)) {
      var changed = false;
      for (final field in ['font', 'englishFont']) {
        final font = decoded[field];
        if (font is! String) continue;
        final value = jsonDecode(font);
        if (value is Map && usesFile(value)) {
          decoded.remove(field);
          changed = true;
        }
      }
      final readingInfo = decoded['readingInfo'];
      if (readingInfo is String) {
        final sections = jsonDecode(readingInfo);
        if (sections is Map<String, dynamic> && clearSectionFonts(sections)) {
          decoded['readingInfo'] = jsonEncode(sections);
          changed = true;
        }
      }
      if (changed) updates[key] = jsonEncode(decoded);
    } else if (key == 'documentTextStyles' || key == 'readingInfo') {
      if (clearSectionFonts(decoded)) updates[key] = jsonEncode(decoded);
    } else if (key == 'readerPopupOutputStyle' ||
        key.endsWith('TranslationTextStyle')) {
      if (decoded['font'] == filename) {
        updates[key] = jsonEncode({...decoded, 'font': ''});
      }
    } else if (usesFile(decoded)) {
      updates[key] = null;
    }
    if (updates.containsKey(key)) previous[key] = raw;
  }
  try {
    for (final entry in updates.entries) {
      final saved = entry.value == null
          ? await prefs.remove(entry.key)
          : await prefs.setString(entry.key, entry.value!);
      if (!saved) throw StateError('Could not save font fallback');
    }
    await file.delete();
  } catch (_) {
    for (final entry in previous.entries) {
      await prefs.setString(entry.key, entry.value);
    }
    rethrow;
  }
  _removedFonts.add(filename);
  Prefs().notifyExternalChange();
  return updates.keys.toSet();
}
