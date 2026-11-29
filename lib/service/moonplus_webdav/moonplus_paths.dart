import 'dart:convert';

import 'package:crypto/crypto.dart';

/// 月读（KOReader 插件）「静读天下」WebDAV 布局。
///
/// 与 Modu 自己的 `SyncPaths`（`modu/...`）完全分开：这里只描述 Kindle 上
/// 官方月读写入坚果云的边车路径，不改动 Modu 的同步根目录。
abstract final class MoonplusPaths {
  static const moonDir = '.Moon+';
  static const catalog = '$moonDir/books.sync';
  static const cacheDir = '$moonDir/Cache';
  static const coverDir = '$moonDir/Cover';
  static const notesDir = '$moonDir/Notes';
  static const statsDir = '$moonDir/Stats';

  /// 旧版月读共用一个统计分区；新版每台设备一个分区。
  static const legacyStatsIndex = '$statsDir/index.json';
  static const legacyStatsFile = '$statsDir/stats.json';
  static const legacyStatsBooks = '$statsDir/books';

  /// 月读 v0.8.1 起，设备分区里的按书统计放在 `books/` 子目录下：
  /// `.Moon+/Stats/devices/<md5(device_id)>/index.json`
  /// `.Moon+/Stats/devices/<md5(device_id)>/books/<md5(filename)>.json`
  static const deviceStatsBooks = 'books';

  /// 书的稳定标识前缀：`webdav://<相对路径>`。
  static const stableIdPrefix = 'webdav://';

  static String digest(String value) =>
      md5.convert(utf8.encode(value)).toString();

  /// 月读边车只用文件 basename 寻址，不保留分类目录。
  static String sidecarKey(String relativePath) =>
      relativePath.split('/').last;

  static String progressFile(String relativePath) =>
      '$cacheDir/${sidecarKey(relativePath)}.po';

  static String notesFile(String relativePath) =>
      '$notesDir/${sidecarKey(relativePath)}.json';

  static String coverFile(String relativePath) =>
      '$coverDir/${sidecarKey(relativePath)}_2.png';

  static String statsDeviceDir(String deviceId) =>
      '$statsDir/devices/${digest(deviceId)}';

  static String statsDeviceIndex(String deviceId) =>
      '${statsDeviceDir(deviceId)}/index.json';

  /// 设备分区里的按书统计文件；月读 v0.8.1 起多一层 `books/`。
  static String statsDeviceBook(String deviceId, String filename) =>
      '${statsDeviceDir(deviceId)}/$deviceStatsBooks/${digest(filename)}.json';

  static String statsLegacyBook(String filename) =>
      '$legacyStatsBooks/${digest(filename)}.json';

  static String relativeFromStableId(String stableId) => stableId.startsWith(
          stableIdPrefix)
      ? stableId.substring(stableIdPrefix.length)
      : '';

  static String stableId(String relativePath) =>
      '$stableIdPrefix$relativePath';

  /// 月读 WebDAV 连通性测试会留下 `__probe.po`，书目版本标记也不是书。
  /// 这些文件不能被当成一本书导入。
  static bool isIgnoredSidecar(String filename) {
    final name = sidecarKey(filename).toLowerCase();
    return name.startsWith('__probe') ||
        name.startsWith('books_sync_version') ||
        name == 'thumbs.db' ||
        name == '.ds_store';
  }

  /// 与月读 `safeRel` 一致：拒绝绝对路径、反斜杠、空段和 `.`/`..`。
  static bool isSafeRelativePath(String value) {
    if (value.isEmpty ||
        value.startsWith('/') ||
        value.endsWith('/') ||
        value.contains('\\') ||
        value.contains('//') ||
        value.contains('\u0000')) {
      return false;
    }
    return value.split('/').every((part) => part.isNotEmpty &&
        part != '.' &&
        part != '..' &&
        !part.endsWith(' ') &&
        !part.endsWith('.'));
  }
}
