import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

/// KOReader 的「文档指纹」：只读取 12 段 1KB 采样，不依赖整书内容。
///
/// 与 KOReader `util.partialMD5` 完全一致：
/// `for i in -1..10: seek(1024 << (2*i)); read(1024)`，读不到即停止。
/// 只有两端文件字节完全相同时才会得到同一个指纹，这正是默认的
/// 「Binary」匹配方式所需要的。
class PartialMd5 {
  static final Map<String, String> _cache = {};

  static Future<String?> ofFile(String path) async {
    final file = File(path);
    if (!await file.exists()) return null;
    final stat = await file.stat();
    final key = '$path|${stat.size}|${stat.modified.millisecondsSinceEpoch}';
    final cached = _cache[key];
    if (cached != null) return cached;

    RandomAccessFile? raf;
    try {
      raf = await file.open();
      final length = await raf.length();
      final sink = _DigestSink();
      final hasher = md5.startChunkedConversion(sink);
      for (var i = -1; i <= 10; i++) {
        final shift = 2 * i;
        final offset = shift >= 0 ? (1024 << shift) : (1024 >> -shift);
        if (offset >= length) break;
        await raf.setPosition(offset);
        final chunk = await raf.read(1024);
        if (chunk.isEmpty) break;
        hasher.add(chunk);
      }
      hasher.close();
      final digest = sink.value?.toString();
      if (digest != null) _cache[key] = digest;
      return digest;
    } catch (_) {
      return null;
    } finally {
      await raf?.close();
    }
  }

  /// 文件名指纹：KOReader 使用「Filename」匹配方式时的 document 键。
  static String ofFileName(String fileName) {
    final base = fileName.split(RegExp(r'[/\\]')).last;
    return md5.convert(utf8.encode(base)).toString();
  }
}

class _DigestSink implements Sink<Digest> {
  Digest? value;

  @override
  void add(Digest data) => value = data;

  @override
  void close() {}
}
