import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:modu_reader/service/bangumi/bangumi_api.dart';

Map<String, dynamic> subjectJson({
  int id = 9585,
  int type = 1,
  String name = 'Example Original Title',
  String nameCn = '示例书名',
  Object? score = 8.4,
}) =>
    {
      'id': id,
      'type': type,
      'name': name,
      'name_cn': nameCn,
      'platform': '小说',
      'date': '2008-01-01',
      'summary': 'A public summary.\nSecond line.',
      'images': {
        'large': 'https://lain.bgm.tv/pic/cover/l/demo.jpg',
        'small': 'https://lain.bgm.tv/pic/cover/s/demo.jpg',
      },
      'rating': {
        'rank': 149,
        'total': 1729,
        'score': score,
        'count': {'1': 1, '8': 2, '10': 3, 'bad': 9},
      },
      'tags': [
        {'name': '科幻', 'count': 359, 'total_count': 999},
        {'name': '', 'count': 1},
        {'name': '小说', 'count': 242},
      ],
      'infobox': [
        {'key': '作者', 'value': 'Author'},
        {
          'key': '别名',
          'value': [
            {'v': 'Alias one'},
            {'v': 'Alias two'}
          ]
        },
        {'key': 'ISBN', 'value': '9787536692930'},
        {'key': '空', 'value': ''},
      ],
      'nsfw': false,
      'locked': false,
    };

