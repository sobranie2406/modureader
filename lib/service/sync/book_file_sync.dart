import 'dart:io';

import 'package:modu_reader/service/private_library.dart';
import 'package:modu_reader/models/book.dart';
import 'package:modu_reader/service/sync/sync_client_base.dart';
import 'package:modu_reader/service/sync/sync_paths.dart';
import 'package:modu_reader/service/sync/webdav_client.dart';
import 'package:modu_reader/service/sync/s3_client.dart';

bool canSyncBookAsset(Iterable<Book> books, String relativePath) {
  final privacy = PrivateLibrary.instance;
  if (!privacy.hasSyncExclusions) return true;
  if (!privacy.canSyncSource(filePath: relativePath)) return false;
  final owners = books
      .where((book) =>
          book.filePath == relativePath || book.coverPath == relativePath)
      .toList();
  return owners.isNotEmpty && owners.every(privacy.canSyncBook);
}

// Only book bodies are independent. Drain both requests before propagating
// an error so the next sync cannot overlap an unfinished transfer.
Future<void> forEachBookTransfer<T>(SyncClientBase client, Iterable<T> items,
    Future<void> Function(T item) transfer) async {
  final parallel = client is S3SyncClient ||
      (client is WebdavClient && !client.requestPolicy.jianguoyun);
  final iterator = items.iterator;
  while (iterator.moveNext()) {
    final first = iterator.current;
    if (parallel && iterator.moveNext()) {
      await Future.wait([transfer(first), transfer(iterator.current)]);
    } else {
      await transfer(first);
    }
  }
}

/// The directory listing is a hint, not proof that a recently uploaded book
/// is absent. Some DAV servers return delayed or paginated listings.
Future<void> syncBookFiles({
  required SyncClientBase client,
  required Iterable<String> currentPaths,
  required Set<String> listedPaths,
  required File Function(String relativePath) localFile,
  required Future<void> Function(String localPath, String remotePath) upload,
  void Function(String relativePath)? onRemotePresent,
  bool Function(String relativePath)? canSyncPath,
}) async {
  bool allowed(String path) =>
      canSyncPath?.call(path) ?? !PrivateLibrary.instance.hasSyncExclusions;
  await forEachBookTransfer(client, currentPaths.toSet(), (path) async {
    if (!allowed(path)) return;
    final remotePath = SyncPaths.data(path);
    if (listedPaths.contains(path)) return;
    final local = localFile(path);
    if (!await local.exists()) return;
    if (!allowed(path)) return;

    // Probe the exact target before PUT, without trusting an in-memory
    // "already uploaded" flag. A later real cloud deletion must be repairable.
    final remote = await client.readProps(remotePath);
    if (!allowed(path)) return;
    if (remote != null) {
      if (remote.isDir != false) {
        throw const FormatException('云端书籍路径不是文件，已停止覆盖');
      }
      // Book replacements have unique paths. Match the existing sync policy
      // for present files; never assume a weak/missing ETag means absence.
      onRemotePresent?.call(path);
      return;
    }
    await upload(local.path, remotePath);
  });
}
