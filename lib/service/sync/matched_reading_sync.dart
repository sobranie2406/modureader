import 'dart:convert';
import 'dart:io';
import 'package:modu_reader/dao/database.dart' show currentDbVersion;
import 'package:modu_reader/service/private_library.dart';
import 'package:modu_reader/service/sync/immutable_sync_log.dart';
import 'package:modu_reader/service/sync/private_book_sync_client.dart';
import 'package:modu_reader/service/sync/row_sync_engine.dart';
import 'package:modu_reader/service/sync/row_sync_record.dart';
import 'package:modu_reader/service/sync/row_sync_store.dart';
import 'package:modu_reader/service/sync/sync_client_base.dart';
import 'package:modu_reader/service/sync/sync_paths.dart';
import 'package:modu_reader/service/sync/sync_preview.dart';

/// Reading-only devices exchange annotations under each local content hash.
class MatchedReadingSync {
  MatchedReadingSync(this.store, this.client, this.cache,
      {this.enabled, this.durableDirectory, this.progressOnly = false});
  final bool progressOnly;

  // Keep pending uploads, compaction and retries separate from full annotations.
  String get _directory =>
      progressOnly ? '${SyncPaths.root}/progress-v1' : directory;

  bool _include(RowSyncRecord row) =>
      !progressOnly ||
      (row.kind == 'position' && (row.deleted || hasReadingPosition(row))) ||
      (row.kind == 'note' && row.data['type'] == 'bookmark');
  final bool Function()? enabled;
  final RowSyncStore store;
  final SyncClientBase client;
  final Directory cache;
  final Directory? durableDirectory;
  static const folderName = 'reading-v1';
  static const directory = '${SyncPaths.root}/$folderName';
  static final _digest = RegExp(r'^[a-f0-9]{32}$');

  final _byHash = <String, String>{};
  final _compact = <String>{};
  final _remote = <String, List<RowSyncRecord>>{};
  final _libraryReading = <RowSyncRecord>[];
  final _owners = <String, String?>{};
  final _currentHashes = <String, String>{};
  final _labels = <RowSyncRecord>[];
  final _privacy = PrivateLibrary.instance.syncExclusionToken;

  void _check() {
    if (enabled?.call() == false ||
        _privacy != PrivateLibrary.instance.syncExclusionToken) {
      throw const PrivateBookSyncBlocked();
    }
  }

  Future<void> prepare(Set<String> localFiles,
      {Map<String, String> sourceHashes = const {},
      bool readFullLibrary = false}) async {
    final rows = await store.readingSnapshot();
    final public = RowSyncStore.readingBookIds(rows);
    _owners.addAll({for (final r in rows) r.key: RowSyncStore.historyOwner(r)});
    for (final row
        in rows.where((r) => r.kind == 'book' && public.contains(r.id))) {
      final hash = (row.data['file_md5'] as String? ?? '').toLowerCase();
      if (!_digest.hasMatch(hash) || !localFiles.contains(hash)) continue;
      for (final key in [
        hash,
        if (sourceHashes[hash] case final String source) source.toLowerCase()
      ]) {
        if (_digest.hasMatch(key) &&
            (!_byHash.containsKey(key) || row.id == 'md5:$key')) {
          _byHash[key] = row.id;
          _currentHashes[row.id] = hash;
        }
      }
    }
    if (_byHash.isEmpty) return;
    _labels.addAll(rows.where((r) =>
        r.kind == 'book' &&
        _byHash[(r.data['file_md5'] as String? ?? '').toLowerCase()] == r.id));
    final staging = await cache.createTemp('reading-sync-');
    try {
      if (!progressOnly && readFullLibrary) await _readLibrary(staging);
      if (await client.readProps(_directory) == null) return;
      for (final item in await client.readSyncDirectory(_directory)) {
        final hash = item.name;
        if (hash == null || !_byHash.containsKey(hash)) continue;
        if (item.isDir != true) {
          throw const FormatException('Invalid reading sync directory');
        }
        _check();
        final log = _log(hash, staging);
        final records =
            await log.read(pendingFiles: await log.readPendingFiles());
        for (final r in records) {
          if (!_include(r) ||
              RowSyncStore.historyOwner(r) != 'md5:$hash' ||
              bookSyncAliasTarget(r) != null) {
            throw const FormatException('Invalid reading record owner');
          }
        }
        _remote[hash] = records;
        if (log.needsCompaction) _compact.add(hash);
      }
    } finally {
      await staging.delete(recursive: true);
    }
  }

  ImmutableSyncLog _log(String hash, Directory staging) => ImmutableSyncLog(
        client,
        staging,
        cache,
        durableDirectory: durableDirectory ?? cache,
        directory: '$_directory/$hash',
        beforeWrite: _check,
      );

