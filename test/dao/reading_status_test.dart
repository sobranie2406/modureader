import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/dao/book.dart';
import 'package:modu_reader/dao/database.dart';
import 'package:modu_reader/enums/reading_status.dart';
import 'package:modu_reader/models/book.dart';
import 'package:modu_reader/providers/book_filters.dart';
import 'package:modu_reader/providers/book_list.dart';
import 'package:modu_reader/service/bookshelf/reading_status_actions.dart';
import 'package:modu_reader/service/sync/row_sync_engine.dart';
import 'package:modu_reader/service/sync/row_sync_record.dart';
import 'package:modu_reader/service/sync/row_sync_store.dart';
import 'package:modu_reader/utils/get_path/get_base_path.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../service/sync/row_sync_test.dart' show bookRow;

class _Paths extends PathProviderPlatform {
  _Paths(this.root);
  final String root;
  @override
  Future<String?> getApplicationDocumentsPath() async => root;
  @override
  Future<String?> getApplicationSupportPath() async => root;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  late Directory root;
  late PathProviderPlatform previousPaths;
  late String previousDocumentPath;
  late Database db;

  setUp(() async {
    await DBHelper.close();
    root = await Directory.systemTemp.createTemp('modu-reading-status-');
    previousPaths = PathProviderPlatform.instance;
    previousDocumentPath = documentPath;
    PathProviderPlatform.instance = _Paths(root.path);
    SharedPreferences.setMockInitialValues({});
    await Prefs().initPrefs();
    await initBasePath();
    db = await DBHelper().database;
  });

  tearDown(() async {
    await DBHelper.close();
    PathProviderPlatform.instance = previousPaths;
    documentPath = previousDocumentPath;
    await root.delete(recursive: true);
  });

  Future<void> insertBook(int id, double percentage,
      {ManualReadingStatus? manual}) async {
    await db.insert('tb_books', {
      ...bookRow(id, md5: 'book-$id'),
      'reading_percentage': percentage,
      if (manual != null) 'manual_reading_status': manual.name,
    });
  }

  test('fresh database has manual_reading_status column defaulting to follow',
      () async {
    expect(await db.getVersion(), currentDbVersion);
    final columns = (await db.rawQuery('PRAGMA table_info(tb_books)'))
        .map((row) => row['name'])
        .toSet();
    expect(columns, contains('manual_reading_status'));
    await insertBook(1, 0.5);
    expect(await bookDao.selectManualReadingStatus(1),
        ManualReadingStatus.followProgress);
    final book = await bookDao.selectBookById(1);
    expect(book.manualReadingStatus, ManualReadingStatus.followProgress);
    expect(book.readingStatus, ReadingStatus.reading);
  });

  test('v11 upgrade adds the column, preserves books and defaults to follow',
      () async {
    await insertBook(1, 0.6);
    await bookDao.updateManualReadingStatus(1, ManualReadingStatus.shelved);
    // Reconstruct a v11 schema: remove the v12 column and lower the version.
    await db.execute('ALTER TABLE tb_books DROP COLUMN manual_reading_status');
    await db.setVersion(11);
    await DBHelper.close();
    db = await DBHelper().database;
    expect(await db.getVersion(), 12);
    final columns = (await db.rawQuery('PRAGMA table_info(tb_books)'))
        .map((row) => row['name'])
        .toSet();
    expect(columns, contains('manual_reading_status'));
    final book = await bookDao.selectBookById(1);
    expect(book.title, 'Synthetic book');
    expect(book.readingPercentage, 0.6);
    expect(book.manualReadingStatus, ManualReadingStatus.followProgress);
    expect(book.readingStatus, ReadingStatus.reading);
    // The upgraded database accepts new manual statuses.
    await bookDao.updateManualReadingStatus(1, ManualReadingStatus.abandoned);
    expect((await bookDao.selectBookById(1)).readingStatus,
        ReadingStatus.abandoned);
  });

