import 'package:modu_reader/utils/get_path/get_base_path.dart';
import 'dart:convert';
import 'dart:io';
import 'package:modu_reader/service/dictionary/dictionary_document.dart';
import 'package:modu_reader/service/dictionary/local_dictionary.dart';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'local_dictionary_test.dart' show mdx;

void main() {
  late Directory temp;
  late LocalDictionaryStore store;
  setUp(() {
    temp = Directory.systemTemp.createTempSync('modu-dict-media-');
    store = LocalDictionaryStore(p.join(temp.path, 'db'));
  });
  tearDown(() => temp.deleteSync(recursive: true));

  test('desktop-style loose files in one directory preserve CSS and images',
      () async {
    const markup = '<link rel="stylesheet" href="demo.css"><img src="pic.png">';
    final main = mdx(temp, definitions: {'sample': markup});
    final css = File(p.join(temp.path, 'demo.css'))
      ..writeAsStringSync('p{color:red}');
    final image = File(p.join(temp.path, 'pic.png'))
      ..writeAsBytesSync([137, 80, 78, 71]);
    await store.importFiles([main, css.path, image.path], 'Loose files');
    final entry = (await store.lookup('sample')).single;
    expect(entry.html, markup);
    expect(await store.resource(entry.dictionaryId!, 'demo.css'),
        utf8.encode('p{color:red}'));
    expect(await store.resource(entry.dictionaryId!, 'pic.png'),
        image.readAsBytesSync());
  });

  test('loose companions in separate picker cache directories import by name',
      () async {
    final mainDir = Directory(p.join(temp.path, 'file_picker', '100'))
      ..createSync(recursive: true);
    final mediaDir = Directory(p.join(temp.path, 'file_picker', '101'))
      ..createSync(recursive: true);
    final cssDir = Directory(p.join(temp.path, 'file_picker', '102'))
      ..createSync(recursive: true);
    const markup = '<link rel="stylesheet" href="demo.css"><img src="pic.png">';
    final main = mdx(mainDir, definitions: {'sample': markup});
    final media = mdx(mediaDir, utf16: true, resources: {
      r'\pic.png': [137, 80, 78, 71]
    });
    final css = File(p.join(cssDir.path, 'demo.css'))
      ..writeAsStringSync('p{color:red}');
    await store.importFiles([main, css.path, media], 'Picker');
    final entry = (await store.lookup('sample')).single;
    expect(entry.html, markup);
    expect(await store.resource(entry.dictionaryId!, 'demo.css'),
        utf8.encode('p{color:red}'));
    expect(await store.resource(entry.dictionaryId!, 'pic.png'),
        [137, 80, 78, 71]);
    expect([main, css.path, media].every((path) => File(path).existsSync()),
        isTrue);
  });

  test('old text-only databases stay readable without migration or HTML',
      () async {
    final main = mdx(temp, definitions: {'sample': '<p>旧词条</p>'});
    await store.importFiles([main], 'Old');
    final id = (await store.list()).single.id;
    final db = sqlite3.open(p.join(store.root, '$id.sqlite'));
    try {
      db.execute('ALTER TABLE entries DROP COLUMN html');
      db.execute('DROP TABLE resources');
    } finally {
      db.dispose();
    }
    final entry = (await store.lookup('sample')).single;
    expect(entry.definition, '旧词条');
    expect(entry.html, isNull);
    expect(await store.resource(id, 'pic.png'), isNull);
  });

  test(
      'MDX raw HTML and MDD image/audio/script resources survive import and redirects',
      () async {
    const markup =
        '<p>释义</p><img src="pic.png"><a href="sound://voice.wav">播放</a><script src="main.js"></script>';
    final main =
        mdx(temp, definitions: {'sample': markup, 'alias': '@@@LINK=sample'});
    final resources = mdx(temp, utf16: true, resources: {
      r'\pic.png': [137, 80, 78, 71],
      r'\voice.wav': [82, 73, 70, 70],
      r'\main.js': utf8.encode('document.body.append("动态释义");'),
    });
    await store.importFiles([main, resources], 'Media');
    final entry = (await store.lookup('alias')).single;
    expect(entry.html, markup);
    expect(entry.definition, contains('释义'));
    expect(await store.resource(entry.dictionaryId!, 'pic.png'),
        [137, 80, 78, 71]);
    expect(await store.resource(entry.dictionaryId!, 'missing.png'), isNull);
    expect(() => dictionaryResourcePath('../secret'),
        throwsA(isA<DictionaryFailure>()));
  });

  for (final looseFirst in [false, true]) {
    test('external CSS overrides MDD independent of order ($looseFirst)',
        () async {
      final main = mdx(temp);
      final media = mdx(temp, utf16: true, resources: {
        r'\style.css': utf8.encode('old'),
        r'\sound.mp3': [1, 2, 3],
      });
      final css = File(p.join(temp.path, 'style.css'))
        ..writeAsStringSync('new');
      await store.importFiles(
          [main, if (looseFirst) css.path, media, if (!looseFirst) css.path],
          'Enhanced');
      final id = (await store.list()).single.id;
      expect(await store.resource(id, 'style.css'), utf8.encode('new'));
      expect(await store.resource(id, 'sound.mp3'), [1, 2, 3]);
    });
  }

  test('MDD reads media past 1 GiB of decoded data and reports saved resources',
      () async {
    final media = mdx(temp, utf16: true, leadingMiB: 1025, resources: {
      r'\voice.mp3': [1, 2, 3],
      r'\image.jpg': [4, 5],
    });
    final progress = <int>[];
    await store.importFiles([mdx(temp), media], 'Large MDD',
        onResourceProgress: progress.add);
    final id = (await store.list()).single.id;
    expect(await store.resource(id, 'voice.mp3'), [1, 2, 3]);
    expect(await store.resource(id, 'image.jpg'), [4, 5]);
    expect(progress, [0, 2]);
  });

  test('large MDX, MDD and ZIP enforce independent file limits', () async {
    const gib = 1024 * 1024 * 1024;
    void resize(String path, int length) {
      final file = File(path).openSync(mode: FileMode.append);
      try {
        file.truncateSync(length);
      } finally {
        file.closeSync();
      }
    }

    final main = mdx(temp, definitions: {'sample': '<img src="pic.png">'});
    final media = mdx(temp, utf16: true, resources: {
      r'\pic.png': [137, 80, 78, 71]
    });
    // Sparse padding keeps these fixtures small on disk.
    resize(main, 256 * 1024 * 1024 + 1);
    resize(media, 2 * gib + 1);
    await store.importFiles([main, media], 'Large media');
    final id = (await store.list()).single.id;
    expect(await store.resource(id, 'pic.png'), [137, 80, 78, 71]);
    for (final (path, limit, code) in [
      (media, 4 * gib, 'mddSize'),
      (main, gib, 'mdxSize'),
      (p.join(temp.path, 'demo.zip'), 4 * gib, 'zipSize'),
    ]) {
      resize(path, limit + 1);
      await expectLater(
          store.importFiles(
              path == media ? [main, media] : [path], 'Too large'),
          throwsA(
              isA<DictionaryFailure>().having((e) => e.code, 'code', code)));
    }
    expect(await store.list(), hasLength(1));
    expect(await store.resource(id, 'pic.png'), [137, 80, 78, 71]);
  });

  test(
      'ZIP preserves nested loose CSS/images; failed resource import is atomic',
      () async {
    final file = mdx(temp, definitions: {'sample': '<img src="img/pic.png">'});
    final zip = Archive()
      ..addFile(ArchiveFile('dict/demo.mdx', File(file).lengthSync(),
          File(file).readAsBytesSync()))
      ..addFile(ArchiveFile('dict/img/pic.png', 4, [1, 2, 3, 4]))
      ..addFile(ArchiveFile('dict/css/main.css', 6, utf8.encode('p{a:b}')));
    final path = File(p.join(temp.path, 'test.zip'))
      ..writeAsBytesSync(ZipEncoder().encode(zip)!);
    await store.importFiles([path.path], 'ZIP');
    final id = (await store.list()).single.id;
    expect(await store.resource(id, 'img/pic.png'), [1, 2, 3, 4]);
    final bad = mdx(temp, utf16: true, resources: {
      '../escape.png': [1]
    });
    await expectLater(store.importFiles([file, bad], 'Bad'),
        throwsA(isA<DictionaryFailure>()));
    expect(await store.list(), hasLength(1));
    expect(await store.resource(id, 'img/pic.png'), [1, 2, 3, 4]);
  });

  test(
      'loopback document isolates requests, CSP, resource ranges and missing media',
      () async {
    final main = mdx(temp, definitions: {
      'sample':
          '<script>document.body.append("dynamic")</script><img src="pic.png">'
    });
    final media = mdx(temp, utf16: true, resources: {
      'pic.png': [1, 2, 3, 4]
    });
    await store.importFiles([main, media], 'Media');
    final document = await DictionaryDocument.open(
        store, (await store.lookup('sample')).single);
    final client = HttpClient();
    addTearDown(() async {
      client.close(force: true);
      await document.close();
    });
    final response = await (await client.getUrl(document.uri)).close();
    final csp = response.headers.value('Content-Security-Policy')!;
    expect(csp, contains('sandbox allow-scripts;'));
    expect(csp, isNot(contains('allow-same-origin')));
    expect(csp, contains("connect-src 'none'"));
    expect(await utf8.decoder.bind(response).join(),
        contains('document.body.append'));
    expect(document.allows(document.uri.replace(fragment: 'part')), true);
    expect(document.allows(Uri.parse('https://example.org/')), false);
    expect(document.allows(document.uri.resolve('pic.png')), false);
    final oldPath = documentPath;
    documentPath = temp.path;
    addTearDown(() => documentPath = oldPath);
    await getFontDir().create();
    await File(p.join(getFontDir().path, 'one.ttf')).writeAsBytes([4, 5, 6]);
    expect(document.selectFont('../one.ttf'), isNull);
    expect(document.selectFont('C:one.ttf'), isNull);
    expect(document.selectFont('device:one.ttf'), isNull);
    final fontUrl = document.selectFont('one.ttf')!;
    expect(fontUrl.toString(), isNot(contains('one.ttf')));
    expect(document.allows(fontUrl), isFalse);
    final fontResponse = await (await client.getUrl(fontUrl)).close();
    expect(fontResponse.statusCode, 200);
    expect(await fontResponse.expand((chunk) => chunk).toList(), [4, 5, 6]);
    expect(document.selectFont(''), isNull);
    final expired = await (await client.getUrl(fontUrl)).close();
    expect(expired.statusCode, 404);
    await expired.drain<void>();
    final req = await client.getUrl(document.uri.resolve('pic.png'));
    req.headers.set('Range', 'bytes=1-2');
    final pic = await req.close();
    expect(pic.statusCode, 206);
    expect(await pic.expand((bytes) => bytes).toList(), [2, 3]);
    for (final uri in [
      document.uri.resolve('missing.png'),
      document.uri.resolve('../secret')
    ]) {
      final missing = await (await client.getUrl(uri)).close();
      expect(missing.statusCode, 404);
      await missing.drain<void>();
    }
  });

  test(
      'render document preserves scripts but strips nested browsing and normalizes audio',
      () {
    final doc = dictionaryDocumentHtml(
        '<base href="https://evil.test"><iframe src="file:///secret"></iframe>'
        '<a href="sound://voice.wav">play</a><img src="\\img\\pic.png">'
        '<script>document.body.append("dynamic")</script>');
    expect(doc, contains('<audio controls="" preload="none" src="voice.wav">'));
    expect(doc, contains('src="img/pic.png"'));
    expect(doc, contains('document.body.append'));
    expect(doc, isNot(contains('<base')));
    expect(doc, isNot(contains('<iframe')));
    expect(doc, contains('min-height:0!important'));
    expect(doc, contains('margin:0!important'));
    expect(doc, contains('p{margin-block:.3em}'));
  });
}
