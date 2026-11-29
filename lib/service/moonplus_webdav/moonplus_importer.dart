import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import 'package:modu_reader/service/remote_library/webdav_library.dart';
import 'package:modu_reader/service/sync/row_sync_store.dart';
import 'package:modu_reader/providers/reading_data_revision.dart';

import 'moonplus_books_sync.dart';
import 'moonplus_epub_locator.dart';
import 'moonplus_identity.dart';
import 'moonplus_ledger.dart';
import 'moonplus_mapper.dart';
import 'moonplus_notes.dart';
import 'moonplus_paths.dart';
import 'moonplus_progress.dart';
import 'moonplus_snapshot.dart';
import 'moonplus_stats.dart';
import 'moonplus_stats_import.dart';
import 'moonplus_webdav_client.dart';

class MoonplusImportResult {
 const MoonplusImportResult({
    required this.addedBooks,
    required this.addedTimeRecords,
    required this.missingBooks,
    required this.warnings,
    required this.backupPath,
  });

  final int addedBooks;
  final int addedTimeRecords;
  final List<String> missingBooks;
  final List<String> warnings;
  final String backupPath;
}

/// 从坚果云上的月读数据导入 Modu。
///
/// 写入复用 `RowSyncStore.merge(importOnlyMissingRecords: true)`：与 ANX 备份
/// 导入走同一条入口，重复同步不会覆盖 Modu 已有的较新记录，也不会重复计时。
class MoonplusImporter {
  MoonplusImporter(this.db, this.targetRoot, {this.ledger});

  final Database db;
  final Directory targetRoot;

  /// 导入完把「书名 → MD5 / 本地路径 / 进度原文」记下来，日常同步就不用再下载
  /// 整本书去算 MD5 了。
  final MoonplusLedger? ledger;

  static Future<String> _hashFile(File file) async =>
      (await md5.bind(file.openRead()).first).toString();

