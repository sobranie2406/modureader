import 'dart:io';
import 'dart:typed_data';

import 'package:modu_reader/config/shared_preference_provider.dart';

final _hanCharacter =
    RegExp(r'[\u3400-\u9fff\u{20000}-\u{323af}]', unicode: true);

String getFontNameFromFile(File file, {bool requireNameTable = false}) {
  final filename = file.uri.pathSegments.last;
  try {
    final handle = file.openSync();
    try {
      return _readFontName(_readNameTable(handle)) ?? filename;
    } finally {
      handle.closeSync();
    }
  } on FileSystemException {
    if (requireNameTable) rethrow;
  } on FormatException {
    if (requireNameTable) rethrow;
  }
  return filename;
}

ByteData _readNameTable(RandomAccessFile file) {
  const invalid = FormatException('Invalid font name table');
  final header = file.readSync(12);
  if (header.length != 12) throw invalid;
  final tableCount = ByteData.sublistView(header).getUint16(4);
  final directory = file.readSync(tableCount * 16);
  if (directory.length != tableCount * 16) throw invalid;
  final tables = ByteData.sublistView(directory);
  for (var index = 0; index < tables.lengthInBytes; index += 16) {
    if (tables.getUint32(index) != 0x6e616d65) continue; // name
    final offset = tables.getUint32(index + 8);
    final length = tables.getUint32(index + 12);
    if (length < 6 ||
        length > 1024 * 1024 ||
        offset + length > file.lengthSync()) {
      throw invalid;
    }
    file.setPositionSync(offset);
    final data = file.readSync(length);
    if (data.length != length) throw invalid;
    return ByteData.sublistView(data);
  }
  throw invalid;
}

String? _readFontName(ByteData table) {
  final count = table.getUint16(2);
  final strings = table.getUint16(4);
  if (strings < 6 + count * 12 || strings > table.lengthInBytes) {
    throw const FormatException('Invalid font name records');
  }

  final locale = Prefs().effectiveLocale;
  final chinese = locale.languageCode == 'zh';
  final preferredChinese = locale.countryCode == 'CN' ? 0x0804 : 0x0404;
  String? best;
  var bestRank = -1;
  for (var offset = 6; offset < 6 + count * 12; offset += 12) {
    final nameRank = switch (table.getUint16(offset + 6)) {
      4 => 2, // Full name, including the face when provided.
      16 => 1, // Typographic family.
      1 => 0, // Family.
      _ => -1,
    };
    if (nameRank < 0) continue;
    final platform = table.getUint16(offset);
    final encoding = table.getUint16(offset + 2);
    final unicode =
        platform == 0 || (platform == 3 && (encoding == 1 || encoding == 10));
    final macRoman = platform == 1 && encoding == 0;
    if (!unicode && !macRoman) continue;
    final length = table.getUint16(offset + 8);
    final start = strings + table.getUint16(offset + 10);
    if (length == 0 ||
        start + length > table.lengthInBytes ||
        (unicode && length.isOdd)) {
      continue;
    }

    final units = [
      for (var index = start; index < start + length; index += unicode ? 2 : 1)
        unicode ? table.getUint16(index) : table.getUint8(index),
    ];
    if (macRoman && units.any((unit) => unit > 0x7f)) continue;
    final value = String.fromCharCodes(units).trim();
    if (value.isEmpty || value.contains('\x00')) continue;

    final language = table.getUint16(offset + 4);
    final primaryLanguage = platform == 3 ? language & 0x03ff : null;
    final english = primaryLanguage == 9 || (macRoman && language == 0);
    final languageRank = switch ((chinese, primaryLanguage)) {
      (true, 4) when language == preferredChinese => 6,
      (true, 4) => 5,
      (true, 9) || (true, null) when _hanCharacter.hasMatch(value) => 4,
      _ when english => 3,
      _ when platform == 0 => 2,
      _ when unicode => 1,
      _ => 0,
    };
    final rank = languageRank * 3 + nameRank;
    if (rank > bestRank) {
      bestRank = rank;
      best = value;
    }
  }
  return best;
}
