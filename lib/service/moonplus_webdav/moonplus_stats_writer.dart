import 'dart:convert';
import 'dart:typed_data';

import 'package:sqflite/sqflite.dart';

import 'moonplus_books_sync.dart';
import 'moonplus_identity.dart';
import 'moonplus_paths.dart';
import 'moonplus_stats.dart';
import 'moonplus_webdav_client.dart';

/// 月读统计写回的结果。
class MoonplusStatsWriteResult {
  const MoonplusStatsWriteResult({
    required this.written,
    required this.skipped,
    required this.failed,
  });

  /// 实际改写了云端统计文件的书。
  final int written;

  /// 云端已是最新、不必再写的书。
  final int skipped;

  /// 写失败的书，附原因；单本失败不影响其余书。
  final List<String> failed;
}

/// 默读本地一行阅读时长，以及它写回月读时需要的全部信息。
class MoonplusLocalReading {
  const MoonplusLocalReading({
    required this.rowId,
    required this.bookId,
    required this.filePath,
    required this.date,
    required this.duration,
    required this.syncId,
  });

  /// `tb_reading_time.id`：行在本地库里的身份。
  final int rowId;

  /// `tb_books.id`。
  final int bookId;

  /// 本地书库里的资源路径。
  final String filePath;

  /// 阅读日期，日键 `YYYY-MM-DD`。
  final String date;

  /// 本次阅读时长（秒）。
  final int duration;

  /// `modu_sync_records.sync_id`；缺失时用 `row:<id>` 兜底。
  final String syncId;

  /// 写回时用的稳定标识：跨设备一致，月读侧靠它去重。
  String get stableId => syncId.isNotEmpty ? syncId : 'row:$rowId';
}

/// 从默读本地库取出「可以写回月读」的阅读时长。
///
/// **只取默读原生的行**：月读导入的行（`sync_id` 以 `moonplus:` 开头）
/// 绝不能写回去——Kindle 已经在自己那边记过这一段，默读再写一份，月读
/// 拉取时会当成两段不同的阅读，Kindle 上的时长就翻倍了。
abstract final class MoonplusStatsSource {
  /// 写回时排除月读导入行的 SQL 条件（与 [MoonplusIdentity] 共用同一份前缀）。
  static const excludeImported = MoonplusIdentity.importedTimeSqlExclude;

  /// 读出本地所有可以写回的阅读时长。
  ///
  /// 条件：
  /// - 书没被删、且有资源路径；
  /// - 时长为正；
  /// - 这一行不是月读导入的行（见 [excludeImported]）。
  static Future<List<MoonplusLocalReading>> loadLocalReadings(
      Database db) async {
    final rows = await db.rawQuery('''
      SELECT t.id AS row_id,
             t.book_id AS book_id,
             b.file_path AS file_path,
             t.date AS date,
             t.reading_time AS reading_time,
             COALESCE(r.sync_id, '') AS sync_id
      FROM tb_reading_time t
      JOIN tb_books b ON b.id = t.book_id
      LEFT JOIN modu_sync_records r
        ON r.kind = 'time'
       AND r.local_id = t.id
      WHERE b.is_deleted = 0 AND COALESCE(b.file_path, '') != ''
        AND COALESCE(t.reading_time, 0) > 0
        AND $excludeImported
    ''');
    return rows
        .map((row) => MoonplusLocalReading(
              rowId: (row['row_id'] as num?)?.toInt() ?? 0,
              bookId: (row['book_id'] as num?)?.toInt() ?? 0,
              filePath: (row['file_path'] as String?) ?? '',
              date: (row['date'] as String?) ?? '',
              duration: (row['reading_time'] as num?)?.toInt() ?? 0,
              syncId: (row['sync_id'] as String?) ?? '',
            ))
        .where((row) => row.duration > 0 && row.date.isNotEmpty)
        .toList();
  }
}

/// 把默读本地的阅读时长写回月读的统计分区。
///
/// 严格按月读 v0.8.1 的 `pushStatsAsync` 语义实现：
///
/// 1. 每台设备写自己的分区 `Stats/devices/<md5(device_id)>/`，避免跨设备
///    读改写互相覆盖；Kindle 侧的月读会读取所有设备分区。
/// 2. 分区里的 `index.json` 必须带 `device_id`，且 `md5(device_id)` 等于
///    目录名，否则月读会报「阅读统计文件损坏」。
/// 3. 按书写 `books/<md5(filename)>.json`：先读远端已有行，按
///    `device_id\31filename\31start_time`（汇总行再加 `\31r`）去重追加；
///    有变化才写回，写回后把 `md5(正文)` 记进 `index.json` 当版本号。
///
/// 与月读的三处差异，都是为了适配默读的数据模型：
///
/// - **文件名用完整相对路径**。月读的统计按 `books.sync` 里的相对路径
///   （含分类目录）寻址，不是 `.po` 那套 basename；写 basename 会让
///   不同分类下的同名书写到同一个文件里。
/// - **每行对应一次阅读会话**。月读推的是本地 `reading_stats` 里
///   `sync_status=0` 的脏行，每行有独立的 `start_time`；默读这边按天
///   聚合会互相覆盖，所以一行写一次会话。
/// - **只写默读原生的行**。月读导入的行带着 `moonplus:` 前缀，写回去
///   会让 Kindle 把同一段时长算两遍。
class MoonplusStatsWriter {
  MoonplusStatsWriter(this.db, this.client, {this.deviceId});

  final Database db;
  final MoonplusWebdavClient client;

  /// 本机在月读统计里的身份。留空时用 [MoonplusIdentity.deviceIdOf] 的稳定值。
  final String? deviceId;

