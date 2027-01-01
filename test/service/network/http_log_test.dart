import 'dart:io';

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
    AnxLog.logFile = null;
    await dir.delete(recursive: true);
  });

  test('safe URL hides query, fragment and credentials', () {
    final uri =
        Uri.parse('https://user:pass@example.com:8443/a/b?token=secret#frag');
    expect(logSafeUrl(uri), 'https://example.com:8443/a/b');
  });

  test('successful requests log method, host/path, status and duration',
      () async {
    final client = loggedHttpClient('demo',
        inner: MockClient((request) async => http.Response('ok', 200)));
    final response = await client
        .get(Uri.parse('https://example.com/api/chat?token=secret'));
    expect(response.statusCode, 200);
    client.close();
    final content = file.readAsStringSync();
    expect(
        content, contains('HTTP demo GET https://example.com/api/chat -> 200'));
    expect(content, contains('ms)'));
    expect(content, isNot(contains('secret')));
  });

  test('failed requests are logged and rethrown', () async {
    final client = loggedHttpClient('demo', inner: MockClient((request) async {
      throw http.ClientException('boom');
    }));
    await expectLater(client.get(Uri.parse('https://example.com/x')),
        throwsA(isA<http.ClientException>()));
    client.close();
    final content = file.readAsStringSync();
    expect(content, contains('HTTP demo GET https://example.com/x failed'));
    expect(content, contains('ClientException'));
  });

  test('error status codes are logged as warnings', () async {
    final client = loggedHttpClient('demo',
        inner: MockClient((request) async => http.Response('no', 401)));
    await client.get(Uri.parse('https://example.com/private'));
    client.close();
    final lines = file.readAsLinesSync();
    expect(lines.single, startsWith('WARNING'));
    expect(lines.single, contains('-> 401'));
  });
}
