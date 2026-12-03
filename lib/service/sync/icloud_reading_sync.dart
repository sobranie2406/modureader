import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:modu_reader/service/private_library.dart';
import 'package:modu_reader/service/sync/row_sync_record.dart';
import 'package:modu_reader/service/sync/row_sync_store.dart';
import 'package:modu_reader/service/sync/sync_preview.dart';

/// One private CloudKit asset per book. Reading metadata is matched by content
/// hash when available, including older installations with path-based row IDs.
class ICloudReadingSync {
  ICloudReadingSync(this.store);
  final RowSyncStore store;
  static const channel = MethodChannel('com.modu.reader/icloud_reading');

  static Future<String> account() async =>
      (await channel.invokeMethod<String>('account'))!;

  Future<bool> synchronize(
      {required bool Function() enabled, SyncPreviewHook? preview}) async {
    final accountId = await account();
    final privacy = PrivateLibrary.instance.syncExclusionToken;
    bool allowed() =>
        enabled() && privacy == PrivateLibrary.instance.syncExclusionToken;
    for (var attempt = 0; attempt < 3; attempt++) {
      if (!allowed()) return false;
      try {
        return await _merge(accountId, allowed, preview);
      } on PlatformException catch (error) {
        if (error.code != 'icloud_conflict' || attempt == 2) rethrow;
      }
    }
    return false;
  }

  Future<bool> _merge(String accountId, bool Function() allowed,
      SyncPreviewHook? preview) async {
    final snapshot = await store.readingSnapshot();
    final eligible = RowSyncStore.readingBookIds(snapshot);
    final books = <String, RowSyncRecord>{};
    final identities = <String, String>{};
    final local = <String, List<RowSyncRecord>>{};
    for (final book
        in snapshot.where((r) => r.kind == 'book' && eligible.contains(r.id))) {
      final hash =
          (book.data['file_md5'] as String? ?? '').trim().toLowerCase();
      final key = hash.isEmpty ? book.id : 'md5:$hash';
      identities[book.id] = key;
      if (!books.containsKey(key) || book.id == key) books[key] = book;
      local.putIfAbsent(key, () => []);
    }
    for (final r in snapshot) {
      final key = identities[RowSyncStore.historyOwner(r)];
      if (key != null) local[key]!.add(_withOwner(r, key));
    }

    final byCloudId = {
      for (final key in books.keys)
        sha256.convert(utf8.encode(key)).toString(): key
    };
    final ids = byCloudId.keys.toList();
    final tags = <String, String>{};
    final remote = <String, List<RowSyncRecord>>{};
    for (var offset = 0; offset < ids.length; offset += 50) {
      if (!allowed()) return false;
      final batch = ids.skip(offset).take(50).toList();
      final found = (await channel.invokeMapMethod<String, dynamic>(
          'read', {'account': accountId, 'ids': batch}))!;
      for (final entry in found.entries) {
        final key = byCloudId[entry.key]!;
        final item = entry.value as Map;
        tags[key] = item['tag'] as String;
        final doc =
            jsonDecode(utf8.decode(item['payload'] as Uint8List)) as Map;
        if (doc['version'] != 1 || doc['records'] is! List) {
          throw const FormatException('Unsupported iCloud reading history');
        }
        remote[key] = [
          for (final row in doc['records'] as List)
            RowSyncRecord.fromMap(Map<String, Object?>.from(row as Map))
        ];
        for (final r in remote[key]!) {
          if (RowSyncStore.historyOwner(r) != key ||
              bookSyncAliasTarget(r) != null) {
            throw const FormatException('Invalid iCloud record owner');
          }
          RowSyncStore.validate(r);
        }
      }
    }

    var resolution = SyncConflictResolution.newest;
    if (preview != null) {
      if (!allowed()) return false;
      final labels = [
        for (final entry in books.entries)
          RowSyncRecord('book', entry.key, entry.value.clock,
              entry.value.revision, false, entry.value.data)
      ];
      final decision = await preview(SyncPreviewContext(
          local: [...labels, ...local.values.expand((v) => v)],
          remote: [...labels, ...remote.values.expand((v) => v)],
          remoteMissing: tags.isEmpty));
      if (decision.cancelled) throw const SyncPreviewCancelled();
      resolution = decision.resolution!;
    }
    final incoming = <RowSyncRecord>[];
    for (final entry in byCloudId.entries) {
      final key = entry.value;
      final here = local[key]!;
      final there = remote[key] ?? const <RowSyncRecord>[];
      final merged = resolveSyncConflicts(
          local: here,
          remote: there,
          merged: mergeSyncRecords(here, there),
          resolution: resolution == SyncConflictResolution.uploadOnly
              ? SyncConflictResolution.preferLocal
              : resolution);
      if (!allowed()) return false;
      if (!sameSyncRecords(there, merged)) {
        await channel.invokeMethod<void>('write', {
          'account': accountId,
          'id': entry.key,
          'tag': tags[key],
          'payload': Uint8List.fromList(utf8.encode(jsonEncode({
            'version': 1,
            'records': [for (final r in merged) r.toMap()]
          })))
        });
      }
      if (resolution != SyncConflictResolution.uploadOnly &&
          !sameSyncRecords(here, merged)) {
        incoming.addAll(merged.map((r) => _withOwner(r, books[key]!.id)));
      }
    }
    if (incoming.isNotEmpty) {
      if (await account() != accountId || !allowed()) return false;
      await store.merge(incoming, readingOnly: true, protectPrivateBooks: true);
    }
    return allowed();
  }

  static RowSyncRecord _withOwner(RowSyncRecord record, String owner) {
    final original = RowSyncStore.historyOwner(record)!;
    if (original == owner) return record;
    final id = record.kind == 'position'
        ? owner
        : record.kind == 'round' && record.id.startsWith('$original:r')
            ? owner + record.id.substring(original.length)
            : record.id;
    return RowSyncRecord(
        record.kind,
        id,
        record.clock,
        record.revision,
        record.deleted,
        record.kind == 'position'
            ? record.data
            : {...record.data, 'book_id': owner},
        narration: record.narration);
  }
}
