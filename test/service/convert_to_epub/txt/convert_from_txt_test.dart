import 'dart:convert';
import 'dart:io';

import 'package:charset/charset.dart';
import 'package:modu_reader/models/chapter_split_presets.dart';
import 'package:modu_reader/service/convert_to_epub/txt/convert_from_txt.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('TXT encoding', () {
    late File file;

    setUp(() {
      final dir = Directory.systemTemp.createTempSync('modu-txt-');
      addTearDown(() => dir.deleteSync(recursive: true));
      file = File('${dir.path}/book.txt');
    });

    test('UTF-16LE banner is not mistaken for Latin-1', () {
      final text = '${'=' * 62}\r\n本书由新书站整理\r\nTXT\r\n第一章 一点不科学';
      file.writeAsBytesSync(const Utf16Encoder().encodeUtf16Le(text, true));
      expect(readFileWithEncoding(file), text);
    });

    test('Unicode BOM takes precedence over garbled-text detection', () {
      const text = '第一章 Café déjà vu 📚';
      for (final bytes in [
        utf8.encode('\ufeff$text'),
        // Write UTF-16BE code units directly to preserve surrogate pairs.
        [
          for (final unit in '\ufeff$text'.codeUnits) ...[
            unit >> 8,
            unit & 0xff
          ]
        ],
        const Utf32Encoder().encodeUtf32Le(text, true),
        utf32.encode(text),
      ]) {
        file.writeAsBytesSync(bytes);
        expect(readFileWithEncoding(file), text,
            reason: bytes.take(4).toString());
      }
    });

    test('UTF-8 and GBK without a BOM still import', () {
      const text = '第一章 一点不科学';
      for (final bytes in [utf8.encode(text), gbk.encode(text)]) {
        file.writeAsBytesSync(bytes);
        expect(readFileWithEncoding(file), text);
      }
    });
  });

  group('default chapter split pattern', () {
    final pattern = getDefaultChapterSplitRule().buildRegExp();

    test('matches headings with trailing ASCII whitespace', () {
      expect(pattern.hasMatch('第一章 '), isTrue);
      expect(pattern.hasMatch('第二章  '), isTrue);
    });

    test('matches headings with trailing ideographic whitespace', () {
      expect(pattern.hasMatch('第三章　'), isTrue);
    });
  });
}
