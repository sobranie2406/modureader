import 'dart:io';
import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:uuid/uuid.dart';
import 'package:dio/dio.dart';
import 'package:sqflite/sqflite.dart';
import 'package:modu_reader/models/remote_file.dart';
import 'package:modu_reader/service/sync/row_sync_engine.dart';
import 'package:modu_reader/service/sync/row_sync_record.dart';
import 'package:modu_reader/service/sync/sync_client_base.dart';
import 'package:modu_reader/service/sync/sync_paths.dart';
import 'package:modu_reader/utils/log/common.dart';

/// Content-addressed batches are never replaced with different bytes. Two
/// concurrent publishers either write different names or identical content.
/// No shared head/manifest/lock file is necessary. Compaction retains the merged
/// state INCLUDING tombstones, so offline devices can still converge.
class ImmutableSyncLog {
  ImmutableSyncLog(this.client, this.staging, Directory cache,
      {required Directory durableDirectory,
      this.directory = SyncPaths.recordLog,
      this.beforeWrite,
      this.filterPending,
      this.filteringNeeded})
      : verifiedCache = Directory('${cache.path}/modu-sync-record-cache-v1'),
        pending = Directory(
            '${durableDirectory.path}/modu-sync-pending-v1/${sha256.convert(utf8.encode(jsonEncode(directory == SyncPaths.recordLog ? client.syncIdentity : [
                ...client.syncIdentity,
                directory
              ])))}');
  final SyncClientBase client;
  final String directory;
  final void Function()? beforeWrite;
  final Directory staging;
  final Directory pending;
  final Directory verifiedCache;
  final Future<List<RowSyncRecord>> Function(List<RowSyncRecord>)?
      filterPending;
  final bool Function()? filteringNeeded;
  bool get _filterActive =>
      filterPending != null && (filteringNeeded?.call() ?? true);
  static final _shard = RegExp(r'^[0-9a-f]$');
  static final _batch = RegExp(r'^([0-9a-f]{64})\.db$');
  static const maxBatchBytes = 64 * 1024 * 1024;
  static const maxScanBytes = 256 * 1024 * 1024;
  static const compactAfterBatches = 64;
  Map<String, RemoteFile>? _readFiles;
  List<RowSyncRecord>? _readRecords;
  bool get needsCompaction => (_readFiles?.length ?? 0) >= compactAfterBatches;
  bool get hasReadBatches => _readFiles?.isNotEmpty == true;

  // Finder/Explorer may create these files when the WebDAV directory is browsed.
  // Ignore exact, known non-record filenames only, never arbitrary hidden files,
  // directories, database batches, or entries with an unknown resource type.
  static bool _isSystemSidecar(RemoteFile file) =>
      file.isDir == false &&
      const {'.DS_Store', 'Thumbs.db', 'desktop.ini'}.contains(file.name);

  /// Verify recovery copies without publishing them before user confirmation.
  Future<Map<String, File>> readPendingFiles() async {
    if (!await pending.exists()) return {};
    final files = <String, File>{};
    var bytes = 0;
    await for (final entity in pending.list(followLinks: false)) {
      if (entity is! File) continue;
      final name = entity.uri.pathSegments.last;
      final match = _batch.firstMatch(name);
      if (match == null) continue; // Uncommitted local temporary copy.
      if (await entity.length() > maxBatchBytes ||
          (await sha256.bind(entity.openRead()).first).toString() != match[1]) {
        throw const FormatException('本机待同步记录校验失败，已停止同步');
      }
      bytes += await entity.length();
      if (bytes > maxScanBytes) throw const FormatException('本机待同步记录过大');
      files[name] = entity;
    }
    return files;
  }

  Future<bool> resumePending() async {
    final files = await readPendingFiles();
    for (final entry in files.entries) {
      final filter = filterPending;
      if (!_filterActive) {
        await _upload(entry.value, _batch.firstMatch(entry.key)![1]!);
      } else {
        final original = await RowSyncArchive.read(entry.value.path);
        final allowed = await filter!(original);
        if (sameSyncRecords(original, allowed)) {
          await _upload(entry.value, _batch.firstMatch(entry.key)![1]!);
        } else {
          // Keep the original recovery copy until its public successor is
          // durable. Never remove or rewrite an old cloud batch.
          if (allowed.isNotEmpty) await publish(allowed);
          if (await entry.value.exists()) await entry.value.delete();
        }
      }
    }
    return files.isNotEmpty;
  }

  Future<List<RowSyncRecord>> read({
    Future<void> Function(List<RowSyncRecord>)? onVerifiedBatch,
    Map<String, File> pendingFiles = const {},
  }) async {
    _readFiles = null;
    _readRecords = null;
    for (var attempt = 0; attempt < 3; attempt++) {
      try {
        final files = await _listBatches();
        var records = <RowSyncRecord>[];
        final batches = <List<RowSyncRecord>>[];
        var bytes = 0;
        await verifiedCache.create(recursive: true);
        for (final entry in files.entries) {
          final name = entry.value.name!;
          final digest = _batch.firstMatch(name)![1]!;
          // A failed PUT may leave partial remote bytes. Preview from the
          // verified recovery copy; repair the cloud only after confirmation.
          final local =
              pendingFiles[name] ?? File('${verifiedCache.path}/$name');
          final cached =
              await local.exists() && await _matchesBatchDigest(local, digest);
          if (!cached) {
            final download = File('${staging.path}/batch.db');
            await client.downloadFile(entry.key, download.path);
            if (!await _matchesBatchDigest(download, digest)) {
              throw const FormatException('同步记录尚未完整上传或校验失败，请稍后重试');
            }
            await download.rename(local.path);
          }
          bytes += await local.length();
          if (bytes > maxScanBytes) {
            throw const FormatException('同步记录过大，已保留本机数据并停止同步');
          }
          final batch = await _readVerifiedBatch(local, digest);
          if (onVerifiedBatch != null) batches.add(batch);
          records =
              mergeSyncRecords(records, batch, reconcileBookIdentities: false);
        }
        // A compactor may add its checkpoint to an already listed shard and
        // remove inputs from a not-yet-listed shard. Check the complete name
        // set again; a successful scan must not silently miss BOTH generations.
        final after = await _listBatches();
        if (files.length != after.length ||
            !files.keys.every(after.containsKey)) {
          continue;
        }
        for (final batch in batches) {
          await onVerifiedBatch!(batch);
        }
        _readFiles = files;
        _readRecords = records;
        return records;
      } on DioException catch (e) {
        if (e.response?.statusCode != 404) rethrow;
        // A verified replacement may have removed a listed input. Re-list,
        // never interpret a missing batch as empty records or report success.
      }
    }
    throw StateError('云端同步记录正在变化，已保留本机数据；请稍后重试');
  }

  static Future<bool> _matchesBatchDigest(File file, String digest) async =>
      await file.length() <= maxBatchBytes &&
      (await sha256.bind(file.openRead()).first).toString() == digest;

  Future<List<RowSyncRecord>> _readVerifiedBatch(
      File file, String digest) async {
    try {
      return await RowSyncArchive.read(file.path);
    } on DatabaseException catch (error, stack) {
      int? code;
      try {
        code = error.getResultCode();
      } catch (_) {
        Error.throwWithStackTrace(error, stack);
      }
      const sqliteCantOpen = 14;
      if (((code ?? 0) & 0xff) != sqliteCantOpen) rethrow;

      // A standalone copy avoids blocked SQLite sidecar paths. A nonempty
      // journal can contain recovery data that the verified bytes do not cover.
      for (final suffix in ['-wal', '-journal']) {
        final sidecar = File('${file.path}$suffix');
        if (await sidecar.exists() && await sidecar.length() > 0) rethrow;
      }
      final isolated = await staging.createTemp('modu-sync-read-');
      try {
        final copy = await file.copy('${isolated.path}/batch.db');
        if (!await _matchesBatchDigest(copy, digest)) {
          throw const FormatException('同步记录副本校验失败，已停止同步');
        }
        final records = await RowSyncArchive.read(copy.path, readOnly: false);
        AnxLog.info('Sync: verified record batch read from isolated copy');
        return records;
      } finally {
        await isolated.delete(recursive: true);
      }
    }
  }

  Future<Map<String, RemoteFile>> _listBatches() async {
    final root = await client.readProps(directory);
    if (root == null) return {};
    if (root.isDir != true) throw const FormatException('同步记录目录无效');
    final files = <String, RemoteFile>{};
    final shards = <String>[];
    for (final first in await client.readSyncDirectory(directory)) {
      if (_isSystemSidecar(first)) continue;
      if (first.isDir != true || !_shard.hasMatch(first.name ?? '')) {
        throw const FormatException('未知同步记录目录，请更新所有客户端');
      }
      final firstPath = '$directory/${first.name}';
      if (shards.contains(firstPath)) {
        throw const FormatException('同步记录目录包含重复分片');
      }
      shards.add(firstPath);
    }
    // Two consistent listings protect against concurrent compaction. Bound the
    // shard requests to four in parallel so this safety check doesn't double
    // the latency of sixteen sequential network round trips.
    for (var start = 0; start < shards.length; start += 4) {
      final group = shards.skip(start).take(4).toList();
      final listings = await Future.wait(group.map(client.readSyncDirectory));
      for (var i = 0; i < group.length; i++) {
        final firstPath = group[i];
        final prefix = firstPath.substring(firstPath.length - 1);
        for (final item in listings[i]) {
          if (_isSystemSidecar(item)) continue;
          final match = _batch.firstMatch(item.name ?? '');
          if (item.isDir != false ||
              match == null ||
              !match[1]!.startsWith(prefix) ||
              (item.size ?? 0) > maxBatchBytes ||
              files.length >= 10000) {
            throw const FormatException('同步记录文件无效或超过安全限制');
          }
          final path = '$firstPath/${item.name}';
          if (files.containsKey(path)) {
            throw const FormatException('同步记录目录包含重复文件');
          }
          files[path] = item;
        }
      }
    }
    return files;
  }

  /// Only the exact inputs of a completed, validated read may be reclaimed.
  /// Publishing first creates a durable successor, including every tombstone.
  /// Competing compactors can remove each other's output only if it was one of
  /// their inputs (and is therefore preserved by their own verified successor).
  Future<int> compactIfNeeded() async {
    if (_filterActive) return 0;
    final inputs = _readFiles;
    final records = _readRecords;
    if (inputs == null ||
        records == null ||
        inputs.length < compactAfterBatches) {
      return 0;
    }
    final digest = await publish(records);
    final keep = '$directory/${digest[0]}/$digest.db';
    return reclaimReadBatches(keep: keep);
  }

  /// Caller must first durably publish AND read-back verify a successor which
  /// covers all records returned by read(). Reliable CAS uses database8.db;
  /// compatibility mode uses a content-addressed batch in this same directory.
  Future<int> reclaimReadBatches({String? keep}) async {
    if (_filterActive) return 0;
    final inputs = _readFiles;
    if (inputs == null) return 0;
    final obsolete = inputs.keys.where((path) => path != keep).toList();
    var removed = 0;
    // Limit concurrent DELETE requests. Stop on failure; a verified checkpoint
    // and any remaining inputs are sufficient to retry safely on the next sync.
    for (var i = 0; i < obsolete.length; i += 4) {
      await Future.wait(obsolete.skip(i).take(4).map((path) async {
        if (_filterActive) return;
        try {
          beforeWrite?.call();
          await client.remove(path);
          removed++;
        } on DioException catch (e) {
          if (e.response?.statusCode != 404) rethrow;
        }
      }));
    }
    _readFiles = null;
    _readRecords = null;
    return removed;
  }

  Future<String> publish(List<RowSyncRecord> records) async {
    if (_filterActive) records = await filterPending!(records);
    final source = File('${staging.path}/publish-log.db');
    if (await source.exists()) await source.delete();
    // Sorting gives identical batches the same bytes/name on every client.
    await RowSyncArchive.write(source.path, mergeSyncRecords([], records));
    if (await source.length() > maxBatchBytes) {
      throw const FormatException('同步记录批次超过安全限制');
    }
    final digest = (await sha256.bind(source.openRead()).first).toString();
    await pending.create(recursive: true);
    final copy =
        await source.copy('${pending.path}/$digest.tmp-${const Uuid().v4()}');
    final durable = await copy.rename('${pending.path}/$digest.db');
    await _upload(durable, digest);
    return digest;
  }

  Future<DioException?> _putBatch(File source, String target) async {
    if (_filterActive) {
      final records = await RowSyncArchive.read(source.path);
      if (!sameSyncRecords(records, await filterPending!(records))) {
        throw StateError('私密书籍状态已改变，请重新同步');
      }
    }
    // Plain PUT is allowed ONLY for this content-addressed, immutable object,
    // never database8.db. Retrying the same name can only resend the same bytes.
    beforeWrite?.call();
    try {
      await client.uploadFile(source.path, target);
    } on DioException catch (e) {
      // A previous PUT may have succeeded before its reply was lost. Some
      // WebDAV servers refuse overwrites. Only the read-back can confirm it.
      if (client.protocolName != 'WebDAV' ||
          e.requestOptions.method != 'PUT' ||
          e.response?.statusCode != 405) {
        rethrow;
      }
      return e;
    }
    return null;
  }

  // Some servers return MKCOL 405 even when a parent is missing. Verify each
  // directory before trusting mkdirAll, which treats 405 as already present.
  Future<bool> _repairJournalFolder(String folder, DioException refused) async {
    final shard = await client.readProps('$folder/');
    if (shard?.isDir == true) return false;
    if (shard != null) Error.throwWithStackTrace(refused, refused.stackTrace);
    for (final path in [SyncPaths.root, directory, folder]) {
      final dir = '$path/';
      var props = path == folder ? null : await client.readProps(dir);
      if (props == null) {
        beforeWrite?.call();
        await client.mkdirAll(dir);
        props = await client.readProps(dir);
      }
      if (props?.isDir != true) {
        Error.throwWithStackTrace(refused, refused.stackTrace);
      }
    }
    return true;
  }

  Future<void> _upload(File source, String digest) async {
    final folder = '$directory/${digest.substring(0, 1)}';
    final target = '$folder/$digest.db';
    beforeWrite?.call();
    await client.mkdirAll(folder);
    final verify = File('${staging.path}/verify-log.db');
    final refused = await _putBatch(source, target);
    try {
      await client.downloadFile(target, verify.path);
    } on DioException catch (e) {
      if (refused == null || e.response?.statusCode != 404) rethrow;
      if (directory != SyncPaths.recordLog ||
          e.requestOptions.method != 'GET') {
        Error.throwWithStackTrace(refused, refused.stackTrace);
      }
      DioException? lastRefusal = refused;
      if (await _repairJournalFolder(folder, refused)) {
        // Retry once, rechecking the privacy filter and write guard.
        lastRefusal = await _putBatch(source, target);
      } else {
        // The first upload may still be becoming visible. Only retry the GET.
        await Future<void>.delayed(const Duration(milliseconds: 400));
      }
      try {
        await client.downloadFile(target, verify.path);
      } on DioException catch (retry) {
        if (lastRefusal == null || retry.response?.statusCode != 404) rethrow;
        Error.throwWithStackTrace(lastRefusal, lastRefusal.stackTrace);
      }
    }
    if (await verify.length() != await source.length() ||
        (await sha256.bind(verify.openRead()).first).toString() != digest) {
      throw const FormatException('同步记录上传校验失败，未确认同步成功');
    }
    // Reuse the already verified read-back, including large checkpoints,
    // instead of downloading it again on the very next synchronization.
    await verifiedCache.create(recursive: true);
    await verify.rename('${verifiedCache.path}/$digest.db');
    // Delete only after read-back succeeds. A crash/timeout replays the exact
    // same bytes on restart and repairs a partially visible remote upload.
    if (await source.exists()) await source.delete();
  }
}
