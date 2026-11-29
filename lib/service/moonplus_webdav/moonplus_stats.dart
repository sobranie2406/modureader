import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'moonplus_paths.dart';

/// 月读写入 `.Moon+/Stats/...` 的一条阅读统计。
///
/// Wire 字段与月读服务 `/index/stats/import` 的 `stats[]` 一致：
/// `filename`、`device_id`、`page`、`start_time`（秒）、`duration`（秒）、
/// `total_pages`。
///
/// 月读把 30 天前的逐页行折成带 `event_count`、`last_time` 的小时汇总行，
/// 所以从云端读回来的行可能带这两个字段；默读写回去的永远是逐页行。
class MoonplusStatRow {
 const MoonplusStatRow({
    required this.filename,
    required this.deviceId,
    required this.page,
    required this.startTime,
    required this.duration,
    required this.totalPages,
    this.eventCount,
    this.lastTime = 0,
  });

  final String filename;
  final String deviceId;
  final int page;
  final int startTime;
  final int duration;
  final int totalPages;
  final int? eventCount;
  final int lastTime;

  bool get isRollup => eventCount != null;

  String get stableId => MoonplusPaths.stableId(filename);

  String get dateKey => DateTime.fromMillisecondsSinceEpoch(startTime * 1000)
      .toLocal()
      .toIso8601String()
      .substring(0, 10);

  String get dedupeKey => [
        deviceId,
        filename,
        startTime.toString(),
        if (isRollup) 'r',
      ].join('\u001f');

  Map<String, Object?> toJson() => {
        'filename': filename,
        'device_id': deviceId,
        'page': page,
        'start_time': startTime,
        'duration': duration,
        'total_pages': totalPages,
        if (eventCount != null) 'event_count': eventCount,
        if (eventCount != null) 'last_time': lastTime,
      };
}

abstract final class MoonplusStats {
  static int _int(Object? value) =>
      value is num ? value.toInt() : int.tryParse(value?.toString() ?? '') ?? 0;

  static String _text(Object? value) => value is String ? value.trim() : '';

  static List<MoonplusStatRow> decodeBytes(Uint8List bytes) {
    if (bytes.isEmpty) return const [];
    final decoded = jsonDecode(utf8.decode(bytes, allowMalformed: true));
    if (decoded is! List) {
      throw const FormatException('月读统计文件不是数组');
    }
    final rows = <MoonplusStatRow>[];
    for (final item in decoded) {
      if (item is! Map) continue;
      final filename = _text(item['filename']);
      final start = _int(item['start_time']);
      final duration = _int(item['duration']);
      if (!MoonplusPaths.isSafeRelativePath(filename) ||
          start <= 0 ||
          duration < 0) {
        continue;
      }
      final eventCount =
          item['event_count'] == null ? null : _int(item['event_count']);
      rows.add(MoonplusStatRow(
        filename: filename,
        deviceId: _text(item['device_id']),
        page: _int(item['page']),
        startTime: start,
        duration: duration,
        totalPages: _int(item['total_pages']),
        eventCount: eventCount == null || eventCount < 1 ? null : eventCount,
        lastTime: _int(item['last_time']),
      ));
    }
    return rows;
  }

  /// 同一设备同一本书同一开始时间只算一条；汇总行另算。
  /// 跨设备重复同步时按这个键去重，避免重复累计阅读时长。
  static List<MoonplusStatRow> merge(Iterable<MoonplusStatRow> rows) {
    final result = <String, MoonplusStatRow>{};
    for (final row in rows) {
      final previous = result[row.dedupeKey];
      if (previous == null) {
        result[row.dedupeKey] = row;
        continue;
      }
      // 汇总行的 event_count 表示被折进去的事件数，不能当成一次阅读。
      if (row.isRollup && previous.isRollup) {
        result[row.dedupeKey] = MoonplusStatRow(
          filename: previous.filename,
          deviceId: previous.deviceId,
          page: row.page > previous.page ? row.page : previous.page,
          startTime: previous.startTime,
          duration: previous.duration + row.duration,
          totalPages:
              row.totalPages > previous.totalPages ? row.totalPages : previous.totalPages,
          eventCount: (previous.eventCount ?? 0) + (row.eventCount ?? 0),
          lastTime: row.lastTime > previous.lastTime ? row.lastTime : previous.lastTime,
        );
      }
    }
    final values = result.values.toList()
      ..sort((a, b) => a.startTime.compareTo(b.startTime));
    return values;
  }

