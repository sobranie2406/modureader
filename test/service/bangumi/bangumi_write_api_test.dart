import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:modu_reader/service/bangumi/bangumi_api.dart';
import 'package:modu_reader/service/bangumi/bangumi_oauth.dart';

const _token = 'example-token-1234567890';

void main() {
  test('saveCollection PATCHes JSON whitelist fields with bearer token', () async {
    late http.Request seen;
    final api = BangumiApi(
      userAgent: 'TestReader/1.0',
      client: MockClient((request) async {
        if (request.url.path == '/v0/me') {
          return http.Response(jsonEncode({'id': 42, 'username': 'reader', 'nickname': 'Reader'}), 200);
        }
        seen = request;
        return http.Response('', 202);
      }),
    );
    await api.saveCollection(9585, _token, {
      'type': 2,
      'rate': 9,
      'comment': '  updated  ',
      'private': true,
      'ep_status': 12,
      'vol_status': 2,
    });
    expect(seen.method, 'PATCH');
    expect(seen.url.toString(), 'https://api.bgm.tv/v0/users/-/collections/9585');
    expect(seen.headers['Authorization'], 'Bearer $_token');
    // Bangumi rejects `application/json; charset=utf-8` with 415.
    expect(seen.headers['Content-Type'], 'application/json');
    expect(jsonDecode(utf8.decode(seen.bodyBytes)), {
      'type': 2,
      'rate': 9,
      'comment': 'updated',
      'private': true,
      'ep_status': 12,
      'vol_status': 2,
    });
    api.close();
  });

  test('saveCollection uses POST when creating and rejects invalid input locally', () async {
    final methods = <String>[];
    var calls = 0;
    final api = BangumiApi(client: MockClient((request) async {
      if (request.url.path == '/v0/me') {
        return http.Response(jsonEncode({'id': 42, 'username': 'reader', 'nickname': 'Reader'}), 200);
      }
      calls++;
      methods.add(request.method);
      return http.Response('', 202);
    }));
    await api.saveCollection(9585, _token, {'type': 1}, create: true);
    expect(methods, ['POST']);
    await expectLater(api.saveCollection(9585, _token, {}),
        throwsA(isA<BangumiException>().having((e) => e.code, 'code', 'invalidQuery')));
    await expectLater(api.saveCollection(9585, _token, {'type': 9}),
        throwsA(isA<BangumiException>().having((e) => e.code, 'code', 'invalidQuery')));
    await expectLater(api.saveCollection(9585, _token, {'rate': 11}),
        throwsA(isA<BangumiException>().having((e) => e.code, 'code', 'invalidQuery')));
    await expectLater(api.saveCollection(9585, _token, {'ep_status': -1}),
        throwsA(isA<BangumiException>().having((e) => e.code, 'code', 'invalidQuery')));
    await expectLater(api.saveCollection(9585, _token, {'tags': ['has space']}),
        throwsA(isA<BangumiException>().having((e) => e.code, 'code', 'invalidQuery')));
    await expectLater(api.saveCollection(9585, 'bad', {'type': 1}),
        throwsA(isA<BangumiException>().having((e) => e.code, 'code', 'invalidToken')));
    expect(calls, 1);
    api.close();
  });

  test('saveCollection maps 400 and 401 to sanitized stable codes', () async {
    for (final entry in {400: 'invalidRequest', 401: 'unauthorized', 403: 'unauthorized', 415: 'invalidRequest'}.entries) {
      final api = BangumiApi(client: MockClient((request) async {
        if (request.url.path == '/v0/me') {
          return http.Response(jsonEncode({'id': 42, 'username': 'reader', 'nickname': 'Reader'}), 200);
        }
        return http.Response('secret-body', entry.key);
      }));
      await expectLater(
          api.saveCollection(9585, _token, {'rate': 5}),
          throwsA(isA<BangumiException>()
              .having((e) => e.code, 'code', entry.value)
              .having((e) => e.toString(), 'sanitized', isNot(anyOf(contains('secret'), contains(_token))))));
      api.close();
    }
  });

  test('me reads the signed-in user with a whitelist', () async {
    final api = BangumiApi(client: MockClient((request) async {
      expect(request.method, 'GET');
      expect(request.url.toString(), 'https://api.bgm.tv/v0/me');
      expect(request.headers['Authorization'], 'Bearer $_token');
      return http.Response.bytes(
          utf8.encode(jsonEncode({
            'id': 42,
            'username': 'reader',
            'nickname': 'Reader',
            'email': 'secret@example.com',
          })),
          200);
    }));
    final me = await api.me(_token);
    expect(me, {'id': 42, 'username': 'reader', 'nickname': 'Reader'});
    expect(jsonEncode(me), isNot(contains('secret@example.com')));
    api.close();
  });

  test('myCollections resolves the username then lists with filters', () async {
    final urls = <String>[];
    final api = BangumiApi(client: MockClient((request) async {
      urls.add(request.url.toString());
      expect(request.headers['Authorization'], 'Bearer $_token');
      if (request.url.path == '/v0/me') {
        return http.Response.bytes(utf8.encode(jsonEncode({'id': 1, 'username': 'reader', 'nickname': 'Reader'})), 200);
      }
      return http.Response.bytes(
          utf8.encode(jsonEncode({
            'data': [
              {
                'subject_id': 100,
                'type': 2,
                'rate': 9,
                'comment': 'great',
                'ep_status': 3,
                'vol_status': 1,
                'private': true,
                'updated_at': '2026-12-01T00:00:00+08:00',
                'subject': {
                  'id': 100,
                  'name': 'Original',
                  'name_cn': '示例书',
                  'images': {'large': 'https://lain.bgm.tv/pic/cover/l/demo.jpg'},
                  'score': 8,
                  'rank': 5,
                  'eps': 30,
                  'volumes': 4,
                },
                'secret': 'nope',
              },
            ],
            'total': 1,
            'limit': 20,
            'offset': 0,
          })),
          200);
    }));
    final page = await api.myCollections(_token, type: 2, offset: 0, limit: 20);
    expect(urls.first, 'https://api.bgm.tv/v0/me');
    expect(urls.last, contains('/v0/users/reader/collections'));
    expect(Uri.parse(urls.last).queryParameters,
        {'subject_type': '1', 'limit': '20', 'offset': '0', 'type': '2'});
    expect(page.total, 1);
    expect(page.hasMore, false);
    final item = page.items.single;
    expect(item['subject_id'], 100);
    expect(item['title'], '示例书');
    expect(item['type'], 2);
    expect(item['rate'], 9);
    expect(item['ep_status'], 3);
    expect(item['vol_status'], 1);
    expect(item['private'], true);
    expect(item['cover'], 'https://lain.bgm.tv/pic/cover/l/demo.jpg');
    expect(item['eps'], 30);
    expect(item['volumes'], 4);
    expect(jsonEncode(item), isNot(contains('secret')));
    api.close();
  });

  test('episodes, episode states and bulk updates use the documented endpoints', () async {
    final seen = <String>[];
    final bodies = <String>[];
    final api = BangumiApi(client: MockClient((request) async {
      seen.add('${request.method} ${request.url}');
      if (request.body.isNotEmpty) bodies.add(request.body);
      if (request.url.path == '/v0/me') {
        return http.Response(jsonEncode({'id': 42, 'username': 'reader', 'nickname': 'Reader'}), 200);
      }
      if (request.url.path == '/v0/episodes') {
        return http.Response.bytes(utf8.encode(jsonEncode({
          'data': [
            {'id': 7, 'subject_id': 302, 'type': 0, 'sort': 1, 'ep': 1, 'name': 'First', 'name_cn': '第一话', 'airdate': '2001-01-01', 'secret': 'x'},
          ],
          'total': 1,
          'limit': 100,
          'offset': 0,
        })), 200);
      }
      if (request.url.path.endsWith('/episodes') && request.method == 'GET') {
        return http.Response.bytes(utf8.encode(jsonEncode({
          'data': [
            {'episode': {'id': 7}, 'type': 2, 'updated_at': 0},
          ],
        })), 200);
      }
      return http.Response('', 202);
    }));
    final page = await api.episodes(302, limit: 100);
    expect(page.total, 1);
    expect(page.items.single['name_cn'], '第一话');
    expect(page.items.single['sort'], 1.0);
    expect(jsonEncode(page.items.single), isNot(contains('secret')));
    final states = await api.myEpisodeStates(302, _token);
    expect(states, {7: 2});
    await api.setEpisodeState(7, _token, 2);
    await api.setEpisodeStates(302, _token, [7, 8], 2);
    expect(seen, [
      'GET https://api.bgm.tv/v0/episodes?subject_id=302&type=0&limit=100&offset=0',
      'GET https://api.bgm.tv/v0/users/-/collections/302/episodes?limit=100&episode_type=0&offset=0',
      'PUT https://api.bgm.tv/v0/users/-/collections/-/episodes/7',
      'PATCH https://api.bgm.tv/v0/users/-/collections/302/episodes',
    ]);
    expect(jsonDecode(bodies[0]), {'type': 2});
    expect(jsonDecode(bodies[1]), {'episode_id': [7, 8], 'type': 2});
    api.close();
  });

  test('reviews use next host, row offsets and whitelist summaries', () async {
    final api = BangumiApi(client: MockClient((request) async {
      expect(request.method, 'GET');
      expect(request.url.toString(),
          'https://next.bgm.tv/p1/subjects/9585/reviews?limit=20&offset=0');
      return http.Response.bytes(utf8.encode(jsonEncode({
        'total': 7,
        'data': [
          {
            'id': 331727,
            'user': {'id': 5, 'username': 'reader', 'nickname': '示例读者', 'avatar': {'large': 'https://evil.test/a.jpg'}},
            'entry': {
              'id': 378357,
              'type': 1,
              'title': 'Long review title',
              'summary': 'Long review summary',
              'replies': 5,
              'public': true,
              'createdAt': 1786408635,
              'updatedAt': 1787007743,
            },
          },
          {
            'id': 1,
            'entry': {'id': 2, 'title': 'private', 'summary': 'x', 'public': false},
          },
        ],
      })), 200);
    }));
    final page = await api.reviews(9585);
    expect(page.total, 7);
    expect(page.items, hasLength(1));
    final item = page.items.single;
    expect(item['entry_id'], 378357);
    expect(item['title'], 'Long review title');
    expect(item['user'], '示例读者');
    expect(item['replies'], 5);
    expect(jsonEncode(item), isNot(contains('evil.test')));
    api.close();
  });

  test('blog returns a whitelisted full review and hides non-public entries', () async {
    final api = BangumiApi(client: MockClient((request) async {
      expect(request.url.toString(), 'https://next.bgm.tv/p1/blogs/378357');
      return http.Response.bytes(utf8.encode(jsonEncode({
        'id': 378357,
        'title': 'Long review',
        'content': 'Line one\r\nLine two',
        'replies': 3,
        'public': true,
        'user': {'nickname': 'Reader'},
        'icon': 'https://evil.test/icon.png',
        'createdAt': 1786408635,
      })), 200);
    }));
    final blog = await api.blog(378357);
    expect(blog['title'], 'Long review');
    expect(blog['content'], 'Line one\nLine two');
    expect(blog['user'], 'Reader');
    expect(jsonEncode(blog), isNot(contains('evil.test')));
    api.close();
    final hidden = BangumiApi(client: MockClient((_) async => http.Response(
        jsonEncode({'id': 1, 'title': 'x', 'content': 'y', 'public': false}), 200)));
    await expectLater(hidden.blog(1),
        throwsA(isA<BangumiException>().having((e) => e.code, 'code', 'notFound')));
    hidden.close();
  });

  test('related subjects, characters and persons are whitelisted lists', () async {
    final api = BangumiApi(client: MockClient((request) async {
      if (request.url.path.endsWith('/subjects')) {
        return http.Response.bytes(utf8.encode(jsonEncode([
          {'id': 90411, 'type': 1, 'name': 'Series', 'name_cn': '系列', 'relation': '系列', 'images': {'large': 'https://lain.bgm.tv/a.jpg'}, 'staff': 'x'},
        ])), 200);
      }
      if (request.url.path.endsWith('/characters')) {
        return http.Response.bytes(utf8.encode(jsonEncode([
          {'id': 5, 'name': 'Someone', 'relation': '主角', 'summary': 'hi', 'actors': [{'id': 9, 'name': 'Actor'}]},
        ])), 200);
      }
      return http.Response.bytes(utf8.encode(jsonEncode([
        {'id': 16302, 'name': 'Author', 'relation': '作者', 'career': ['writer'], 'type': 1},
      ])), 200);
    }));
    final related = await api.relatedSubjects(9585);
    expect(related.single['id'], 90411);
    expect(related.single['relation'], '系列');
    expect(related.single['cover'], 'https://lain.bgm.tv/a.jpg');
    final characters = await api.subjectCharacters(9585);
    expect(characters.single['name'], 'Someone');
    expect(characters.single['actors'], ['Actor']);
    final persons = await api.subjectPersons(9585);
    expect(persons.single['name'], 'Author');
    expect(persons.single['career'], ['writer']);
    api.close();
  });

  group('OAuth', () {
    final config = BangumiOAuthConfig(
      clientId: 'client-id',
      clientSecret: 'client-secret-value',
      redirectUri: 'http://localhost:17321/callback',
    );

    test('authorize URI carries client id, redirect and state only', () {
      final uri = bangumiAuthorizeUri(config, 'state-123');
      expect(uri.toString(), startsWith('https://bgm.tv/oauth/authorize?'));
      expect(uri.queryParameters, {
        'client_id': 'client-id',
        'response_type': 'code',
        'redirect_uri': 'http://localhost:17321/callback',
        'state': 'state-123',
      });
      expect(uri.toString(), isNot(contains('client-secret-value')));
    });

    test('exchange sends a form body and parses tokens', () async {
      late http.Request seen;
      final oauth = BangumiOAuth(client: MockClient((request) async {
        seen = request;
        return http.Response.bytes(utf8.encode(jsonEncode({
          'access_token': 'access-token-123456',
          'refresh_token': 'refresh-token-123456',
          'expires_in': 604800,
          'token_type': 'Bearer',
          'user_id': 42,
          'scope': null,
        })), 200);
      }));
      final tokens = await oauth.exchangeCode(config, 'code-value', 'state-123');
      expect(seen.method, 'POST');
      expect(seen.url.toString(), 'https://bgm.tv/oauth/access_token');
      expect(seen.headers['Content-Type'], contains('application/x-www-form-urlencoded'));
      expect(seen.bodyFields, {
        'grant_type': 'authorization_code',
        'client_id': 'client-id',
        'client_secret': 'client-secret-value',
        'code': 'code-value',
        'redirect_uri': 'http://localhost:17321/callback',
        'state': 'state-123',
      });
      expect(tokens.accessToken, 'access-token-123456');
      expect(tokens.refreshToken, 'refresh-token-123456');
      expect(tokens.expiresIn, 604800);
      expect(tokens.userId, 42);
      expect(tokens.toString(), isNot(contains('access-token')));
      oauth.close();
    });

    test('refresh and rejection are sanitized', () async {
      final oauth = BangumiOAuth(client: MockClient((request) async {
        expect(request.bodyFields['grant_type'], 'refresh_token');
        expect(request.bodyFields['refresh_token'], 'refresh-token-123456');
        return http.Response.bytes(utf8.encode(jsonEncode({'access_token': 'new-access-123456', 'refresh_token': 'new-refresh-123456', 'expires_in': 60})), 200);
      }));
      final tokens = await oauth.refresh(config, 'refresh-token-123456');
      expect(tokens.accessToken, 'new-access-123456');
      oauth.close();
      final rejected = BangumiOAuth(client: MockClient((_) async => http.Response(
          jsonEncode({'error': 'invalid_client', 'error_description': 'secret-detail'}), 400)));
      await expectLater(rejected.refresh(config, 'r-token-123456'),
          throwsA(isA<BangumiException>()
              .having((e) => e.code, 'code', 'oauthRejected')
              .having((e) => e.toString(), 'sanitized', isNot(contains('secret-detail')))));
      rejected.close();
    });

    test('token-exchange proxy posts JSON without a client secret', () async {
      final seen = <http.Request>[];
      final oauth = BangumiOAuth(client: MockClient((request) async {
        seen.add(request);
        if (jsonDecode(utf8.decode(request.bodyBytes))['grant_type'] ==
            'refresh_token') {
          return http.Response.bytes(
              utf8.encode(jsonEncode({
                'access_token': 'refreshed-access-123456',
                'refresh_token': 'refreshed-refresh-123456',
                'expires_in': 604800,
                'user_id': 42,
              })),
              200);
        }
        return http.Response.bytes(
            utf8.encode(jsonEncode({
              'access_token': 'proxy-access-123456',
              'refresh_token': 'proxy-refresh-123456',
              'expires_in': 604800,
              'user_id': 42,
            })),
            200);
      }));
      const config = BangumiOAuthConfig(
        clientId: 'client-id',
        redirectUri: 'modu://bangumi/callback',
        tokenEndpoint: 'https://worker.example/oauth/token',
      );
      expect(config.usesTokenProxy, isTrue);
      expect(config.configured, isTrue);
      final tokens = await oauth.exchangeCode(config, 'the-code', 'the-state');
      expect(seen, hasLength(1));
      final exchange = seen.single;
      expect(exchange.method, 'POST');
      expect(exchange.url.toString(),
          'https://worker.example/oauth/token');
      expect(exchange.headers['Content-Type'], contains('application/json'));
      final body =
          jsonDecode(utf8.decode(exchange.bodyBytes)) as Map<String, dynamic>;
      expect(body['grant_type'], 'authorization_code');
      expect(body['client_id'], 'client-id');
      expect(body['code'], 'the-code');
      expect(body['state'], 'the-state');
      expect(body['redirect_uri'], 'modu://bangumi/callback');
      expect(body.containsKey('client_secret'), isFalse);
      expect(utf8.decode(exchange.bodyBytes), isNot(contains('client-secret')));
      expect(tokens.accessToken, 'proxy-access-123456');
      final refreshed = await oauth.refresh(config, tokens.refreshToken);
      expect(refreshed.accessToken, 'refreshed-access-123456');
      expect(seen, hasLength(2));
      final refreshBody =
          jsonDecode(utf8.decode(seen.last.bodyBytes)) as Map<String, dynamic>;
      expect(refreshBody['grant_type'], 'refresh_token');
      expect(refreshBody['refresh_token'], 'proxy-refresh-123456');
      expect(refreshBody.containsKey('client_secret'), isFalse);
      oauth.close();
      expect(
          const BangumiOAuthConfig(
                  clientId: 'id',
                  redirectUri: 'modu://bangumi/callback',
                  tokenEndpoint: 'http://worker.example/oauth/token')
              .usesTokenProxy,
          isFalse);
    });

    test('deep-link callback parser only accepts the app scheme', () {
      expect(BangumiOAuthConfig.callbackUri, 'modu://bangumi/callback');
      expect(BangumiOAuthConfig.validRedirect('modu://bangumi/callback'), isTrue);
      expect(BangumiOAuthConfig.validRedirect('http://localhost:17321/callback'),
          isTrue);
      expect(BangumiOAuthConfig.validRedirect('https://example.com/callback'),
          isTrue);
      for (final bad in [
        'modu://evil/callback',
        'modu://bangumi/other',
        'other://bangumi/callback',
        'http://evil.com/callback',
        'ftp://localhost/callback',
        '',
      ]) {
        expect(BangumiOAuthConfig.validRedirect(bad), isFalse,
            reason: 'must reject $bad');
      }
      final parsed = parseBangumiOAuthCallback(
          'modu://bangumi/callback?code=the-code&state=the-state');
      expect(parsed, isNotNull);
      expect(parsed!.code, 'the-code');
      expect(parsed.state, 'the-state');
      expect(parseBangumiOAuthCallback('modu://read?code=abc'), isNull);
      expect(parseBangumiOAuthCallback('modu://bangumi/callback?error=denied'),
          isNull);
      expect(parseBangumiOAuthCallback('modu://bangumi/callback?code='), isNull);
      expect(parseBangumiOAuthCallback('modu://bangumi/callback?code=a%20b'),
          isNull);
      expect(parseBangumiOAuthCallback(''), isNull);
      for (final query in ['code=test', 'code=test&state=', 'code=%FF&state=s', 'code=test&state=a&state=b',
        'code=one&code=two&state=s', 'code=test&state=a#error']) {
        expect(parseBangumiOAuthCallback('modu://bangumi/callback?$query'), isNull);
      }
      const redirect = 'https://example.com/callback';
      expect(parseBangumiOAuthCallback('$redirect?code=c&state=s', redirectUri: redirect)?.code, 'c');
      expect(parseBangumiOAuthCallback('https://other.example/callback?code=c&state=s',
          redirectUri: redirect), isNull);
    });

    test('loopback server accepts the matching state and rejects a mismatch', () async {
      final server = BangumiOAuthCallbackServer('http://127.0.0.1:0/callback');
      await server.start();
      final port = server.port;
      final waiting = server.waitForCode('expected-state',
          timeout: const Duration(seconds: 5));
      final bad = await http.get(Uri.parse('http://127.0.0.1:$port/callback?code=abc&state=wrong'));
      expect(bad.statusCode, 400);
      await expectLater(waiting,
          throwsA(isA<BangumiException>().having((e) => e.code, 'code', 'oauthDenied')));
      await server.close();
      final server2 = BangumiOAuthCallbackServer('http://127.0.0.1:0/callback');
      await server2.start();
      final port2 = server2.port;
      final waiting2 = server2.waitForCode('expected-state',
          timeout: const Duration(seconds: 5));
      final good = await http.get(Uri.parse('http://127.0.0.1:$port2/callback?code=abc&state=expected-state'));
      expect(good.statusCode, 200);
      expect(await waiting2, 'abc');
      await server2.close();
    });
  });
}
