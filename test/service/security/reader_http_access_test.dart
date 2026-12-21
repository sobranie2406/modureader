import 'dart:io';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/service/book_player/book_player_server.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('loopback HTTP rejects raw file paths and cross-origin reads', () async {
    SharedPreferences.setMockInitialValues({'lastServerPort': 0});
    await Prefs().initPrefs();
    final directory = await Directory.systemTemp.createTemp('modu-http-test-');
    final book = await File('${directory.path}/fixture.pdf')
        .writeAsString('synthetic book bytes');
    final server = Server();
    await server.start();
    final client = HttpClient();
    Future<(int, String)> get(String url,
        {String? origin,
        String? host,
        String? range,
        String? chunkRange,
        String? contentRange}) async {
      final request = await client.getUrl(Uri.parse(url));
      if (range != null) request.headers.set('Range', range);
      if (origin != null) request.headers.set('Origin', origin);
      if (host != null) request.headers.set('Host', host);
      final response = await request.close();
      expect(response.headers.value('access-control-allow-origin'), isNull);
      expect(response.headers.value('content-range'), contentRange);
      expect(response.headers.value('x-modu-range'), chunkRange);
      final bytes =
          await response.fold<List<int>>([], (all, part) => all..addAll(part));
      return (response.statusCode, String.fromCharCodes(bytes));
    }

    try {
      final url = server.bookUrl(book);
      expect(await get(url), (200, 'synthetic book bytes'));
      expect(await get('$url?moduRange=10-13', chunkRange: 'bytes 10-13/20'),
          (200, 'book'));
      expect(await get('$url?moduRange=15-99', chunkRange: 'bytes 15-19/20'),
          (200, 'bytes'));
      expect(await get('$url?moduRange=20-21', contentRange: 'bytes */20'),
          (416, ''));
      expect(await get('$url?moduRange=abc'), (400, ''));
      expect(await get('$url?moduRange=1-2', range: 'bytes=0-1'), (400, ''));
      expect(
          (await get('$url?moduRange=1-2', origin: 'https://example.com')).$1,
          403);
      final head = await (await client.headUrl(Uri.parse(url))).close();
      expect(head.headers.value('accept-ranges'), 'bytes');
      expect(head.contentLength, 20);
      await head.drain<void>();
      expect(
          await get(url, range: 'bytes=10-13', contentRange: 'bytes 10-13/20'),
          (206, 'book'));
      for (final range in ['bytes=-5', 'bytes=15-', 'bytes=15-88']) {
        expect(await get(url, range: range, contentRange: 'bytes 15-19/20'),
            (206, 'bytes'));
      }
      for (final range in [
        'bytes=20-',
        'bytes=-0',
        'bytes=5-1',
        'bytes=0-2,4-6'
      ]) {
        expect(await get(url, range: range, contentRange: 'bytes */20'),
            (416, ''));
      }
      expect(
          (await get(
                  'http://127.0.0.1:${server.port}/book/${Uri.encodeComponent(book.path)}'))
              .$1,
          404);
      expect((await get(url, origin: 'https://example.com')).$1, 403);
      expect((await get(url, host: 'attacker.invalid:${server.port}')).$1, 403);
      expect(
          (await get(url, origin: 'http://127.0.0.1:${server.port}')).$1, 200);
      final route = server.setTempFile(book);
      server.releaseTempFile(route);
      expect((await get('http://127.0.0.1:${server.port}/$route')).$1, 404);
      expect((await get(url)).$1, 200);
      final linked =
          await File('${directory.path}/same.epub').writeAsString('old');
      final previous = server.bookUrl(linked);
      expect(await get(previous), (200, 'old'));
      server.forgetBookFile(linked);
      expect(await linked.readAsString(), 'old');
      await linked.writeAsString('new');
      final current = server.bookUrl(linked);
      expect(current, isNot(previous));
      expect((await get(previous)).$1, 404);
      expect(await get(current), (200, 'new'));
      expect((await get(url)).$1, 200);
    } finally {
      client.close(force: true);
      await server.stop();
      await directory.delete(recursive: true);
    }
  });
}
