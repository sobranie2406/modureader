import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:modu_reader/service/bangumi/bangumi_api.dart';
import 'package:modu_reader/service/bangumi/bangumi_oauth.dart';

/// A local mock of the Bangumi OAuth endpoints. It behaves like the real
/// service: /oauth/authorize redirects to the registered callback with a code
/// and a state, and /oauth/access_token exchanges the code for tokens and
/// refreshes them.
class MockOAuthServer {
  MockOAuthServer();

  HttpServer? _server;
  final List<Map<String, String>> tokenRequests = [];
  String? issuedCode;
  String? issuedState;
  String? expectedCode;
  String? expectedState;

  String get base => 'http://127.0.0.1:${_server!.port}';

  Future<void> start() async {
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server!.listen((request) async {
      final uri = request.uri;
      if (uri.path == '/oauth/authorize') {
        issuedState = uri.queryParameters['state'];
        final redirect = uri.queryParameters['redirect_uri'] ?? '';
        final code = 'mock-code-${DateTime.now().microsecondsSinceEpoch}';
        issuedCode = code;
        final target = Uri.parse(redirect).replace(queryParameters: {
          'code': code,
          'state': uri.queryParameters['state'] ?? '',
        });
        request.response
          ..statusCode = HttpStatus.found
          ..headers.set(HttpHeaders.locationHeader, target.toString());
        await request.response.close();
        return;
      }
      if (uri.path == '/oauth/access_token') {
        final body = await utf8.decoder.bind(request).join();
        final fields = <String, String>{};
        for (final pair in body.split('&')) {
          final index = pair.indexOf('=');
          if (index <= 0) continue;
          fields[Uri.decodeQueryComponent(pair.substring(0, index))] =
              Uri.decodeQueryComponent(pair.substring(index + 1));
        }
        tokenRequests.add(fields);
        if (fields['grant_type'] == 'refresh_token') {
          if (fields['refresh_token'] != expectedRefreshToken) {
            request.response.statusCode = 400;
            request.response.write(jsonEncode({'error': 'invalid_grant'}));
            await request.response.close();
            return;
          }
          request.response
            ..statusCode = 200
            ..headers.contentType = ContentType.json
            ..write(jsonEncode({
              'access_token': 'refreshed-access-token-123456',
              'refresh_token': 'refreshed-refresh-token-123456',
              'expires_in': 604800,
              'token_type': 'Bearer',
            }));
          await request.response.close();
          return;
        }
        if (fields['code'] != expectedCode ||
            (expectedState != null && fields['state'] != expectedState)) {
          request.response.statusCode = 400;
          request.response.write(jsonEncode({'error': 'invalid_grant'}));
          await request.response.close();
          return;
        }
        request.response
          ..statusCode = 200
          ..headers.contentType = ContentType.json
          ..write(jsonEncode({
            'access_token': 'mock-access-token-123456',
            'refresh_token': 'mock-refresh-token-123456',
            'expires_in': 604800,
            'token_type': 'Bearer',
            'user_id': 42,
            'scope': null,
          }));
        await request.response.close();
        return;
      }
      request.response.statusCode = 404;
      await request.response.close();
    });
  }

  String? expectedRefreshToken = 'mock-refresh-token-123456';

  /// Requests the authorization page without following the redirect, so the
  /// test can act as the browser and open the callback URL itself.
  Future<Uri> authorize(Uri authorizeUri) async {
    final client = http.Client();
    try {
      final request = http.Request('GET', authorizeUri)
        ..followRedirects = false;
      final response = await client.send(request);
      await response.stream.drain<void>();
      expect(response.statusCode, HttpStatus.found);
      return Uri.parse(response.headers['location']!);
    } finally {
      client.close();
    }
  }

  Future<void> stop() async {
    await _server?.close(force: true);
    _server = null;
  }
}

void main() {
  test('the full authorization flow works against a mock OAuth server',
      () async {
    final server = MockOAuthServer()..start();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    // The callback server binds an ephemeral loopback port, so the redirect
    // URI must point at the port it actually got.
    final callbackServer = BangumiOAuthCallbackServer('http://127.0.0.1:0/callback');
    await callbackServer.start();
    final callbackUri = 'http://127.0.0.1:${callbackServer.port}/callback';
    final config = BangumiOAuthConfig(
      clientId: 'client-id',
      clientSecret: 'client-secret-value',
      redirectUri: callbackUri,
    );
    final state = bangumiOAuthState();
    final waiting = callbackServer.waitForCode(state,
        timeout: const Duration(seconds: 10));
    final oauth = BangumiOAuth(base: server.base, userAgent: 'TestReader/1.0');
    final authorizeUri = bangumiAuthorizeUri(config, state, base: server.base);
    final callback = await server.authorize(authorizeUri);
    expect(callback.queryParameters['code'], isNotEmpty);
    expect(callback.queryParameters['state'], state);
    // The browser follows the redirect to the loopback callback server.
    final delivered = await http.get(callback);
    expect(delivered.statusCode, 200);
    server.expectedCode = callback.queryParameters['code'];
    server.expectedState = state;
    final code = await waiting;
    expect(code, callback.queryParameters['code']);
    final tokens = await oauth.exchangeCode(config, code, state);
    expect(tokens.accessToken, 'mock-access-token-123456');
    expect(tokens.refreshToken, 'mock-refresh-token-123456');
    expect(tokens.expiresIn, 604800);
    expect(tokens.userId, 42);
    expect(server.tokenRequests.single['grant_type'], 'authorization_code');
    expect(server.tokenRequests.single['client_id'], 'client-id');
    expect(server.tokenRequests.single['redirect_uri'], callbackUri);
    expect(server.tokenRequests.single['code'], code);
    final refreshed = await oauth.refresh(config, tokens.refreshToken);
    expect(refreshed.accessToken, 'refreshed-access-token-123456');
    expect(server.tokenRequests.last['grant_type'], 'refresh_token');
    oauth.close();
    await callbackServer.close();
    await server.stop();
  });

  test('an expired code is rejected by the token endpoint', () async {
    final server = MockOAuthServer()..start();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    server.expectedCode = 'a-different-code';
    server.expectedState = 'some-state';
    final config = BangumiOAuthConfig(
      clientId: 'client-id',
      clientSecret: 'client-secret-value',
      redirectUri: 'http://127.0.0.1:17321/callback',
    );
    final oauth = BangumiOAuth(base: server.base);
    await expectLater(
      oauth.exchangeCode(config, 'expired-code', 'some-state'),
      throwsA(isA<BangumiException>()
          .having((e) => e.code, 'code', 'oauthRejected')),
    );
    oauth.close();
    await server.stop();
  });
}