  /// 把本机行按去重键合并：同一键的时长相加。
  ///
  /// `start_time` 由稳定标识派生，一天只有 86400 个秒位，同一本书同一天
  /// 的会话多了就可能撞上。撞键若直接当两行写出去，月读拉取时会当成两次
  /// 不同的阅读，Kindle 上时长翻倍；这里先合成一行、时长相加，云端与
  /// Kindle 看到的都是正确总时长。
  ///
  /// 合并只按「同一设备 + 同一文件 + 同一开始时间」进行，与月读的
  /// statKey 完全一致，所以不会把两次阅读误并成一次。
  static List<MoonplusStatRow> foldByKey(Iterable<MoonplusStatRow> rows) {
    final index = <String, int>{};
    final folded = <MoonplusStatRow>[];
    for (final row in rows) {
      final position = index[row.dedupeKey];
      if (position == null) {
        index[row.dedupeKey] = folded.length;
        folded.add(row);
        continue;
      }
      final previous = folded[position];
      folded[position] = MoonplusStatRow(
        filename: previous.filename,
        deviceId: previous.deviceId,
        page: row.page > previous.page ? row.page : previous.page,
        startTime: previous.startTime,
        duration: previous.duration + row.duration,
        totalPages:
            row.totalPages > previous.totalPages ? row.totalPages : previous.totalPages,
        eventCount: previous.eventCount,
        lastTime: previous.lastTime,
      );
    }
    return folded;
  }

  /// 写回前的合并：读远端已有行 → 按去重键追加本机行。
  ///
  /// 语义照月读 v0.8.1 的 `mergeBook`：去重键是
  /// `device_id\31filename\31start_time`，汇总行再加 `\31r`；同一行
  /// 重推按这个键跳过，不会重复计时。
  ///
  /// 与月读有一处刻意的差别：**同一个键取时长较大的那个**，而不是跳过。
  /// 默读本地一行的时长可能因为两端同步而变大（Modu 的同步对 `moonplus:`
  /// 基线取最大值、不做累加），云端若留着旧值就永远追不上。取大值既不
  /// 产生新行（不会重复计时），又能把增长推进上去。
  ///
  /// **这里不做折算**：月读推给云端的永远是本地 `reading_stats` 里
  /// 未同步的原始逐页行，折算只发生在它读远端时。折算是有损的——一旦把
  /// 逐页行折成小时汇总，就分不清它对应哪几次阅读，再写回时只能当新行
  /// 追加，时长会被重复累加。所以默读这边也只写逐页行：行的 `start_time`
  /// 用 [startTimeFor] 从本地稳定标识派生，同一会话重复写回时键不变，
  /// 自动跳过。
  static MoonplusStatsMerge mergeForWrite(
    Iterable<MoonplusStatRow> remote,
    Iterable<MoonplusStatRow> local,
  ) {
    final merged = <MoonplusStatRow>[];
    final index = <String, int>{};
    for (final row in remote) {
      index[row.dedupeKey] = merged.length;
      merged.add(row);
    }
    var changed = false;
    for (final row in local) {
      final position = index[row.dedupeKey];
      if (position == null) {
        index[row.dedupeKey] = merged.length;
        merged.add(row);
        changed = true;
        continue;
      }
      final previous = merged[position];
      if (row.duration <= previous.duration) continue;
      merged[position] = MoonplusStatRow(
        filename: previous.filename,
        deviceId: previous.deviceId,
        page: row.page > previous.page ? row.page : previous.page,
        startTime: previous.startTime,
        duration: row.duration,
        totalPages:
            row.totalPages > previous.totalPages ? row.totalPages : previous.totalPages,
        eventCount: previous.eventCount,
        lastTime: previous.lastTime,
      );
      changed = true;
    }
    return MoonplusStatsMerge(
      rows: merged,
      // 没有变化就是没有变化，不该发请求。
      changed: changed,
    );
  }

