import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:modu_reader/service/book_transfer.dart';
import 'package:modu_reader/service/private_library.dart';
import 'package:modu_reader/service/sync/private_book_sync_client.dart';
import 'package:sqflite/sqflite.dart';
import 'package:modu_reader/service/sync/immutable_sync_log.dart';
import 'package:modu_reader/service/sync/row_sync_engine.dart';
import 'package:modu_reader/service/sync/row_sync_record.dart';
import 'package:modu_reader/service/sync/row_sync_store.dart';
import 'package:modu_reader/service/sync/sync_client_base.dart';
import 'package:modu_reader/service/sync/sync_paths.dart';

/// Local evidence of explicit replacements, not a list of remotely absent books.
/// Kept across syncs/endpoints so a late offline upload can be reclaimed again.
class ReplacedBookFiles {
  static const table = 'modu_replaced_book_files';
  static const recycleRoot = 'modu/replaced-files-v1';
  static const maxFileBytes = maxRemoteBookBytes;
  static const maxFilesPerSync = 3;
  static final _md5 = RegExp(r'^[0-9a-fA-F]{32}$');

  static Future<void> _ensureTable(DatabaseExecutor db) => db.execute('''
    CREATE TABLE IF NOT EXISTS $table (
      book_id TEXT NOT NULL, old_path TEXT NOT NULL, old_md5 TEXT,
      PRIMARY KEY(book_id, old_path))''');

  static bool _bookPath(Object? path) =>
      path is String &&
      path.startsWith('file/') &&
      path.split('/').length == 2 &&
      path.length > 5 &&
      !path.contains(RegExp(r'[\\\x00-\x1f]')) &&
      !const ['.', '..'].contains(path.substring(5));

  /// Call in the same transaction as the book update. No network in the DAO.
  static Future<void> record(
      DatabaseExecutor txn, Map<String, Object?> old, String nextPath) async {
    final oldPath = old['file_path'];
    if (!PrivateLibrary.instance.canSyncSource(
        md5: old['file_md5'] is String ? old['file_md5'] as String : null,
        filePath: oldPath is String ? oldPath : null)) {
      return;
    }
    if (oldPath == nextPath) return;
    if (!_bookPath(oldPath) || !_bookPath(nextPath)) return;
    final identity = await txn.query(syncRecordsTable,
        columns: ['sync_id'],
        where: "kind='book' AND local_id=?",
        whereArgs: [old['id']]);
    if (identity.length != 1) {
      throw StateError('Replacement has no sync identity');
    }
    await _ensureTable(txn);
    await txn.insert(
        table,
        {
          'book_id': identity.single['sync_id'],
          'old_path': oldPath,
          'old_md5': old['file_md5'],
        },
        conflictAlgorithm: ConflictAlgorithm.ignore);
  }

  ReplacedBookFiles(
      {required this.store,
      required this.client,
      required this.cache,
      required this.durableDirectory});
  final RowSyncStore store;
  final SyncClientBase client;
  final Directory cache, durableDirectory;

  String get _endpoint => jsonEncode(client.syncIdentity);

