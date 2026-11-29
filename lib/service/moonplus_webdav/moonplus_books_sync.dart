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
      decodeBytes(Uint8List.fromList(utf8.encode(text)));

  /// 服务端可能给明文、zlib、gzip，或带 BOM 的 JSON；逐个试。
  ///
  /// 都不行时把长度和开头字节写进异常，这样真机样本对不上时一眼能看出是
  /// HTML 错误页、UTF-16，还是别的压缩格式，而不用猜。
  static Object? _decodeJson(Uint8List bytes) {
    final candidates = <String, List<int>>{'原文': bytes};

    if (bytes.length >= 2 && bytes[0] == 0x1f && bytes[1] == 0x8b) {
      try {
        candidates['gzip'] = GZipDecoder().decodeBytes(bytes);
      } on Object {
        // 不是 gzip，继续试别的。
      }
    }
    if (bytes.length > 2 && (bytes[0] & 0x0f) == 8) {
      try {
        candidates['zlib'] = ZLibDecoder().decodeBytes(bytes);
      } on Object {
        // 不是 zlib，继续试别的。
      }
    }

    final errors = <String>[];
    for (final entry in candidates.entries) {
      final text = _utf8Text(Uint8List.fromList(entry.value));
      try {
        return jsonDecode(text);
      } on Object catch (error) {
        errors.add('${entry.key}:${error.runtimeType}');
      }
    }
    throw FormatException(
        '月读书目无法识别（${bytes.length} 字节，开头 ${_hex(bytes)}；${errors.join(' ')}）');
  }

  /// 去掉 UTF-8 BOM 与首尾空白；没有可打印内容时保留原文让错误更明显。
  static String _utf8Text(Uint8List bytes) {
    var start = 0;
    if (bytes.length >= 3 &&
        bytes[0] == 0xef &&
        bytes[1] == 0xbb &&
        bytes[2] == 0xbf) {
      start = 3;
    }
    final body = start == 0 ? bytes : Uint8List.sublistView(bytes, start);
    return utf8
        .decode(body, allowMalformed: true)
        .replaceFirst(RegExp(r'^\uFEFF'), '')
        .trim();
  }

  static String _hex(Uint8List bytes) => bytes
      .take(12)
      .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
      .join(' ');
}
