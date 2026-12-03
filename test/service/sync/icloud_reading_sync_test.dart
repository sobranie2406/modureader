import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/enums/sync_protocol.dart';
import 'package:modu_reader/service/sync/book_file_sync.dart';
import 'package:modu_reader/service/sync/icloud_client.dart';
import 'package:modu_reader/service/sync/matched_reading_sync.dart';
import 'package:modu_reader/service/sync/icloud_reading_sync.dart';
import 'package:modu_reader/service/sync/row_sync_engine.dart';
import 'package:modu_reader/service/sync/row_sync_record.dart';
import 'package:modu_reader/service/sync/row_sync_store.dart';
import 'package:modu_reader/service/sync/sync_client_factory.dart';
import 'package:modu_reader/service/sync/sync_paths.dart';
import 'package:modu_reader/service/sync/sync_preview.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'row_sync_test.dart' show fixture, noteRow, bookRow, MemorySyncClient;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final metadata = <String, Map<String, Object?>>{};
  final blobs = <String, List<int>>{};
  late Directory temp;
  late ICloudSyncClient client;
  var account = 'account-A', revision = 0, conflicts = 0;
  var breakDownload = false;
  Map<String, Object?> entry(String path, int size, bool directory) => {
        'id': path,
        'path': path,
        'tag': 'v${++revision}',
        'dir': directory,
        'size': size,
        'modified': revision
      };

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Prefs().initPrefs();
    temp = await Directory.systemTemp.createTemp('modu-cloud-regression-');
    metadata.clear();
    blobs.clear();
    revision = conflicts = 0;
    account = 'account-A';
    breakDownload = false;
    client = ICloudSyncClient(account);
    messenger.setMockMethodCallHandler(ICloudSyncClient.channel, (call) async {
      if (call.method == 'account') return account;
      final arg = call.arguments as Map;
      if (arg['account'] != account) {
        throw PlatformException(code: 'icloud_account');
      }
      final path = arg['path'] as String? ?? '';
      switch (call.method) {
        case 'stat':
          return metadata[path];
        case 'mkdir':
          metadata.putIfAbsent(path, () => entry(path, 0, true));
          return null;
        case 'changes':
          return {
            'records': metadata.values.toList(),
            'deleted': [],
            'token': Uint8List(1),
            'more': false
          };
        case 'put':
          if (arg['createOnly'] == true && metadata.containsKey(path) ||
              arg['tag'] != null && metadata[path]?['tag'] != arg['tag']) {
            throw PlatformException(code: 'icloud_conflict');
          }
          if (path == RowSyncEngine.remotePath && conflicts > 0) {
            conflicts--;
            throw PlatformException(code: 'icloud_conflict');
          }
          final bytes = await File(arg['local'] as String).readAsBytes();
          blobs[path] = bytes;
          metadata[path] = entry(path, bytes.length, false);
          return null;
        case 'get':
          final bytes = blobs[path];
          if (bytes == null) throw PlatformException(code: 'icloud_missing');
          await File(arg['local'] as String).writeAsBytes(bytes);
          if (breakDownload) throw PlatformException(code: 'icloud_temporary');
          return null;
        case 'remove':
          metadata.remove(path);
          blobs.remove(path);
          return null;
        default:
          throw UnsupportedError(call.method);
      }
    });
  });
  tearDown(() async {
    messenger.setMockMethodCallHandler(ICloudSyncClient.channel, null);
    await temp.delete(recursive: true);
    debugDefaultTargetPlatformOverride = null;
    SyncClientFactory.resetCurrentClient();
  });

  test(
      'another library receives books, covers, notes, positions and sessions through the common transport',
      () async {
    final a = await fixture();
    final empty = await fixture(install: false);
    await empty.delete('tb_books');
    await empty.transaction(RowSyncStore.install);
    addTearDown(a.close);
    addTearDown(empty.close);
    await a.insert('tb_notes', noteRow(1, 'chapter-highlight'));
    await a.update(
        'tb_books',
        {
          'cover_path': 'cover/art.jpg',
          'last_read_position': 'chapter-3',
          'reading_percentage': 0.7
        },
        where: 'id=1');
    await a.insert('tb_reading_time', {
      'book_id': 1,
      'date': '2026-12-01T12:00:00Z',
      'reading_time': 75,
      'round': 1
    });
    final original =
        await File('${temp.path}/book').writeAsBytes([0, 255, 3, 44]);
    final cover = await File('${temp.path}/cover').writeAsBytes([15, 88]);
    Future<void> assets() async {
      await client.mkdirAll(SyncPaths.books);
      await client.mkdirAll(SyncPaths.covers);
      await syncBookFiles(
          client: client,
          currentPaths: ['file/same-content.epub'],
          listedPaths: {},
          localFile: (_) => original,
          upload: client.uploadFile);
      await client.uploadFile(cover.path, SyncPaths.data('cover/art.jpg'));
    }

    conflicts = 1;
    final source = RowSyncStore(a);
    await expectLater(
        RowSyncEngine(
                store: source,
                client: client,
                cache: temp,
                beforePublish: assets,
                onPreview: (_) async => const SyncPreviewDecision.cancel())
            .synchronize(),
        throwsA(isA<SyncPreviewCancelled>()));
    expect(blobs, isEmpty);
    await RowSyncEngine(
            store: source, client: client, cache: temp, beforePublish: assets)
        .synchronize();
    expect(conflicts, 0);
    final other = ICloudSyncClient(account);
    await RowSyncEngine(store: RowSyncStore(empty), client: other, cache: temp)
        .synchronize();
    final book = (await empty.query('tb_books')).single;
    expect(book['last_read_position'], 'chapter-3');
    expect(book['reading_percentage'], 0.7);
    expect((await empty.query('tb_notes')).single['cfi'], 'chapter-highlight');
    expect((await empty.query('tb_reading_time')).single['reading_time'], 75);
    for (final field in ['file_path', 'cover_path']) {
      final relative = book[field] as String;
      final received = File('${temp.path}/received');
      await other.downloadFile(SyncPaths.data(relative), received.path);
      expect(await received.readAsBytes(),
          await (field == 'file_path' ? original : cover).readAsBytes());
    }
  });

  test(
      'account change, stale conditional writes and partial downloads fail safely',
      () async {
    final file = await File('${temp.path}/original').writeAsString('original');
    final path = SyncPaths.database('database8.db');
    await client.uploadFileConditionally(file.path, path, createOnly: true);
    final tag = (await client.readProps(path))!.eTag;
    await client.uploadFileConditionally(file.path, path, expectedETag: tag);
    await expectLater(
        client.uploadFileConditionally(file.path, path, expectedETag: tag),
        throwsA(isA<DioException>()
            .having((e) => e.response?.statusCode, 'status', 412)));
    breakDownload = true;
    final dest =
        await File('${temp.path}/destination').writeAsString('retained');
    await expectLater(client.downloadFile(path, dest.path),
        throwsA(isA<PlatformException>()));
    expect(await dest.readAsString(), 'retained');
    account = 'account-B';
    await expectLater(
        client.readDir(SyncPaths.root), throwsA(isA<PlatformException>()));
    await expectLater(
        client.uploadFile(file.path, 'modu/../other'), throwsFormatException);
  });

  test('directory changes are committed only after the final page', () async {
    final tokens = <int?>[];
    var offline = false;
    Map<String, Object?> page(
            int token, bool more, List<Map<String, Object?>> records,
            {List<String> deleted = const []}) =>
        {
          'token': Uint8List.fromList([token]),
          'more': more,
          'records': records,
          'deleted': deleted
        };
    messenger.setMockMethodCallHandler(ICloudSyncClient.channel, (call) async {
      expect(call.method, 'changes');
      final token = (call.arguments['token'] as Uint8List?)?.single;
      tokens.add(token);
      switch (token) {
        case null:
          return page(1, false, [entry('modu/first', 0, false)]);
        case 1:
          return page(2, true, [entry('modu/second', 4, false)]);
        case 2:
          if (offline) throw PlatformException(code: 'icloud_temporary');
          return page(3, false, [entry('modu/nested/child', 9, false)],
              deleted: ['modu/first']);
        default:
          throw StateError('Unexpected token');
      }
    });
    expect((await client.readDir('modu')).single.name, 'first');
    offline = true;
    await expectLater(
        client.readDir('modu'), throwsA(isA<PlatformException>()));
    offline = false;
    expect((await client.readDir('modu')).single.name, 'second');
    expect(tokens, [null, 1, 2, 1, 2]);
  });

  test(
      'legacy reading beta stays selected, pauses before expanding uploads and preserves WebDAV configuration',
      () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    SharedPreferences.setMockInitialValues({
      'iCloudReadingSync': true,
      'webdavStatus': true,
      'remoteLibraryConnection': 'independent'
    });
    await Prefs().initPrefs();
    expect(SyncClientFactory.getCurrentSyncProtocol(), SyncProtocol.icloud);
    expect(Prefs().webdavStatus, isFalse);
    SyncClientFactory.switchProtocol(SyncProtocol.s3);
    expect(SyncClientFactory.getCurrentSyncProtocol(), SyncProtocol.s3);
    SyncClientFactory.switchProtocol(SyncProtocol.icloud);
    expect(Prefs().prefs.getString('remoteLibraryConnection'), 'independent');
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    expect(SyncClientFactory.availableProtocols,
        [SyncProtocol.webdav, SyncProtocol.s3]);
    expect(SyncClientFactory.getCurrentSyncProtocol(), SyncProtocol.s3);
  });

  test(
      'file-free iCloud matches real file hashes, never imports an unknown book, and retains annotations on mixed-mode devices',
      () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    SyncClientFactory.switchProtocol(SyncProtocol.icloud);
    await Prefs().setSyncBookFiles(false);
    final original =
        await File('${temp.path}/First.epub').writeAsBytes([42, 99, 128]);
    final renamed = await original.copy('${temp.path}/Renamed.epub');
    final hash = (await md5.bind(original.openRead()).first).toString();
    final renamedHash = (await md5.bind(renamed.openRead()).first).toString();
    final otherHash = md5.convert([42, 99, 129]).toString();
    Future<Database> local(int id, String hash, String filename) async {
      final db = await fixture(bookId: id, install: false);
      await db.update('tb_books', {
        'file_md5': hash,
        'file_path': 'file/$filename',
        'title': 'Same title'
      });
      await db.transaction(RowSyncStore.install);
      addTearDown(db.close);
      return db;
    }

    final a = await local(10, hash, 'First.epub');
    final b = await local(77, otherHash, 'First.epub');
    final c = await local(93, renamedHash, 'Renamed.epub');
    Future<MatchedReadingSync> prepared(
        Database db, Set<String> localFiles) async {
      final m =
          MatchedReadingSync(RowSyncStore(db), ICloudSyncClient(account), temp);
      await m.prepare(localFiles, readFullLibrary: Prefs().readingDataOnly);
      return m;
    }

    await a.update('tb_books',
        {'last_read_position': 'chapter-9', 'reading_percentage': 0.75});
    await a.insert('tb_notes', noteRow(10, 'highlight-A'));
    await a.insert('tb_reading_time', {
      'book_id': 10,
      'date': '2026-12-01T10:00:00Z',
      'reading_time': 90,
      'round': 1
    });
    await expectLater(
        (await prepared(a, {hash})).mergeAndPublish(
            preview: (_) async => const SyncPreviewDecision.cancel()),
        throwsA(isA<SyncPreviewCancelled>()));
    expect(blobs, isEmpty);
    await (await prepared(a, {hash})).mergeAndPublish();
    expect(blobs.keys, hasLength(1));
    expect(blobs.keys.single,
        startsWith('${MatchedReadingSync.directory}/$hash/'));
    expect(utf8.decode(blobs.values.single, allowMalformed: true),
        isNot(contains('First.epub')));
    await expectLater(
        client.uploadFile(original.path, SyncPaths.data('file/First.epub')),
        throwsStateError);
    await (await prepared(b, {otherHash})).mergeAndPublish();
    expect(await b.query('tb_notes'), isEmpty);
    expect((await b.query('tb_books')).length, 1);
    expect((await b.query('tb_books')).single['last_read_position'], 'start');
    // A later independent import now matches without replacing the first book.
    await b.insert('tb_books', {
      ...bookRow(78, md5: renamedHash),
      'last_read_position': '',
      'file_path': 'file/Renamed.epub'
    });
    await (await prepared(b, {otherHash, renamedHash})).mergeAndPublish();
    expect(
        (await b.query('tb_books', where: 'id=78'))
            .single['last_read_position'],
        'chapter-9');
    expect((await b.query('tb_notes')).single['book_id'], 78);
    expect((await b.query('tb_reading_time')).single['reading_time'], 90);
    // A full-sync device consumes the same readings via its ordinary row merge.
    await Prefs().setSyncBookFiles(true);
    final full = await prepared(c, {renamedHash});
    await RowSyncEngine(
            store: RowSyncStore(c),
            client: client,
            cache: temp,
            additionalReadingRecords: full.incoming)
        .synchronize();
    await c.insert('tb_notes', noteRow(93, 'highlight-C'));
    await RowSyncEngine(store: RowSyncStore(c), client: client, cache: temp)
        .synchronize();
    await Prefs().setSyncBookFiles(false);
    await (await prepared(a, {hash})).mergeAndPublish();
    expect((await a.query('tb_notes')).map((r) => r['cfi']),
        containsAll(['highlight-A', 'highlight-C']));
    expect((await a.query('tb_books')).single['file_path'], 'file/First.epub');
  });

  test(
      'imports earlier CloudKit reading progress through the full-library merge',
      () async {
    final db = await fixture();
    addTearDown(db.close);
    final store = RowSyncStore(db);
    final row =
        (await store.snapshot()).firstWhere((r) => r.kind == 'position');
    final record = RowSyncRecord('position', row.id, row.clock + 1000, 'legacy',
        false, {'last_read_position': 'restored', 'reading_percentage': 0.88});
    messenger.setMockMethodCallHandler(ICloudSyncClient.channel, (call) async {
      expect(call.method, 'read');
      final id = (call.arguments['ids'] as List).single;
      return {
        id: {
          'tag': 'v1',
          'payload': Uint8List.fromList(utf8.encode(jsonEncode({
            'version': 1,
            'records': [record.toMap()]
          })))
        }
      };
    });
    final old = (await readLegacyICloudHistory(store, account))!;
    expect(old.single.data['last_read_position'], 'restored');
    expect((await db.query('tb_books')).single['last_read_position'], 'start');
    final cloud = MemorySyncClient();
    await RowSyncEngine(
            store: store,
            client: cloud,
            cache: temp,
            additionalReadingRecords: old)
        .synchronize();
    expect(
        (await db.query('tb_books')).single['last_read_position'], 'restored');
    final fresh = await fixture();
    addTearDown(fresh.close);
    await RowSyncEngine(store: RowSyncStore(fresh), client: cloud, cache: temp)
        .synchronize();
    expect((await fresh.query('tb_books')).single['last_read_position'],
        'restored');
  });
}
