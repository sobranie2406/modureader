import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/models/book.dart';
import 'package:modu_reader/models/custom_css_profile.dart';
import 'package:modu_reader/service/bangumi/bangumi_api.dart';
import 'package:modu_reader/service/bangumi/bangumi_store.dart';
import 'package:modu_reader/service/private_library.dart';
import 'package:modu_reader/service/sync/bangumi_metadata_sync.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'document_reflow_sync_test.dart' show OcrClient;

Map<String, dynamic> info(int id, String title) => {
      'id': id,
      'type': 1,
      'name': 'Original',
      'name_cn': title,
      'summary': 'Public summary $id',
      'rating': {
        'score': 8.4,
        'count': {'8': 1}
      },
    };

void main() {
  late Directory temp, a, b;
  late OcrClient client;
  final bookA = Book.mock().copyWith(id: 1, md5: md5.convert([1]).toString());
  final bookB = bookA.copyWith(id: 50);
  BangumiStore store(Directory dir, Book book) =>
      BangumiStore(customCssBookKey(book),
          directory: Directory('${dir.path}/data'));
  Future<void> sync(Directory dir, Book book) => BangumiMetadataSync(
      client: client,
      cache: Directory('${dir.path}/cache'),
      durableDirectory: dir,
      sourceFile: (book) => File('${dir.path}/${book.id}.epub'),
      store: (book) => store(dir, book)).sync([book]);
  setUp(() async {
    temp = await Directory.systemTemp.createTemp('bangumi-sync-test-');
    a = await Directory('${temp.path}/a').create();
    b = await Directory('${temp.path}/b').create();
    await File('${a.path}/1.epub').writeAsBytes([1]);
    await File('${b.path}/50.epub').writeAsBytes([1]);
    client = OcrClient();
  });
  tearDown(() => temp.delete(recursive: true));

  test(
      'links and cached info follow same checksum across different local book IDs',
      () async {
    final initial = await store(a, bookA).bind(info(9585, '示例书名'));
    await store(a, bookA)
        .saveInfo(BangumiData.revision(initial)!, info(9585, '示例书名'));
    await sync(a, bookA);
    await sync(b, bookB);
    expect(BangumiData.bookId(await store(b, bookB).read()), 9585);
    expect(BangumiData.content(await store(b, bookB).read(), 'info')['name_cn'],
        '示例书名');
    final count = client.uploaded.length;
    await sync(b, bookB);
    expect(client.uploaded.length, count);
    expect(utf8.decode(client.files.values.first), isNot(contains('secret')));
    expect(
        client.uploaded
            .every((path) => path.startsWith('modu/bangumi-metadata-v1/')),
        isTrue);
  });

  test('metadata syncs without downloading the original', () async {
    await store(a, bookA).bind(info(9585, '示例书名'));
    await sync(a, bookA);
    await File('${b.path}/50.epub').delete();
    final downloads = client.downloads;
    await sync(b, bookB);
    expect(client.downloads, greaterThan(downloads));
    expect(BangumiData.bookId(await store(b, bookB).read()), 9585);
    await File('${b.path}/50.epub').writeAsBytes([1]);
    await sync(b, bookB);
    expect(BangumiData.bookId(await store(b, bookB).read()), 9585);
  });

  test('unlink tombstone propagates; old cache does not resurrect association',
      () async {
    await store(a, bookA).bind(info(9585, '示例书名'));
    await sync(a, bookA);
    await sync(b, bookB);
    await store(b, bookB).bind(null);
    await sync(b, bookB);
    await sync(a, bookA);
    expect(BangumiData.bookId(await store(a, bookA).read()), null);
    expect((await store(a, bookA).read())['sections'], isEmpty);
  });

  test('local rebind during download wins over old remote response', () async {
    await store(a, bookA).bind(info(1, 'Old'));
    await sync(a, bookA);
    client.afterDownload = () async {
      await store(b, bookB).bind(info(2, 'New'));
    };
    await sync(b, bookB);
    await sync(a, bookA);
    expect(BangumiData.bookId(await store(a, bookA).read()), 2);
    expect(BangumiData.content(await store(a, bookA).read(), 'info')['name_cn'],
        'New');
  });

  test('failed read-back retains pending publication and local link for retry',
      () async {
    await store(a, bookA).bind(info(9585, '示例书名'));
    client.corrupt = true;
    await expectLater(sync(a, bookA), throwsA(isA<FormatException>()));
    expect(BangumiData.bookId(await store(a, bookA).read()), 9585);
    client.corrupt = false;
    await sync(a, bookA);
    await sync(b, bookB);
    expect(BangumiData.bookId(await store(b, bookB).read()), 9585);
    expect(BangumiData.content(await store(b, bookB).read(), 'info')['name_cn'],
        '示例书名');
  });

  test('another checksum cannot reuse this book association', () async {
    await store(a, bookA).bind(info(9585, '示例书名'));
    await sync(a, bookA);
    final other = bookB.copyWith(id: 51, md5: md5.convert([2]).toString());
    await File('${b.path}/51.epub').writeAsBytes([2]);
    await sync(b, other);
    expect(BangumiData.bookId(await store(b, other).read()), null);
  });

  test('cached public comments travel with the sidecar to another device',
      () async {
    final bound = await store(a, bookA).bind(info(9585, '示例书名'));
    await store(a, bookA).saveComments(
        BangumiData.revision(bound)!,
        const BangumiCommentsPage(
          comments: [
            {
              'id': 7,
              'user': 'reader',
              'comment': '公开短评',
              'rate': 8,
              'updatedAt': 1765500000,
            }
          ],
          total: 1,
          nextOffset: 1,
          hasMore: false,
        ));
    await sync(a, bookA);
    await sync(b, bookB);
    final content =
        BangumiData.content(await store(b, bookB).read(), 'comments');
    expect(content['total'], 1);
    expect(content['nextOffset'], 1);
    expect(content['hasMore'], false);
    expect((content['items'] as List).single, {
      'id': 7,
      'user': 'reader',
      'comment': '公开短评',
      'rate': 8,
      'updatedAt': 1765500000,
    });
    // Round-trip again: the verified remote snapshot is stable and bounded.
    final uploaded = client.uploaded.length;
    await sync(b, bookB);
    expect(client.uploaded.length, uploaded);
    expect(utf8.decode(client.files.values.first), isNot(contains('token')));
  });
  test('private and deleted books do not publish Bangumi links', () async {
    SharedPreferences.setMockInitialValues({});
    await Prefs().initPrefs();
    final library = PrivateLibrary.instance;
    library.setPluginActive(true);
    addTearDown(() => library.setPluginActive(false));
    await library.unlock();
    await store(a, bookA).bind(info(9585, 'Private'));
    await sync(a, bookA.copyWith(isDeleted: true));
    await library.setBooksPrivate([bookA], true);
    library.lock();
    await sync(a, bookA);
    expect(client.uploaded, isEmpty);
    expect(client.downloads, 0);
  });
}