  /// Only explicit replacements qualify; never sweep arbitrary unreferenced files.
  static Future<int> reclaimLocal({
    required Database db,
    required Directory files,
    bool Function(String path)? isInUse,
  }) async {
    if (await FileSystemEntity.type(files.path, followLinks: false) !=
        FileSystemEntityType.directory) {
      return 0;
    }
    await _ensureTable(db);
    var reclaimed = 0;
    for (final item in await db.query(table)) {
      final oldPath = item['old_path'];
      if (!_bookPath(oldPath) || (oldPath as String).contains(':')) continue;
      if (isInUse?.call(oldPath) ?? false) continue;
      final replacement = await _localReplacement(db, item);
      if (replacement == null) continue;
      final nextPath = replacement['file_path'];
      if (!_bookPath(nextPath) || (nextPath as String).contains(':')) continue;
      final old = File('${files.path}/${oldPath.substring(5)}');
      final next = File('${files.path}/${nextPath.substring(5)}');
      // Hash outside the database transaction so large books do not block readers.
      final oldStat = await _verifiedLocalFile(old, item['old_md5']);
      if (oldStat == null) continue;
      final nextStat = await _verifiedLocalFile(next, replacement['file_md5']);
      if (nextStat == null) continue;
      final removed = await db.transaction((txn) async {
        final fresh = await _localReplacement(txn, item);
        if (fresh == null ||
            fresh['id'] != replacement['id'] ||
            fresh['file_path'] != nextPath ||
            fresh['file_md5'] != replacement['file_md5'] ||
            (isInUse?.call(oldPath) ?? false)) {
          return false;
        }
        // No await between final filesystem checks and unlink. Ref changes are
        // serialized by the transaction; links and changed bytes are retained.
        if (!_unchangedLocalFile(old, oldStat) ||
            !_unchangedLocalFile(next, nextStat)) {
          return false;
        }
        old.deleteSync();
        return true;
      });
      if (removed) reclaimed++;
    }
    // Keep evidence for cloud reclamation and late downloads from older clients.
    return reclaimed;
  }

  static Future<Map<String, Object?>?> _localReplacement(
      DatabaseExecutor db, Map<String, Object?> item) async {
    final references = await db.query('tb_books',
        columns: ['id'], where: 'file_path=?', whereArgs: [item['old_path']]);
    if (references.isNotEmpty) return null; // Includes trash/restorable rows.
    final current = await db.rawQuery('''
      SELECT b.id, b.file_path, b.file_md5 FROM tb_books b
      JOIN $syncRecordsTable r ON r.local_id=b.id
      WHERE r.kind='book' AND r.sync_id=? AND r.deleted=0
        AND b.is_deleted=0''', [item['book_id']]);
    return current.length == 1 ? current.single : null;
  }

  static Future<FileStat?> _verifiedLocalFile(File file, Object? digest) async {
    if (digest is! String || !_md5.hasMatch(digest)) return null;
    if (FileSystemEntity.typeSync(file.path, followLinks: false) !=
        FileSystemEntityType.file) {
      return null;
    }
    final stat = file.statSync();
    if (stat.size <= 0 || stat.size > maxFileBytes) return null;
    if ((await md5.bind(file.openRead()).first).toString() !=
        digest.toLowerCase()) {
      return null;
    }
    return _unchangedLocalFile(file, stat) ? stat : null;
  }

  static bool _unchangedLocalFile(File file, FileStat expected) {
    if (FileSystemEntity.typeSync(file.path, followLinks: false) !=
        FileSystemEntityType.file) {
      return false;
    }
    final current = file.statSync();
    return current.size == expected.size &&
        current.modified == expected.modified &&
        current.changed == expected.changed;
  }