  /// 把早于 [before] 的逐页行按「设备+文件+小时」折成汇总行。
  ///
  /// 完全照月读 v0.8.1 的 `compactStats`：
  /// - 逐页行（无 `event_count`）晚于 [before] 的原样保留，早于的折进
  ///   「设备+文件+所在小时」的汇总组。
  /// - 汇总行（有 `event_count`）直接进自己的组，分组键用它自己的
  ///   `start_time`。
  ///
  /// 分组键**不带**汇总标记（与去重键不同），所以同一设备同一文件同一
  /// 小时的逐页行与汇总行会并成一条，不会重复计时。
  ///
  /// 默读写回**不调用**它：折算是有损的，折完的汇总行没法再写回去。
  /// 这里保留一份实现，作为月读语义的对照与测试基准。
  static List<MoonplusStatRow> compact(
      Iterable<MoonplusStatRow> rows, int before) {
    final out = <MoonplusStatRow>[];
    final groups = <String, int>{};
    for (final row in rows) {
      final raw = !row.isRollup;
      // 近期逐页行不折算，原样保留。
      if (raw && row.startTime >= before) {
        out.add(row);
        continue;
      }
      // 逐页行按所在小时归组，汇总行按自己的开始时间归组。
      final start = raw ? _hourOf(row.startTime) : row.startTime;
      final key = [
        row.deviceId,
        row.filename,
        start.toString(),
      ].join('\u001f');
      final index = groups[key];
      if (index == null) {
        final created = MoonplusStatRow(
          filename: row.filename,
          deviceId: row.deviceId,
          page: row.page,
          startTime: start,
          duration: row.duration,
          totalPages: row.totalPages,
          eventCount: row.eventCount ?? 1,
          lastTime:
              row.lastTime > row.startTime ? row.lastTime : row.startTime,
        );
        groups[key] = out.length;
        out.add(created);
        continue;
      }
      // 折进已有的小时汇总：时长与事件数累加，页码与末次时间取最大。
      final group = out[index];
      out[index] = MoonplusStatRow(
        filename: group.filename,
        deviceId: group.deviceId,
        page: row.page > group.page ? row.page : group.page,
        startTime: group.startTime,
        duration: group.duration + row.duration,
        totalPages:
            row.totalPages > group.totalPages ? row.totalPages : group.totalPages,
        eventCount: (group.eventCount ?? 0) + (row.eventCount ?? 1),
        lastTime:
            row.lastTime > group.lastTime ? row.lastTime : group.lastTime,
      );
    }
    return out;
  }

  /// 所在本地整点的秒级时间戳，和月读的 `hourOf` 一致。
  static int _hourOf(int timestamp) {
    final local = DateTime.fromMillisecondsSinceEpoch(timestamp * 1000);
    return DateTime(local.year, local.month, local.day, local.hour)
        .millisecondsSinceEpoch ~/
        1000;
  }

  /// 某一天本地零点的秒级时间戳。
  ///
  /// `tb_reading_time.date` 只到日键（`YYYY-MM-DD`），没有更细的时刻，
  /// 所以写回月读时必须自己给每行安排一个「当天内的秒」。
  static int dayStartSeconds(String date) {
    if (date.length < 10) return 0;
    final parsed = DateTime.tryParse(date.substring(0, 10));
    if (parsed == null) return 0;
    return DateTime(parsed.year, parsed.month, parsed.day)
        .millisecondsSinceEpoch ~/
        1000;
  }

  /// 由本地行的稳定标识派生写回用的 `start_time`（秒）。
  ///
  /// 三个要求同时满足：
  ///
  /// - **同一行重复写回得到同一个值** → 月读的 statKey
  ///   （`device_id\31filename\31start_time`）不变，同一会话不会被重复计时。
  ///   所以不能用 `modu_sync_records.clock`：它会被 `tb_reading_time` 的
  ///   UPDATE 触发器刷新（轮次变化就会改），键会漂移。
  /// - **同一天里的不同会话得到不同的值** → 不会两行撞键丢时长。
  ///   稳定标识本身互不相同，取哈希后落在同一天的 86400 个秒位里。
  /// - **落在本地当天内** → 月读按「本地日期 × 小时」统计时归属正确。
  ///
  /// 稳定标识优先用 `modu_sync_records.sync_id`：同一段阅读在多台默读
  /// 设备上是同一个 sync_id，派生出的 `start_time` 也一样，Kindle 侧的
  /// 唯一索引（stable_id + start_time + duration）才能把重复的那份挡掉。
  static int startTimeFor({required String date, required String stableId}) {
    final dayStart = dayStartSeconds(date);
    if (dayStart <= 0) return 0;
    final digest = md5.convert(utf8.encode(stableId)).bytes;
    final raw = (digest[0] << 24) |
        (digest[1] << 16) |
        (digest[2] << 8) |
        digest[3];
    return dayStart + (raw % 86400);
  }
}

/// 写回前的合并结果。
class MoonplusStatsMerge {
  const MoonplusStatsMerge({required this.rows, required this.changed});

  /// 合并、去重之后的行。
  final List<MoonplusStatRow> rows;

  /// 相对远端现状是否有变化；没变化就不该发请求。
  final bool changed;
}