  Future<MoonplusStatsWriteResult> writeAll() async {
    final device = deviceId ?? await MoonplusIdentity.deviceIdOf();
    // 月读的统计按 books.sync 里的相对路径寻址，所以这里要的是完整路径，
    // 不能只留书名。
    final catalog = await _catalogPaths();
    final readings = await MoonplusStatsSource.loadLocalReadings(db);

    final byFile = <String, List<MoonplusStatRow>>{};
    for (final reading in readings) {
      final filePath = reading.filePath;
      final name = filePath.split('/').last;
      if (name.isEmpty ||
          !MoonplusPaths.isSafeRelativePath(name) ||
          MoonplusPaths.isIgnoredSidecar(name)) {
        continue;
      }
      // 月读统计按完整相对路径寻址：同一个书名在不同分类下是两个文件。
      final relative = catalog[name];
      if (relative == null) {
        // 月读书目里没有这本，写上去也读不到。
        continue;
      }
      // 开始时间由本地行的稳定标识派生：同一行重复写回键不变，
      // 同一天里的不同会话不会撞键，日期也落在本地当天内。
      final startTime = MoonplusStats.startTimeFor(
        date: reading.date,
        stableId: reading.stableId,
      );
      if (startTime <= 0) continue;
      byFile.putIfAbsent(relative, () => []).add(MoonplusStatRow(
        filename: relative,
        deviceId: device,
        page: 0,
        startTime: startTime,
        duration: reading.duration,
        totalPages: 0,
      ));
    }

    var written = 0;
    var skipped = 0;
    final failed = <String>[];
    final names = byFile.keys.toList()..sort();
    for (final name in names) {
      // 同一天内多个会话可能派生到同一个开始时间，先按键合并时长：
      // 直接写两行会让月读当成两次阅读，Kindle 上时长翻倍。
      final rows = MoonplusStats.foldByKey(byFile[name]!);
      try {
        final changed = await _mergeBook(name, rows, device);
        if (changed) {
          written++;
        } else {
          skipped++;
        }
      } on MoonplusWebdavException catch (error) {
        failed.add('$name：${error.zh}');
      } on Object catch (error) {
        failed.add('$name：$error');
      }
    }
    return MoonplusStatsWriteResult(
      written: written,
      skipped: skipped,
      failed: failed,
    );
  }

  /// 月读书目里的「书名 → 完整相对路径」。
  ///
  /// 同名的书在月读那边是不同文件，这里保留第一个；写回时按书名匹配不上
  /// 就跳过，不猜。
  Future<Map<String, String>> _catalogPaths() async {
    try {
      final entries = MoonplusBooksSync.decodeBytes(
          await client.read(MoonplusPaths.catalog));
      final result = <String, String>{};
      for (final entry in entries) {
        final name = MoonplusPaths.sidecarKey(entry.filename);
        if (name.isEmpty || MoonplusPaths.isIgnoredSidecar(name)) continue;
        if (!MoonplusPaths.isSafeRelativePath(entry.filename)) continue;
        result.putIfAbsent(name, () => entry.filename);
      }
      return result;
    } on Object {
      // 读不到书目时不做过滤，交给逐本写入判断。
      return <String, String>{};
    }
  }

  /// 把本机的行并进这本书的远端统计文件；有变化才写回。
  Future<bool> _mergeBook(
      String filename, List<MoonplusStatRow> local, String device) async {
    final path = MoonplusPaths.statsDeviceBook(device, filename);
    final remote = await _readRows(path);
    // 只做去重追加，不做折算：折算是有损的，折完再写回只会重复累计。
    final merged = MoonplusStats.mergeForWrite(remote, local);
    if (!merged.changed) return false;
    final body = jsonEncode(merged.rows.map((row) => row.toJson()).toList());
    await client.write(path, Uint8List.fromList(utf8.encode(body)));
    await _commitIndex(filename, MoonplusPaths.digest(body), device);
    return true;
  }

  /// 读远端这本书的统计行；文件不存在时按空处理。
  Future<List<MoonplusStatRow>> _readRows(String path) async {
    try {
      return MoonplusStats.decodeBytes(await client.read(path));
    } on MoonplusWebdavException catch (error) {
      if (error.isNotFound) return const [];
      rethrow;
    }
  }

  /// 更新设备分区总表。
  ///
  /// 总表结构与月读一致：`{version: 1, device_id, books: {文件名: {updated_at,
  /// device_id, hash}}}`。`hash` 是书文件正文的 md5，月读拿它当版本号判断
  /// 要不要重拉；`device_id` 必须与目录名对得上，否则月读报「统计文件损坏」。
  Future<void> _commitIndex(String filename, String hash, String device) async {
    final path = MoonplusPaths.statsDeviceIndex(device);
    var books = <String, Object?>{};
    try {
      final decoded =
          jsonDecode(utf8.decode(await client.read(path), allowMalformed: true));
      if (decoded is Map && decoded['books'] is Map) {
        final map = decoded['books'] as Map;
        books = {
          for (final entry in map.entries)
            '${entry.key}': entry.value is Map
                ? Map<String, Object?>.from(entry.value as Map)
                : <String, Object?>{},
        };
      }
    } on MoonplusWebdavException catch (error) {
      // 远端还没有总表是正常情况：第一次写回时自己建。
      if (!error.isNotFound) rethrow;
    } on Object {
      // 总表坏了就当空的重建，避免一本书写不回去把整批卡住。
    }

    books[filename] = {
      'updated_at': DateTime.now().millisecondsSinceEpoch ~/ 1000,
      'device_id': device,
      'hash': hash,
    };
    final body = jsonEncode({
      'version': 1,
      'device_id': device,
      'books': books,
    });
    await client.write(path, Uint8List.fromList(utf8.encode(body)));
  }
}
