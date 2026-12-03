import 'package:modu_reader/service/sync/matched_reading_sync.dart';
import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:modu_reader/service/sync/icloud_client.dart';
import 'package:modu_reader/service/sync/row_sync_record.dart';
import 'package:modu_reader/service/sync/row_sync_store.dart';

/// Read the earlier history-only beta format into the normal merge/preview.
Future<List<RowSyncRecord>?> readLegacyICloudHistory(
    RowSyncStore store, String accountId) async {
  final snapshot = await store.readingSnapshot();
  final eligible = RowSyncStore.readingBookIds(snapshot);
  if (eligible.isEmpty) return null;
  final books = <String, RowSyncRecord>{};

  for (final book
      in snapshot.where((r) => r.kind == 'book' && eligible.contains(r.id))) {
    final hash = (book.data['file_md5'] as String? ?? '').trim().toLowerCase();
    final key = hash.isEmpty ? book.id : 'md5:$hash';

    if (!books.containsKey(key) || book.id == key) books[key] = book;
  }
  final byCloudId = {
    for (final key in books.keys)
      sha256.convert(utf8.encode(key)).toString(): key
  };
  final ids = byCloudId.keys.toList();
  final owners = {
    for (final r in snapshot) r.key: RowSyncStore.historyOwner(r)
  };
  final remote = <String, List<RowSyncRecord>>{};
  for (var offset = 0; offset < ids.length; offset += 50) {
    final batch = ids.skip(offset).take(50).toList();
    final found = (await ICloudSyncClient.channel
        .invokeMapMethod<String, dynamic>(
            'read', {'account': accountId, 'ids': batch}))!;
    for (final entry in found.entries) {
      final key = byCloudId[entry.key]!;
      final item = entry.value as Map;

      final doc = jsonDecode(utf8.decode(item['payload'] as Uint8List)) as Map;
      if (doc['version'] != 1 || doc['records'] is! List) {
        throw const FormatException('Unsupported iCloud reading history');
      }
      remote[key] = [
        for (final row in doc['records'] as List)
          RowSyncRecord.fromMap(Map<String, Object?>.from(row as Map))
      ];
      for (final r in remote[key]!) {
        if (!const {'position', 'time', 'round'}.contains(r.kind) ||
            RowSyncStore.historyOwner(r) != key ||
            bookSyncAliasTarget(r) != null) {
          throw const FormatException('Invalid iCloud record owner');
        }
        RowSyncStore.validate(r);
      }
    }
  }

  return [
    for (final entry in remote.entries)
      for (final item in entry.value)
        if (sameReadingOwner(item, books[entry.key]!.id, owners))
          withReadingOwner(item, books[entry.key]!.id)
  ];
}
