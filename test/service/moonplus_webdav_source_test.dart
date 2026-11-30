import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modu_reader/service/remote_library/moonplus_webdav_source.dart';
import 'package:modu_reader/service/remote_library/webdav_library.dart';

const _root = '/webdav/Moon Books';
const _index = '$_root/.Moon+/books.sync';
const _deviceA = '11111111111111111111111111111111';
const _deviceB = '22222222222222222222222222222222';
const _devices = '$_root/.Moon+/Stats/devices';

class _DavFixture {
  _DavFixture(this.server, this.source);

  final HttpServer server;
  final MoonplusWebdavSource source;
  final requests = <(String, Uri, String?)>[];
  final responses = <String, Object>{};

  static Future<_DavFixture> start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final source = MoonplusWebdavSource(LibraryConnection(
      url: 'http://127.0.0.1:${server.port}$_root/',
      username: 'moon',
      password: 'test',
      allowHttp: true,
    ));
    final fixture = _DavFixture(server, source);
    server.listen((request) async {
      fixture.requests.add((
        request.method,
        request.uri,
        request.headers.value(HttpHeaders.authorizationHeader)
      ));
      final path = '/${request.uri.pathSegments.join('/')}';
      final value = fixture.responses[path];
      final output = request.response;
      if (value is int) {
        output.statusCode = value;
        if (value == 302) {
          output.headers.set(HttpHeaders.locationHeader, '/trap');
        }
      } else if (value == null) {
        output.statusCode = 404;
      } else {
        output.statusCode = request.method == 'PROPFIND' ? 207 : 200;
        output.headers.contentType = ContentType.binary;
        if (value is List<int>) {
          output.contentLength = value.length;
          output.add(value);
        } else {
          output.add(utf8.encode(value as String));
        }
      }
      try {
        await output.close();
      } on HttpException {
        // Limits and cancelled requests may close the response before the body.
      }
    });
    addTearDown(() async {
      source.close();
      await server.close(force: true);
    });
    return fixture;
  }

  Future<Map<String, Object?>> read(String kind,
          {String? path, int offset = 0}) =>
      source.read(
          kind: kind, path: path, offset: offset, cancel: CancelToken());
}

String _deviceListing() {
  String entry(String location) {
    return '<d:response><d:href>${Uri(path: location)}</d:href>'
        '<d:propstat><d:status>HTTP/1.1 200 OK</d:status><d:prop>'
        '<d:resourcetype><d:collection/></d:resourcetype>'
        '</d:prop></d:propstat></d:response>';
  }

  return '<d:multistatus xmlns:d="DAV:">'
      '${entry('$_devices/$_deviceA/')}${entry('$_devices/$_deviceB/')}'
      '${entry('/outside/$_deviceA/')}${entry('$_devices/invalid/')}'
      '</d:multistatus>';
}

