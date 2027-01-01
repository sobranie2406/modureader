import 'dart:io';
import 'package:dio/dio.dart';
import 'package:modu_reader/service/sync/webdav_client.dart';
import 'package:modu_reader/service/feedback/detailed_runtime_log.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:modu_reader/service/network/http_log.dart';
import 'package:modu_reader/utils/log/common.dart';

void main() {
  late Directory dir;
  late File file;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('modu-http-log-');
    file = File('${dir.path}/modu.log')..writeAsStringSync('');
    AnxLog.logFile = file;
    AnxLog.bootstrap();
  });

  tearDown(() async {
    await AnxLog.flush();
    AnxLog.logFile = null;
    await dir.delete(recursive: true);
  });

  test('safe URL hides query, fragment and credentials', () {
    final uri =
        Uri.parse('https://user:pass@example.com:8443/a/b?token=secret#frag');
    expect(logSafeUrl(uri), 'HTTPS');
  });

  test('paths and tenant names are omitted even for token-based endpoints', () {
    expect(
        logSafeUrl(
            Uri.parse('https://tenant.example/FAKE_PATH_TOKEN/translate')),
        'HTTPS');
  });

  test('successful requests log method, scheme, status and duration', () async {
    final client = loggedHttpClient('demo',
        inner: MockClient((request) async => http.Response('ok', 200)));
    final response = await client
        .get(Uri.parse('https://example.com/api/chat?token=secret'));
    expect(response.statusCode, 200);
    client.close();
    await AnxLog.flush();
    final content = file.readAsStringSync();
    expect(content, contains('HTTP demo GET HTTPS -> 200'));
    expect(content, contains('ms)'));
    expect(content, isNot(contains('secret')));
    expect(content, isNot(contains('example.com')));
    expect(content, isNot(contains('/api/chat')));
  });

  test('failed requests are logged and rethrown', () async {
    final client = loggedHttpClient('demo', inner: MockClient((request) async {
      throw http.ClientException('boom');
    }));
    await expectLater(client.get(Uri.parse('https://example.com/x')),
        throwsA(isA<http.ClientException>()));
    client.close();
    await AnxLog.flush();
    final content = file.readAsStringSync();
    expect(content, contains('HTTP demo GET HTTPS failed'));
    expect(content, contains('ClientException'));
  });

  test('error status codes are logged as warnings', () async {
    final client = loggedHttpClient('demo',
        inner: MockClient((request) async => http.Response('no', 401)));
    await client.get(Uri.parse('https://example.com/private'));
    client.close();
    await AnxLog.flush();
    final lines = file.readAsLinesSync();
    expect(lines.single, startsWith('WARNING'));
    expect(lines.single, contains('-> 401'));
  });

  test('WebDAV records actual PUT 405 without credentials or book paths',
      () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      await request.drain<void>();
      request.response.statusCode = request.method == 'PUT' ? 405 : 200;
      await request.response.close();
    });
    final client = WebdavClient(
        url: 'http://127.0.0.1:${server.port}/secret-root',
        username: 'private-user',
        password: 'private-password');
    final book = File('${dir.path}/PrivateTitle.epub')
      ..writeAsStringSync('sample');
    DetailedRuntimeLog.clear();
    await expectLater(client.uploadFile(book.path, 'PrivateTitle.epub'),
        throwsA(isA<DioException>()));
    await AnxLog.flush();
    final raw = file.readAsStringSync();
    expect(raw, contains('HTTP webdav_sync PUT HTTP'));
    expect(raw, contains('-> 405'));
    final report = DetailedRuntimeLog.preview();
    expect(report, contains('"operation":"webdav_sync"'));
    expect(report, contains('"httpMethod":"PUT"'));
    expect(report, contains('"httpStatus":405'));
    expect(report, contains('"durationMs"'));
    for (final sensitive in [
      '127.0.0.1',
      'secret-root',
      'PrivateTitle',
      'private-user',
      'private-password'
    ]) {
      expect(raw + report, isNot(contains(sensitive)));
    }
  });
}
