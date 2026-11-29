import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'package:modu_reader/service/remote_library/webdav_library.dart';

/// 一本书的月读边车状态。
class MoonplusLedgerBook {
  const MoonplusLedgerBook({
    this.md5 = '',
    this.path = '',
    this.po = '',
    this.sig = '',
    this.mtime,
  });

  /// 小写 MD5，即 Modu 的书籍身份 `md5:<hash>`。
  final String md5;

  /// 本地资源相对路径，以 `file/` 开头。
  final String path;

  /// 上次读到的 `.po` 原文；只用于判断云端是否变了，不参与定位。
  final String po;

  /// 上次写出去的位置签名（CFI + 百分比），用来跳过没变的书。
  final String sig;

  /// 云端 `.po` 的 getlastmodified（毫秒）；用于跳过没改过的文件。
  final int? mtime;

  Map<String, Object?> toJson() =>
      {'m': md5, 'p': path, 'o': po, 's': sig, 't': mtime};

  static MoonplusLedgerBook fromJson(Object? value) {
    if (value is! Map) return const MoonplusLedgerBook();
    final mtime = value['t'];
    return MoonplusLedgerBook(
      md5: _text(value['m']),
      path: _text(value['p']),
      po: _text(value['o']),
      sig: _text(value['s']),
      mtime: mtime is num ? mtime.toInt() : null,
    );
  }

  // 台账是本机缓存，字段被写坏时按缺省处理，不能让整次同步失败。
  static String _text(Object? value) => value is String ? value : '';
}

/// 本地记下「书名 → 书籍身份 / 上次见到的进度」。
///
/// 两件事都靠它做：写回时跳过位置没变的书（连 EPUB 都不用打开，也不发请求），
/// 拉取时按文件名找到本地书籍身份，从而不必为了算 MD5 把书重新下一遍。
class MoonplusLedger {
  MoonplusLedger({required this.url, Map<String, MoonplusLedgerBook>? books})
      : books = books ?? <String, MoonplusLedgerBook>{};

  static const key = 'moonplusLedger';

  final String url;
  final Map<String, MoonplusLedgerBook> books;

  static Future<MoonplusLedger> load(LibraryConnection connection) async {
    final url = connection.url.trim();
    final raw = (await SharedPreferences.getInstance()).getString(key);
    if (raw == null || raw.isEmpty) return MoonplusLedger(url: url);
    try {
      final map = jsonDecode(raw) as Map;
      // 换服务器就当没有记录，避免把另一台服务器的书对上号。
      if (map['url'] != url) return MoonplusLedger(url: url);
      final stored = map['books'];
      if (stored is! Map) return MoonplusLedger(url: url);
      return MoonplusLedger(url: url, books: {
        for (final entry in stored.entries)
          '${entry.key}': MoonplusLedgerBook.fromJson(entry.value),
      });
    } on Object {
      return MoonplusLedger(url: url);
    }
  }

  MoonplusLedgerBook? operator [](String filename) => books[filename];

  void record(String filename,
      {String? md5, String? path, String? po, String? sig, int? mtime}) {
    final previous = books[filename] ?? const MoonplusLedgerBook();
    books[filename] = MoonplusLedgerBook(
      md5: md5 ?? previous.md5,
      path: path ?? previous.path,
      po: po ?? previous.po,
      sig: sig ?? previous.sig,
      // 云端时间未知时保留旧值：下次拉取多读一次文件就能自己校准。
      mtime: mtime == null || mtime == 0 ? previous.mtime : mtime,
    );
  }

  Future<void> save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      key,
      jsonEncode({
        'url': url,
        'books': {
          for (final entry in books.entries) entry.key: entry.value.toJson(),
        },
      }),
    );
  }

  Future<void> clear() async {
    books.clear();
    await (await SharedPreferences.getInstance()).remove(key);
  }
}
