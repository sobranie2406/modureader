import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'package:modu_reader/service/remote_library/webdav_library.dart';

import 'moonplus_paths.dart';
import 'moonplus_webdav_client.dart';

/// `.Moon+` 相对配置根目录的位置。
class MoonplusLayout {
  const MoonplusLayout({
    required this.prefix,
    required this.found,
    required this.lines,
  });

  /// `.Moon+` 所在目录；`''` 表示就在 WebDAV 根目录下。
  final String prefix;

  final bool found;

  /// 给用户看的探测过程：找到了什么、根目录里有什么。
  final List<String> lines;

  /// `.Moon+` 的完整相对路径，用于提示与日志。
  String get moonDirectory =>
      prefix.isEmpty ? MoonplusPaths.moonDir : '$prefix/${MoonplusPaths.moonDir}';

  String get summary => found
      ? (prefix.isEmpty ? '已定位到根目录下的 .Moon+' : '已定位到 $prefix/.Moon+')
      : '没有找到 .Moon+';
}

/// 在 WebDAV 上找 `.Moon+`。
///
/// 月读允许把同步目录设成子文件夹（`webdavPath()`），而 Modu 的「远程书库」根
/// 通常填服务器根地址；两边不是同一个目录时，所有边车都会 404。与其让用户自己
/// 猜，这里先直接探一次 `.Moon+/books.sync`，再按广度优先往下找 3 层，找到就把
/// 前缀记下来，下次直接用。
class MoonplusLayoutProbe {
  static const maxListings = 24;
  static const maxDepth = 3;

  static Future<MoonplusLayout> detect(MoonplusWebdavClient client) async {
    final lines = <String>[];

    // 先直接探根目录：有的服务器 Depth:1 清单会漏掉点开头的条目，
    // 直接 HEAD 边车文件不受这个影响，也覆盖了「`.Moon+` 就在根上」的常见情况。
    if (await client.exists(MoonplusPaths.catalog, fromRoot: true)) {
      lines.add(prefixLine(''));
      return MoonplusLayout(prefix: '', found: true, lines: lines);
    }

    final visited = <String>{};
    final queue = <(String, int)>[('', 0)];
    var listings = 0;
    List<String> rootNames = const [];
    var legadoHint = '';

    while (queue.isNotEmpty) {
      final (path, depth) = queue.removeAt(0);
      if (!visited.add(path)) continue;
      if (listings >= maxListings) {
        lines.add('子目录太多，只查了前 $maxListings 个；建议直接把「远程书库」地址'
            '填到月读同步的那个文件夹。');
        break;
      }
      listings++;
      final List<LibraryEntry> entries;
      try {
        entries = await client.list(path, fromRoot: true);
      } on MoonplusWebdavException catch (error) {
        if (path.isEmpty) rethrow; // 根目录都读不到就不用往下找了。
        lines.add('跳过 $path：${error.status ?? '连接失败'}');
        continue;
      }
      final directories = entries.where((entry) => entry.isDirectory).toList();
      if (directories.any((entry) => _isMoonDir(entry.name))) {
        final layout = MoonplusLayout(prefix: path, found: true, lines: lines);
        lines.add(prefixLine(path));
        if (!await client.exists('${layout.moonDirectory}/books.sync',
            fromRoot: true)) {
          lines.add('.Moon+ 里还没有 books.sync：月读还没同步过书目，'
              '先让 Kindle 上的月读跑一次同步。');
        }
        return layout;
      }
      if (depth == 0) {
        rootNames = directories.map((entry) => entry.name).toList();
      }
      if (legadoHint.isEmpty &&
          directories.any((entry) => entry.name == 'bookProgress')) {
        legadoHint = path.isEmpty ? '根目录' : path;
      }
      if (depth + 1 > maxDepth) continue;
      for (final directory in directories) {
        // `.Moon+` 自己不会被继续展开；其他隐藏目录也不看。
        if (directory.name.startsWith('.')) continue;
        queue.add((
          path.isEmpty ? directory.name : '$path/${directory.name}',
          depth + 1,
        ));
      }
    }

    lines.add('在这个 WebDAV 目录下没有找到 .Moon+。');
    if (rootNames.isNotEmpty) {
      lines.add('根目录下只有：${rootNames.take(10).join('、')}');
    }
    if (legadoHint.isNotEmpty) {
      lines.add('$legadoHint 下有 bookProgress：月读的同步风格是「Legado」，'
          '本模块只认「.Moon+」（静读天下 / 月读）风格，'
          '请在月读的 WebDAV 设置里把同步风格改回默认值。');
    }
    lines.add('请确认两点：① Kindle 月读「同步到 WebDAV」里填的地址与路径；'
        '② 默读「书库 → 远程书库」里填的地址是不是同一个文件夹。');
    return MoonplusLayout(prefix: '', found: false, lines: lines);
  }

  /// 先试上次定位到的前缀（一次 HEAD），失效了再重新探测。
  static Future<MoonplusLayout> resolve(
      MoonplusWebdavClient client, LibraryConnection connection) async {
    final cached = await MoonplusLayoutStore.load(connection);
    if (cached != null) {
      client.prefix = cached;
      if (await client.exists(MoonplusPaths.catalog)) {
        return MoonplusLayout(
          prefix: cached,
          found: true,
          lines: [
            cached.isEmpty ? '沿用上次定位：根目录下的 .Moon+' : '沿用上次定位：$cached/.Moon+',
          ],
        );
      }
    }
    final layout = await detect(client);
    client.prefix = layout.prefix;
    if (layout.found) await MoonplusLayoutStore.save(connection, layout.prefix);
    return layout;
  }

  static bool _isMoonDir(String name) =>
      name.toLowerCase() == MoonplusPaths.moonDir.toLowerCase();

  static String prefixLine(String path) =>
      path.isEmpty ? '在 WebDAV 根目录找到 .Moon+' : '在 $path 找到 .Moon+';
}

/// 记住上次定位到的 `.Moon+` 前缀；换了服务器地址就作废。
abstract final class MoonplusLayoutStore {
  static const key = 'moonplusWebdavPrefix';

  static Future<String?> load(LibraryConnection connection) async {
    final raw = (await SharedPreferences.getInstance()).getString(key);
    if (raw == null || raw.isEmpty) return null;
    try {
      final map = jsonDecode(raw) as Map;
      if (map['url'] != connection.url.trim()) return null;
      final prefix = map['prefix'] as String? ?? '';
      if (prefix.isEmpty) return '';
      return MoonplusPaths.isSafeRelativePath(prefix) ? prefix : null;
    } on Object {
      return null;
    }
  }

  static Future<void> save(LibraryConnection connection, String prefix) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      key,
      jsonEncode({'url': connection.url.trim(), 'prefix': prefix}),
    );
  }
}
