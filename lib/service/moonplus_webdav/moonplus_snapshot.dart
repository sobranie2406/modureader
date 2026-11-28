import 'dart:io';

import 'moonplus_books_sync.dart';
import 'moonplus_notes.dart';
import 'moonplus_paths.dart';
import 'moonplus_progress.dart';
import 'moonplus_stats.dart';

/// 一次从坚果云取回的月读数据快照。
///
/// 目录布局与 Kindle 上 `.Moon+/` 一致；解析只读取本地文件，不接触 Modu 数据库。
/// 真实同步文件可放到 `test/fixtures/moonplus_webdav/<名称>/` 做兼容回归。
class MoonplusSnapshot {
 const MoonplusSnapshot({
    this.books = const [],
    this.progress = const {},
    this.stats = const [],
    this.notes = const {},
    this.warnings = const [],
  });

  final List<MoonplusBookEntry> books;
  /// key 是月读边车 basename（不含 `.po`），例如 `书.epub`。
  final Map<String, MoonplusProgress> progress;
  final List<MoonplusStatRow> stats;
  /// key 是笔记边车 basename（不含 `.json`）。
  final Map<String, List<MoonplusNoteBundle>> notes;
  final List<String> warnings;

  MoonplusProgress? progressFor(MoonplusBookEntry book) =>
      progress[MoonplusPaths.sidecarKey(book.filename)];

  List<MoonplusStatRow> statsFor(MoonplusBookEntry book) => stats
      .where((row) =>
          MoonplusPaths.sidecarKey(row.filename) ==
          MoonplusPaths.sidecarKey(book.filename))
      .toList();

  static Future<MoonplusSnapshot> fromDirectory(Directory root) async {
    if (!await root.exists()) {
      throw FormatException('月读快照目录不存在：${root.path}');
    }
    final warnings = <String>[];
    final catalog = File('${root.path}${Platform.pathSeparator}'
        '${MoonplusPaths.catalog.replaceAll('/', Platform.pathSeparator)}');
    var books = <MoonplusBookEntry>[];
    if (await catalog.exists()) {
      try {
        books = MoonplusBooksSync.decodeBytes(await catalog.readAsBytes());
      } on Object catch (error) {
        warnings.add('书目解析失败：${root.path}：${error.toString()}');
      }
    }

    final progress = <String, MoonplusProgress>{};
    final notes = <String, List<MoonplusNoteBundle>>{};
    final stats = <MoonplusStatRow>[];
    await for (final entity in root.list(recursive: true, followLinks: false)) {
      if (entity is! File) continue;
      final relative = _relative(root, entity);
      final name = entity.uri.pathSegments.last;
      try {
        if (relative.startsWith('${MoonplusPaths.cacheDir}/') &&
            name.endsWith('.po')) {
          final parsed = MoonplusProgressCodec.tryDecode(
              await entity.readAsString());
          if (parsed == null) {
            warnings.add('进度格式无法识别：$relative');
          } else {
            progress[name.substring(0, name.length - 3)] = parsed;
          }
        } else if (relative.startsWith('${MoonplusPaths.notesDir}/') &&
            name.endsWith('.json')) {
          notes[name.substring(0, name.length - 5)] =
              MoonplusNoteBundle.decodeBytes(await entity.readAsBytes());
        } else if (relative.startsWith('${MoonplusPaths.statsDir}/') &&
            name.endsWith('.json') &&
            name != 'index.json') {
          stats.addAll(MoonplusStats.decodeBytes(await entity.readAsBytes()));
        }
      } on Object catch (error) {
        warnings.add('解析失败：$relative：${error.toString()}');
      }
    }

    // 只有进度边车、没有书目时也能导入（例如刚配好 WebDAV 的设备）。
    final seen = books.map((b) => MoonplusPaths.sidecarKey(b.filename)).toSet();
    for (final key in progress.keys) {
      if (seen.contains(key) || !MoonplusPaths.isSafeRelativePath(key)) {
        continue;
      }
      books.add(MoonplusBookEntry(filename: key));
    }
    return MoonplusSnapshot(
      books: books,
      progress: progress,
      stats: MoonplusStats.merge(stats),
      notes: notes,
      warnings: warnings,
    );
  }

  static String _relative(Directory root, File file) => file.path
      .replaceAll('\\', '/')
      .substring(root.path.replaceAll('\\', '/').length)
      .replaceFirst(RegExp(r'^/'), '');
}
