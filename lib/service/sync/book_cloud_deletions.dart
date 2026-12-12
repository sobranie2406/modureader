import 'dart:convert';
import 'dart:io';
import 'package:modu_reader/utils/get_path/get_base_path.dart';
import 'package:modu_reader/models/book.dart';
import 'package:modu_reader/service/private_library.dart';
import 'package:modu_reader/service/sync/sync_client_base.dart';
import 'package:modu_reader/service/sync/sync_paths.dart';

/// Explicit deletion intents, scoped to one backend. Never infer from absence.
class BookCloudDeletions {
  BookCloudDeletions(this.file);
  factory BookCloudDeletions.local() =>
      BookCloudDeletions(File(getBasePath('book_cloud_deletions.json')));
  final File file;
  static bool _matches(Map<String, dynamic> row, Book book) =>
      row['path'] == book.filePath ||
      (book.md5?.isNotEmpty == true && row['md5'] == book.md5);

  Future<void> cancel(Iterable<Book> books) async {
    if (!await file.exists()) return;
    await _change((rows) async {
      rows.removeWhere((row) => books.any((book) => _matches(row, book)));
    });
  }

  static Future<void> _pending = Future.value();
  Future<void> _change(
      Future<void> Function(List<Map<String, dynamic>>) action) {
    final next = _pending.then((_) async {
      final rows = await file.exists()
          ? (jsonDecode(await file.readAsString()) as List)
              .map((e) => Map<String, dynamic>.from(e as Map))
              .toList()
          : <Map<String, dynamic>>[];
      await action(rows);
      await file.parent.create(recursive: true);
      final temp = File('${file.path}.tmp');
      await temp.writeAsString(jsonEncode(rows), flush: true);
      await temp.rename(file.path);
    });
    _pending = next.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return next;
  }

  Future<void> enqueue(SyncClientBase client, Iterable<Book> books) {
    final endpoint = jsonEncode(client.syncIdentity);
    return _change((rows) async {
      for (final book in books) {
        if (!PrivateLibrary.instance.canSyncBook(book)) continue;
        if (!book.isDeleted) {
          throw StateError('Expected a committed deletion');
        }
        rows.removeWhere((r) => r['endpoint'] == endpoint && _matches(r, book));
        rows.add({
          'endpoint': endpoint,
          'path': book.filePath,
          'cover': book.coverPath,
          'md5': book.md5,
          'deletedAt': book.updateTime.toIso8601String(),
        });
      }
    });
  }

  /// Call only after a successful merged database publication. Retain intents
  /// after success too: a late offline upload must be cleaned on a later sync.
  Future<void> apply(SyncClientBase client, List<Book> books,
          {void Function()? onUnverified,
          Future<bool> Function(Book, String)? stillDeleted}) =>
      _change((rows) async {
        final endpoint = jsonEncode(client.syncIdentity);
        final cancelled = <Map<String, dynamic>>{};
        for (final row in rows.where((r) => r['endpoint'] == endpoint)) {
          final path = row['path'] as String;
          final hash = row['md5'];
          bool allowed() => PrivateLibrary.instance
              .canSyncSource(md5: hash is String ? hash : null, filePath: path);
          if (!allowed()) continue;
          // Older queues learned the generation on first sync, too late to prove consent.
          if (row['deletedAt'] is! String) {
            cancelled.add(row);
            onUnverified?.call();
            continue;
          }
          final same = books.where((book) => _matches(row, book));
          if (same.isEmpty ||
              same.any((b) =>
                  !b.isDeleted ||
                  b.filePath != path ||
                  b.md5 != hash ||
                  b.coverPath != row['cover'] ||
                  b.updateTime.toIso8601String() != row['deletedAt'])) {
            cancelled.add(row);
            continue;
          }
          if (same.any((book) => !PrivateLibrary.instance.canSyncBook(book))) {
            continue;
          }
          for (final asset in [path, row['cover'] as String]) {
            bool assetAllowed() =>
                allowed() &&
                !books.any((book) =>
                    !PrivateLibrary.instance.canSyncBook(book) &&
                    (book.filePath == asset || book.coverPath == asset));
            if (!assetAllowed()) continue;
            if (asset.isEmpty ||
                books.any((b) =>
                    !b.isDeleted &&
                    (b.filePath == asset || b.coverPath == asset))) {
              continue;
            }
            final parts = asset.split('/');
            if (parts.length != 2 ||
                !['file', 'cover'].contains(parts.first) ||
                parts.last.isEmpty ||
                ['.', '..'].contains(parts.last) ||
                asset.contains('\\')) {
              throw const FormatException('Invalid deletion path');
            }
            final remote = SyncPaths.data(asset);
            final props = await client.readProps(remote);
            if (!assetAllowed()) continue;
            if (props == null) continue;
            if (props.isDir != false) {
              throw const FormatException(
                  'Refusing to delete a remote directory');
            }
            if (stillDeleted != null &&
                !await stillDeleted(same.first, asset)) {
              cancelled.add(row);
              break;
            }
            if (assetAllowed()) await client.remove(remote);
          }
        }
        rows.removeWhere(cancelled.contains);
      });
}
