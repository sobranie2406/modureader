import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import 'moonplus_paths.dart';

/// `.Moon+/books.sync` 中的一本书。月读与静读天下 / 月读服务共用这份契约。
class MoonplusBookEntry {
 const MoonplusBookEntry({
    required this.filename,
    this.title = '',
    this.author = '',
    this.description = '',
    this.favorite = '',
    this.category = '',
    this.series = '',
    this.seriesNumber = 0,
    this.addTimeMs = 0,
    this.deviceId = '',
    this.syncVersion = 0,
    this.syncDevice = '',
    this.raw = const <String, Object?>{},
  });

  final String filename;
  final String title;
  final String author;
  final String description;
  final String favorite;
  final String category;
  final String series;
  final int seriesNumber;
  final int addTimeMs;
  final String deviceId;
  final int syncVersion;
  final String syncDevice;
  final Map<String, Object?> raw;

  String get stableId => MoonplusPaths.stableId(filename);

  static String _text(Object? value) =>
      value is String ? value.trim() : '';

  static int _int(Object? value) =>
      value is num ? value.toInt() : int.tryParse(value?.toString() ?? '') ?? 0;

  factory MoonplusBookEntry.fromJson(Map<String, Object?> json) {
    final filename = _text(json['filename']);
    if (!MoonplusPaths.isSafeRelativePath(filename)) {
      throw const FormatException('月读书目包含不安全的书籍路径');
    }
    final category = _text(json['category']);
    // 系列写在 category 首部：`<系列>\n#编号#\n`。
    final match = RegExp(r'^<(.*?)>\s*\n\s*#(\d+)#\s*\n').firstMatch(category);
    final series = _text(json['series']);
    final seriesNumber = _int(json['seriesNum']);
    return MoonplusBookEntry(
      filename: filename,
      title: _text(json['bookName']),
      author: _text(json['author']),
      description: _text(json['description']),
      favorite: _text(json['favorite']),
      category: match == null ? category : category.substring(match.end),
      series: series.isNotEmpty ? series : (match?.group(1) ?? ''),
      seriesNumber: seriesNumber != 0
          ? seriesNumber
          : (match == null ? 0 : _int(match.group(2))),
      addTimeMs: _int(json['addTime']),
      deviceId: _text(json['deviceId']),
      syncVersion: _int(json['syncVersion']),
      syncDevice: _text(json['syncDevice']),
      raw: json,
    );
  }

  Map<String, Object?> get baseEntry => raw;
}

abstract final class MoonplusBooksSync {
  /// 月读写明文 JSON；静读天下写 zlib 压缩 JSON。两种都要能读。
  static List<MoonplusBookEntry> decodeBytes(Uint8List bytes) {
    if (bytes.isEmpty) return const [];
    final decoded = _decodeJson(bytes);
    if (decoded is! List) {
      throw const FormatException('月读书目不是数组');
    }
    final result = <MoonplusBookEntry>[];
    for (final item in decoded) {
      if (item is! Map) continue;
      result.add(MoonplusBookEntry.fromJson(Map<String, Object?>.from(item)));
    }
    return result;
  }

  static List<MoonplusBookEntry> decodeText(String text) =>
      decodeBytes(utf8.encode(text));

  static Object? _decodeJson(Uint8List bytes) {
    try {
      return jsonDecode(utf8.decode(bytes, allowMalformed: true));
    } on FormatException {
      // 明文解析失败再按 zlib 解压；解压尺寸未知，由 archive 逐步扩容。
      try {
        final inflated = ZLibDecoder().decodeBytes(bytes);
        return jsonDecode(utf8.decode(inflated, allowMalformed: true));
      } on Object {
        throw const FormatException('月读书目既不是 JSON 也不是 zlib 压缩 JSON');
      }
    }
  }
}