  test('Book.fromDb parses manual status; toMap never writes it', () async {
    await insertBook(1, 0.3);
    await bookDao.updateManualReadingStatus(1, ManualReadingStatus.shelved);
    final book = await bookDao.selectBookById(1);
    expect(book.manualReadingStatus, ManualReadingStatus.shelved);
    expect(book.toMap().containsKey('manual_reading_status'), isFalse);
    expect(book.copyWith().manualReadingStatus, ManualReadingStatus.shelved);
    expect(
        Book.fromDb({
          ...book.toMap(),
          'id': 1,
          'manual_reading_status': 'abandoned'
        }).manualReadingStatus,
        ManualReadingStatus.abandoned);
    expect(
        Book.fromDb({...book.toMap(), 'id': 1, 'manual_reading_status': null})
            .manualReadingStatus,
        ManualReadingStatus.followProgress);
    expect(
        Book.fromDb(
                {...book.toMap(), 'id': 1, 'manual_reading_status': 'garbage'})
            .manualReadingStatus,
        ManualReadingStatus.followProgress);
  });

  test(
      'DAO manual status persists and survives stale Book updates, progress '
      'writes and round resets', () async {
    await insertBook(1, 0.4);
    final stale = await bookDao.selectBookById(1);
    expect(
        await bookDao.updateManualReadingStatus(1, ManualReadingStatus.shelved),
        1);
    expect(await bookDao.selectManualReadingStatus(1),
        ManualReadingStatus.shelved);
    // A stale snapshot saved through updateBook must not overwrite the status.
    stale.title = 'Renamed with stale snapshot';
    await bookDao.updateBook(stale);
    var book = await bookDao.selectBookById(1);
    expect(book.title, 'Renamed with stale snapshot');
    expect(book.manualReadingStatus, ManualReadingStatus.shelved);
    // Progress writes must not clear the manual override.
    final position = await bookDao.readReadingPosition(1);
    await bookDao.updateReadingPosition(1, 'chapter-5', 0.97,
        expectedRevision: position.revision);
    book = await bookDao.selectBookById(1);
    expect(book.readingPercentage, 0.97);
    expect(book.manualReadingStatus, ManualReadingStatus.shelved);
    expect(book.readingStatus, ReadingStatus.shelved);
    await bookDao.resetReadingPosition(1);
    book = await bookDao.selectBookById(1);
    expect(book.manualReadingStatus, ManualReadingStatus.shelved);
    // Updating to another status and back to follow works.
    await bookDao.updateManualReadingStatus(1, ManualReadingStatus.abandoned);
    expect(await bookDao.selectManualReadingStatus(1),
        ManualReadingStatus.abandoned);
    await bookDao.updateManualReadingStatus(
        1, ManualReadingStatus.followProgress);
    expect(await bookDao.selectManualReadingStatus(1),
        ManualReadingStatus.followProgress);
    // Unknown book updates change nothing.
    expect(
        await bookDao.updateManualReadingStatus(
            999, ManualReadingStatus.shelved),
        0);
  });

  test('manual status stays local: no book payload field and no position churn',
      () async {
    await insertBook(1, 0.5);
    final before = await RowSyncStore(db).snapshot();
    final bookBefore = before.singleWhere((r) => r.kind == 'book');
    final positionBefore = before.singleWhere((r) => r.kind == 'position');
    await bookDao.updateManualReadingStatus(1, ManualReadingStatus.abandoned);
    final snapshot = await RowSyncStore(db).snapshot();
    final bookRecord = snapshot.singleWhere((r) => r.kind == 'book');
    expect(bookRecord.data, bookBefore.data);
    expect(bookRecord.data.containsKey('manual_reading_status'), isFalse);
    expect(bookRecord.data.keys, isNot(contains('manual_status')));
    final positionAfter = snapshot.singleWhere((r) => r.kind == 'position');
    expect(positionAfter.clock, positionBefore.clock);
    expect(positionAfter.revision, positionBefore.revision);
  });

  test('manual status keeps the timestamp of a pending book change', () async {
    await insertBook(1, 0.5);
    final before = await bookDao.selectBookById(1);
    await bookDao.updateManualReadingStatus(1, ManualReadingStatus.shelved);
    final snapshot = await RowSyncStore(db).snapshot();
    final record = snapshot.singleWhere((r) => r.kind == 'book');
    expect(DateTime.parse(record.data['update_time'] as String),
        before.updateTime);
  });