  Future<int> reclaim() async {
    // Historical cloud logs cannot prove an old file has no private owner.
    if (PrivateLibrary.instance.hasSyncExclusions) return 0;
    final client = PrivateBookSyncClient(
        this.client, () => !PrivateLibrary.instance.hasSyncExclusions);
    final endpoint = _endpoint;
    final staging = await cache.createTemp('modu-replaced-files-');
    var reclaimed = 0;
    var attempted = 0;
    try {
      // Another device (or an older release) may have performed the replacement.
      // Recover explicit old paths from verified records for the SAME stable book
      // identity, never infer relationships from a title, timestamp or file size.
      await _rememberHistory(staging, client);
      if (PrivateLibrary.instance.hasSyncExclusions) return 0;
      final pending = await store.db.query(table);
      for (final item in pending) {
        if (PrivateLibrary.instance.hasSyncExclusions) return reclaimed;
        if (_endpoint != endpoint) throw StateError('Sync endpoint changed');
        final oldPath = item['old_path'];
        final oldMd5 = item['old_md5'];
        if (!_bookPath(oldPath) ||
            oldMd5 is! String ||
            !_md5.hasMatch(oldMd5)) {
          continue;
        }
        final path = SyncPaths.data(oldPath as String);
        final props = await client.readProps(path);
        if (PrivateLibrary.instance.hasSyncExclusions) return reclaimed;
        if (props == null) continue;
        if (props.isDir != false ||
            props.size == null ||
            props.size! <= 0 ||
            props.size! > maxFileBytes) {
          continue;
        }

        final cloud = await _cloudSnapshot(staging, client);
        if (PrivateLibrary.instance.hasSyncExclusions) return reclaimed;
        final local = await store.snapshot();
        final replacement = _eligible(item, local, cloud);
        if (replacement == null) continue;
        if (attempted++ >= maxFilesPerSync) break;
        final nextPath = replacement.data['file_path'] as String;
        final nextMd5 = replacement.data['file_md5'];
        if (nextMd5 is! String || !_md5.hasMatch(nextMd5)) continue;
        // A database pointer or successful PUT alone is not proof of a complete
        // replacement. Read back the bytes before touching the old object.
        final next = File('${staging.path}/replacement');
        if (!await _downloadBook(SyncPaths.data(nextPath), next, client) ||
            (await md5.bind(next.openRead()).first).toString() !=
                nextMd5.toLowerCase()) {
          continue;
        }
        await next.delete();
        await checkBookSpace(staging, props.size! * 2);
        final old = File('${staging.path}/old');
        if (!await _downloadBook(path, old, client) ||
            (await md5.bind(old.openRead()).first).toString() !=
                oldMd5.toLowerCase()) {
          continue;
        }
        // Recoverable reclamation: preserve verified bytes outside data/file.
        // Old clients do not participate in an acknowledged permanent-GC protocol.
        final digest = (await sha256.bind(old.openRead()).first).toString();
        final pathId = sha256.convert(utf8.encode(oldPath)).toString();
        final folder = '$recycleRoot/$pathId/$digest';
        final backup = '$folder/${oldPath.substring(5)}';
        final verify = File('${staging.path}/verify');
        // A previously denied DELETE must not re-upload the same recovery
        // copy on every sync. Reuse it only after verifying its actual bytes.
        final backupExists = await _downloadBook(backup, verify, client);
        if (!backupExists ||
            (await sha256.bind(verify.openRead()).first).toString() != digest) {
          await client.mkdirAll(folder);
          await client.uploadFile(old.path, backup);
          await client.downloadFile(backup, verify.path);
        }
        if ((await sha256.bind(verify.openRead()).first).toString() != digest) {
          throw StateError('Replaced book backup verification failed');
        }

        // Recheck both endpoints after all slow transfers. Any concurrent change
        // postpones cleanup; nothing is inferred from titles or timestamps.
        if (!await _downloadBook(path, verify, client) ||
            (await sha256.bind(verify.openRead()).first).toString() != digest) {
          continue;
        }
        final freshCloud = await _cloudSnapshot(staging, client);
        final freshLocal = await store.snapshot();
        if (!_sameBookReferences(cloud, freshCloud) ||
            !_sameBookReferences(local, freshLocal) ||
            _eligible(item, freshLocal, freshCloud) == null) {
          continue;
        }
        if (_endpoint != endpoint) throw StateError('Sync endpoint changed');
        if (PrivateLibrary.instance.hasSyncExclusions) return reclaimed;
        await client.remove(path);
        reclaimed++;
      }
      return reclaimed;
    } finally {
      await staging.delete(recursive: true);
    }
  }

