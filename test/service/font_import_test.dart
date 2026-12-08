import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/models/font_model.dart';
import 'package:modu_reader/service/font.dart';
import 'package:modu_reader/service/book_player/book_player_server.dart';
import 'package:modu_reader/utils/font_parser.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Minimal name-table fixture for import/selection tests. Actual font decoding
// is covered separately by reader_font_response_test's private font fixture.
Uint8List namedFont(String name) => fontWithNames([(0x0804, 1, name)]);

Uint8List fontWithNames(List<(int, int, String)> names) {
  const tableStart = 28;
  final stringsStart = 6 + names.length * 12;
  final stringsLength =
      names.fold(0, (length, entry) => length + entry.$3.length * 2);
  final data = ByteData(tableStart + stringsStart + stringsLength);
  data.setUint32(0, 0x00010000);
  data.setUint16(4, 1);
  data.setUint32(12, 0x6e616d65);
  data.setUint32(20, tableStart);
  data.setUint32(24, stringsStart + stringsLength);
  data.setUint16(30, names.length);
  data.setUint16(32, stringsStart);
  var recordOffset = tableStart + 6;
  var stringOffset = 0;
  for (final (language, kind, name) in names) {
    data.setUint16(recordOffset, 3);
    data.setUint16(recordOffset + 2, 1);
    data.setUint16(recordOffset + 4, language);
    data.setUint16(recordOffset + 6, kind);
    data.setUint16(recordOffset + 8, name.length * 2);
    data.setUint16(recordOffset + 10, stringOffset);
    for (final unit in name.codeUnits) {
      data.setUint16(tableStart + stringsStart + stringOffset, unit);
      stringOffset += 2;
    }
    recordOffset += 12;
  }
  return data.buffer.asUint8List();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root, destination;
  late String previousFont;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('modu-font-import-test-');
    destination = Directory('${root.path}/font');
    previousFont = FontModel(label: 'old', name: 'book', path: 'book').toJson();
    SharedPreferences.setMockInitialValues(
        {'locale': 'zh-CN', 'font': previousFont});
    await Prefs().initPrefs();
  });
  tearDown(() async => root.delete(recursive: true));

  Future<PlatformFile> source(String filename, String label) async {
    final bytes = namedFont(label);
    final file = await File('${root.path}/$filename').writeAsBytes(bytes);
    return PlatformFile(name: filename, path: file.path, size: bytes.length);
  }

  test('chooses a localized full name before a family or filename', () async {
    final file = await File('${root.path}/book-font.ttf').writeAsBytes(
      fontWithNames([
        (0x0409, 4, 'Example Font Regular'),
        (0x0804, 1, '示例字体'),
        (0x0404, 4, '範例字體 標準'),
        (0x0804, 4, '示例字体 常规'),
      ]),
    );
    expect(getFontNameFromFile(file), '示例字体 常规');
    await Prefs().saveLocaleToPrefs('zh-TW');
    expect(getFontNameFromFile(file), '範例字體 標準');
    await Prefs().saveLocaleToPrefs('en');
    expect(getFontNameFromFile(file), 'Example Font Regular');
  });

  test('uses Chinese in English records and falls back to the font name',
      () async {
    final file = File('${root.path}/opaque.filename.otf');
    await file.writeAsBytes(fontWithNames([
      (0x0409, 1, '方正宋刻本秀楷粗'),
      (0x0409, 4, 'Example Font Regular'),
    ]));
    expect(getFontNameFromFile(file), '方正宋刻本秀楷粗');
    await file.writeAsBytes(fontWithNames([(0x0809, 1, 'British Serif')]));
    expect(getFontNameFromFile(file), 'British Serif');
    await file.writeAsString('invalid');
    expect(getFontNameFromFile(file), 'opaque.filename.otf');
  });

  test('applies after copying and saving; Chinese filename survives reopening',
      () async {
    final item = await source('京華老宋体v3.0.ttf', '京華老宋体');
    final applied = <FontModel>[];
    final result = await importFontFiles([item],
        directory: destination, serverPort: 12345, onApplied: (font) {
      expect(File('${destination.path}/${item.name}').existsSync(), isTrue);
      expect(jsonDecode(Prefs().prefs.getString('font')!)['name'], font.name);
      applied.add(font);
    });
    expect(result.failed, 0);
    expect(applied.single.label, '京華老宋体');
    expect(result.font, applied.single);
    final restored =
        FontModel.fromJson(Prefs().prefs.getString('font')!, serverPort: 54321);
    expect(restored.litePath, item.name);
    expect(Uri.parse(restored.path).port, 54321);
    expect(await destination.list().length, 1);
  });

  test('batch installs fonts without changing the current font', () async {
    final first = await source('first.ttf', '第一');
    final second = await source('second.otf', '第二');
    final applied = <FontModel>[];
    final result = await importFontFiles([
      first,
      second,
      PlatformFile(name: 'missing.ttf', size: 0),
    ], directory: destination, serverPort: 12345, onApplied: applied.add);
    expect(result.failed, 1);
    expect(result.font!.label, '第二');
    expect(applied, isEmpty);
    expect(result.imported, 2);
    expect(result.applied, isFalse);
    expect(Prefs().prefs.getString('font'), previousFont);
    expect(await destination.list().length, 2);
  });

  test('folder import with one font still preserves the current font',
      () async {
    final file = await source('only.ttf', '单个');
    final result = await importFontFiles([file],
        directory: destination,
        serverPort: 12345,
        applySingle: false,
        onApplied: (_) => fail('Folder import must not change reading font'));
    expect(result.imported, 1);
    expect(result.applied, isFalse);
    expect(Prefs().prefs.getString('font'), previousFont);
  });

  test('folder discovery includes nested TTF/OTF, skips other files and links',
      () async {
    await source('first.TTF', '第一');
    final child = Directory('${root.path}/nested')..createSync();
    await File('${child.path}/second.otf').writeAsBytes(namedFont('第二'));
    await File('${child.path}/notes.txt').writeAsString('not a font');
    if (!Platform.isWindows) {
      await Link('${child.path}/loop').create(root.path);
    }
    final files = await discoverFontFiles(root);
    expect(files.map((file) => file.name), ['first.TTF', 'second.otf']);
    final result = await importFontFiles(files,
        directory: destination, serverPort: 12345, applySingle: false);
    expect(result.imported, 2);
    expect(await destination.list().length, 2);
    expect(Prefs().prefs.getString('font'), previousFont);
    expect(await File('${root.path}/first.TTF').exists(), isTrue);
  });

  test('empty selection and all-failed import preserve previous font',
      () async {
    for (final files in <List<PlatformFile>>[
      [],
      [
        PlatformFile(
            name: 'missing.ttf', path: '${root.path}/missing.ttf', size: 0)
      ],
    ]) {
      var applied = false;
      final result = await importFontFiles(files,
          directory: destination,
          serverPort: 12345,
          onApplied: (_) => applied = true);
      expect(result.font, isNull);
      expect(applied, isFalse);
      expect(Prefs().prefs.getString('font'), previousFont);
    }
  });

  test('English import applies independently and survives reopening', () async {
    await Server().start();
    addTearDown(() => Server().stop());
    final item = await source('English.ttf', 'English Serif');
    final applied = <FontModel>[];
    final result = await importFontFiles([item],
        directory: destination,
        serverPort: 12345,
        target: FontTarget.english,
        onApplied: applied.add);
    expect(result.failed, 0);
    expect(applied.single.label, 'English Serif');
    expect(Prefs().prefs.getString('font'), previousFont);
    expect(Prefs().englishFont!.litePath, 'English.ttf');
    await Prefs().initPrefs();
    expect(Prefs().englishFont!.litePath, 'English.ttf');
    await importFontFiles([await source('中文.ttf', '中文')],
        directory: destination, serverPort: 12345);
    expect(Prefs().englishFont!.litePath, 'English.ttf');
    Prefs().englishFont = null;
    expect(Prefs().englishFont, isNull);
    expect(jsonDecode(Prefs().prefs.getString('font')!)['label'], '中文');
  });

  test('cancelled or failed English imports preserve both choices', () async {
    final previousEnglish =
        FontModel(label: 'English', name: 'system', path: 'system');
    Prefs().englishFont = previousEnglish;
    for (final files in <List<PlatformFile>>[
      [],
      [PlatformFile(name: 'missing.ttf', size: 0)],
    ]) {
      final result = await importFontFiles(files,
          directory: destination,
          serverPort: 12345,
          target: FontTarget.english);
      expect(result.font, isNull);
      expect(Prefs().englishFont!.name, 'system');
      expect(Prefs().prefs.getString('font'), previousFont);
    }
  });

  test(
      'bad replacement does not overwrite existing font and leaves no staging directory',
      () async {
    await destination.create();
    final old = await File('${destination.path}/bad.ttf')
        .writeAsBytes(namedFont('原来字体'));
    final oldBytes = await old.readAsBytes();
    final bad = await File('${root.path}/bad.ttf').writeAsBytes([0, 1]);
    final result = await importFontFiles([
      PlatformFile(name: 'bad.ttf', path: bad.path, size: 2),
    ], directory: destination, serverPort: 12345);
    expect(result.failed, 1);
    expect(result.font, isNull);
    expect(await old.readAsBytes(), oldBytes);
    expect(Prefs().prefs.getString('font'), previousFont);
    expect(await destination.list().length, 1);
  });

  test(
      'valid replacement updates face identity and can import from the font folder itself',
      () async {
    final first = await source('replace.ttf', '原字体');
    final a = await importFontFiles([first],
        directory: destination, serverPort: 12345);
    final second = await source('replace.ttf', '新字体');
    final b = await importFontFiles([second],
        directory: destination, serverPort: 12345);
    expect(a.font!.name, isNot(b.font!.name));
    final c = await importFontFiles([
      PlatformFile(
          name: 'replace.ttf',
          path: '${destination.path}/replace.ttf',
          size: 0),
    ], directory: destination, serverPort: 12345);
    expect(c.failed, 0);
    expect(c.font!.name, b.font!.name);
    expect(await destination.list().length, 1);
  });
}