  test('manual status cannot be saved for a missing book', () async {
    await insertBook(1, 0.5);
    final missing = (await bookDao.selectBookById(1)).copyWith(id: 999);
    var refreshed = false;
    await expectLater(
      persistManualReadingStatus(missing, ManualReadingStatus.abandoned,
          refresh: () async {
        refreshed = true;
      }),
      throwsStateError,
    );
    expect(missing.manualReadingStatus, ManualReadingStatus.followProgress);
    expect(refreshed, isFalse);
    await db.update('tb_books', {'is_deleted': 1}, where: 'id = 1');
    expect(
        await bookDao.updateManualReadingStatus(1, ManualReadingStatus.shelved),
        0);
  });

  test('continuing reading clears shelved/abandoned back to follow progress',
      () async {
    await insertBook(1, 0.4);
    await insertBook(2, 0.4);
    await insertBook(3, 0.4);
    await bookDao.updateManualReadingStatus(1, ManualReadingStatus.shelved);
    await bookDao.updateManualReadingStatus(2, ManualReadingStatus.abandoned);
    var refreshed = 0;
    Future<void> refresh() async => refreshed++;
    final book1 = await bookDao.selectBookById(1);
    final book2 = await bookDao.selectBookById(2);
    final book3 = await bookDao.selectBookById(3);
    await clearManualReadingStatus(book1, refresh: refresh);
    expect(book1.manualReadingStatus, ManualReadingStatus.followProgress);
    expect(book1.readingStatus, ReadingStatus.reading);
    expect(await bookDao.selectManualReadingStatus(1),
        ManualReadingStatus.followProgress);
    expect(refreshed, 1);
    await clearManualReadingStatus(book2, refresh: refresh);
    expect(book2.manualReadingStatus, ManualReadingStatus.followProgress);
    expect(await bookDao.selectManualReadingStatus(2),
        ManualReadingStatus.followProgress);
    expect(refreshed, 2);
    // A book already following progress is untouched and does not refresh.
    await clearManualReadingStatus(book3, refresh: refresh);
    expect(refreshed, 2);
    // Even a stale snapshot still clears the stored override.
    await bookDao.updateManualReadingStatus(1, ManualReadingStatus.shelved);
    final stale = book3.copyWith(id: 1);
    await clearManualReadingStatus(stale, refresh: refresh);
    expect(await bookDao.selectManualReadingStatus(1),
        ManualReadingStatus.followProgress);
    expect(refreshed, 3);
  });

