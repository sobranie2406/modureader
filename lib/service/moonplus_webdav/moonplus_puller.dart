import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import 'package:modu_reader/service/sync/row_sync_store.dart';
import 'package:modu_reader/utils/reading_progress.dart';

import 'moonplus_books_sync.dart';
import 'moonplus_epub_locator.dart';
import 'moonplus_ledger.dart';
import 'moonplus_mapper.dart';
import 'moonplus_paths.dart';
import 'moonplus_progress.dart';
import 'moonplus_snapshot.dart';
import 'moonplus_webdav_client.dart';

class MoonplusPullResult {
  const MoonplusPullResult({
    required this.updated,
    required this.unknown,
    required this.lines,
  });

  /// 实际写回 Modu 的位置条数。
  final int updated;

  /// 云端有进度、但本地还没有对应书籍的文件名。
  final List<String> unknown;

  final List<String> lines;

  int get changes => updated;
}

/// 轻量拉取：只读 `.Moon+/Cache/*.po`，不下载书。
///
/// 完整导入要为每本书算 MD5（等于把整本书下一遍），适合首次建库；日常同步用
/// 这里——文件名到书籍身份的映射来自 [MoonplusLedger]，只有内容变了的 `.po`
/// 才会被读，且只写入 `position` 一种记录。
class MoonplusPuller {
  MoonplusPuller({
    required this.db,
    required this.client,
    required this.ledger,
    required this.locatorFor,
  });

  final Database db;
  final MoonplusWebdavClient client;
  final MoonplusLedger ledger;

  /// 输入本地资源相对路径（`file/...`），返回可解析的 EPUB 定位器。
  final Future<MoonplusEpubLocator?> Function(String filePath) locatorFor;

  Future<MoonplusPullResult> pull() async {
    final lines = <String>[];
    final unknown = <String>[];
    final books = <MoonplusBookEntry>[];
    final progress = <String, MoonplusProgress>{};
    final signatures = <String, String>{};

    for (final entry in await client.list(MoonplusPaths.cacheDir)) {
      if (entry.isDirectory ||
          !entry.name.endsWith('.po') ||
          MoonplusPaths.isIgnoredSidecar(entry.name)) {
        continue;
      }
      final name = entry.name.substring(0, entry.name.length - 3);
      final known = ledger[name];
      final mtime = entry.modifiedAt?.millisecondsSinceEpoch;
      // 云端没改过就不发请求：坚果云对请求频率有限制。
      if (known != null && mtime != null && known.mtime == mtime) continue;
      final String raw;
      try {
        raw = utf8.decode(
            await client.read('${MoonplusPaths.cacheDir}/${entry.name}'));
      } on Object catch (error) {
        lines.add('读取 $name 失败：$error');
        continue;
      }
      if (known != null && known.po == raw) {
        ledger.record(name, mtime: mtime);
        continue;
      }
      final parsed = MoonplusProgressCodec.tryDecode(raw);
      ledger.record(name, po: raw, mtime: mtime);
      if (parsed == null) {
        lines.add('进度格式无法识别：$name');
        continue;
      }
      if (known == null || known.md5.isEmpty) {
        unknown.add(name);
        continue;
      }
      books.add(MoonplusBookEntry(filename: name));
      progress[name] = parsed;
    }

    if (progress.isEmpty) {
      await ledger.save();
      return MoonplusPullResult(updated: 0, unknown: unknown, lines: lines);
    }

    final mapped = await MoonplusRecordMapper(
      hashFor: (relative) async => ledger[relative]?.md5,
      filePathFor: (relative) => ledger[relative]?.path ?? '',
      locatorFor: (relative, position) async {
        final path = ledger[relative]?.path ?? '';
        if (path.isEmpty) return null;
        final locator = await locatorFor(path);
        final cfi = locator?.moonToCfi(position.chapterIndex, position.offset ?? 0);
        // 记下这次写入的位置签名，写回时就知道这本书不用再动。
        signatures[relative] =
            '${cfi ?? ''}|${normalizeReadingProgress(position.fraction).toStringAsFixed(4)}';
        return cfi;
      },
    ).map(MoonplusSnapshot(books: books, progress: progress));

    // 只写位置：书本身、统计、笔记由显式导入负责，自动同步不碰。
    final positions =
        mapped.records.where((record) => record.kind == 'position').toList();
    if (positions.isNotEmpty) {
      for (final record in positions) {
        RowSyncStore.validate(record);
      }
      await RowSyncStore(db).merge(positions);
      for (final entry in signatures.entries) {
        ledger.record(entry.key, sig: entry.value);
      }
    }
    await ledger.save();
    return MoonplusPullResult(
      updated: positions.length,
      unknown: unknown,
      lines: lines,
    );
  }
}
