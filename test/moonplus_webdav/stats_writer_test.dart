import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:modu_reader/service/moonplus_webdav/moonplus_identity.dart';
import 'package:modu_reader/service/moonplus_webdav/moonplus_stats.dart';
import 'package:modu_reader/service/moonplus_webdav/moonplus_stats_import.dart';
import 'package:modu_reader/service/moonplus_webdav/moonplus_stats_writer.dart';
import 'package:modu_reader/service/sync/row_sync_record.dart';

void main() {
  sqfliteFfiInit();

  Future<Database> open() async {
    final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await db.execute('''CREATE TABLE tb_books (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      file_path TEXT,
      is_deleted INTEGER,
      file_md5 TEXT
    )''');
    await db.execute('''CREATE TABLE tb_reading_time (
      id INTEGER PRIMARY KEY,
      book_id INTEGER,
      date TEXT,
      reading_time INTEGER,
      round INTEGER NOT NULL DEFAULT 1
    )''');
    await db.execute('''CREATE TABLE modu_sync_records (
      kind TEXT NOT NULL,
      sync_id TEXT NOT NULL,
      local_id INTEGER,
      clock INTEGER NOT NULL,
      revision TEXT NOT NULL,
      deleted INTEGER NOT NULL,
      payload TEXT NOT NULL DEFAULT '{}',
      dirty INTEGER NOT NULL DEFAULT 1,
      PRIMARY KEY(kind, sync_id), UNIQUE(kind, local_id)
    )''');
    return db;
  }

  group('写回取行：来源隔离', () {
    test('月读导入的行不参与写回', () async {
      final db = await open();
      addTearDown(db.close);
      await db.insert('tb_books',
          {'id': 1, 'file_path': 'file/a.epub', 'is_deleted': 0});
      await db.insert('tb_reading_time', {
        'id': 1,
        'book_id': 1,
        'date': '2026-10-10',
        'reading_time': 60
      });
      await db.insert('modu_sync_records', {
        'kind': 'time',
        'sync_id': 'moonplus:abc',
        'local_id': 1,
        'clock': 1,
        'revision': 'r',
        'deleted': 0
      });

      final rows = await MoonplusStatsSource.loadLocalReadings(db);
      expect(rows, isEmpty);
    });

    test('默读原生的行参与写回，并带上稳定标识', () async {
      final db = await open();
      addTearDown(db.close);
      await db.insert('tb_books',
          {'id': 1, 'file_path': 'file/a.epub', 'is_deleted': 0});
      await db.insert('tb_reading_time', {
        'id': 1,
        'book_id': 1,
        'date': '2026-10-10',
        'reading_time': 60
      });
      await db.insert('modu_sync_records', {
        'kind': 'time',
        'sync_id': 'sync-native',
        'local_id': 1,
        'clock': 1,
        'revision': 'r',
        'deleted': 0
      });

      final rows = await MoonplusStatsSource.loadLocalReadings(db);
      expect(rows, hasLength(1));
      expect(rows.single.duration, 60);
      expect(rows.single.stableId, 'sync-native');
    });

    test('没有同步记录的行用行号兜底', () async {
      final db = await open();
      addTearDown(db.close);
      await db.insert('tb_books',
          {'id': 1, 'file_path': 'file/a.epub', 'is_deleted': 0});
      await db.insert('tb_reading_time', {
        'id': 7,
        'book_id': 1,
        'date': '2026-10-10',
        'reading_time': 60
      });

      final rows = await MoonplusStatsSource.loadLocalReadings(db);
      expect(rows.single.stableId, 'row:7');
    });

    test('已删除的书与零时长不参与写回', () async {
      final db = await open();
      addTearDown(db.close);
      await db.insert('tb_books',
          {'id': 1, 'file_path': 'file/a.epub', 'is_deleted': 1});
      await db.insert('tb_books',
          {'id': 2, 'file_path': '', 'is_deleted': 0});
      await db.insert('tb_books',
          {'id': 3, 'file_path': 'file/c.epub', 'is_deleted': 0});
      await db.insert('tb_reading_time', {
        'id': 1,
        'book_id': 1,
        'date': '2026-10-10',
        'reading_time': 60
      });
      await db.insert('tb_reading_time', {
        'id': 2,
        'book_id': 2,
        'date': '2026-10-10',
        'reading_time': 60
      });
      await db.insert('tb_reading_time', {
        'id': 3,
        'book_id': 3,
        'date': '2026-10-10',
        'reading_time': 0
      });

      final rows = await MoonplusStatsSource.loadLocalReadings(db);
      expect(rows, isEmpty);
    });
  });

  group('写回起始时间：跨轮次稳定', () {
    test('轮次变化不影响起始时间', () async {
      final db = await open();
      addTearDown(db.close);
      await db.insert('tb_books',
          {'id': 1, 'file_path': 'file/a.epub', 'is_deleted': 0});
      await db.insert('tb_reading_time', {
        'id': 1,
        'book_id': 1,
        'date': '2026-10-10',
        'reading_time': 60
      });
      await db.insert('modu_sync_records', {
        'kind': 'time',
        'sync_id': 'sync-native',
        'local_id': 1,
        'clock': 1,
        'revision': 'r',
        'deleted': 0
      });

      final before = await MoonplusStatsSource.loadLocalReadings(db);
      final start = MoonplusStats.startTimeFor(
        date: before.single.date,
        stableId: before.single.stableId,
      );

      // 轮次推进会刷新同步时钟，但同步标识不变，起始时间也就不变。
      await db.update('tb_reading_time', {'round': 2},
          where: 'id = ?', whereArgs: [1]);
      await db.update('modu_sync_records', {'clock': 9999},
          where: 'kind = ? AND sync_id = ?', whereArgs: ['time', 'sync-native']);

      final after = await MoonplusStatsSource.loadLocalReadings(db);
      final startAgain = MoonplusStats.startTimeFor(
        date: after.single.date,
        stableId: after.single.stableId,
      );
      expect(startAgain, start);
      expect(start, greaterThan(0));
    });

    test('同一本书同一天的多行各自有稳定标识', () async {
      final db = await open();
      addTearDown(db.close);
      await db.insert('tb_books',
          {'id': 1, 'file_path': 'file/a.epub', 'is_deleted': 0});
      for (var i = 1; i <= 3; i++) {
        await db.insert('tb_reading_time', {
          'id': i,
          'book_id': 1,
          'date': '2026-10-10',
          'reading_time': 60
        });
        await db.insert('modu_sync_records', {
          'kind': 'time',
          'sync_id': 'sync-$i',
          'local_id': i,
          'clock': 1,
          'revision': 'r',
          'deleted': 0
        });
      }

      final rows = await MoonplusStatsSource.loadLocalReadings(db);
      expect(rows, hasLength(3));
      // 稳定标识互不相同 → 派生出的开始时间不会因为共用一个键而合并。
      expect(rows.map((row) => row.stableId).toSet(), hasLength(3));
      // 同一标识重复派生得到同一个开始时间。
      final first = rows.first;
      expect(
        MoonplusStats.startTimeFor(
            date: first.date, stableId: first.stableId),
        MoonplusStats.startTimeFor(
            date: first.date, stableId: first.stableId),
      );
    });
  });

  group('身份标识约定', () {
    test('月读导入前缀与默读设备前缀各司其职', () {
      expect(MoonplusIdentity.importedTimePrefix, 'moonplus:');
      expect(MoonplusIdentity.localDevicePrefix, 'modu-');
      expect(MoonplusIdentity.importedTimeSqlExclude,
          contains(MoonplusIdentity.importedTimePrefix));
    });
  });

  group('导入侧对账', () {
    RowSyncRecord timeRecord(String syncId, int seconds) => RowSyncRecord(
          'time',
          syncId,
          1700000000000,
          'r',
          false,
          {
            'book_id': 'md5:abc',
            'date': '2026-10-10',
            'reading_time': seconds,
            'round': 1,
          },
        );

    test('Kindle 上新增的时长能推进本地已导入的行', () async {
      final db = await open();
      addTearDown(db.close);
      await db.insert('tb_books',
          {'id': 1, 'file_path': 'file/a.epub', 'is_deleted': 0});
      await db.insert('tb_reading_time', {
        'id': 1,
        'book_id': 1,
        'date': '2026-10-10',
        'reading_time': 60,
        'round': 1
      });
      await db.insert('modu_sync_records', {
        'kind': 'time',
        'sync_id': 'moonplus:abc',
        'local_id': 1,
        'clock': 1,
        'revision': 'r',
        'deleted': 0
      });

      final updated = await MoonplusStatsImport.reconcileImportedTime(
          db, [timeRecord('moonplus:abc', 150)]);
      expect(updated, 1);
      final rows = await db.query('tb_reading_time',
          where: 'id = ?', whereArgs: [1]);
      expect((rows.single['reading_time'] as num).toInt(), 150);
    });

    test('时长没变大时不改本地，避免把数改小', () async {
      final db = await open();
      addTearDown(db.close);
      await db.insert('tb_books',
          {'id': 1, 'file_path': 'file/a.epub', 'is_deleted': 0});
      await db.insert('tb_reading_time', {
        'id': 1,
        'book_id': 1,
        'date': '2026-10-10',
        'reading_time': 150,
        'round': 1
      });
      await db.insert('modu_sync_records', {
        'kind': 'time',
        'sync_id': 'moonplus:abc',
        'local_id': 1,
        'clock': 1,
        'revision': 'r',
        'deleted': 0
      });

      final updated = await MoonplusStatsImport.reconcileImportedTime(
          db, [timeRecord('moonplus:abc', 60)]);
      expect(updated, 0);
      final rows = await db.query('tb_reading_time',
          where: 'id = ?', whereArgs: [1]);
      expect((rows.single['reading_time'] as num).toInt(), 150);
    });

    test('默读原生的行不参与对账', () async {
      final db = await open();
      addTearDown(db.close);
      await db.insert('tb_books',
          {'id': 1, 'file_path': 'file/a.epub', 'is_deleted': 0});
      await db.insert('tb_reading_time', {
        'id': 1,
        'book_id': 1,
        'date': '2026-10-10',
        'reading_time': 60,
        'round': 1
      });
      await db.insert('modu_sync_records', {
        'kind': 'time',
        'sync_id': 'legacy:abc',
        'local_id': 1,
        'clock': 1,
        'revision': 'r',
        'deleted': 0
      });

      final updated = await MoonplusStatsImport.reconcileImportedTime(
          db, [timeRecord('legacy:abc', 150)]);
      expect(updated, 0);
      final rows = await db.query('tb_reading_time',
          where: 'id = ?', whereArgs: [1]);
      expect((rows.single['reading_time'] as num).toInt(), 60);
    });
  });
}