  test('BookList filters by final status with exclusive groups and stacking',
      () async {
    // 1: not started (auto, 0%); 2: reading (auto, 50%); 3: finished (auto, 100%)
    // 4: shelved (manual, 50%); 5: abandoned (manual, 0%)
    // 6: finished progress but manually shelved; 7: not started but abandoned
    await insertBook(1, 0.0);
    await insertBook(2, 0.5);
    await insertBook(3, 1.0);
    await insertBook(4, 0.5, manual: ManualReadingStatus.shelved);
    await insertBook(5, 0.0, manual: ManualReadingStatus.abandoned);
    await insertBook(6, 0.99, manual: ManualReadingStatus.shelved);
    await insertBook(7, 0.01, manual: ManualReadingStatus.abandoned);

    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.listen(bookListProvider, (_, __) {});
    final notifier =
        container.read(readingStatusFilterNotifierProvider.notifier);

    Future<List<int>> visibleIds() async {
      container.read(readingStatusFilterNotifierProvider);
      await container.read(bookListProvider.notifier).refresh();
      final groups = await container.read(bookListProvider.future);
      return groups.expand((group) => group).map((book) => book.id).toList()
        ..sort();
    }

    // Default: everything visible.
    expect(await visibleIds(), [1, 2, 3, 4, 5, 6, 7]);

    // Single group: primary filters by final status.
    notifier.toggle(ReadingStatusFilter.notStarted);
    expect(await visibleIds(), [1]);

    notifier.toggle(ReadingStatusFilter.reading);
    expect(await visibleIds(), [2]);

    notifier.toggle(ReadingStatusFilter.finished);
    expect(await visibleIds(), [3]);

    // Stacked = intersection: progress-derived finished (≥98%) AND manually
    // shelved → only book 6 (99%, shelved).
    notifier.toggle(ReadingStatusFilter.shelved);
    expect(await visibleIds(), [6]);

    // Stacked finished + abandoned: no book has finished progress and is
    // manually abandoned.
    notifier.toggle(ReadingStatusFilter.abandoned);
    expect(await visibleIds(), []);

    // Primary cleared, special abandoned only: manual mark decides → 5, 7.
    notifier.toggle(ReadingStatusFilter.finished);
    expect(await visibleIds(), [5, 7]);

    // Special cleared → back to all.
    notifier.toggle(ReadingStatusFilter.abandoned);
    expect(await visibleIds(), [1, 2, 3, 4, 5, 6, 7]);

    // Special only shelved: 4 and 6.
    notifier.toggle(ReadingStatusFilter.shelved);
    expect(await visibleIds(), [4, 6]);

    // Stacked 「正在读 + 搁置」 = progress-derived reading (2%–98%) AND manual
    // shelved. Book 4 (50%, shelved) matches; book 2 (50%, follow) is not
    // manually shelved; book 6 (99%, shelved) is derived finished, not reading.
    notifier.toggle(ReadingStatusFilter.reading);
    expect(await visibleIds(), [4]);

    // Marking book 2 (50%) shelved makes it satisfy reading progress AND
    // manual shelved immediately.
    await bookDao.updateManualReadingStatus(2, ManualReadingStatus.shelved);
    expect(await visibleIds(), [2, 4]);

    // With the special chip cleared, only primary 「正在读」 remains and it
    // filters by final status: book 2 is now finally shelved, so hidden.
    notifier.toggle(ReadingStatusFilter.shelved);
    expect(await visibleIds(), []);

    // Clearing book 2 back to follow progress returns it to reading.
    await bookDao.updateManualReadingStatus(
        2, ManualReadingStatus.followProgress);
    expect(await visibleIds(), [2]);
  });

  test(
      'old v1.3.15 client opens the v12 library, writes and syncs; new version '
      'reopens with manual status intact', () async {
    await insertBook(1, 0.6);
    await bookDao.updateManualReadingStatus(1, ManualReadingStatus.shelved);
    final path = db.path;
    await DBHelper.close();

    // Released v1.3.15 opens with version 11, the same onCreate/onUpgrade/onOpen
    // callbacks and no onDowngrade. sqflite silently stamps user_version down
    // to 11 instead of failing, leaving the additive v12 column in place.
    final oldClient = await databaseFactory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 11,
        onOpen: (db) async {
          await RowSyncStore.ensureRounds(db);
          await db.transaction(RowSyncStore.ensureReviews);
        },
      ),
    );
    expect(await oldClient.getVersion(), 11);