  // Full-sync clients keep writing their existing checkpoint or immutable log.
  // Consume only annotations on locally matched hashes, never book/life rows.
  Future<void> _readLibrary(Directory staging) async {
    if (await client.readProps(SyncPaths.root) != null) {
      for (final item in await client.readSyncDirectory(SyncPaths.root)) {
        final version = RegExp(r'^database(\d+)\.db$')
            .firstMatch(item.name ?? '')
            ?.group(1);
        if (version != null && int.parse(version) > currentDbVersion) {
          throw const FormatException('Unsupported cloud library version');
        }
      }
    }
    var path = RowSyncEngine.remotePath;
    final journal = ImmutableSyncLog(client, staging, cache,
        durableDirectory: durableDirectory ?? cache);
    final batches =
        await journal.read(pendingFiles: await journal.readPendingFiles());
    var props = await client.readProps(path);
    if (props == null && batches.isEmpty) {
      path = SyncPaths.database('database7.db');
      props = await client.readProps(path);
    }
    var checkpoint = const <RowSyncRecord>[];
    if (props != null) {
      if ((props.size ?? 0) > ImmutableSyncLog.maxBatchBytes) {
        throw const FormatException('Oversized sync database');
      }
      final file = File('${staging.path}/library.db');
      await client.downloadFile(path, file.path);
      final after = await client.readProps(path);
      if (after == null ||
          props.eTag != after.eTag ||
          props.size != after.size ||
          props.mTime != after.mTime) {
        throw StateError('Cloud library changed during sync');
      }
      checkpoint = await RowSyncArchive.read(file.path,
          legacy: path != RowSyncEngine.remotePath);
    }
    final library = mergeSyncRecords(checkpoint, batches);
    final live = RowSyncStore.readingBookIds(library);
    final matches = <String, String>{};
    for (final r
        in library.where((r) => r.kind == 'book' && live.contains(r.id))) {
      final hash = (r.data['file_md5'] as String? ?? '').toLowerCase();
      final local = _byHash[hash];
      if (local != null) matches[r.id] = local;
    }
    for (final r in library) {
      final owner = matches[RowSyncStore.historyOwner(r)];
      if (owner != null &&
          bookSyncAliasTarget(r) == null &&
          sameReadingOwner(r, owner, _owners)) {
        _libraryReading.add(withReadingOwner(r, owner));
      }
    }
  }

  List<RowSyncRecord> get incoming => [
        ..._libraryReading,
        for (final e in _remote.entries)
          for (final r in e.value)
            if (sameReadingOwner(r, _byHash[e.key]!, _owners))
              withReadingOwner(r, _byHash[e.key]!)
      ];

  Future<void> mergeAndPublish(
      {SyncPreviewHook? preview, List<RowSyncRecord> legacy = const []}) async {
    if (_byHash.isEmpty) return;
    _check();
    final expected = _currentHashes;
    final local = await store.readingSnapshot();
    final owners = {for (final r in local) r.key: RowSyncStore.historyOwner(r)};
    final fromCloud = [...incoming, if (!progressOnly) ...legacy].where((r) {
      final owner = RowSyncStore.historyOwner(r);
      return expected.containsKey(owner) &&
          (!owners.containsKey(r.key) || owners[r.key] == owner);
    }).toList();
    var choice = SyncConflictResolution.newest;
    if (preview != null) {
      final decision = await preview(SyncPreviewContext(local: [
        ..._labels,
        ...local.where((r) =>
            _include(r) && expected.containsKey(RowSyncStore.historyOwner(r)))
      ], remote: [
        ..._labels,
        ...fromCloud
      ], remoteMissing: _remote.isEmpty));
      if (decision.cancelled) throw const SyncPreviewCancelled();
      choice = decision.resolution!;
    }
    _check();
    await client.ping();
    _check();
    final merged = await store.merge(
        choice == SyncConflictResolution.uploadOnly ? [] : fromCloud,
        readingOnly: true,
        readingBookHashes: expected,
        protectPrivateBooks: true,
        resolution: choice == SyncConflictResolution.uploadOnly
            ? SyncConflictResolution.newest
            : choice);
    final byOwner = <String, List<RowSyncRecord>>{};
    for (final r in merged.where(_include)) {
      final owner = RowSyncStore.historyOwner(r);
      if (owner != null &&
          expected.containsKey(owner) &&
          bookSyncAliasTarget(r) == null) {
        byOwner.putIfAbsent(owner, () => []).add(r);
      }
    }
    final staging = await cache.createTemp('reading-sync-');
    try {
      for (final e in _byHash.entries) {
        final before = _remote[e.key] ?? const <RowSyncRecord>[];
        final next = mergeSyncRecords(
            before,
            (byOwner[e.value] ?? const <RowSyncRecord>[])
                .map((r) => withReadingOwner(r, 'md5:${e.key}')));
        final known = {for (final r in before) r.key: jsonEncode(r.toMap())};
        final delta =
            next.where((r) => known[r.key] != jsonEncode(r.toMap())).toList();
        _check();
        final log = _log(e.key, staging);
        await log.resumePending();
        if (delta.isNotEmpty) await log.publish(delta);
        if (_compact.contains(e.key)) {
          final batch = await log.read();
          if (batch.every((r) =>
              _include(r) &&
              RowSyncStore.historyOwner(r) == 'md5:${e.key}' &&
              bookSyncAliasTarget(r) == null)) {
            await log.compactIfNeeded();
          }
        }
      }
    } finally {
      await staging.delete(recursive: true);
    }
  }
}

bool sameReadingOwner(
    RowSyncRecord record, String owner, Map<String, String?> owners) {
  final key = withReadingOwner(record, owner).key;
  return !owners.containsKey(key) || owners[key] == owner;
}

RowSyncRecord withReadingOwner(RowSyncRecord record, String owner) {
  final original = RowSyncStore.historyOwner(record)!;
  if (original == owner) return record;
  final byBook = record.kind == 'position' || record.kind == 'review';
  final id = byBook
      ? owner
      : record.kind == 'round' && record.id.startsWith('$original:r')
          ? owner + record.id.substring(original.length)
          : record.id;
  return RowSyncRecord(record.kind, id, record.clock, record.revision,
      record.deleted, byBook ? record.data : {...record.data, 'book_id': owner},
      narration: record.narration);
}
