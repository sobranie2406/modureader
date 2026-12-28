import 'matched_reading_transport_check.dart';
import 'dart:convert';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:modu_reader/service/sync/immutable_sync_log.dart';
import 'package:modu_reader/service/sync/webdav_client.dart';
import 'package:modu_reader/service/sync/row_sync_engine.dart';
import 'package:modu_reader/service/sync/row_sync_store.dart';
import 'row_sync_test.dart' show fixture, noteRow, bookRow;

class _TestPaths extends PathProviderPlatform {
  @override
  Future<String?> getTemporaryPath() async => Directory.systemTemp.path;
}

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  late HttpServer server;
  late WebdavClient client;
  final files = <String, List<int>>{};
  final revisions = <String, int>{};
  final directories = <String>{};
  final calls = <String>[];
  var mode = 'strong';
  int? error;
  String? pageLink;
  String etag(String path) =>
      '"${mode == 'constant' ? 1 : mode == 'second-resolution' ? ((revisions[path] ?? 1) == 1 ? 100 : 101) : revisions[path] ?? 1}"';
  String props(String path, bool dir) =>
      '<d:response><d:href>$path${dir ? '/' : ''}</d:href>'
      '<d:propstat><d:prop><d:resourcetype>${dir ? '<d:collection/>' : ''}</d:resourcetype>'
      '<d:getcontentlength>${files[path]?.length ?? 0}</d:getcontentlength>'
      '<d:getlastmodified>Sat, 12 Sep 2026 00:00:00 GMT</d:getlastmodified>'
      '${mode == 'none' ? '' : '<d:getetag>${mode == 'weak' ? 'W/' : ''}${etag(path)}</d:getetag>'}'
      '</d:prop><d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response>';
  setUp(() async {
    files.clear();
    revisions.clear();
    directories.clear();
    calls.clear();
    mode = 'strong';
    error = null;
    pageLink = null;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    client = WebdavClient(
        url: 'http://127.0.0.1:${server.port}/library',
        username: 'test',
        password: 'test');
    server.listen((request) async {
      final path = request.uri.path.replaceFirst(RegExp(r'/$'), '');
      calls.add('${request.method} $path');
      final body = await request.fold<List<int>>([], (a, b) => a..addAll(b));
      final response = request.response;
      if (error != null) {
        response.statusCode = error!;
        await response.close();
        return;
      }
      switch (request.method) {
        case 'OPTIONS':
          response.statusCode =
              mode == 'file-options' && path.endsWith('.db') ? 405 : 200;
        case 'MKCOL':
          if (mode.startsWith('missing-parent') &&
              path.contains('/record-log-v1/') &&
              !directories.contains('/library/modu/record-log-v1')) {
            response.statusCode = 405;
            break;
          }
          response.statusCode = directories.add(path) ? 201 : 405;
          final parts = path.split('/');
          for (var i = 2; i < parts.length; i++) {
            directories.add(parts.take(i).join('/'));
          }
        case 'PUT':
          if (mode == 'no-put' ||
              (mode.startsWith('missing-parent') &&
                  path.contains('/record-log-v1/') &&
                  (mode == 'missing-parent-denied' ||
                      !directories.contains(
                          path.substring(0, path.lastIndexOf('/')))))) {
            response.statusCode = 405;
            break;
          }
          final stale = request.headers.value('if-match');
          final duplicate = request.headers.value('if-none-match') == '*' &&
              files.containsKey(path);
          final expected = etag(path);
          if (mode == 'reject-all' && stale != null) {
            response.statusCode = 412;
          } else if (mode == 'false-rejection' &&
              stale != null &&
              stale != expected) {
            files[path] = body;
            response.statusCode = 412;
          } else if (mode != 'ignored' &&
              (duplicate || stale != null && stale != expected)) {
            response.statusCode = 412;
          } else {
            files[path] = body;
            if (mode == 'delayed-journal' && path.endsWith('.db')) {
              response.statusCode = 405;
              break;
            }
            revisions[path] = (revisions[path] ?? 0) + 1;
            response.statusCode = 201;
          }
        case 'HEAD':
          response.statusCode = files.containsKey(path) ? 200 : 404;
          if (mode != 'none') {
            response.headers
                .set('etag', '${mode == 'weak' ? 'W/' : ''}${etag(path)}');
          }
        case 'GET':
          if (mode == 'delayed-journal' &&
              path.endsWith('.db') &&
              calls.where((call) => call == 'GET $path').length == 1) {
            response.statusCode = 404;
            break;
          }
          if (mode == 'all-gets-redirect' ||
              (mode == 'probe-redirect' && path.contains('/.sync-probes/'))) {
            response.statusCode = HttpStatus.found;
            response.headers
                .set(HttpHeaders.locationHeader, '/redirect-target');
            break;
          }
          if (mode == 'slow') {
            await Future<void>.delayed(const Duration(milliseconds: 550));
          }
          response.statusCode = files.containsKey(path) ? 200 : 404;
          if (files.containsKey(path)) response.add(files[path]!);
        case 'DELETE':
          files.remove(path);
          directories.remove(path);
          response.statusCode = 204;
        case 'PROPFIND':
          if (mode == 'denied-cover' && path == '/library/modu/data/cover') {
            response.statusCode = 401;
            response.headers.set('www-authenticate', 'Basic realm="test"');
            break;
          }
          if (!files.containsKey(path) && !directories.contains(path)) {
            response.statusCode = 404;
            break;
          }
          response.statusCode = 207;
          response.headers.contentType = ContentType('application', 'xml');
          var children = <String>[];
          if (request.headers.value('depth') == '1') {
            children = {...files.keys, ...directories}
                .where((p) =>
                    p.startsWith('$path/') &&
                    !p.substring(path.length + 1).contains('/'))
                .toList()
              ..sort();
            if (pageLink != null) {
              children = request.uri.query.isEmpty
                  ? children.take(1).toList()
                  : children.skip(1).toList();
              if (request.uri.query.isEmpty) {
                response.headers.set('link', pageLink!);
              }
            }
          }
          response.write(
              '<d:multistatus xmlns:d="DAV:">${props(path, directories.contains(path))}'
              '${children.map((p) => props(p, directories.contains(p))).join()}</d:multistatus>');
        default:
          response.statusCode = 405;
      }
      await response.close();
    });
  });
  tearDown(() => server.close(force: true));

  test('full test checks actual sync directories before writing a test file',
      () async {
    final previous = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _TestPaths();
    addTearDown(() => PathProviderPlatform.instance = previous);
    mode = 'denied-cover';
    await expectLater(
        client.testFullCapabilities(),
        throwsA(isA<DioException>()
            .having((e) => e.response?.statusCode, 'status', 401)));
    expect(
        calls,
        containsAllInOrder([
          'PROPFIND /library/modu/data/file',
          'PROPFIND /library/modu/data/cover'
        ]));
    expect(calls.every((call) => call.startsWith('PROPFIND ')), isTrue);

    mode = 'strong';
    await client.testFullCapabilities();
    expect(calls, contains('PUT /library/modu/.test/test.txt'));
    expect(files, isEmpty);
    expect(directories, isNot(contains('/library/modu/data/file')));
  });

  test('file OPTIONS 405 still requires a real PUT and verified GET', () async {
    final temp = await Directory.systemTemp.createTemp('modu-options-');
    addTearDown(() => temp.delete(recursive: true));
    final log = ImmutableSyncLog(client, temp, temp, durableDirectory: temp);
    mode = 'file-options';
    await client.ping();
    final digest = await log.publish([]);
    final path = '/library/modu/record-log-v1/${digest[0]}/$digest.db';
    expect(
        calls, containsAllInOrder(['OPTIONS $path', 'PUT $path', 'GET $path']));
    expect(await log.readPendingFiles(), isEmpty);
  });

  test('PUT 405 only acknowledges a byte-identical remote journal batch',
      () async {
    final temp = await Directory.systemTemp.createTemp('modu-pending-');
    addTearDown(() => temp.delete(recursive: true));
    final log = ImmutableSyncLog(client, temp, temp, durableDirectory: temp);
    mode = 'no-put';
    await client.ping();
    await expectLater(
        log.publish([]),
        throwsA(isA<DioException>()
            .having((e) => e.response?.statusCode, 'status', 405)));
    final entry = (await log.readPendingFiles()).entries.single;
    final path = '/library/modu/record-log-v1/${entry.key[0]}/${entry.key}';
    final bytes = await entry.value.readAsBytes();
    files[path] = [...bytes]..[0] ^= 1;
    await expectLater(log.resumePending(), throwsFormatException);
    expect(await entry.value.readAsBytes(), bytes);
    files[path] = bytes;
    expect(await log.resumePending(), isTrue);
    expect(await log.readPendingFiles(), isEmpty);
    expect(calls.where((c) => c == 'PUT $path'), hasLength(3));
    expect(calls.where((c) => c == 'GET $path'), hasLength(4));
    expect(calls.where((c) => c.startsWith('DELETE ')), isEmpty);
  });

  for (final scenario in [
    'missing-parent',
    'missing-parent-denied',
    'delayed-journal'
  ]) {
    test('WebDAV pending journal recovery: $scenario', () async {
      final temp = await Directory.systemTemp.createTemp('modu-recovery-');
      addTearDown(() => temp.delete(recursive: true));
      final log = ImmutableSyncLog(client, temp, temp, durableDirectory: temp);
      final refused = throwsA(isA<DioException>()
          .having((e) => e.requestOptions.method, 'method', 'PUT')
          .having((e) => e.response?.statusCode, 'status', 405));
      mode = 'no-put';
      await expectLater(log.publish([]), refused);
      final entry = (await log.readPendingFiles()).entries.single;
      final bytes = await entry.value.readAsBytes();
      const root = '/library/modu/record-log-v1';
      final shard = '$root/${entry.key[0]}';
      final path = '$shard/${entry.key}';
      directories.removeAll([root, shard]);
      calls.clear();
      mode = scenario;
      if (scenario == 'missing-parent-denied') {
        await expectLater(log.resumePending(), refused);
        expect(await entry.value.readAsBytes(), bytes);
      } else {
        expect(await log.resumePending(), isTrue);
        expect(await log.readPendingFiles(), isEmpty);
        expect(files[path], bytes);
      }
      if (scenario != 'delayed-journal') {
        expect(
            calls,
            containsAllInOrder([
              'PUT $path',
              'GET $path',
              'PROPFIND $shard',
              'MKCOL $root',
              'PROPFIND $root',
              'MKCOL $shard',
              'PROPFIND $shard',
              'PUT $path',
              'GET $path'
            ]));
      }
      expect(calls.where((c) => c == 'PUT $path'),
          hasLength(scenario == 'delayed-journal' ? 1 : 2));
      expect(calls.where((c) => c == 'GET $path'), hasLength(2));
      expect(calls.where((c) => c.startsWith('DELETE ')), isEmpty);
    });
  }

  test('metadata-only sync without strong ETags matches local books', () async {
    mode = 'none';
    await checkMatchedReadingTransport(client);
  });

  test('directory existence uses collection metadata, not child file size',
      () async {
    const directory = 'modu/data/file';
    directories.add('/library/$directory');
    for (final path in [directory, '$directory/']) {
      expect((await client.readProps(path))?.isDir, true);
      expect(await client.isExist(path), true);
    }
    expect(await client.readDir(directory), isEmpty);

    files['/library/$directory/.keep'] = [];
    files['/library/$directory/book.epub'] = [1, 2, 3];
    expect((await client.readProps(directory))?.isDir, true);
    final placeholder = await client.readProps('$directory/.keep');
    expect(placeholder?.isDir, false);
    expect(placeholder?.size, 0);
    expect((await client.readDir(directory)).map((f) => f.name).toSet(),
        {'.keep', 'book.epub'});
    expect(await client.readProps('modu/missing'), isNull);
  });

  test('removal addresses the exact book filename including URL characters',
      () async {
    const name = '中文 #100% %2F.epub';
    final relative = 'modu/data/file/$name';
    // Store the URL form used by the loopback server, as with ordinary PUT.
    final target = Uri.parse('http://localhost/library/'
            '${Uri.encodeComponent(relative).replaceAll('%2F', '/')}')
        .path;
    files[target] = [1, 2, 3];
    files['/library/modu/data/file/中文 '] = [4, 5, 6];
    await client.remove(relative);
    expect(calls, ['DELETE $target']);
    expect(files.containsKey(target), isFalse);
    expect(files['/library/modu/data/file/中文 '], [4, 5, 6]);
  });

  test('book listing and exact properties preserve literal filename characters',
      () async {
    const name = '中文 #100% %2F.epub';
    const relative = 'modu/data/file/$name';
    directories.add('/library/modu/data/file');
    final target = Uri.parse('http://localhost/library/'
            '${Uri.encodeComponent(relative).replaceAll('%2F', '/')}')
        .path;
    files[target] = [1, 2, 3];
    final entries = await client.readDir('modu/data/file');
    expect(entries.single.name, name);
    expect(entries.single.path, relative);
    final props = await client.readProps(relative);
    expect(props?.name, name);
    expect(props?.size, 3);
  });

  test('complete directory listing normalizes trailing slashes exactly once',
      () async {
    directories.add('/library/modu/data/file');
    files['/library/modu/data/file/test.epub'] = [1, 2];
    for (final path in [
      'modu/data/file',
      'modu/data/file/',
      '/modu/data/file//'
    ]) {
      final entries = await client.readSyncDirectory(path);
      expect(entries.single.path, 'modu/data/file/test.epub');
      expect(calls.last, 'PROPFIND /library/modu/data/file');
    }
  });

  test('ordinary book listing includes replacement on second page', () async {
    directories.add('/library/modu/data/file');
    files['/library/modu/data/file/old.epub'] = [1];
    files['/library/modu/data/file/replacement.epub'] = [2];
    pageLink = '</library/modu/data/file/?page=2>; rel="next"';
    final entries = await client.safeReadDir('modu/data/file');
    expect(entries.map((e) => e.name), ['old.epub', 'replacement.epub']);
    expect(calls.length, 2);
  });

  for (final value in [
    'strong',
    'none',
    'weak',
    'constant',
    'second-resolution',
    'ignored',
    'false-rejection',
    'reject-all'
  ]) {
    test('isolated HTTP capability check: $value', () async {
      mode = value;
      files['/library/modu/database8.db'] = utf8.encode('do-not-touch');
      expect(await client.supportsAtomicSyncWrites(), value == 'strong');
      expect(
          files, {'/library/modu/database8.db': utf8.encode('do-not-touch')});
      expect(calls.every((c) => !c.endsWith('/modu/database8.db')), isTrue);
      final count = calls.length;
      expect(await client.supportsAtomicSyncWrites(), value == 'strong');
      expect(calls.length, value == 'strong' ? greaterThan(count) : count);
    });
  }
  test('slow probes conservatively select journal mode', () async {
    mode = 'slow';
    expect(await client.supportsAtomicSyncWrites(), isFalse);
    expect(files, isEmpty);
  });
  test('positive capability is rechecked when server behavior changes',
      () async {
    expect(await client.supportsAtomicSyncWrites(), isTrue);
    mode = 'constant';
    expect(await client.supportsAtomicSyncWrites(), isFalse);
    expect(files, isEmpty);
  });
  for (final code in [401, 403, 503]) {
    test('HTTP $code cannot trigger capability downgrade', () async {
      error = code;
      await expectLater(client.supportsAtomicSyncWrites(), throwsA(anything));
      expect(files, isEmpty);
    });
  }
  test('complete directory pagination follows only the same origin and path',
      () async {
    directories.add('/library/modu/record-log-v1');
    directories.add('/library/modu/record-log-v1/ab');
    directories.add('/library/modu/record-log-v1/cd');
    pageLink = '</library/modu/record-log-v1/?page=2>; rel="next"';
    final entries = await client.readSyncDirectory('modu/record-log-v1');
    expect(entries.map((e) => e.name).toSet(), {'ab', 'cd'});
    expect(calls.length, 2);
    calls.clear();
    pageLink = '<https://example.invalid/steal>; rel="next"';
    await expectLater(
        client.readSyncDirectory('modu/record-log-v1'), throwsFormatException);
    expect(calls.length, 1);
    pageLink = '</library/elsewhere/?page=2>; rel="next"';
    await expectLater(
        client.readSyncDirectory('modu/record-log-v1'), throwsFormatException);
  });
  for (final value in ['none', 'ignored', 'probe-redirect', 'strong']) {
    test('real WebDAV engine round trip: $value', () async {
      mode = value;
      final temp = await Directory.systemTemp.createTemp('modu-http-sync-');
      final a = await fixture();
      final b = await fixture(bookId: 77);
      try {
        await a.insert('tb_notes', noteRow(1, 'desktop'));
        await RowSyncEngine(store: RowSyncStore(a), client: client, cache: temp)
            .synchronize();
        await b.insert('tb_notes', noteRow(77, 'phone'));
        await RowSyncEngine(store: RowSyncStore(b), client: client, cache: temp)
            .synchronize();
        await RowSyncEngine(store: RowSyncStore(a), client: client, cache: temp)
            .synchronize();
        expect((await a.query('tb_notes')).map((r) => r['content']).toSet(),
            {'desktop', 'phone'});
        expect(
            files.containsKey('/library/modu/database8.db'), value == 'strong');
        expect(files.keys.any((p) => p.contains('/record-log-v1/')),
            value != 'strong');
        if (value == 'probe-redirect') {
          expect(
              calls.any((call) =>
                  call.startsWith('GET ') && call.contains('/.sync-probes/')),
              isTrue);
          expect(calls, isNot(contains('GET /redirect-target')));
          expect(files.keys.any((p) => p.contains('/.sync-probes/')), isFalse);
        }
      } finally {
        await a.close();
        await b.close();
        await temp.delete(recursive: true);
      }
    });
  }

  test('a redirect on journal read-back still fails synchronization', () async {
    mode = 'all-gets-redirect';
    final temp = await Directory.systemTemp.createTemp('modu-http-sync-');
    addTearDown(() => temp.delete(recursive: true));
    final db = await fixture();
    addTearDown(db.close);
    await db.insert('tb_notes', noteRow(1, 'desktop'));

    await expectLater(
        RowSyncEngine(store: RowSyncStore(db), client: client, cache: temp)
            .synchronize(),
        throwsA(isA<DioException>()
            .having((error) => error.response?.statusCode, 'status', 302)
            .having((error) => error.requestOptions.uri.path, 'path',
                contains('/record-log-v1/'))));
    expect(calls, isNot(contains('GET /redirect-target')));
  });

  for (final value in ['none', 'weak', 'ignored', 'strong']) {
    test(
        'empty HTTP cloud and independent new devices discover subsequent books: $value',
        () async {
      mode = value;
      final temp =
          await Directory.systemTemp.createTemp('modu-http-bootstrap-');
      final a = await fixture(install: false);
      final b = await fixture(install: false);
      final secondClient = WebdavClient(
          url: 'http://127.0.0.1:${server.port}/library',
          username: 'test',
          password: 'test');
      try {
        for (final db in [a, b]) {
          await db.delete('tb_books');
          await db.transaction(RowSyncStore.install);
        }
        final ca = await Directory('${temp.path}/phone').create();
        final cb = await Directory('${temp.path}/tablet').create();
        Future<void> sync(
            Database db, WebdavClient connection, Directory cache) async {
          await RowSyncEngine(
                  store: RowSyncStore(db), client: connection, cache: cache)
              .synchronize();
        }

        expect(files, isEmpty);
        await a.insert(
            'tb_books', bookRow(1, md5: 'phone-first')..remove('id'));
        await sync(a, client, ca);
        await sync(b, secondClient, cb);
        expect(await b.query('tb_books', where: 'is_deleted=0'), hasLength(1));
        await b.insert(
            'tb_books', bookRow(2, md5: 'tablet-second')..remove('id'));
        await sync(b, secondClient, cb);
        await sync(a, client, ca);
        expect(await a.query('tb_books', where: 'is_deleted=0'), hasLength(2));
        await a.insert(
            'tb_books', bookRow(3, md5: 'phone-third')..remove('id'));
        await sync(a, client, ca);
        await sync(b, secondClient, cb);
        expect(await b.query('tb_books', where: 'is_deleted=0'), hasLength(3));
      } finally {
        await a.close();
        await b.close();
        await temp.delete(recursive: true);
      }
    });
  }

  for (final oldMode in ['none', 'weak', 'ignored']) {
    test('unchanged migrated data moves from $oldMode to verified strong ETag',
        () async {
      mode = oldMode;
      final temp = await Directory.systemTemp.createTemp('modu-migration-');
      final oldDevice = await fixture();
      final newDevice = await fixture(bookId: 77);
      try {
        await oldDevice.insert('tb_notes', noteRow(1, 'migration-note'));
        await RowSyncEngine(
                store: RowSyncStore(oldDevice), client: client, cache: temp)
            .synchronize();
        expect(files.keys.any((p) => p.contains('/record-log-v1/')), true);
        expect(files.containsKey('/library/modu/database8.db'), false);
        // Preserve every file byte and path. Only change the server's ETag
        // behavior and use a new connection, as when changing the endpoint.
        mode = 'strong';
        final migratedClient = WebdavClient(
            url: 'http://127.0.0.1:${server.port}/library',
            username: 'test',
            password: 'test');
        final freshCache = await Directory('${temp.path}/new-device').create();
        await RowSyncEngine(
                store: RowSyncStore(newDevice),
                client: migratedClient,
                cache: freshCache)
            .synchronize();
        expect((await newDevice.query('tb_notes')).single['content'],
            'migration-note');
        expect(files.containsKey('/library/modu/database8.db'), true);
        expect(files.keys.any((p) => p.contains('/record-log-v1/')), false);
      } finally {
        await oldDevice.close();
        await newDevice.close();
        await temp.delete(recursive: true);
      }
    });
  }
}
