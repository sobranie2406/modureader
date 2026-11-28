import 'dart:convert';
import 'dart:typed_data';

import 'moonplus_paths.dart';

/// 月读写入 `.Moon+/Stats/...` 的一条阅读统计。
///
/// Wire 字段与月读服务 `/index/stats/import` 的 `stats[]` 一致：
/// `filename`、`device_id`、`page`、`start_time`（秒）、`duration`（秒）、
/// `total_pages`；30 天前的行会折成带 `event_count`、`last_time` 的小时汇总行。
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
}
