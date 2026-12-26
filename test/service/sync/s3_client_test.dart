import 'matched_reading_transport_check.dart';
import 'dart:convert';
import 'dart:io';
import 'package:modu_reader/service/remote_library/s3_library.dart';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:modu_reader/service/sync/s3_client.dart';
import 'package:modu_reader/service/sync/s3_config.dart';
import 'package:modu_reader/service/sync/s3_signer.dart';
import 'package:modu_reader/service/sync/row_sync_engine.dart';
import 'package:modu_reader/service/sync/row_sync_store.dart';
import 'package:modu_reader/service/sync/immutable_sync_log.dart';
import 'row_sync_test.dart' show fixture, noteRow;

Map<String, dynamic> configuration([Map<String, dynamic> extra = const {}]) => {
      'endpoint': 'https://s3.amazonaws.com',
      'bucket': 'examplebucket',
      'region': 'us-east-1',
      'remoteRoot': 'Books/中文',
      'accessKeyId': 'AKIDEXAMPLE',
      'secretAccessKey': 'test-secret',
      ...extra,
    };

/// Isolated wire-protocol fixture. No real cloud credentials/data involved.
class S3Fixture {
  late HttpServer server;
  final objects = <String, List<int>>{};
  final calls = <String>[];
  String? listingOverride;
  int? failure;
  int pageSize = 2;
  bool corruptDownload = false;
  bool markerProbeReportsComplete = false;
  bool formEncodedNames = false;
  bool literalPrefix = false;
  bool brokenEncodedSecondPage = false;
  bool omitProbeObject = false;
  final listQueries = <Map<String, String>>[];
  String xml(String text) => const HtmlEscape().convert(text);
  Future<void> start() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final path = request.uri.pathSegments.skip(1).join('/');
      calls.add('${request.method} $path');
      final response = request.response;
      if (failure != null) {
        response.statusCode = failure!;
        response.headers.set('retry-after', '120');
        if (failure == 302) {
          response.headers
              .set('location', 'https://never-follow.example/private');
        }
        response.write('sensitive-response-body');
        await response.close();
        return;
      }
      if (request.headers.value('authorization') == null) {
        response.statusCode = 403;
        await response.close();
        return;
      }
      if (request.method == 'GET' &&
          request.uri.queryParameters.containsKey('prefix')) {
        listQueries.add(Map.of(request.uri.queryParameters));
        if (listingOverride != null) {
          response.write(listingOverride);
          await response.close();
          return;
        }
        final prefix = request.uri.queryParameters['prefix']!;
        final encoded = request.uri.queryParameters['encoding-type'] == 'url';
        String encodeName(String value) => !encoded
            ? value
            : formEncodedNames
                ? Uri.encodeQueryComponent(value)
                : s3Encode(value);
        final entries = <String, bool>{};
        for (final key in objects.keys.where((key) => key.startsWith(prefix))) {
          final rest = key.substring(prefix.length);
          if (rest.isEmpty) {
            entries[key] = false;
            continue;
          }
          final slash = rest.indexOf('/');
          entries[slash < 0 ? key : '$prefix${rest.substring(0, slash + 1)}'] =
              slash >= 0;
        }
        if (omitProbeObject && prefix.endsWith('/.test/')) entries.clear();
        final keys = entries.keys.toList()..sort();
        final continuation = request.uri.queryParameters['continuation-token'];
        final marker = request.uri.queryParameters['marker'];
        final start = continuation != null
            ? int.parse(continuation.split('+')[1].split('/')[0])
            : marker == null
                ? 0
                : keys.indexOf(marker) + 1;
        if (marker != null) expect(keys, contains(marker));
        final limit = int.parse(request.uri.queryParameters['max-keys']!)
            .clamp(1, pageSize);
        final page = keys.skip(start).take(limit).toList();
        // RainYun can report a marker-only max-keys=1 probe as complete,
        // even when a normal directory listing contains more children.
        final markerOnlyProbe = markerProbeReportsComplete &&
            request.uri.queryParameters['max-keys'] == '1' &&
            page.length == 1 &&
            page.single == prefix;
        final more = !markerOnlyProbe && start + page.length < keys.length;
        response.write(
            '<ListBucketResult xmlns="http://s3.amazonaws.com/doc/2006-03-01/">'
            '<Prefix>${xml(literalPrefix ? prefix : encodeName(prefix))}</Prefix>'
            '${encoded ? '<EncodingType>url</EncodingType>' : ''}'
            '<IsTruncated>$more</IsTruncated>');
        for (final key in page) {
          if (entries[key]!) {
            response.write(
                '<CommonPrefixes><Prefix>${xml(encodeName(key))}</Prefix></CommonPrefixes>');
          } else {
            response.write(
                '<Contents><Key>${xml(encoded && brokenEncodedSecondPage && start > 0 ? 'bad%' : encodeName(key))}</Key><Size>${objects[key]!.length}</Size>'
                '<ETag>"${md5.convert(objects[key]!)}"</ETag></Contents>');
          }
        }
        if (more) {
          response.write(
              '<NextContinuationToken>page+${start + page.length}/=</NextContinuationToken><NextMarker>${xml(encodeName(page.last))}</NextMarker>');
        }
        response.write('</ListBucketResult>');
      } else if (request.method == 'PUT') {
        final bytes =
            await request.fold<List<int>>([], (all, b) => all..addAll(b));
        expect(request.headers.contentLength, bytes.length);
        expect(request.headers.value('transfer-encoding'), isNull);
        if (request.headers.value('x-amz-content-sha256')
            case final String hash) {
          expect(hash, sha256.convert(bytes).toString());
        }
        if (request.headers.value('content-md5') case final String hash) {
          expect(hash, base64Encode(md5.convert(bytes).bytes));
        }
        if (request.headers.value('if-none-match') == '*' &&
            objects.containsKey(path)) {
          response.statusCode = 412;
        } else {
          objects[path] = bytes;
        }
      } else if (request.method == 'DELETE') {
        objects.remove(path);
        response.statusCode = 204;
      } else if (!objects.containsKey(path)) {
        response.statusCode = 404;
      } else {
        var bytes = objects[path]!;
        if (corruptDownload) bytes = [1, 2, 3];
        response.headers.set('etag', '"${md5.convert(bytes)}"');
        response.contentLength = bytes.length;
        if (request.method != 'HEAD') response.add(bytes);
      }
      await response.close();
    });
  }

  S3SyncClient client([Map<String, dynamic> extra = const {}]) =>
      S3SyncClient(configuration({
        'endpoint': 'http://127.0.0.1:${server.port}',
        'allowInsecure': true,
        ...extra,
      }));
}