void main() {
  test('decodes a compressed catalog once and pages without splitting emoji',
      () async {
    final fixture = await _DavFixture.start();
    final catalog = '${'a' * 7999}📖${'b' * 12000}';
    fixture.responses[_index] = zlib.encode(utf8.encode(catalog));
    var restored = '';
    int? offset = 0;
    while (offset != null) {
      final page = await fixture.read('index', offset: offset);
      restored += page['text'] as String;
      offset = page['nextOffset'] as int?;
      if (restored.length < 8000) expect(offset, 7999);
    }
    expect(restored, catalog);
    expect(fixture.requests.single.$1, 'GET');
    expect(fixture.requests.single.$3,
        'Basic ${base64Encode(utf8.encode('moon:test'))}');
  });

  test('accepts a gzip catalog and strips the UTF-8 BOM', () async {
    final fixture = await _DavFixture.start();
    const catalog = '[{"filename":"书.epub"}]';
    fixture.responses[_index] = gzip.encode(utf8.encode('\uFEFF$catalog'));

    expect(await fixture.read('index'), {
      'text': catalog,
      'nextOffset': null,
    });
    expect(fixture.requests.single.$1, 'GET');
  });

  test('rejects gzip catalogs beyond the decoded size limit', () async {
    final fixture = await _DavFixture.start();
    fixture.responses[_index] = gzip.encode(List.filled(256 * 1024 + 1, 65));

    expect(await fixture.read('index'), {'status': 'too-large'});
    expect(fixture.requests.single.$1, 'GET');
  });

  test('reads only bounded sidecars and preserves literal filename characters',
      () async {
    final fixture = await _DavFixture.start();
    const path = 'folder/书 #100%.epub';
    fixture.responses['$_root/.Moon+/Cache/书 #100%.epub.po'] =
        '1700000000*1:10%';
    fixture.responses['$_root/$path'] = [0, 1, 2];
    final staging = await Directory.systemTemp.createTemp('modu-moon-test-');
    addTearDown(() => staging.delete(recursive: true));
    final target = File('${staging.path}/sample.epub');
    final cancelled = CancelToken()..cancel();
    await expectLater(fixture.source.downloadBook(path, target, cancelled),
        throwsA(isA<DioException>()));

    for (final bad in [
      '../book.epub',
      'dir/../book.epub',
      '/book.epub',
      r'dir\book.epub',
      'C:/book.epub',
      '.Moon+/book.epub',
      'folder/script.js'
    ]) {
      await expectLater(
          fixture.read('progress', path: bad), throwsFormatException);
    }
    expect(fixture.requests, isEmpty);
    expect((await fixture.read('progress', path: path))['text'],
        '1700000000*1:10%');
    expect((await fixture.read('notes', path: path))['text'], '');
    await fixture.source.downloadBook(path, target, CancelToken());
    expect(await target.readAsBytes(), [0, 1, 2]);
    expect(fixture.requests.every((request) => request.$1 == 'GET'), isTrue);
    expect(
        fixture.requests.every(
            (request) => !request.$2.hasQuery && !request.$2.hasFragment),
        isTrue);
    expect(fixture.requests.last.$2.pathSegments.last, '书 #100%.epub');
    await expectLater(
        fixture.read('progress', path: 'another.epub'), throwsFormatException);
  });

  test('redirects and denied optional resources are errors, never 404s',
      () async {
    final fixture = await _DavFixture.start();
    fixture.responses[_index] = 302;
    fixture.responses['$_root/.Moon+/Notes/book.epub.json'] = 403;
    for (final (kind, path, code) in [
      ('index', null, 302),
      ('notes', 'book.epub', 403),
    ]) {
      await expectLater(
          fixture.read(kind, path: path),
          throwsA(isA<DioException>()
              .having((e) => e.response?.statusCode, 'HTTP status', code)));
    }
    expect(fixture.requests.length, 2);
    expect(fixture.requests.map((request) => request.$2.path),
        isNot(contains('/trap')));
  });

  test(
      'catalog decompression and declared body sizes are independently bounded',
      () async {
    final fixture = await _DavFixture.start();
    fixture.responses[_index] = zlib.encode(List.filled(256 * 1024 + 1, 65));
    fixture.responses['$_root/.Moon+/Notes/book.epub.json'] =
        List<int>.filled(256 * 1024 + 1, 65);
    expect(await fixture.read('index'), {'status': 'too-large'});
    expect(await fixture.read('notes', path: 'book.epub'),
        {'status': 'too-large'});
    expect(fixture.requests.length, 2);
  });

  test('reads known legacy and per-device stats layouts scoped to one filename',
      () async {
    final fixture = await _DavFixture.start();
    const path = 'folder/书.epub';
    final hash = md5.convert(utf8.encode(path));
    fixture.responses['$_devices/'] = _deviceListing();
    fixture.responses['$_root/.Moon+/Stats/stats.json'] = jsonEncode([
      {'filename': path, 'source': 'legacy'},
      {'filename': 'another.epub', 'source': 'unrelated'}
    ]);
    fixture.responses['$_root/.Moon+/Stats/books/$hash.json'] = jsonEncode([
      {'filename': '书.epub', 'source': 'shared'}
    ]);
    fixture.responses['$_devices/$_deviceA/books/$hash.json'] = jsonEncode([
      {'filename': path, 'source': 'current'}
    ]);
    fixture.responses['$_devices/$_deviceB/$hash.json'] = jsonEncode([
      {'filename': path, 'source': 'old-device'}
    ]);
    final response = await fixture.read('stats', path: path);
    final stats = jsonDecode(response['text'] as String) as List<dynamic>;
    expect(stats.map((row) => row['source']),
        unorderedEquals(['legacy', 'shared', 'current', 'old-device']));
    expect(fixture.requests.where((request) => request.$1 == 'PROPFIND').length,
        1);
    expect(fixture.requests.length, 6);
    expect(
        fixture.requests.every((request) =>
            request.$2.pathSegments.take(2).join('/') == 'webdav/Moon Books'),
        isTrue);
  });
}
