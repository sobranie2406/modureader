import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:modu_reader/service/bangumi/bangumi_api.dart';
import 'package:modu_reader/service/bangumi/bangumi_store.dart';

Map<String, dynamic> info({int id = 9585, String title = '示例书名'}) => {
      'id': id,
      'type': 1,
      'name': 'Example Original Title',
      'name_cn': title,
      'summary': 'Public summary',
      'platform': '小说',
      'tags': [
        {'name': '科幻', 'count': 3}
      ],
      'rating': {
        'score': 8.4,
        'rank': 149,
        'total': 3,
        'count': {'8': 1, '10': 2}
      },
    };

void main() {
  late Directory dir, dirB;
  late BangumiStore store, other;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('bangumi-store-test-');
    dirB = await Directory('${dir.path}/other').create();
    store =
        BangumiStore('book-local-key', directory: Directory('${dir.path}/a'));
    other = BangumiStore('book-local-key', directory: dirB);
  });
  tearDown(() => dir.delete(recursive: true));

  test(
      'binding and public cache survive reopen; no secret or position retained',
      () async {
    final data = await store.bind({...info(), 'apiKey': 'secret-token'});
    final revision = BangumiData.revision(data)!;
    final saved = await store.saveInfo(revision, {
      ...info(),
      'summary': 'Updated summary',
      'access_token': 'secret-token'
    });
    final loaded = await BangumiStore('book-local-key',
            directory: Directory('${dir.path}/a'))
        .read();
    expect(BangumiData.bookId(loaded), 9585);
    expect(BangumiData.revision(loaded), BangumiData.revision(saved));
    expect(jsonEncode(loaded), isNot(contains('secret')));
    expect(jsonEncode(loaded), isNot(contains('access_token')));
    expect(BangumiData.content(loaded, 'info')['summary'], 'Updated summary');
    expect(BangumiData.content(loaded, 'info')['rating']['score'], 8.4);
  });

  test('replace and unlink discard old generation and late responses',
      () async {
    final old = await store.bind(info(id: 1, title: 'Old'));
    final next = await store.bind(info(id: 2, title: 'New'));
    final late = await store.saveInfo(BangumiData.revision(old)!, info(id: 1));
    expect(BangumiData.bookId(late), 2);
    expect(BangumiData.content(await store.read(), 'info')['name_cn'], 'New');
    expect(BangumiData.merge(next, old), next);
    expect(BangumiData.merge(old, next), next);
    final cleared = await store.bind(null);
    expect(BangumiData.bookId(cleared), null);
    expect(cleared['sections'], isEmpty);
    expect(BangumiData.merge(cleared, next), cleared);
    expect(BangumiData.merge(next, cleared), cleared);
  });

  test('wrong item id in cache rejected, existing cache kept', () async {
    final first = await store.bind(info());
    await expectLater(
        store.saveInfo(BangumiData.revision(first)!, info(id: 999)),
        throwsA(isA<FormatException>()));
    expect(BangumiData.bookId(await store.read()), 9585);
    expect(BangumiData.content(await store.read(), 'info')['name_cn'], '示例书名');
  });

  test('concurrent writes under shared lock keep binding and section',
      () async {
    final first = await store.bind(info());
    final second =
        BangumiStore('book-local-key', directory: Directory('${dir.path}/a'));
    await Future.wait([
      store.saveInfo(BangumiData.revision(first)!, {...info(), 'summary': 'A'}),
      second
          .saveInfo(BangumiData.revision(first)!, {...info(), 'summary': 'B'}),
    ]);
    final loaded = await store.read();
    expect(BangumiData.bookId(loaded), 9585);
    expect(
        ['A', 'B'], contains(BangumiData.content(loaded, 'info')['summary']));
  });

  test('merge is deterministic for concurrent section edits on same binding',
      () async {
    final initial = await store.bind({...info(), 'summary': 'old'});
    await other.merge(initial);
    final revision = BangumiData.revision(initial)!;
    final a = await store.saveInfo(revision, {...info(), 'summary': 'A'});
    final b = await other.saveInfo(revision, {...info(), 'summary': 'B'});
    expect(BangumiData.merge(a, b), BangumiData.merge(b, a));
    final newest = BangumiData.merge(a, b);
    expect(BangumiData.content(newest, 'info')['summary'], anyOf('A', 'B'));
  });

  test('rebind on another device wins over older merge', () async {
    final first = await store.bind(info(id: 1, title: 'One'));
    await other.merge(first);
    await other.bind(info(id: 2, title: 'Two'));
    final merged = await store.merge(await other.read());
    expect(BangumiData.bookId(merged), 2);
    expect(BangumiData.content(merged, 'info')['name_cn'], 'Two');
  });

  Map<String, dynamic> comment(int id, String text) => {
        'id': id,
        'user': 'reader-$id',
        'comment': text,
        'rate': 8,
        'updatedAt': 1765500000,
      };
  BangumiCommentsPage page(List<int> ids, int offset,
          {int total = 5, bool hasMore = true}) =>
      BangumiCommentsPage(
        comments: [for (final id in ids) comment(id, 'review $id')],
        total: total,
        nextOffset: offset + ids.length,
        hasMore: hasMore,
      );

  test('comments pages append into a cached section with binding guard',
      () async {
    final bound = await store.bind(info());
    final revision = BangumiData.revision(bound)!;
    var data = await store.saveComments(revision, page([1, 2], 0));
    data = await store.saveComments(revision, page([2, 3], 2));
    final section = BangumiData.section(data, 'comments');
    final content = BangumiData.content(data, 'comments');
    expect(content['total'], 5);
    expect(content['nextOffset'], 4);
    expect(content['hasMore'], true);
    expect((content['items'] as List).map((c) => c['id']), [1, 2, 3]);
    expect(BangumiData.updated(section).isUtc, true);
    expect((data['sections'] as Map).keys.toSet(), {'info', 'comments'});
    // A first-page refresh replaces the section instead of merging stale rows.
    data =
        await store.saveComments(revision, page([4], 0, total: 5), reset: true);
    expect(
        (BangumiData.content(data, 'comments')['items'] as List)
            .map((c) => c['id']),
        [4]);
    // Reopening the file keeps the comments section round-trippable.
    final loaded = await BangumiStore('book-local-key',
            directory: Directory('${dir.path}/a'))
        .read();
    expect(loaded, data);
    // A page from an older generation never touches the new association.
    final rebound = await store.bind(info(id: 2, title: 'New'));
    final late = await store.saveComments(revision, page([9], 4));
    expect(BangumiData.bookId(late), 2);
    expect(BangumiData.content(late, 'comments'), isEmpty);
    expect(BangumiData.revision(rebound), BangumiData.revision(late));
  });

  test('a full final cache page stops pagination without an extra request',
      () async {
    final bound = await store.bind(info());
    final data = await store.saveComments(
        BangumiData.revision(bound)!,
        page(List.generate(bangumiMaxCachedComments, (i) => i + 1), 0,
            total: 500));
    expect(BangumiData.content(data, 'comments')['hasMore'], false);
  });

  test('comment cache caps items and stops advertising more pages', () async {
    final bound = await store.bind(info());
    final revision = BangumiData.revision(bound)!;
    final many = BangumiCommentsPage(
      comments: [for (var i = 1; i <= 130; i++) comment(i, 'review $i')],
      total: 500,
      nextOffset: 130,
      hasMore: true,
    );
    final first = await store.saveComments(revision, many);
    final second = await store.saveComments(
        revision,
        BangumiCommentsPage(
            comments: many.comments,
            total: 500,
            nextOffset: 130,
            hasMore: true));
    final content = BangumiData.content(second, 'comments');
    // Re-saving the same page must not duplicate or inflate cached rows.
    expect((content['items'] as List).length, 130);
    expect(content['hasMore'], true);
    final more = await store.saveComments(
        revision,
        BangumiCommentsPage(
            comments: [for (var i = 131; i <= 260; i++) comment(i, 'r')],
            total: 500,
            nextOffset: 260,
            hasMore: true));
    final capped = BangumiData.content(more, 'comments');
    expect((capped['items'] as List).length, bangumiMaxCachedComments);
    expect(capped['hasMore'], false);
    expect(BangumiData.content(first, 'comments')['hasMore'], true);
  });

  test('comment sections merge independently from info edits', () async {
    final initial = await store.bind(info());
    await other.merge(initial);
    final revision = BangumiData.revision(initial)!;
    final withComments = await store.saveComments(revision, page([1], 0));
    final withInfo =
        await other.saveInfo(revision, {...info(), 'summary': 'B'});
    final merged = BangumiData.merge(withComments, withInfo);
    expect(BangumiData.content(merged, 'info')['summary'], 'B');
    expect(
        (BangumiData.content(merged, 'comments')['items'] as List).length, 1);
    expect(BangumiData.merge(merged, withComments), merged);
  });
}
