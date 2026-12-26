import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modu_reader/service/remote_library/webdav_library.dart';
import 'package:modu_reader/service/sync/replaced_book_files.dart';
import 'package:modu_reader/service/remote_library/s3_library.dart';

void main() {
  late HttpServer server;
  late WebdavLibrary client;
  late Directory root;
  late File target;
  late List<String?> calls;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('range-test');
    target = File('${root.path}/book.pdf');
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    client = WebdavLibrary(
        LibraryConnection(
            url: 'http://127.0.0.1:${server.port}/', allowHttp: true),
        cacheDirectory: () async => root);
    calls = [];
  });
  tearDown(() async {
    client.close();
    await server.close(force: true);
    await root.delete(recursive: true);
  });

  Future<void> download(int size,
          {CancelToken? token, void Function(int, int)? progress}) =>
      client.download(
          LibraryEntry(
              client.root.resolve('book.pdf'), 'book.pdf', false, size),
          target,
          token ?? CancelToken(),
          progress ?? (_, __) {});

  void serve(int size,
      {String mode = 'normal', int lanes = 2, bool s3 = false}) {
    final barrier = Completer<void>();
    var awaiting = 0;
    server.listen((request) async {
      final range = request.headers.value('range');
      calls.add(range);
      final out = request.response;
      if (range == null || mode == 'ignore') {
        out.contentLength = 'new version'.length;
        out.write('new version');
      } else {
        final pair = range.substring(6).split('-').map(int.parse).toList();
        final start = pair.first, end = pair.last;
        final probe = end == 0;
        if (s3) {
          expect(request.method, 'GET');
          expect(request.headers.value('authorization'), startsWith('AWS4-'));
          expect(request.uri.path, '/books/library/book.pdf');
        }
        if (!probe) {
          expect(request.headers.value(s3 ? 'if-match' : 'if-range'), '"rev1"');
          if (++awaiting == lanes) barrier.complete();
          await barrier.future.timeout(const Duration(seconds: 5));
        }
        out.statusCode = 206;
        out.headers.set(
            'ETag',
            mode == 'weak'
                ? 'W/"rev1"'
                : !probe && mode == 'change'
                    ? '"rev2"'
                    : '"rev1"');
        out.headers.set('Content-Range',
            'bytes ${!probe && mode == 'wrong' ? start + 1 : start}-$end/$size');
        if (probe || mode != 'normal') {
          out.add([0]);
        } else {
          final data = Uint8List(65536);
          for (int pos = start; pos <= end;) {
            final remaining = (end - pos + 1).clamp(0, data.length);
            data.fillRange(0, remaining, pos < size ~/ 2 ? 1 : 2);
            out.add(Uint8List.sublistView(data, 0, remaining));
            await out.flush();
            pos += remaining;
          }
        }
      }
      await out.close();
    });
  }

  test('cancelled ranges resume only missing bytes and join in order',
      () async {
    const size = (32 << 20) + 1;
    serve(size);
    final token = CancelToken();
    await expectLater(
        download(size, token: token, progress: (n, _) {
          if (n > 1024 * 1024) token.cancel();
        }),
        throwsA(anything));
    expect(await target.exists(), false);
    expect(calls.length, 3);
    final saved = <String>[];
    await for (final part in root.list(recursive: true)) {
      if (part is! File) continue;
      final second = part.path.endsWith('1.part');
      final start = (second ? size ~/ 2 : 0) + await part.length();
      final end = (second ? size : size ~/ 2) - 1;
      if (start <= end) saved.add('bytes=$start-$end');
    }
    expect(saved, isNotEmpty);
    expect(saved, isNot(unorderedEquals(calls.skip(1))));
    calls.clear();
    await download(size);
    expect(calls.skip(1), unorderedEquals(saved));
    expect(await target.length(), size);
    final handle = await target.open();
    await handle.setPosition((size ~/ 2) - 1);
    expect(await handle.read(2), [1, 2]);
    await handle.close();
    expect(await root.list(recursive: true).where((f) => f is File).length, 1);
  });

  for (final mode in ['ignore', 'change', 'weak', 'wrong']) {
    test('never joins incompatible ranges ($mode)', () async {
      const size = 700 << 20;
      serve(size, mode: mode, lanes: 4);
      await download(size);
      expect(await target.readAsString(), 'new version');
      if (mode == 'wrong' || mode == 'change') expect(calls.length, 6);
      if (mode == 'ignore') {
        expect(calls, ['bytes=0-0']);
      } else {
        expect(calls.last, null);
      }
    });
  }
  test('S3 signs concurrent ranges against the same object version', () async {
    const size = 32 << 20;
    serve(size, s3: true);
    final s3 = S3Library({
      'bucket': 'books',
      'remoteRoot': 'library',
      'accessKeyId': 'id',
      'secretAccessKey': 'secret',
      'endpoint': 'http://127.0.0.1:${server.port}',
      'allowInsecure': true
    }, cacheDirectory: () async => root);
    addTearDown(s3.close);
    await s3.download(
        LibraryEntry(s3.root.resolve('book.pdf'), 'book.pdf', false, size),
        target,
        CancelToken(),
        (_, __) {});
    expect(
        calls,
        unorderedEquals(
            ['bytes=0-0', 'bytes=0-16777215', 'bytes=16777216-33554431']));
    expect(await target.length(), size);
    expect(
        await target
            .openRead((size ~/ 2) - 1, (size ~/ 2) + 1)
            .expand((e) => e)
            .toList(),
        [1, 2]);
  });
  test('4 GiB ceiling checked before the request', () async {
    expect(WebdavLibrary.maxBookBytes, 4 << 30);
    expect(ReplacedBookFiles.maxFileBytes, WebdavLibrary.maxBookBytes);
    await expectLater(download((4 << 30) + 1), throwsFormatException);
    expect(calls, isEmpty);
    expect(await target.exists(), false);
  });
}