void main() {
  for (final prefix in ['', '书库/Books']) {
    test(
        'read-only S3 library lists pages and downloads under "$prefix" without writes',
        () async {
      final fixture = S3Fixture();
      await fixture.start();
      addTearDown(() => fixture.server.close(force: true));
      final config = fixture
          .client({'remoteRoot': prefix.isEmpty ? 'modu' : prefix}).config
        ..['remoteRoot'] = prefix;
      final key = prefix.isEmpty ? '' : '$prefix/';
      fixture.objects.addAll({
        '${key}A/中文 +#.pdf': [1, 2, 3],
        '${key}B.txt': [4],
        '${key}C.epub': [5]
      });
      final library = S3Library(config);
      addTearDown(library.close);
      final entries = await library.list(library.root);
      expect(entries.map((e) => e.name), ['A', 'B.txt', 'C.epub']);
      final book = (await library.list(entries.first.uri)).single;
      expect(book.name, '中文 +#.pdf');
      final temp = await Directory.systemTemp.createTemp('s3-library');
      addTearDown(() => temp.delete(recursive: true));
      final file = File('${temp.path}/test.pdf');
      await library.download(book, file, CancelToken(), (_, __) {});
      expect(await file.readAsBytes(), [1, 2, 3]);
      expect(library.contains(Uri.parse('s3://otherbucket/x')), false);
      expect(library.contains(library.root.resolve('bad%2Fname')), false);
      final readonly = S3SyncClient(config, library: true);
      addTearDown(readonly.close);
      await readonly.ping();
      await expectLater(
          readonly.uploadFile(file.path, 'modu/test.pdf'), throwsStateError);
      await expectLater(readonly.remove('modu/test.pdf'), throwsStateError);
      expect(fixture.calls, everyElement(startsWith('GET ')));
      if (prefix.isEmpty) expect(() => S3Config(config), throwsFormatException);
    });
  }
  test('literal listing names are scoped to RainYun only', () {
    for (final host in ['cn-nb1.rains3.com', '19216811.cn-nb1.rains3.com']) {
      expect(
          S3Config(configuration({'endpoint': 'https://$host'}))
              .useEncodedListingNames,
          false);
    }
    expect(
        S3Config(configuration({'provider': 'rainyun'})).useEncodedListingNames,
        false);
    for (final host in [
      's3.amazonaws.com',
      'notrains3.com',
      'rains3.com.example.org'
    ]) {
      expect(
          S3Config(configuration({'endpoint': 'https://$host'}))
              .useEncodedListingNames,
          true);
    }
  });
  test(
      'V4 agrees with official @smithy/signature-v4 for Unicode and query tokens',
      () {
    final config = S3Config(configuration({
      'endpoint': 'https://s3.amazonaws.com',
      'addressing': 'virtual',
      'sessionToken': 'test-token'
    }));
    // Independently generated by AWS @smithy/signature-v4, uriEscapePath=false.
    for (final entry in {
      'test.txt':
          '60bc77b8755eff3b4eba934e73c080981dab0e63a99ba6359df961df04e6cd4c',
      'modu/中文 +%?.txt':
          '92c3d61de9a91abaf8bcc4ff32d8eabc2a651bbd6be444da435633e7705b8df6',
    }.entries) {
      final uri = s3Uri(config, entry.key,
          {'prefix': '中文/+%', 'continuation-token': 'a+b/='});
      final headers = signS3Request(
          config: config,
          method: 'GET',
          uri: uri,
          key: entry.key,
          payloadHash: sha256.convert([]).toString(),
          now: DateTime.utc(2026, 10, 7, 1, 2, 3));
      expect(headers['authorization'], endsWith('Signature=${entry.value}'));
    }
  });
  test('V2 matches the published AWS S3 GET example', () {
    final config = S3Config(configuration({
      'signature': 'v2',
      'bucket': 'johnsmith',
      'accessKeyId': 'AKIAIOSFODNN7EXAMPLE',
      'secretAccessKey': 'wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY'
    }));
    final headers = signS3Request(
        config: config,
        method: 'GET',
        uri: Uri.parse('https://johnsmith.s3.amazonaws.com/photos/puppy.jpg'),
        key: 'photos/puppy.jpg',
        payloadHash: '',
        now: DateTime.utc(2007, 3, 27),
        headers: {'date': 'Tue, 27 Mar 2007 19:36:42 +0000'});
    expect(headers['authorization'],
        'AWS AKIAIOSFODNN7EXAMPLE:bWq2s1WEIj+Ydj0vQ697zp+IXMU=');
  });
  test('provider addressing and path boundaries preserve case', () {
    for (final preset
        in S3Preset.values.where((p) => p.addressing == 'virtual')) {
      final config = S3Config(configuration(
          {'endpoint': preset.endpoint, 'addressing': preset.addressing}));
      expect(s3Uri(config, config.key('modu/data/书 %.epub'), {}).host,
          startsWith('examplebucket.'));
    }
    final config = S3Config(configuration());
    expect(config.key('/modu/A%2F.epub'), 'Books/中文/A%2F.epub');
    expect(config.logicalPath('Books/中文/A%2F.epub'), 'modu/A%2F.epub');
    for (final bad in [
      'modu/../x',
      'other/x',
      'modu//x',
      'modu/./x',
      'modu/\\x'
    ]) {
      expect(() => config.key(bad), throwsFormatException);
    }
    expect(() => config.logicalPath('Books/中文-other/x'), throwsFormatException);
    expect(() => S3Config(configuration({'endpoint': 'http://example.com'})),
        throwsFormatException);
    expect(
        () => S3Config(
            configuration({'endpoint': 'https://user:secret@example.com'})),
        throwsFormatException);
  });

  group('HTTP and sync integration', () {
    late S3Fixture server;
    late Directory temp;
    setUp(() async {
      server = S3Fixture();
      await server.start();
      temp = await Directory.systemTemp.createTemp('modu-s3-test-');
    });
    tearDown(() async {
      await server.server.close(force: true);
      await temp.delete(recursive: true);
    });
    test('metadata-only sync matches local books using S3 objects', () async {
      await checkMatchedReadingTransport(server.client());
    });

    test('V1/V2 complete pagination, virtual directories and special names',
        () async {
      for (final name in [
        '一 +%.epub',
        'two.pdf',
        'three.txt',
        'four.md',
        'five.mobi'
      ]) {
        server.objects['Books/中文/data/file/$name'] = [1, 2, 3];
      }
      for (final version in ['v1', 'v2']) {
        final client = server.client({'listVersion': version});
        final files = await client.readSyncDirectory('modu/data/file');
        expect(files.length, 5);
        expect(files.map((f) => f.name), contains('一 +%.epub'));
        expect((await client.readProps('modu/data/file'))?.isDir, true);
        expect(await client.safeReadDir('modu/empty'), isEmpty);
      }
    });
    test('RustFS literal prefix keeps encoded keys and pagination intact',
        () async {
      server.literalPrefix = true;
      final names = {
        '中文.epub',
        '全角　空格.txt',
        'a b.txt',
        'a+b.txt',
        'a%.txt',
        'a%20b.txt',
        'a%2Fb.txt'
      };
      for (final root in ['Books/中文 +%', 'Books/a%20b', 'Books/a%2Fb']) {
        server.objects.clear();
        for (final name in names) {
          server.objects['$root/data/file/$name'] = utf8.encode(name);
        }
        server.objects['$root/子目录 +%/child'] = [1];
        for (final version in ['v1', 'v2']) {
          final client =
              server.client({'remoteRoot': root, 'listVersion': version});
          final files = await client.readDir('modu/data/file');
          expect(files.map((f) => f.name).toSet(), names);
          expect((await client.readDir('modu')).map((f) => f.name),
              contains('子目录 +%'));
          for (final file in files) {
            await client.downloadFile(file.path!, '${temp.path}/result');
            expect(await File('${temp.path}/result').readAsString(), file.name);
          }
        }
      }
      expect(
          server.listQueries.every((q) => q['encoding-type'] == 'url'), true);
    });

    test('invalid encoding on page two restarts once from the first page',
        () async {
      server.brokenEncodedSecondPage = true;
      final names = {'a b.txt', 'a+b.txt', 'a%20b.txt', 'a%2Fb.txt', '中文%.txt'};
      for (final name in names) {
        server.objects['Books/中文/$name'] = [1];
      }
      for (final version in ['v1', 'v2']) {
        server.listQueries.clear();
        final files =
            await server.client({'listVersion': version}).readDir('modu');
        expect(files.map((f) => f.name).toSet(), names);
        final literal = server.listQueries
            .where((q) => !q.containsKey('encoding-type'))
            .toList();
        expect(literal.length, 3);
        expect(literal.first.containsKey('marker'), false);
        expect(literal.first.containsKey('continuation-token'), false);
        expect(
            server.listQueries.where((q) => q['encoding-type'] == 'url').length,
            2);
      }
    });

    test('invalid encoding that persists fails without exposing object names',
        () async {
      server.listingOverride = '<ListBucketResult><Prefix>Books/中文/</Prefix>'
          '<EncodingType>url</EncodingType><IsTruncated>false</IsTruncated>'
          '<Contents><Key>private-secret%</Key><Size>1</Size></Contents></ListBucketResult>';
      await expectLater(
          server.client().readDir('modu'),
          throwsA(isA<FormatException>().having((e) => e.toString(),
              'safe error', isNot(contains('private-secret')))));
      expect(server.listQueries.length, 2);
    });

    test('capability check detects missing listing and cleans its own probe',
        () async {
      server.omitProbeObject = true;
      server.objects['outside/untouched'] = [1];
      await expectLater(
          server.client().testFullCapabilities(), throwsFormatException);
      expect(server.objects.keys, ['outside/untouched']);
    });

    test('RainYun listings preserve spaces, literal plus and percent names',
        () async {
      server.formEncodedNames = true;
      final names = {
        'a b.png',
        'a+b.png',
        'a%20b.png',
        'a%2Bb.png',
        '中文 +%&.png'
      };
      for (final root in ['Books/中文', 'Books/中文 folder+%']) {
        server.objects.clear();
        server.objects['$root/data/cover/'] = [];
        for (final name in names) {
          server.objects['$root/data/cover/$name'] = utf8.encode(name);
        }
        server.objects['$root/folder +%/child'] = [1];
        for (final version in ['v1', 'v2']) {
          final client = server.client({
            'provider': 'rainyun',
            'remoteRoot': root,
            'listVersion': version
          });
          final listing = await client.readDir('modu/data/cover');
          expect(listing.map((f) => f.name).toSet(), names);
          expect((await client.readProps('modu/data/cover'))?.isDir, true);
          expect((await client.readDir('modu')).map((f) => f.name),
              contains('folder +%'));
          for (final entry in listing) {
            expect((await client.readProps(entry.path!))?.size, entry.size);
            final destination = '${temp.path}/download';
            await client.downloadFile(entry.path!, destination);
            expect(await File(destination).readAsString(), entry.name);
          }
        }
      }
    });
    test('capability probe cleans only its own object, streamed round trip',
        () async {
      final client = server.client();
      server.objects['outside/untouched'] = [4];
      await client.testFullCapabilities();
      expect(server.objects.keys, ['outside/untouched']);
      for (final signature in ['v4', 'v2']) {
        final c = server.client({'signature': signature});
        final input = File('${temp.path}/input');
        await input.writeAsBytes(List.generate(100000, (i) => i % 256));
        await c.uploadFile(input.path, 'modu/data/file/中文 +%.epub');
        final output = '${temp.path}/output';
        await c.downloadFile('modu/data/file/中文 +%.epub', output);
        expect(await File(output).readAsBytes(), await input.readAsBytes());
        await expectLater(
            c.uploadFile(input.path, 'modu/data/file/中文 +%.epub',
                replace: false),
            throwsA(isA<DioException>()));
      }
      expect(await client.supportsAtomicSyncWrites(), false);
      expect(() => client.uploadFileConditionally('', 'modu/database8.db'),
          throwsUnsupportedError);
    });
    test('a directory marker on the first page cannot hide real children',
        () async {
      server.objects['Books/中文/data/file/'] = [];
      server.objects['Books/中文/data/file/book.pdf'] = [1, 2, 3];
      for (final version in ['v1', 'v2']) {
        final client = server.client({'listVersion': version});
        expect((await client.readProps('modu/data/file/'))?.isDir, true);
        expect(
            (await client.readDir('modu/data/file')).single.name, 'book.pdf');
      }
    });
    test('RainYun marker-only probes still identify populated directories',
        () async {
      server.markerProbeReportsComplete = true;
      server.objects['Books/中文/data/file/'] = [];
      for (final name in ['one.pdf', 'two.epub', '中文.txt']) {
        server.objects['Books/中文/data/file/$name'] = [1, 2, 3];
      }
      for (final version in ['v1', 'v2']) {
        final client = server.client({'listVersion': version});
        for (final path in ['modu/data/file', 'modu/data/file/']) {
          expect((await client.readProps(path))?.isDir, true);
          expect(await client.isExist(path), true);
          final files = await client.readDir(path);
          expect(files.map((f) => f.name).toSet(),
              {'one.pdf', 'two.epub', '中文.txt'});
          expect(files.every((f) => f.isDir == false), true);
        }
      }
    });
    test('empty marked directories exist but markers are never listed as files',
        () async {
      server.objects['Books/中文/'] = [];
      server.objects['Books/中文/empty/'] = [];
      server.objects['Books/中文/zero.txt'] = [];
      for (final version in ['v1', 'v2']) {
        final client = server.client({'listVersion': version});
        for (final path in ['modu', 'modu/empty', 'modu/empty/']) {
          expect((await client.readProps(path))?.isDir, true);
        }
        expect(await client.readDir('modu/empty'), isEmpty);
        expect(await client.readProps('modu/missing'), isNull);
        expect(await client.readProps('modu/missing/'), isNull);
        final file = await client.readProps('modu/zero.txt');
        expect(file?.isDir, false);
        expect(file?.size, 0);
        expect((await client.readDir('modu')).map((f) => f.name).toSet(),
            {'empty', 'zero.txt'});
      }
    });
    test('errors, redirects, malformed and truncated lists fail closed',
        () async {
      for (final status in [403, 404, 302, 503]) {
        server.failure = status;
        final client = server.client();
        await expectLater(client.readDir('modu'), throwsA(isA<DioException>()));
        try {
          await client.readDir('modu');
        } on DioException catch (e) {
          expect(e.toString(), isNot(contains('test-secret')));
          expect(e.toString(), isNot(contains('sensitive-response-body')));
          expect(e.requestOptions.headers, isEmpty);
        }
      }
      server.failure = null;
      for (final xml in [
        '<Error><Code>Denied</Code></Error>',
        '<ListBucketResult><Prefix>Books/中文/</Prefix><IsTruncated>true</IsTruncated></ListBucketResult>',
        '<ListBucketResult><Prefix>wrong/</Prefix><IsTruncated>false</IsTruncated></ListBucketResult>'
      ]) {
        server.listingOverride = xml;
        await expectLater(
            server.client().readDir('modu'), throwsFormatException);
      }
    });
    test(
        'failed download preserves existing local file and cooldown avoids retry requests',
        () async {
      final output = File('${temp.path}/output');
      await output.writeAsString('keep-me');
      server.failure = 503;
      final client = server.client();
      await expectLater(client.downloadFile('modu/data/file/a', output.path),
          throwsA(isA<DioException>()));
      await expectLater(client.ping(), throwsA(isA<DioException>()));
      expect(server.calls.length, 1);
      expect(await output.readAsString(), 'keep-me');
      expect((await temp.list().toList()).length, 1);
    });
    test(
        'two devices merge book notes through real S3 HTTP without shared DB overwrite',
        () async {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      final a = await fixture();
      final b = await fixture(bookId: 77);
      try {
        final sa = RowSyncStore(a), sb = RowSyncStore(b);
        await a.insert('tb_notes', noteRow(1, 'desktop'));
        await b.insert('tb_notes', noteRow(77, 'phone'));
        Future<void> sync(RowSyncStore store) async {
          await RowSyncEngine(
                  store: store, client: server.client(), cache: temp)
              .synchronize();
        }

        await sync(sa);
        server.markerProbeReportsComplete = true;
        server.objects['Books/中文/record-log-v1/'] = [];
        await sync(sb);
        await sync(sa);
        expect((await a.query('tb_notes')).map((r) => r['content']).toSet(),
            {'desktop', 'phone'});
        expect(
            server.calls.where(
                (s) => s.startsWith('PUT ') && s.endsWith('/database8.db')),
            isEmpty);
        final pendingA = ImmutableSyncLog(server.client(), temp, temp,
                durableDirectory: temp)
            .pending
            .path;
        final pendingB = ImmutableSyncLog(
                server.client({'bucket': 'other-bucket'}), temp, temp,
                durableDirectory: temp)
            .pending
            .path;
        final pendingC = ImmutableSyncLog(
                server.client({'remoteRoot': 'Other'}), temp, temp,
                durableDirectory: temp)
            .pending
            .path;
        expect({pendingA, pendingB, pendingC}.length, 3);
      } finally {
        await a.close();
        await b.close();
      }
    });
    test(
        'corrupt remote records do not erase local records or publish an empty library',
        () async {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      final a = await fixture();
      final b = await fixture(bookId: 77);
      try {
        await a.insert('tb_notes', noteRow(1, 'cloud-note'));
        await RowSyncEngine(
                store: RowSyncStore(a), client: server.client(), cache: temp)
            .synchronize();
        await b.insert('tb_notes', noteRow(77, 'local-note'));
        final localBefore = await b.query('tb_notes');
        // A second device must not share the first device's verified cache.
        final phoneCache = await Directory('${temp.path}/phone').create();
        final previousObjects = Map<String, List<int>>.from(server.objects);
        server.calls.clear();
        server.corruptDownload = true;
        await expectLater(
            RowSyncEngine(
                    store: RowSyncStore(b),
                    client: server.client(),
                    cache: phoneCache)
                .synchronize(),
            throwsA(anything));
        expect(await b.query('tb_notes'), localBefore);
        expect(
            server.calls
                .where((s) => s.startsWith('PUT ') || s.startsWith('DELETE ')),
            isEmpty);
        expect(server.objects, previousObjects);
      } finally {
        await a.close();
        await b.close();
      }
    });
  });
}