  Future<MoonplusImportResult> import(MoonplusWebdavClient client) async {
    final warnings = <String>[];
    final books = <MoonplusBookEntry>[];
    try {
      books.addAll(MoonplusBooksSync.decodeBytes(
          await client.read(MoonplusPaths.catalog)));
    } on Object catch (error) {
      warnings.add('书目读取失败：$error');
    }

    final progress = <String, MoonplusProgress>{};
    for (final entry in await _safeList(client, MoonplusPaths.cacheDir, warnings)) {
      if (entry.isDirectory ||
          !entry.name.endsWith('.po') ||
          MoonplusPaths.isIgnoredSidecar(entry.name)) {
        continue;
      }
      final key = entry.name.substring(0, entry.name.length - 3);
      try {
        final raw =
            utf8.decode(await client.read('${MoonplusPaths.cacheDir}/${entry.name}'));
        final parsed = MoonplusProgressCodec.tryDecode(raw);
        ledger?.record(key,
            po: raw, mtime: entry.modifiedAt?.millisecondsSinceEpoch);
        if (parsed == null) {
          warnings.add('进度格式无法识别：${entry.name}');
        } else {
          progress[key] = parsed;
        }
      } on Object catch (error) {
        warnings.add('进度读取失败：${entry.name}：$error');
      }
    }

    final notes = <String, List<MoonplusNoteBundle>>{};
    for (final entry in await _safeList(client, MoonplusPaths.notesDir, warnings)) {
      if (entry.isDirectory || !entry.name.endsWith('.json')) continue;
      final key = entry.name.substring(0, entry.name.length - 5);
      try {
        notes[key] = MoonplusNoteBundle.decodeBytes(
            await client.read('${MoonplusPaths.notesDir}/${entry.name}'));
      } on Object catch (error) {
        warnings.add('笔记读取失败：${entry.name}：$error');
      }
    }

    final stats = <MoonplusStatRow>[];
    // 旧版共用分区：Stats/books/<md5(filename)>.json。
    for (final entry in await _safeList(client, MoonplusPaths.statsDir, warnings)) {
      if (!entry.isDirectory || entry.name == 'devices') continue;
      for (final child in await _safeList(
          client, '${MoonplusPaths.statsDir}/${entry.name}', warnings)) {
        if (child.isDirectory ||
            !child.name.endsWith('.json') ||
            child.name == 'index.json') {
          continue;
        }
        try {
          stats.addAll(MoonplusStats.decodeBytes(await client.read(
              '${MoonplusPaths.statsDir}/${entry.name}/${child.name}')));
        } on Object catch (error) {
          warnings.add('统计读取失败：${child.name}：$error');
        }
      }
    }
    // 旧版单文件 Stats/stats.json：月读 v0.8.1 会把它并进按书文件后删除，
    // 但旧设备可能还没升级，这里照样读。
    try {
      stats.addAll(MoonplusStats.decodeBytes(
          await client.read(MoonplusPaths.legacyStatsFile)));
    } on MoonplusWebdavException catch (error) {
      if (!error.isNotFound) {
        warnings.add('统计读取失败：${MoonplusPaths.legacyStatsFile}：${error.zh}');
      }
    } on Object catch (error) {
      warnings.add('统计读取失败：${MoonplusPaths.legacyStatsFile}：$error');
    }
    // v0.8.1 每台设备一个分区，按书文件在 books/ 子目录下：
    // Stats/devices/<md5(device_id)>/books/<md5(filename)>.json
    //
    // 本机自己写回去的分区整个跳过：那是默读自己的阅读，导进来会变成
    // 「自己导自己」，时长翻倍。
    final ownDeviceId = await MoonplusIdentity.deviceIdOf();
    for (final entry in await _safeList(
        client, '${MoonplusPaths.statsDir}/devices', warnings)) {
      if (!entry.isDirectory) continue;
      if (MoonplusIdentity.isOwnDeviceDir(entry.name, ownDeviceId)) continue;
      final deviceDir = '${MoonplusPaths.statsDir}/devices/${entry.name}';
      for (final child in await _safeList(
          client, '$deviceDir/${MoonplusPaths.deviceStatsBooks}', warnings)) {
        if (child.isDirectory || !child.name.endsWith('.json')) continue;
        try {
          stats.addAll(MoonplusStats.decodeBytes(
              await client.read('$deviceDir/${MoonplusPaths.deviceStatsBooks}/'
                  '${child.name}')));
        } on Object catch (error) {
          warnings.add('统计读取失败：${entry.name}/${child.name}：$error');
        }
      }
    }

    // 行级再过滤一次：别的默读设备写的行也不导。
    //
    // 默读之间的阅读时长由 Modu 自己的同步负责，再从月读云端导一遍就是
    // 同一段时间记两次。Kindle 等其他设备的行照常导入。
    stats.removeWhere((row) => MoonplusIdentity.isLocalDevice(row.deviceId));

    for (final key in progress.keys) {
      if (books.any((b) => MoonplusPaths.sidecarKey(b.filename) == key) ||
          !MoonplusPaths.isSafeRelativePath(key)) {
        continue;
      }
      books.add(MoonplusBookEntry(filename: key));
    }
    if (books.isEmpty && progress.isEmpty && stats.isEmpty) {
      warnings.add('在 ${client.prefix.isEmpty ? '' : '${client.prefix}/'}'
          '.Moon+ 下没有读到书目、进度或统计，先让 Kindle 上的月读跑一次同步。');
    }
    final snapshot = MoonplusSnapshot(
      books: books,
      progress: progress,
      stats: MoonplusStats.merge(stats),
      notes: notes,
      warnings: warnings,
    );

    final hashes = <String, String>{};
    final paths = <String, String>{};
    final locators = <String, MoonplusEpubLocator>{};
    final missing = <String>[];
    final cache = Directory('${targetRoot.path}/import-cache');
    await cache.create(recursive: true);
    final id = const Uuid().v4();
    for (final book in books) {
      final fileName = MoonplusPaths.sidecarKey(book.filename);
      final temporary = File('${cache.path}/$id-$fileName');
      final extension = fileName.contains('.')
          ? '.${fileName.split('.').last.toLowerCase()}'
          : '.epub';
      final safeExtension = RegExp(r'^\.[a-z0-9]{1,10}$').hasMatch(extension)
          ? extension
          : '.epub';
      await Directory('${targetRoot.path}/file').create(recursive: true);
      try {
        await client.downloadBook(book.filename, temporary);
        final hash = await _hashFile(temporary);
        final hashedRelative =
            'file/moonplus-$id-${hash.substring(0, 12)}$safeExtension';
        final hashedDestination = File('${targetRoot.path}/$hashedRelative');
        if (!await hashedDestination.exists()) {
          await temporary.rename(hashedDestination.path);
        }
        hashes[book.filename] = hash;
        paths[book.filename] = hashedRelative;
        ledger?.record(fileName, md5: hash.toLowerCase(), path: hashedRelative);
        if (safeExtension == '.epub') {
          final locator = MoonplusEpubLocator.parse(
              await hashedDestination.readAsBytes());
          if (locator != null) locators[book.filename] = locator;
        }
      } on Object catch (error) {
        missing.add(book.filename);
        warnings.add('书籍下载失败：${book.filename}：$error');
      } finally {
        if (await temporary.exists()) await temporary.delete();
      }
    }
    await cache.delete(recursive: true);

    final mapped = await MoonplusRecordMapper(
      hashFor: (rel) async => hashes[rel],
      filePathFor: (rel) => paths[rel] ?? '',
      locatorFor: (rel, position) async =>
          locators[rel]?.moonToCfi(position.chapterIndex, position.offset ?? 0),
    ).map(snapshot);
    for (final entry in mapped.records) {
      RowSyncStore.validate(entry);
    }

    final recovery = Directory('${targetRoot.path}/import-backups');
    await recovery.create(recursive: true);
    final backup = '${recovery.path}/before-moonplus-$id.db';
    await db.execute("VACUUM INTO '${backup.replaceAll("'", "''")}'");
    final before = await RowSyncStore(db).snapshot();
    // 先把已导入的时长行对齐到本次导入的合计：通用同步入口是「本地优先」，
    // Kindle 上新增的时长不先对齐就进不来。行还是同一行，不新增也不累加。
    await MoonplusStatsImport.reconcileImportedTime(db, mapped.records);
    final after = await RowSyncStore(db).merge(mapped.records,
        importOnlyMissingRecords: true);
    // 导入直接写库，不经过 DAO，统计 UI 不会自己刷新。
    bumpReadingDataRevision();
    int count(String kind) => after
        .where((r) => r.kind == kind && !r.deleted)
        .length -
        before.where((r) => r.kind == kind && !r.deleted).length;

    await ledger?.save();

    return MoonplusImportResult(
      addedBooks: count('book'),
      addedTimeRecords: count('time'),
      missingBooks: [...missing, ...mapped.missingBooks],
      warnings: [...warnings, ...snapshot.warnings],
      backupPath: backup,
    );
  }

  static Future<List<LibraryEntry>> _safeList(MoonplusWebdavClient client,
      String path, List<String> warnings) async {
    try {
      return await client.list(path);
    } on Object catch (error) {
      warnings.add('目录读取失败：$path：$error');
      return const [];
    }
  }
}