void main() {
  test(
      'search sends POST JSON to official host, filters to books and paginates',
      () async {
    int calls = 0;
    final api = BangumiApi(
      userAgent: 'TestReader/1.0',
      client: MockClient((request) async {
        calls++;
        expect(request.method, 'POST');
        expect(request.url.origin, 'https://api.bgm.tv');
        expect(request.url.path, '/v0/search/subjects');
        expect(request.url.queryParameters, {'limit': '10', 'offset': '0'});
        expect(request.followRedirects, false);
        expect(request.headers['User-Agent'], 'TestReader/1.0');
        expect(request.headers['Content-Type'], contains('application/json'));
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['keyword'], '示例关键词 Author');
        expect((body['filter'] as Map)['type'], [1]);
        expect((body['filter'] as Map)['nsfw'], false);
        expect(body.containsKey('offset'), false);
        expect(body.containsKey('limit'), false);
        return http.Response.bytes(
          utf8.encode(jsonEncode({
            'data': [
              subjectJson(),
              subjectJson(id: 12, type: 2, name: 'Anime'),
              subjectJson(id: 7, name: '', nameCn: ''),
              subjectJson(id: 20, name: 'No CN', nameCn: ''),
            ],
            'total': 30,
            'limit': 10,
            'offset': 0,
          })),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );
    final page = await api.searchBooks('  示例关键词 Author  ');
    expect(calls, 1);
    expect(page.total, 30);
    expect(page.nextOffset,
        4); // advances by raw returned rows, including filtered-out types
    expect(page.hasMore, true);
    expect(page.books.map((book) => book['id']), [9585, 20]);
    expect(bangumiTitle(page.books.last), 'No CN');
    final info = page.books.first;
    expect(info['name_cn'], '示例书名');
    expect(info['summary'], contains('public summary'));
    expect(info['cover'], 'https://lain.bgm.tv/pic/cover/l/demo.jpg');
    final rating = info['rating'] as Map;
    expect(rating['score'], 8.4);
    expect(rating['rank'], 149);
    expect(rating['count'], {'1': 1, '8': 2, '10': 3});
    expect(info['tags'], [
      {'name': '科幻', 'count': 359},
      {'name': '小说', 'count': 242},
    ]);
    expect(info['infobox'], [
      {'key': '作者', 'value': 'Author'},
      {'key': '别名', 'value': 'Alias one / Alias two'},
      {'key': 'ISBN', 'value': '9787536692930'},
    ]);
    // Normalization is idempotent for portable caches and never rescales score.
    expect(bangumiInfo(bangumiInfo(info)), info);
    expect(bangumiInfoboxValue(info, 'ISBN'), '9787536692930');
    api.close();
  });

  test('empty page terminates pagination; invalid arguments rejected locally',
      () async {
    final api = BangumiApi(client: MockClient((request) async {
      expect(request.url.queryParameters, {'limit': '10', 'offset': '20'});
      return http.Response(
          jsonEncode({'data': [], 'total': 20, 'limit': 10}), 200);
    }));
    final page = await api.searchBooks('x', offset: 20, limit: 10);
    expect(page.books, isEmpty);
    expect(page.hasMore, false);
    expect(page.nextOffset, 20);
    for (final call in [
      () => api.searchBooks(''),
      () => api.searchBooks('x', limit: 0),
      () => api.searchBooks('x', limit: 31),
      () => api.searchBooks('x', offset: -1),
      () => api.info(0),
    ]) {
      await expectLater(
          call(),
          throwsA(isA<BangumiException>()
              .having((e) => e.code, 'code', 'invalidQuery')));
    }
    api.close();
  });

  test('detail fetches only books and checks id and type', () async {
    final api = BangumiApi(
      client: MockClient((request) async {
        expect(request.method, 'GET');
        expect(request.url.toString(), 'https://api.bgm.tv/v0/subjects/9585');
        expect(request.headers['User-Agent'], isNotEmpty);
        return http.Response.bytes(utf8.encode(jsonEncode(subjectJson())), 200,
            headers: {'content-type': 'application/json; charset=utf-8'});
      }),
    );
    final info = await api.info(9585);
    expect(info['platform'], '小说');
    expect(info['type'], 1);
    api.close();
    final wrong = BangumiApi(
        client: MockClient((_) async => http.Response.bytes(
            utf8.encode(jsonEncode(subjectJson(id: 99))), 200)));
    await expectLater(
        wrong.info(9585),
        throwsA(isA<BangumiException>()
            .having((e) => e.code, 'code', 'invalidResponse')));
    wrong.close();
    final anime = BangumiApi(
        client: MockClient((_) async => http.Response.bytes(
            utf8.encode(jsonEncode(subjectJson(type: 2))), 200)));
    await expectLater(
        anime.info(9585),
        throwsA(isA<BangumiException>()
            .having((e) => e.code, 'code', 'invalidResponse')));
    anime.close();
  });

  test('score stays on 0..10 scale and invalid values are dropped', () {
    for (final value in [
      -0.1,
      10.1,
      double.nan,
      double.infinity,
      '8.4',
      null
    ]) {
      final info = bangumiInfo({
        ...subjectJson(),
        'rating': {
          'score': value,
          'count': {'5': 1}
        }
      });
      expect((info['rating'] as Map).containsKey('score'), false,
          reason: 'value $value');
    }
    for (final value in [0, 8.4, 9, 10]) {
      final info = bangumiInfo({
        ...subjectJson(),
        'rating': {'score': value}
      });
      expect((info['rating'] as Map)['score'], value);
    }
    final info = bangumiInfo(subjectJson(score: 9));
    expect((info['rating'] as Map)['score'], 9);
  });

  test('untrusted cover URLs rejected; only official bgm hosts allowed',
      () async {
    for (final bad in [
      'http://lain.bgm.tv/a.jpg',
      'https://evil.test/a.jpg',
      'https://lain.bgm.tv.evil.test/a.jpg',
      'https://user:pass@lain.bgm.tv/a.jpg',
      'https://lain.bgm.tv:8443/a.jpg',
      'https://127.0.0.1/a.jpg',
      'file:///etc/passwd',
      '',
    ]) {
      expect(bangumiImageUri(bad), isNull, reason: bad);
    }
    expect(bangumiImageUri('https://lain.bgm.tv/a.jpg')?.host, 'lain.bgm.tv');
    expect(bangumiImageUri('https://bgm.tv/a.jpg')?.host, 'bgm.tv');
    final info = bangumiInfo({
      ...subjectJson(),
      'images': {
        'large': 'https://evil.test/x.jpg',
        'small': 'https://lain.bgm.tv/s.jpg'
      },
    });
    expect(info['cover'], 'https://lain.bgm.tv/s.jpg');
    final none = bangumiInfo({
      ...subjectJson(),
      'images': {'large': 'https://evil.test/x.jpg'}
    });
    expect(none.containsKey('cover'), false);
    final api =
        BangumiApi(client: MockClient((_) async => http.Response('x', 500)));
    await expectLater(
        api.cover('https://evil.test/x.jpg'), throwsA(isA<BangumiException>()));
    api.close();
  });

  test('cover download is bounded, keyless and content is returned as bytes',
      () async {
    final api = BangumiApi(client: MockClient((request) async {
      expect(
          request.url.toString(), 'https://lain.bgm.tv/pic/cover/l/demo.jpg');
      expect(request.headers.containsKey('Authorization'), false);
      expect(request.headers.containsKey('Cookie'), false);
      return http.Response.bytes([1, 2, 3], 200);
    }));
    expect(
        await api.cover('https://lain.bgm.tv/pic/cover/l/demo.jpg'), [1, 2, 3]);
    api.close();
    final tooLarge = BangumiApi(
        client: MockClient((_) async =>
            http.Response.bytes(Uint8List(BangumiApi.maxCoverBytes + 1), 200)));
    await expectLater(
        tooLarge.cover('https://lain.bgm.tv/x.jpg'),
        throwsA(
            isA<BangumiException>().having((e) => e.code, 'code', 'tooLarge')));
    tooLarge.close();
  });

  for (final entry in {
    'unauthorized': 401,
    'forbidden': 403,
    'notFound': 404,
    'rateLimited': 429,
    'tooLarge': 413,
    'server': 500,
    'redirect': 302
  }.entries) {
    test('sanitized ${entry.key} failure without server payload', () async {
      final expected = switch (entry.value) {
        401 || 403 => 'unauthorized',
        404 => 'notFound',
        429 => 'rateLimited',
        413 => 'tooLarge',
        _ => 'network',
      };
      final api = BangumiApi(client: MockClient((_) async {
        return http.Response('secret-server-payload', entry.value,
            headers: {'location': 'https://evil.test'});
      }));
      await expectLater(
          api.info(9585),
          throwsA(isA<BangumiException>()
              .having((e) => e.code, 'code', expected)
              .having((e) => e.toString(), 'sanitized',
                  isNot(contains('secret')))));
      api.close();
    });
  }

  test('malformed json and oversized search rejected', () async {
    final malformed = BangumiApi(
        client: MockClient((_) async => http.Response('<html>x</html>', 200)));
    await expectLater(
        malformed.searchBooks('x'),
        throwsA(isA<BangumiException>()
            .having((e) => e.code, 'code', 'invalidResponse')));
    malformed.close();
    final large = BangumiApi(
        client: MockClient((_) async =>
            http.Response('a' * (BangumiApi.maxSearchBytes + 1), 200)));
    await expectLater(
        large.searchBooks('x'),
        throwsA(
            isA<BangumiException>().having((e) => e.code, 'code', 'tooLarge')));
    large.close();
  });

  Map<String, dynamic> commentJson(
          {int id = 1,
          String comment = 'A public short review',
          int rate = 8}) =>
      {
        'id': id,
        'type': 2,
        'rate': rate,
        'comment': comment,
        'updatedAt': 1765500000,
        'user': {
          'id': 5,
          'username': 'reader',
          'nickname': '示例读者',
          'avatar': {'large': 'https://evil.test/avatar.jpg'},
          'sign': 'not stored',
        },
      };

  test('invalid review timestamps cannot overflow the displayed date', () {
    final item = bangumiComment({
      'id': 1,
      'comment': 'Review',
      'updatedAt': 9999999999999999,
    });
    expect(item!['updatedAt'], isNull);
  });

  test('comments use next host, offset pagination and a text-only whitelist',
      () async {
    final api = BangumiApi(
        userAgent: 'TestReader/1.0',
        client: MockClient((request) async {
          expect(request.method, 'GET');
          expect(request.url.host, 'next.bgm.tv');
          expect(request.url.path, '/p1/subjects/9585/comments');
          expect(request.url.queryParameters, {'limit': '20', 'offset': '20'});
          expect(request.headers.containsKey('Authorization'), false);
          expect(request.headers['User-Agent'], 'TestReader/1.0');
          return http.Response.bytes(
              utf8.encode(jsonEncode({
                'data': [
                  commentJson(id: 11, comment: '  第一条\n短评  '),
                  {'id': 'bad', 'comment': 'skip'},
                  commentJson(id: 12, comment: ''),
                  commentJson(id: 13, comment: 'Second', rate: 0),
                  commentJson(id: 11, comment: 'duplicate row'),
                ],
                'total': 267,
              })),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'});
        }));
    final page = await api.comments(9585, offset: 20);
    expect(page.total, 267);
    expect(page.comments.map((c) => c['id']), [11, 13]);
    expect(page.nextOffset, 25);
    expect(page.hasMore, true);
    final first = page.comments.first;
    expect(first['comment'], '第一条\n短评');
    expect(first['user'], '示例读者');
    expect(first['rate'], 8);
    expect(first['updatedAt'], 1765500000);
    expect(jsonEncode(first), isNot(contains('avatar')));
    expect(jsonEncode(first), isNot(contains('not stored')));
    expect(page.comments.last.containsKey('rate'), false);
    api.close();

    final empty = BangumiApi(
        client: MockClient((_) async =>
            http.Response(jsonEncode({'data': [], 'total': 267}), 200)));
    final last = await empty.comments(9585, offset: 267);
    expect(last.comments, isEmpty);
    expect(last.hasMore, false);
    expect(last.nextOffset, 267);
    empty.close();
  });

  test('comments validate arguments and never expose server payloads',
      () async {
    final api = BangumiApi(client: MockClient((request) async {
      return http.Response('secret-comment-payload', 500);
    }));
    for (final call in [
      () => api.comments(0),
      () => api.comments(9585, limit: 0),
      () => api.comments(9585, limit: 51),
      () => api.comments(9585, offset: -1),
    ]) {
      await expectLater(
          call(),
          throwsA(isA<BangumiException>()
              .having((e) => e.code, 'code', 'invalidQuery')));
    }
    await expectLater(
        api.comments(9585),
        throwsA(isA<BangumiException>()
            .having((e) => e.code, 'code', 'network')
            .having(
                (e) => e.toString(), 'sanitized', isNot(contains('secret')))));
    api.close();
    final missing = BangumiApi(
        client: MockClient((_) async => http.Response('secret', 404)));
    await expectLater(
        missing.comments(9585),
        throwsA(
            isA<BangumiException>().having((e) => e.code, 'code', 'notFound')));
    missing.close();
    final malformed = BangumiApi(
        client: MockClient((_) async =>
            http.Response(jsonEncode({'data': 'nope', 'total': 1}), 200)));
    await expectLater(
        malformed.comments(9585),
        throwsA(isA<BangumiException>()
            .having((e) => e.code, 'code', 'invalidResponse')));
    malformed.close();
  });

  test('cached comment section round-trips strictly and caps size', () {
    final page = bangumiCommentsData({
      'total': 267,
      'nextOffset': 40,
      'hasMore': true,
      'items': [bangumiComment(commentJson(id: 1))],
    });
    expect(bangumiCommentsData(page), page);
    for (final bad in [
      null,
      {'total': -1, 'nextOffset': 0, 'hasMore': false, 'items': []},
      {'total': 1, 'nextOffset': '0', 'hasMore': false, 'items': []},
      {
        'total': 1,
        'nextOffset': 1,
        'hasMore': false,
        'items': [
          {'id': 1, 'user': 'u', 'comment': ''}
        ]
      },
      {
        'total': 1,
        'nextOffset': 1,
        'hasMore': false,
        'items': List.generate(bangumiMaxCachedComments + 1,
            (i) => bangumiComment(commentJson(id: i + 1))),
      },
    ]) {
      expect(() => bangumiCommentsData(bad), throwsA(isA<BangumiException>()));
    }
  });

  test('personal collection sends PAT only to api.bgm.tv and is whitelisted',
      () async {
    const token = 'example-token-1234567890';
    final api = BangumiApi(
        userAgent: 'TestReader/1.0',
        client: MockClient((request) async {
          expect(request.method, 'GET');
          expect(request.headers['Authorization'], 'Bearer $token');
          expect(request.headers['User-Agent'], 'TestReader/1.0');
          if (request.url.path == '/v0/me') {
            return http.Response(
                jsonEncode({'id': 42, 'username': 'reader', 'nickname': 'Reader'}),
                200);
          }
          expect(request.url.toString(),
              'https://api.bgm.tv/v0/users/reader/collections/9585');
          return http.Response.bytes(
              utf8.encode(jsonEncode({
                'subject_id': 9585,
                'subject_type': 1,
                'type': 3,
                'rate': 8,
                'comment': '  我的短评  ',
                'ep_status': 0,
                'vol_status': 0,
                'updated_at': '2026-12-15T18:00:00+08:00',
                'private': true,
                'tags': ['secret-tag'],
                'secret_field': 'secret',
              })),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'});
        }));
    final mine = await api.myCollection(9585, token);
    expect(mine, {
      'subject_id': 9585,
      'type': 3,
      'rate': 8,
      'comment': '我的短评',
      'ep_status': 0,
      'vol_status': 0,
      'private': true,
      'updated_at': '2026-12-15T18:00:00+08:00',
    });
    expect(jsonEncode(mine), isNot(contains(token)));
    api.close();
  });

  test('personal collection treats 404 as not collected and sanitizes errors',
      () async {
    const token = 'example-token-1234567890';
    final missing = BangumiApi(
        client: MockClient((request) async {
      if (request.url.path == '/v0/me') {
        return http.Response(
            jsonEncode({'id': 42, 'username': 'reader', 'nickname': 'Reader'}),
            200);
      }
      return http.Response('secret-body', 404);
    }));
    expect(await missing.myCollection(9585, token), null);
    missing.close();
    final refused = BangumiApi(
        client: MockClient((_) async => http.Response('secret-body', 401)));
    await expectLater(
        refused.myCollection(9585, token),
        throwsA(isA<BangumiException>()
            .having((e) => e.code, 'code', 'unauthorized')
            .having((e) => e.toString(), 'sanitized',
                isNot(anyOf(contains('secret'), contains(token))))));
    refused.close();
    for (final bad in ['', 'short', 'has space in token', 'x' * 257]) {
      var called = false;
      final api = BangumiApi(client: MockClient((_) async {
        called = true;
        return http.Response('{}', 200);
      }));
      await expectLater(
          api.myCollection(9585, bad),
          throwsA(isA<BangumiException>()
              .having((e) => e.code, 'code', 'invalidToken')));
      expect(called, false, reason: 'bad tokens never hit the network');
      api.close();
    }
    final mismatch = BangumiApi(
        client: MockClient((request) async {
      if (request.url.path == '/v0/me') {
        return http.Response(
            jsonEncode({'id': 42, 'username': 'reader', 'nickname': 'Reader'}),
            200);
      }
      return http.Response(
          jsonEncode({'subject_id': 1, 'type': 2, 'rate': 0}), 200);
    }));
    await expectLater(
        mismatch.myCollection(9585, token),
        throwsA(isA<BangumiException>()
            .having((e) => e.code, 'code', 'invalidResponse')));
    mismatch.close();
  });

  test('relay bases validate strictly and fall back to official when invalid',
      () {
    expect(normalizeBangumiBase(''), null);
    expect(normalizeBangumiBase('   '), null);
    expect(normalizeBangumiBase(' https://relay.example/bgm/ '),
        'https://relay.example/bgm');
    expect(normalizeBangumiBase('https://relay.example:8443/a/'),
        'https://relay.example:8443/a');
    for (final bad in [
      'http://relay.example',
      'https://user:pass@relay.example',
      'https://relay.example/?x=1',
      'https://relay.example/#frag',
      'https://relay.example/a/../b',
      'ftp://relay.example',
      'https://',
      'https://relay.example/a b',
      'relay.example',
    ]) {
      expect(() => normalizeBangumiBase(bad), throwsA(isA<FormatException>()),
          reason: bad);
    }
    final fallback = BangumiEndpoints.fromStored(
      apiBase: 'http://evil.example',
      nextBase: 'https://relay.example/next/',
      coverBase: 'not a url',
    );
    expect(fallback.apiBase, BangumiEndpoints.officialApiBase);
    expect(fallback.nextBase, 'https://relay.example/next');
    expect(fallback.coverBase, BangumiEndpoints.officialCoverBase);
    expect(fallback.customApi, false);
    expect(fallback.customNext, true);
    expect(fallback.hasCustom, true);
    const defaults = BangumiEndpoints();
    expect(defaults.hasCustom, false);
    expect(defaults.apiUri('/v0/subjects/1').toString(),
        'https://api.bgm.tv/v0/subjects/1');
    expect(defaults.nextUri('/p1/x', {'limit': '20'}).toString(),
        'https://next.bgm.tv/p1/x?limit=20');
  });

  test('custom relay routes API, reviews and covers; caches stay canonical',
      () async {
    const endpoints = BangumiEndpoints(
      apiBase: 'https://relay.example/bgm-api',
      nextBase: 'https://relay.example/bgm-next',
      coverBase: 'https://relay.example/bgm-img',
    );
    const token = 'example-token-1234567890';
    final seen = <String>[];
    final api = BangumiApi(
        userAgent: 'TestReader/1.0',
        endpoints: endpoints,
        client: MockClient((request) async {
          seen.add('${request.method} ${request.url}');
          expect(request.followRedirects, false);
          final path = request.url.path;
          if (path == '/bgm-api/v0/search/subjects') {
            expect(request.headers.containsKey('Authorization'), false);
            return http.Response.bytes(
                utf8.encode(jsonEncode({
                  'data': [
                    {
                      ...subjectJson(),
                      'images': {
                        'large':
                            'https://relay.example/bgm-img/pic/cover/l/demo.jpg'
                      },
                    }
                  ],
                  'total': 1,
                  'limit': 10,
                  'offset': 0,
                })),
                200);
          }
          if (path == '/bgm-api/v0/subjects/9585') {
            return http.Response.bytes(
                utf8.encode(jsonEncode({
                  ...subjectJson(),
                  'images': {
                    'large':
                        'https://relay.example/bgm-img/pic/cover/l/demo.jpg'
                  },
                })),
                200);
          }
          if (path == '/bgm-api/v0/me') {
            expect(request.headers['Authorization'], 'Bearer $token');
            return http.Response.bytes(
                utf8.encode(jsonEncode(
                    {'id': 42, 'username': 'reader', 'nickname': 'Reader'})),
                200);
          }
          if (path == '/bgm-api/v0/users/reader/collections/9585') {
            expect(request.headers['Authorization'], 'Bearer $token');
            return http.Response.bytes(
                utf8.encode(
                    jsonEncode({'subject_id': 9585, 'type': 3, 'rate': 8})),
                200);
          }
          if (path == '/bgm-next/p1/subjects/9585/comments') {
            expect(request.headers.containsKey('Authorization'), false);
            expect(request.url.queryParameters, {'limit': '20', 'offset': '0'});
            return http.Response(jsonEncode({'data': [], 'total': 0}), 200,
                headers: {'content-type': 'application/json; charset=utf-8'});
          }
          if (path == '/bgm-img/pic/cover/l/demo.jpg') {
            expect(request.headers.containsKey('Authorization'), false);
            return http.Response.bytes([7], 200);
          }
          fail('unexpected request ${request.url}');
        }));
    final page = await api.searchBooks('示例');
    expect(
        page.books.single['cover'], 'https://lain.bgm.tv/pic/cover/l/demo.jpg');
    final info = await api.info(9585);
    expect(info['cover'], 'https://lain.bgm.tv/pic/cover/l/demo.jpg');
    expect(bangumiImageUri(info['cover']), isNotNull,
        reason: 'canonical cache URL stays usable with default endpoints');
    expect(await api.myCollection(9585, token),
        {'subject_id': 9585, 'type': 3, 'rate': 8, 'comment': ''});
    expect((await api.comments(9585)).total, 0);
    expect(await api.cover(info['cover'] as String), [7]);
    expect(seen, [
      'POST https://relay.example/bgm-api/v0/search/subjects?limit=10&offset=0',
      'GET https://relay.example/bgm-api/v0/subjects/9585',
      'GET https://relay.example/bgm-api/v0/me',
      'GET https://relay.example/bgm-api/v0/users/reader/collections/9585',
      'GET https://relay.example/bgm-next/p1/subjects/9585/comments?limit=20&offset=0',
      'GET https://relay.example/bgm-img/pic/cover/l/demo.jpg',
    ]);
    // Cover URLs from any other host are still rejected without a request.
    await expectLater(api.cover('https://evil.test/pic.jpg'),
        throwsA(isA<BangumiException>()));
    expect(seen.length, 6);
    expect(
        bangumiImageUri('https://relay.example/bgm-img/pic/cover/l/demo.jpg',
            endpoints: endpoints),
        Uri.parse('https://lain.bgm.tv/pic/cover/l/demo.jpg'));
    expect(
        bangumiImageUri('https://relay.example/other/pic.jpg',
            endpoints: endpoints),
        null);
    expect(bangumiCoverRequestUri('https://lain.bgm.tv/pic/x.jpg', endpoints),
        Uri.parse('https://relay.example/bgm-img/pic/x.jpg'));
    api.close();
  });
}
