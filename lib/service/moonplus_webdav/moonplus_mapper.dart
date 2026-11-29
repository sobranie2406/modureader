import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'package:modu_reader/service/sync/row_sync_record.dart';
import 'package:modu_reader/utils/reading_progress.dart';

import 'moonplus_identity.dart';
import 'moonplus_progress.dart';
import 'moonplus_snapshot.dart';

/// 月读快照 → Modu 同步记录。
///
/// 只生成 [RowSyncRecord]，写入仍交给现有的 `RowSyncStore.merge`，
/// 不新增一套数据库写入或冲突合并逻辑。书籍身份沿用 Modu 的 `md5:` 约定，
/// 因此同一本书在两处都能对上，不会重复入库。
class MoonplusMapResult {
 const MoonplusMapResult({
    required this.records,
    required this.missingBooks,
    required this.skippedStats,
  });

  final List<RowSyncRecord> records;
  final List<String> missingBooks;
  final int skippedStats;
}

class MoonplusRecordMapper {
 MoonplusRecordMapper({
    required this.hashFor,
    required this.filePathFor,
    this.locatorFor,
  });

  /// 返回书内容的完整 MD5（小写）；拿不到书文件就返回 null，这本书跳过。
  final Future<String?> Function(String relativePath) hashFor;

  /// 已导入到 Modu 资源目录的相对路径，必须以 `file/` 开头。
  final String Function(String relativePath) filePathFor;

  /// 把月读的「章号 + 章内字符偏移」转成默读 CFI；失败时返回 null，
  /// 只保留百分比，绝不写入无法解析的定位串。
  final Future<String?> Function(String relativePath, MoonplusProgress progress)?
      locatorFor;

  static String _hash(Object value) =>
      sha256.convert(utf8.encode(jsonEncode(value))).toString();

  static String _timeText(int ms) =>
      DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true).toIso8601String();

  /// Modu 的 revision 是「这次操作」的指纹，不是一个固定来源名。
  /// 固定成 'moonplus' 会让相同 clock 的记录在冲突比较时失去区分度。
  static String _revision(int clock, Map<String, Object?> data) => sha256
      .convert(utf8.encode('$clock:${jsonEncode(data)}'))
      .toString()
      .substring(0, 16);

  Future<MoonplusMapResult> map(MoonplusSnapshot snapshot) async {
    final records = <RowSyncRecord>[];
    final missing = <String>[];
    final bookKeys = <String, String>{};
    final clocks = <String, int>{};

    void add(String kind, String id, int clock, Map<String, Object?> data) {
      final tick = clock < 0 ? 0 : clock;
      records.add(RowSyncRecord(
          kind, id, tick, _revision(tick, data), false, data));
      final previous = clocks['$kind/$id'];
      if (previous == null || clock > previous) clocks['$kind/$id'] = clock;
    }

    for (final book in snapshot.books) {
      final hash = await hashFor(book.filename);
      if (hash == null || hash.isEmpty) {
        missing.add(book.filename);
        continue;
      }
      final key = 'md5:${hash.toLowerCase()}';
      bookKeys[book.filename] = key;
      final path = filePathFor(book.filename);
      final clock = book.addTimeMs;
      add('book', key, clock, {
        'title': book.title,
        'author': book.author,
        'description': book.description,
        'rating': 0,
        'file_path': path,
        'cover_path': '',
        'file_md5': hash.toLowerCase(),
        'group_id': 'root',
        'create_time': clock > 0 ? _timeText(clock) : null,
        'update_time': clock > 0 ? _timeText(clock) : null,
      });
      final progress = snapshot.progressFor(book);
      String? cfi;
      if (progress != null && locatorFor != null) {
        cfi = await locatorFor!(book.filename, progress);
      }
      add('position', key, progress?.updatedAtMs ?? clock, {
        'last_read_position': cfi ?? '',
        'reading_percentage':
            normalizeReadingProgress(progress?.fraction ?? 0),
      });
      add('life', key, clock, {'is_deleted': 0});
    }

    final totals = <String, _TimeBucket>{};
    var skippedStats = 0;
    for (final row in snapshot.stats) {
      final key = bookKeys[row.filename];
      if (key == null) {
        skippedStats++;
        continue;
      }
      final date = row.dateKey;
      // 用专属前缀标记「这是从月读导入的时长」：
      //
      // - 写回月读时按这个前缀排除，避免 Kindle 把同一段时长算两遍；
      // - 不与迁移期的 `moonplus:` 基线撞同一个 sync_id，导入时长不会被
      //   「旧基线取最大值」的规则吞掉。
      final id = '${MoonplusIdentity.importedTimePrefix}${_hash([key, date])}';
      final bucket = totals.putIfAbsent(
          id, () => _TimeBucket(bookKey: key, date: date));
      bucket.duration += row.duration;
      if (row.startTime > bucket.clock) bucket.clock = row.startTime;
    }
    for (final entry in totals.entries) {
      final bucket = entry.value;
      add('time', entry.key, bucket.clock * 1000, {
        'book_id': bucket.bookKey,
        'date': bucket.date,
        'reading_time': bucket.duration,
        'round': 1,
      });
    }

    return MoonplusMapResult(
      records: records,
      missingBooks: missing,
      skippedStats: skippedStats,
    );
  }
}

class _TimeBucket {
 _TimeBucket({required this.bookKey, required this.date});

  final String bookKey;
  final String date;
  int duration = 0;
  int clock = 0;
}
