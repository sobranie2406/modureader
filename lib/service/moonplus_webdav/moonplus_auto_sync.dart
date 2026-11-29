import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:modu_reader/dao/database.dart';
import 'package:modu_reader/service/remote_library/webdav_library.dart';
import 'package:modu_reader/utils/get_path/get_base_path.dart';

import 'moonplus_epub_locator.dart';
import 'moonplus_exporter.dart';
import 'moonplus_layout.dart';
import 'moonplus_ledger.dart';
import 'moonplus_puller.dart';
import 'moonplus_stats_writer.dart';
import 'moonplus_webdav_client.dart';

class MoonplusAutoSyncReport {
  const MoonplusAutoSyncReport({
    required this.pulled,
    required this.pushed,
    required this.lines,
  });

  /// 从云端接过来的位置条数。
  final int pulled;

  /// 写回云端的位置条数。
  final int pushed;

  final List<String> lines;

  bool get isEmpty => pulled == 0 && pushed == 0;
}

/// 回到前台时顺手做一次双向同步。
///
/// 默认关闭：这里只用「文件名 → 书籍身份」的记录和云端 `.po`，不下载书、不碰
/// 书库与统计，所以代价只有一次列目录加几条 `.po`；但要不要让它自己动，仍然
/// 交给用户在设置里决定。
abstract final class MoonplusAutoSync {
  static const enabledKey = 'moonplusAutoSync';

  /// 两次自动同步的最小间隔；坚果云对请求频率有限制。
  static const minimumInterval = Duration(minutes: 3);

  static bool _running = false;
  static DateTime? _lastRun;

  static Future<bool> isEnabled() async =>
      (await SharedPreferences.getInstance()).getBool(enabledKey) ?? false;

  static Future<void> setEnabled(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(enabledKey, value);
    if (!value) _lastRun = null;
  }

  /// 到点就跑一次；调用方不需要处理异常，失败只记日志。
  static Future<MoonplusAutoSyncReport?> runIfDue() async {
    if (_running) return null;
    final now = DateTime.now();
    final last = _lastRun;
    if (last != null && now.difference(last) < minimumInterval) return null;
    if (!await isEnabled()) return null;
    final connection = await LibraryConnectionStore.load();
    if (connection == null) return null;

    _running = true;
    _lastRun = now;
    final client = MoonplusWebdavClient(connection);
    final locators = <String, MoonplusEpubLocator?>{};
    try {
      final layout = await MoonplusLayoutProbe.resolve(client, connection);
      if (!layout.found) return null;
      final ledger = await MoonplusLedger.load(connection);
      final db = await DBHelper().database;
      final root = await getAnxDocumentDir();

      Future<MoonplusEpubLocator?> locator(String path) async {
        if (locators.containsKey(path)) return locators[path];
        final file = File('${root.path}/$path');
        MoonplusEpubLocator? parsed;
        if (path.toLowerCase().endsWith('.epub') && await file.exists()) {
          parsed = MoonplusEpubLocator.parse(await file.readAsBytes());
        }
        return locators[path] = parsed;
      }

      final pull = await MoonplusPuller(
        db: db,
        client: client,
        ledger: ledger,
        locatorFor: locator,
      ).pull();
      final export = await MoonplusExporter(db, client, locator, ledger: ledger)
          .exportAll();
      // 阅读时长也写回月读，让 Kindle 上也能看到默读这边的时间。
      final stats = await MoonplusStatsWriter(db, client).writeAll();
      await ledger.save();
      return MoonplusAutoSyncReport(
        pulled: pull.updated,
        pushed: export.written,
        lines: [
          ...pull.lines,
          if (export.failed.isNotEmpty) ...export.failed.take(3),
          if (stats.failed.isNotEmpty) ...stats.failed.take(3),
        ],
      );
    } on Object catch (error) {
      // 自动同步不能打断用户：没有网络、凭据失效都只写日志。
      debugPrint('Moonplus auto sync skipped: ${error.runtimeType} $error');
      return null;
    } finally {
      client.close();
      _running = false;
    }
  }
}
