import 'package:sqflite/sqflite.dart';

import 'package:modu_reader/service/sync/row_sync_record.dart';

import 'moonplus_identity.dart';

/// 月读导入的阅读时长在本地库里的对账。
///
/// 月读导入的时长用 `moonplus:` 前缀标记（见 [MoonplusIdentity]），这些行
/// 完全由导入流程拥有：默读自己产生的时长用的是别的 sync_id，写回月读时
/// 也按这个前缀排除。
///
/// ## 为什么需要对账
///
/// 通用同步入口 `RowSyncStore.merge(importOnlyMissingRecords: true)` 的语义
/// 是「本地已有记录优先」：同一个 sync_id 已经存在于本地时，远端的新值进
/// 不来。这对「把别的设备当编辑者」的用法是对的，但对月读导入不对——
///
/// Kindle 上又读了一段，同一本书同一天的合计变大，重新导入时应该更新
/// 默读这边的数，而不是一直停在第一次导入的值。
///
/// 所以在合并之前，把**已经导入的行**的数值先对齐到本次导入的合计：
///
/// - 行还是同一行（sync_id 不变），别的 Modu 设备也能拿到更新后的值；
/// - 数值变大时按「取大值」处理，绝不把时长做小、也绝不累加成两倍；
/// - 合并仍然走原来的入口，导入行的归属与写回排除规则都不受影响。
abstract final class MoonplusStatsImport {
  /// 把本地已导入的时长行对齐到本次导入的合计。
  ///
  /// 返回被更新的行数。
  static Future<int> reconcileImportedTime(
      Database db, Iterable<RowSyncRecord> records) async {
    final targets = records
        .where((record) =>
            record.kind == 'time' && !record.deleted &&
            MoonplusIdentity.isImportedTime(record.id))
        .toList();
    if (targets.isEmpty) return 0;

    var updated = 0;
    for (final record in targets) {
      final wanted = record.data['reading_time'];
      if (wanted is! num) continue;
      final seconds = wanted.toInt();
      if (seconds < 0) continue;

      final meta = await db.query('modu_sync_records',
          columns: ['local_id'],
          where: 'kind = ? AND sync_id = ?',
          whereArgs: ['time', record.id]);
      if (meta.isEmpty) continue;
      final localId = meta.single['local_id'];
      if (localId is! int) continue;

      final rows = await db.query('tb_reading_time',
          columns: ['reading_time', 'round'],
          where: 'id = ?',
          whereArgs: [localId]);
      if (rows.length != 1) continue;
      final current = (rows.single['reading_time'] as num?)?.toInt() ?? 0;
      final round = (rows.single['round'] as num?)?.toInt() ?? 1;
      // 只增不减：导入的合计变大才更新，变小说明云端这次读到的不全，
      // 保留本地较大的值更安全。
      if (seconds <= current) continue;

      final wantedRound = record.data['round'];
      await db.update(
        'tb_reading_time',
        {
          'reading_time': seconds,
          'round': wantedRound is num && wantedRound.toInt() >= 1
              ? wantedRound.toInt()
              : round,
        },
        where: 'id = ?',
        whereArgs: [localId],
      );
      updated++;
    }
    return updated;
  }
}