  Future<void> _rememberHistory(
      Directory staging, SyncClientBase client) async {
    final local = {
      for (final record in await store.snapshot())
        if (record.kind == 'book' && !record.deleted) record.id: record,
    };
    await _ensureTable(store.db);
    final evidence = <String, Map<String, Object?>>{};
    final log = ImmutableSyncLog(client, staging, cache,
        durableDirectory: durableDirectory);
    await log.read(onVerifiedBatch: (batch) async {
      for (final old in batch) {
        final current = local[old.id];
        final path = old.data['file_path'];
        final digest = old.data['file_md5'];
        if (old.kind != 'book' ||
            old.deleted ||
            current == null ||
            !_bookPath(path) ||
            !_bookPath(current.data['file_path']) ||
            path == current.data['file_path'] ||
            digest is! String ||
            !_md5.hasMatch(digest)) {
          continue;
        }
        // Require a strictly older clock; equal-clock conflicts and newer
        // remote records are not assumed to be obsolete.
        if (old.clock >= current.clock) continue;
        evidence[jsonEncode([old.id, path])] = {
          'book_id': old.id,
          'old_path': path,
          'old_md5': digest,
        };
      }
    });
    // Incomplete/invalid scans throw above without installing partial evidence.
    await store.db.transaction((txn) async {
      for (final item in evidence.values) {
        await txn.insert(table, item,
            conflictAlgorithm: ConflictAlgorithm.ignore);
      }
    });
  }

  /// Notes, reading time and positions cannot introduce a file reference.
  /// Still compare ALL books (including trash) and deletion/restore operations.
  bool _sameBookReferences(List<RowSyncRecord> a, List<RowSyncRecord> b) =>
      sameSyncRecords(
        a.where((r) => r.kind == 'book' || r.kind == 'life'),
        b.where((r) => r.kind == 'book' || r.kind == 'life'),
      );

  Future<bool> _downloadBook(
      String path, File target, SyncClientBase client) async {
    final props = await client.readProps(path);
    if (props?.isDir != false ||
        props?.size == null ||
        props!.size! <= 0 ||
        props.size! > maxFileBytes) {
      return false;
    }
    await checkBookSpace(target.parent, props.size!);
    await client.downloadFile(path, target.path);
    return await target.length() == props.size;
  }

  RowSyncRecord? _eligible(Map<String, Object?> item, List<RowSyncRecord> local,
      List<RowSyncRecord> remote) {
    if ([...local, ...remote].any((r) =>
        r.kind == 'life' &&
        r.id == item['book_id'] &&
        (r.deleted || r.data['is_deleted'] == 1))) {
      return null;
    }
    // Protect every reference, including trash/restorable books and duplicates.
    if ([
      ...local,
      ...remote
    ].any((r) => r.kind == 'book' && r.data['file_path'] == item['old_path'])) {
      return null;
    }
    final a = local
        .where((r) => r.kind == 'book' && r.id == item['book_id'])
        .toList();
    final b = remote
        .where((r) => r.kind == 'book' && r.id == item['book_id'])
        .toList();
    if (a.length != 1 ||
        b.length != 1 ||
        a.single.deleted ||
        !sameSyncRecords(a, b) ||
        !_bookPath(a.single.data['file_path'])) {
      return null;
    }
    return a.single;
  }

  Future<List<RowSyncRecord>> _cloudSnapshot(
      Directory staging, SyncClientBase client) async {
    final log = ImmutableSyncLog(client, staging, cache,
        durableDirectory: durableDirectory);
    final journal = await log.read();
    final path = RowSyncEngine.remotePath;
    final before = await client.readProps(path);
    List<RowSyncRecord> records = [];
    if (before != null) {
      if (before.isDir != false ||
          before.size == null ||
          before.size! > 64 * 1024 * 1024) {
        throw StateError('Invalid cloud archive');
      }
      final first = File('${staging.path}/gc-snapshot.db');
      final second = File('${staging.path}/gc-snapshot-check.db');
      await client.downloadFile(path, first.path);
      records = await RowSyncArchive.read(first.path);
      await client.downloadFile(path, second.path);
      if ((await sha256.bind(first.openRead()).first).toString() !=
          (await sha256.bind(second.openRead()).first).toString()) {
        final latest = await RowSyncArchive.read(second.path);
        if (!_sameBookReferences(records, latest)) {
          throw StateError('Cloud changed during replacement cleanup');
        }
        records = latest;
      }
    }
    final afterJournal = await log.read();
    if (!_sameBookReferences(journal, afterJournal)) {
      throw StateError('Cloud log changed during replacement cleanup');
    }
    // No legacy guessing; newly synchronized replacements use v8 or the log.
    return mergeSyncRecords(records, afterJournal);
  }
}
