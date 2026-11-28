import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:sqflite/sqflite.dart';

import 'moonplus_epub_locator.dart';
import 'moonplus_paths.dart';
import 'moonplus_progress.dart';
import 'moonplus_webdav_client.dart';

class MoonplusExportResult {
 const MoonplusExportResult({
    required this.written,
    required this.skipped,
  });

  final int written;
  final List<String> skipped;
}

/// 把默读的阅读位置写回月读的 `.po` 文件。
///
/// 只在默读位置比云端更新时覆盖，避免 Kindle 刚读过的数据被旧位置拉回。
/// 转换失败时退化为「只写百分比」，不把错误 CFI 塞进月读。
class MoonplusExporter {
 MoonplusExporter(this.db, this.client, this.locatorFor);

 final Database db;
 final MoonplusWebdavClient client;

 /// 输入 `tb_books.file_path`（相对资源路径），返回可解析的 EPUB 定位器。
 final Future<MoonplusEpubLocator?> Function(String filePath) locatorFor;

 Future<MoonplusExportResult> exportAll() async {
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
   var written = 0;
   for (final row in rows) {
     final filePath = (row['file_path'] as String?) ?? '';
     final name = filePath.split('/').last;
     if (name.isEmpty || !MoonplusPaths.isSafeRelativePath(name)) {
       skipped.add(filePath);
       continue;
     }
     final remotePath = '${MoonplusPaths.cacheDir}/$name.po';
     final localClock = (row['clock'] as num?)?.toInt() ?? 0;
     try {
       final remoteRaw = await client.read(remotePath);
       final remote = MoonplusProgressCodec.tryDecode(utf8.decode(remoteRaw));
       if (remote != null && remote.updatedAtMs > localClock) {
         skipped.add(name); // Kindle 上的进度更新，保留云端版本。
         continue;
       }
     } on DioException {
       // 404 表示月读还没为这本书建进度文件，可以新建。
     } on Object {
       // 云端读取失败时保守跳过，避免用旧数据覆盖未知的新进度。
       skipped.add(name);
       continue;
     }

     final cfi = (row['position'] as String?) ?? '';
     final fraction = ((row['fraction'] as num?) ?? 0).clamp(0, 1).toDouble();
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
     progress = MoonplusProgress(
       updatedAtMs: DateTime.now().millisecondsSinceEpoch,
       chapterIndex: progress.chapterIndex,
       volume: progress.volume,
       offset: progress.offset,
       fraction: progress.fraction,
     );
     await client.write(remotePath,
         Uint8List.fromList(utf8.encode(MoonplusProgressCodec.encode(progress))));
     written++;
   }
   return MoonplusExportResult(written: written, skipped: skipped);
 }
}
