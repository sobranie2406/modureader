import 'dart:convert';
import 'dart:typed_data';

import 'package:sqflite/sqflite.dart';

import 'moonplus_books_sync.dart';
import 'moonplus_epub_locator.dart';
import 'moonplus_ledger.dart';
import 'moonplus_paths.dart';
import 'moonplus_progress.dart';
import 'moonplus_webdav_client.dart';

class MoonplusExportResult {
  const MoonplusExportResult({
    required this.written,
    required this.skipped,
    this.notInCatalog = 0,
    this.unchanged = 0,
    this.failed = const [],
  });

  final int written;

  /// 云端更新更晚，或位置无法转换而保守跳过的书。
  final List<String> skipped;

  /// 月读书目里没有这本，写 `.po` 也没人能读到。
  final int notInCatalog;

  /// 位置没变，连请求都没发。
  final int unchanged;

  /// 写入报错的书（附原因）；单本失败不影响其余书。
  final List<String> failed;
}

/// 把默读的阅读位置写回月读的 `.po` 文件。
///
/// 只在默读位置比云端更新时覆盖，避免 Kindle 刚读过的数据被旧位置拉回。
/// 转换失败时退化为「只写百分比」，不把错误 CFI 塞进月读。
class MoonplusExporter {
  MoonplusExporter(this.db, this.client, this.locatorFor, {this.ledger});

  final Database db;
  final MoonplusWebdavClient client;

  /// 输入 `tb_books.file_path`（相对资源路径），返回可解析的 EPUB 定位器。
  final Future<MoonplusEpubLocator?> Function(String filePath) locatorFor;

  /// 记录了「上次写出去的位置」时，没变的书直接跳过，不发请求。
  final MoonplusLedger? ledger;

  Future<MoonplusExportResult> exportAll() async {
    // 只写月读书目里有的书：`books.sync` 才是月读的入口，凭空建 `.po`
    // 既占空间也不会被读到。
    var catalog = <String>{};
    try {
      catalog = MoonplusBooksSync.decodeBytes(
              await client.read(MoonplusPaths.catalog))
          .map((entry) => MoonplusPaths.sidecarKey(entry.filename))
          .toSet();
    } on Object {
      // 读不到书目时不做过滤，交给逐本 404 判断是否可新建。
    }

    final rows = await db.rawQuery('''
      SELECT b.file_path AS file_path,
             b.last_read_position AS position,
             b.reading_percentage AS fraction,
             r.clock AS clock
      FROM tb_books b
      LEFT JOIN modu_sync_records r
        ON r.kind = 'position'
       AND r.sync_id = 'md5:' || lower(COALESCE(b.file_md5, ''))
      WHERE b.is_deleted = 0 AND COALESCE(b.file_path, '') != ''
    ''');
    final skipped = <String>[];
    final failed = <String>[];
    var written = 0;
    var notInCatalog = 0;
    var unchanged = 0;
    for (final row in rows) {
      final filePath = (row['file_path'] as String?) ?? '';
      final name = filePath.split('/').last;
      if (name.isEmpty ||
          !MoonplusPaths.isSafeRelativePath(name) ||
          MoonplusPaths.isIgnoredSidecar(name)) {
        skipped.add(filePath);
        continue;
      }
      if (catalog.isNotEmpty && !catalog.contains(name)) {
        notInCatalog++;
        continue;
      }
      final cfi = (row['position'] as String?) ?? '';
      final fraction = ((row['fraction'] as num?) ?? 0).clamp(0, 1).toDouble();
      final signature = '$cfi|${fraction.toStringAsFixed(4)}';
      final known = ledger?[name];
      if (known != null && known.po.isNotEmpty && known.sig == signature) {
        unchanged++;
        continue;
      }

      final remotePath = '${MoonplusPaths.cacheDir}/$name.po';
      final localClock = (row['clock'] as num?)?.toInt() ?? 0;
      try {
        final remoteRaw = await client.read(remotePath);
        final remote = MoonplusProgressCodec.tryDecode(utf8.decode(remoteRaw));
        if (remote != null && remote.updatedAtMs > localClock) {
          // Kindle 上的进度更新更晚，保留云端版本并把签名对齐，下次不再重试。
          ledger?.record(name, po: utf8.decode(remoteRaw), sig: signature);
          skipped.add('$name（云端更新更晚）');
          continue;
        }
      } on MoonplusWebdavException catch (error) {
        // 404 表示月读还没为这本书建进度文件，可以新建。
        if (!error.isNotFound) {
          skipped.add('$name（${error.zh}）');
          continue;
        }
      } on Object {
        // 云端读取失败时保守跳过，避免用旧数据覆盖未知的新进度。
        skipped.add(name);
        continue;
      }

      MoonplusProgress? progress;
      if (cfi.isNotEmpty) {
        final locator = await locatorFor(filePath);
        progress = locator?.cfiToMoon(cfi, fraction: fraction);
      }
      progress ??= MoonplusProgress(
        updatedAtMs: DateTime.now().millisecondsSinceEpoch,
        chapterIndex: 0,
        fraction: fraction,
      );
      // 用本机同步记录的 clock 作为 .po 时间戳：月读按这个数比较新旧。
      // 每次都写 DateTime.now() 会伪造一个更晚的远端操作，让回退阅读失效。
      final stamp = localClock > 0
          ? localClock
          : DateTime.now().millisecondsSinceEpoch;
      progress = MoonplusProgress(
        updatedAtMs: stamp,
        chapterIndex: progress.chapterIndex,
        volume: progress.volume,
        offset: progress.offset,
        fraction: progress.fraction,
      );
      final body = MoonplusProgressCodec.encode(progress);
      try {
        await client.write(
            remotePath, Uint8List.fromList(utf8.encode(body)));
        ledger?.record(name, po: body, sig: signature);
        written++;
      } on MoonplusWebdavException catch (error) {
        failed.add('$name：${error.zh}');
      } on Object catch (error) {
        failed.add('$name：$error');
      }
    }
    return MoonplusExportResult(
      written: written,
      skipped: skipped,
      notInCatalog: notInCatalog,
      unchanged: unchanged,
      failed: failed,
    );
  }
}