    // Old Book.toMap/updateBook only writes its known columns.
    await oldClient.update(
        'tb_books',
        {
          'title': 'Renamed by old client',
          'update_time': DateTime.now().toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [1]);
    final oldRow =
        (await oldClient.query('tb_books', where: 'id = ?', whereArgs: [1]))
            .single;
    expect(oldRow['title'], 'Renamed by old client');
    expect(oldRow['manual_reading_status'], 'shelved');

    // The old client's v9 sync snapshot works on the shared schema and never
    // exports the manual status (same book whitelist as the new version).
    final oldRecords = await RowSyncStore(oldClient).snapshot();
    final oldBook = oldRecords.singleWhere((record) => record.kind == 'book');
    expect(oldBook.data['title'], 'Renamed by old client');
    expect(oldBook.data.containsKey('manual_reading_status'), isFalse);
    await oldClient.close();

    // New version reopens: 11 → 12 is idempotent even though the column exists.
    db = await DBHelper().database;
    expect(await db.getVersion(), currentDbVersion);
    final reopened = await bookDao.selectBookById(1);
    expect(reopened.title, 'Renamed by old client');
    expect(reopened.manualReadingStatus, ManualReadingStatus.shelved);
    expect(reopened.readingStatus, ReadingStatus.shelved);
  });

  test(
      'reopening after older clients stamp user_version 11, 10 or 9 '
      're-upgrades idempotently without losing data', () async {
    await insertBook(1, 0.4);
    await bookDao.updateManualReadingStatus(1, ManualReadingStatus.abandoned);
    final path = db.path;
    await DBHelper.close();

    for (final stamped in [11, 10, 9]) {
      // An older client without onDowngrade only rewrites the version stamp;
      // the additive v10/v11/v12 schema remains in place.
      final older = await databaseFactory.openDatabase(
        path,
        options: OpenDatabaseOptions(version: stamped),
      );
      expect(await older.getVersion(), stamped);
      await older.close();

      db = await DBHelper().database;
      expect(await db.getVersion(), currentDbVersion, reason: 'from $stamped');
      final columns = (await db.rawQuery('PRAGMA table_info(tb_books)'))
          .map((row) => row['name'] as String)
          .toList();
      expect(columns.where((name) => name == 'review').length, 1,
          reason: 'from $stamped');
      expect(columns.where((name) => name == 'manual_reading_status').length, 1,
          reason: 'from $stamped');
      expect(columns.where((name) => name == 'current_round').length, 1,
          reason: 'from $stamped');
      final timeColumns =
          (await db.rawQuery('PRAGMA table_info(tb_reading_time)'))
              .map((row) => row['name'] as String)
              .toList();
      expect(timeColumns.where((name) => name == 'round').length, 1,
          reason: 'from $stamped');
      final roundsTable = await db.rawQuery(
          "SELECT name FROM sqlite_master WHERE type='table' AND name='tb_reading_rounds'");
      expect(roundsTable, hasLength(1), reason: 'from $stamped');

      final book = await bookDao.selectBookById(1);
      expect(book.title, 'Synthetic book', reason: 'from $stamped');
      expect(book.manualReadingStatus, ManualReadingStatus.abandoned,
          reason: 'from $stamped');
      await DBHelper.close();
    }
  });

  test(
      'transport stays v9 and old-device book updates never clear local manual '
      'status', () async {
    await insertBook(1, 0.5);
    await RowSyncStore(db).snapshot();
    await bookDao.updateManualReadingStatus(1, ManualReadingStatus.shelved);
    final local = await RowSyncStore(db).snapshot();
    final localBook = local.singleWhere((record) => record.kind == 'book');

    // Released clients can only publish the shared v9 book whitelist.
    // Simulate a newer revision of the book record coming from an old device.
    final fromOldDevice = RowSyncRecord(
        'book',
        localBook.id,
        localBook.clock + 1000,
        'old-device-revision',
        false,
        {...localBook.data, 'title': 'Title edited on old device'});
    await RowSyncStore(db).merge([fromOldDevice]);
    var book = await bookDao.selectBookById(1);
    expect(book.title, 'Title edited on old device');
    expect(book.manualReadingStatus, ManualReadingStatus.shelved);
    expect(book.readingStatus, ReadingStatus.shelved);
    // The old client's snapshot also fits the new whitelist validator.
    final after = await RowSyncStore(db).snapshot();
    final mergedBook = after.singleWhere((record) => record.kind == 'book');
    expect(mergedBook.data['title'], 'Title edited on old device');
    expect(mergedBook.data.containsKey('manual_reading_status'), isFalse);

    // Outgoing archives stay on transport v9 (not the v12 app schema) and
    // never carry the local-only manual status field.
    expect(RowSyncArchive.databaseVersion, 9);
    final archive = File('${root.path}/transport-check.db');
    await RowSyncArchive.write(archive.path, after);
    final raw = await databaseFactory.openDatabase(archive.path,
        options: OpenDatabaseOptions(readOnly: true, singleInstance: false));
    try {
      expect(await raw.getVersion(), 9);
      final payloads = await raw.query('modu_sync_records',
          columns: ['payload'], where: 'kind = ?', whereArgs: ['book']);
      expect(payloads, hasLength(1));
      final payload = payloads.single['payload'] as String;
      expect(payload.contains('manual_reading_status'), isFalse);
      expect(payload.contains('manual_status'), isFalse);
      expect(payload.contains('Title edited on old device'), isTrue);
    } finally {
      await raw.close();
    }
    final readBack = await RowSyncArchive.read(archive.path);
    expect(
        readBack
            .singleWhere((r) => r.kind == 'book')
            .data
            .containsKey('manual_reading_status'),
        isFalse);
  });
}
