import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:modu_reader/service/sync/matched_reading_sync.dart';
import 'package:modu_reader/service/sync/row_sync_store.dart';
import 'package:modu_reader/service/sync/sync_client_base.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'row_sync_test.dart' show fixture, noteRow;

Future<void> checkMatchedReadingTransport(SyncClientBase client) async {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  final cache = await Directory.systemTemp.createTemp('modu-matched-');
  addTearDown(() => cache.delete(recursive: true));
  const hash = 'd41d8cd98f00b204e9800998ecf8427e';
  Future<Database> imported(int id) async {
    final db = await fixture(bookId: id, install: false);
    addTearDown(db.close);
    await db.update('tb_books', {
      'file_md5': hash,
      'file_path': 'file/renamed-$id.epub',
      'last_read_position': ''
    });
    await db.transaction(RowSyncStore.install);
    return db;
  }

  final a = await imported(11);
  final b = await imported(29);
  Future<void> sync(Database db) async {
    final data = MatchedReadingSync(RowSyncStore(db), client, cache);
    await data.prepare({hash}, readFullLibrary: true);
    await data.mergeAndPublish();
  }

  await a.insert('tb_notes', noteRow(11, 'chapter-note'));
  await a.update(
      'tb_books', {'last_read_position': 'p5', 'reading_percentage': 0.5});
  await sync(a);
  await sync(b);
  expect((await b.query('tb_books')).single['last_read_position'], 'p5');
  expect((await b.query('tb_notes')).single['book_id'], 29);
  // A new device in progress-only mode must not consume the existing notes log.
  final c = await imported(31);
  Future<void> progress(Database db) async {
    final data =
        MatchedReadingSync(RowSyncStore(db), client, cache, progressOnly: true);
    await data.prepare({hash}, readFullLibrary: true);
    await data.mergeAndPublish();
  }

  await a.insert('tb_notes', {...noteRow(11, 'mark'), 'type': 'bookmark'});
  await progress(a);
  await progress(c);
  expect((await c.query('tb_books')).single['last_read_position'], 'p5');
  expect((await c.query('tb_notes')).single['type'], 'bookmark');
  await c.update(
      'tb_books', {'last_read_position': 'p2', 'reading_percentage': 0.2});
  await c.delete('tb_notes');
  await progress(c);
  await progress(a);
  expect((await a.query('tb_books')).single['last_read_position'], 'p2');
  expect((await a.query('tb_notes')).single['type'], 'highlight');
  expect(await client.readProps('modu/data/file'), isNull);
  expect(await client.readProps('modu/database8.db'), isNull);
}
