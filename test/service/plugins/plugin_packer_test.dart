import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modu_reader/service/plugins/plugin_packer.dart';
import 'package:path/path.dart' as p;

import 'plugin_test_utils.dart';

void main() {
  late Directory temp;
  setUp(() async {
    temp = await Directory.systemTemp.createTemp('modu-pack-');
  });
  tearDown(() => temp.delete(recursive: true));

  Future<Directory> plugin(Map<String, String> files,
      {String manifest = '', String name = 'echo'}) async {
    final directory = Directory(p.join(temp.path, name));
    await directory.create(recursive: true);
    final contents = <String, String>{
      'manifest.json': manifest.isEmpty
          ? manifestJson(id: 'dev.example.echo', capabilities: [
              'script:run'
            ], contributes: [
              {
                'kind': 'scriptAction',
                'schema': 1,
                'id': 'echo',
                'name': 'Echo',
                'entry': 'main.js',
                'surface': 'library'
              }
            ])
          : manifest,
      ...files,
    };
    for (final entry in contents.entries) {
      final file = File(p.join(directory.path, entry.key));
      await file.parent.create(recursive: true);
      await file.writeAsString(entry.value);
    }
    return directory;
  }

  test('packs a directory deterministically with manifest.json at the root',
      () async {
    final source = await plugin({'main.js': 'return {text:"hi"};'});
    final first = await PluginPacker.pack(source);
    final second = await PluginPacker.pack(source);

    expect(first.name, 'echo-1.0.0.moduplugin');
    expect(first.sha256, second.sha256);
    expect(first.bytes, second.bytes);
    expect(first.sha256, hasLength(64));

    final archive = ZipDecoder().decodeBytes(first.bytes);
    final names = archive.files
        .where((file) => file.isFile)
        .map((file) => file.name)
        .toSet();
    expect(names, containsAll(<String>{'manifest.json', 'main.js'}));
    expect(first.files.keys.toSet(),
        containsAll(<String>{'manifest.json', 'main.js'}));
    expect(first.manifest.id, 'dev.example.echo');
  });

  test('every packed file is reported with its digest', () async {
    final source = await plugin({
      'main.js': 'return {text:"hi"};',
      'lib/util.js': 'export const a = 1;',
    });
    final packed = await PluginPacker.pack(source);
    expect(packed.files['lib/util.js'], hasLength(64));
    final archive = ZipDecoder().decodeBytes(packed.bytes);
    final entry =
        archive.files.firstWhere((file) => file.name == 'lib/util.js');
    expect(utf8.decode(entry.content as List<int>), 'export const a = 1;');
  });

  test('a missing manifest or directory is a developer-facing error', () async {
    await expectLater(PluginPacker.pack(Directory(p.join(temp.path, 'nope'))),
        throwsA(isA<PluginPackError>()));
    final empty = Directory(p.join(temp.path, 'empty'))..createSync();
    await expectLater(
        PluginPacker.pack(empty), throwsA(isA<PluginPackError>()));
  });

  test('refuses a symbolic link inside the plugin directory', () async {
    final source = await plugin({'main.js': 'return {text:"hi"};'});
    final target = File(p.join(temp.path, 'outside.txt'))
      ..writeAsStringSync('secret');
    await Link(p.join(source.path, 'link.txt')).create(target.path);
    await expectLater(
        PluginPacker.pack(source), throwsA(isA<PluginPackError>()));
  });

  test('ignores the editor backup the packer used to ship', () async {
    final source = await plugin({'main.js': 'return {text:"hi"};'});
    File(p.join(source.path, 'manifest.json.orig')).writeAsStringSync('{}');
    final packed = await PluginPacker.pack(source);
    expect(packed.files.keys, isNot(contains('manifest.json.orig')));
  });
}
