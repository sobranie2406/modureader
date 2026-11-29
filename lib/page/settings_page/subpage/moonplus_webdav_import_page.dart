import 'dart:io';

import 'package:modu_reader/dao/database.dart';
import 'package:modu_reader/l10n/modu_strings.dart';
import 'package:modu_reader/providers/book_list.dart';
import 'package:modu_reader/providers/book_notes.dart';
import 'package:modu_reader/providers/bookmark.dart';
import 'package:modu_reader/providers/sync.dart';
import 'package:modu_reader/providers/sync_database_revision.dart';
import 'package:modu_reader/providers/tb_groups.dart';
import 'package:modu_reader/providers/tags.dart';
import 'package:modu_reader/service/moonplus_webdav/moonplus_auto_sync.dart';
import 'package:modu_reader/service/moonplus_webdav/moonplus_epub_locator.dart';
import 'package:modu_reader/service/moonplus_webdav/moonplus_exporter.dart';
import 'package:modu_reader/service/moonplus_webdav/moonplus_importer.dart';
import 'package:modu_reader/service/moonplus_webdav/moonplus_layout.dart';
import 'package:modu_reader/service/moonplus_webdav/moonplus_ledger.dart';
import 'package:modu_reader/service/moonplus_webdav/moonplus_stats_writer.dart';
import 'package:modu_reader/service/moonplus_webdav/moonplus_webdav_client.dart';
import 'package:modu_reader/service/remote_library/webdav_library.dart';
import 'package:modu_reader/utils/get_path/get_base_path.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 从 Kindle 月读写到坚果云的 `.Moon+/` 数据导入 Modu，并把 Modu 的位置写回。
///
/// WebDAV 连接直接复用「远程书库」里已配置的地址与凭据，不再增加一套账号设置。
class MoonplusWebdavImportPage extends ConsumerStatefulWidget {
  const MoonplusWebdavImportPage({super.key});

  @override
  ConsumerState<MoonplusWebdavImportPage> createState() =>
      _MoonplusWebdavImportPageState();
}

class _MoonplusWebdavImportPageState
    extends ConsumerState<MoonplusWebdavImportPage> {
  bool _busy = false;
  String? _status;
  String? _error;
  MoonplusLayout? _layout;
  MoonplusImportResult? _result;
  MoonplusExportResult? _exportResult;
  MoonplusStatsWriteResult? _statsResult;
  bool? _autoSync;

  @override
  void initState() {
    super.initState();
    MoonplusAutoSync.isEnabled().then((value) {
      if (mounted) setState(() => _autoSync = value);
    });
  }

  bool get _zh => Localizations.localeOf(context).languageCode == 'zh';

  String _t(String zh, String en) => _zh ? zh : en;

  /// 只在出错时显示前几帧，便于定位「type 'Null' is not a subtype...」来自哪里。
  String _stackHint(StackTrace stack) => stack
      .toString()
      .split('\n')
      .where((line) => line.trim().isNotEmpty)
      .take(4)
      .map((line) => line.trim())
      .join('\n');

  void _clearReports() {
    _result = null;
    _exportResult = null;
    _statsResult = null;
    _layout = null;
  }

  /// 定位 `.Moon+`：先试上次记住的前缀，失效才重新扫描。
  Future<(MoonplusWebdavClient, LibraryConnection)?> _connect() async {
    final connection = await LibraryConnectionStore.load();
    if (connection == null) {
      setState(() => _error = _t(
          '请先在「书库 → 远程书库」配置 WebDAV 连接，再执行月读同步。',
          'Configure a WebDAV connection in Library → Remote library first.'));
      return null;
    }
    final client = MoonplusWebdavClient(connection);
    try {
      final layout = await MoonplusLayoutProbe.resolve(client, connection);
      if (!mounted) {
        client.close();
        return null;
      }
      setState(() {
        _layout = layout;
        _error = layout.found ? null : layout.lines.join('\n');
      });
      if (!layout.found) {
        client.close();
        return null;
      }
      return (client, connection);
    } catch (error, stack) {
      client.close();
      if (mounted) {
        setState(() => _error = _t('连接坚果云失败：$error\n${_stackHint(stack)}',
            'WebDAV failed: $error\n${_stackHint(stack)}'));
      }
      return null;
    }
  }

  Future<void> _detect() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _status = _t('正在检查 WebDAV 目录…', 'Checking WebDAV layout…');
      _error = null;
      _clearReports();
    });
    final handle = await _connect();
    handle?.$1.close();
    if (mounted) {
      setState(() => _status = null);
    }
  }

  Future<void> _import() async {
    if (_busy || _result != null) return;
    if (ref.read(syncProvider).isSyncing) {
      setState(() => _error = _t('请等待当前同步完成后再导入。',
          'Wait for the current sync to finish before importing.'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _clearReports();
      _status = _t('正在读取坚果云上的月读数据，请勿关闭应用…',
          'Reading Moon+ data from WebDAV. Keep the app open…');
    });
    final handle = await _connect();
    if (handle == null) {
      if (mounted) setState(() => _busy = false);
      return;
    }
    final client = handle.$1;
    try {
      final ledger = await MoonplusLedger.load(handle.$2);
      final result = await MoonplusImporter(
              await DBHelper().database, await getAnxDocumentDir(),
              ledger: ledger)
          .import(client);
      if (!mounted) return;
      setState(() {
        _result = result;
        _status = null;
      });
      ref.invalidate(bookListProvider);
      ref.invalidate(groupDaoProvider);
      ref.invalidate(bookNotesControllerProvider);
      ref.invalidate(bookmarkProvider);
      ref.invalidate(tagListProvider);
      ref.read(syncDatabaseRevisionProvider.notifier).state++;
    } catch (error, stack) {
      if (mounted) {
        setState(() => _error = _t('导入失败：$error\n${_stackHint(stack)}',
            'Import failed: $error\n${_stackHint(stack)}'));
      }
    } finally {
      client.close();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _export() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _clearReports();
      _status = _t('正在把默读进度写回坚果云…',
          'Writing Modu progress back to WebDAV…');
    });
    final handle = await _connect();
    if (handle == null) {
      if (mounted) setState(() => _busy = false);
      return;
    }
    final client = handle.$1;
    try {
      final ledger = await MoonplusLedger.load(handle.$2);
      final root = await getAnxDocumentDir();
      final db = await DBHelper().database;
      final result = await MoonplusExporter(
        db,
        client,
        (filePath) async {
          final file = File('${root.path}/$filePath');
          if (!await file.exists() ||
              !filePath.toLowerCase().endsWith('.epub')) {
            return null;
          }
          return MoonplusEpubLocator.parse(await file.readAsBytes());
        },
        ledger: ledger,
      ).exportAll();
      // 阅读时长也写回月读：月读会把它并进统计，Kindle 上能看到默读的时长。
      final stats = await MoonplusStatsWriter(db, client).writeAll();
      await ledger.save();
      if (mounted) {
        setState(() {
          _exportResult = result;
          _statsResult = stats;
          _status = null;
        });
      }
    } catch (error, stack) {
      if (mounted) {
        setState(() => _error =
            _t('写回失败：$error\n${_stackHint(stack)}', 'Export failed: $error\n${_stackHint(stack)}'));
      }
    } finally {
      client.close();
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final result = _result;
    final exported = _exportResult;
    final stats = _statsResult;
    final layout = _layout;
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(ModuStrings.text(
            context, '月读 WebDAV 同步', 'Moon+ WebDAV sync')),
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(ModuStrings.text(
              context,
              'Kindle 上的月读继续同步到坚果云；默读读同一目录下的 .Moon+/ 书目、进度和统计，也能把默读的阅读位置与阅读时长写回月读。',
              'Moon+ on Kindle keeps syncing to WebDAV. Modu reads .Moon+/ books, progress and statistics from the same folder and can write its own position and reading time back.')),
          const SizedBox(height: 12),
          Text(ModuStrings.text(
              context,
              '重复同步不会覆盖默读已有的较新记录；写回只在默读位置比云端更新时进行。',
              'Repeated syncs never overwrite newer Modu records; write-back only happens when Modu is newer.')),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: _busy || result != null ? null : _import,
            icon: const Icon(Icons.cloud_download_outlined),
            label: Text(
                ModuStrings.text(context, '从坚果云导入', 'Import from WebDAV')),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _busy ? null : _export,
            icon: const Icon(Icons.cloud_upload_outlined),
            label: Text(ModuStrings.text(
                context, '把默读进度写回月读', 'Write Modu progress back to Moon+')),
          ),
          const SizedBox(height: 12),
          TextButton.icon(
            onPressed: _busy ? null : _detect,
            icon: const Icon(Icons.travel_explore),
            label: Text(ModuStrings.text(
                context, '检查 WebDAV 目录', 'Check WebDAV layout')),
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _autoSync ?? false,
            onChanged: _autoSync == null
                ? null
                : (value) async {
                    await MoonplusAutoSync.setEnabled(value);
                    if (mounted) setState(() => _autoSync = value);
                  },
            title: Text(ModuStrings.text(
                context, '回到前台时自动同步位置', 'Sync positions when app resumes')),
            subtitle: Text(ModuStrings.text(
                context,
                '只交换阅读位置：不下载书、不动书目与统计，最短间隔 3 分钟。',
                'Positions only: no book downloads, no catalog or stats changes, at most every 3 minutes.')),
          ),
          if (layout != null) ...[
            const SizedBox(height: 8),
            Text(layout.summary,
                style: theme.textTheme.bodyMedium?.copyWith(
                    color: layout.found
                        ? theme.colorScheme.primary
                        : theme.colorScheme.error)),
            for (final line in layout.lines)
              Text(line, style: theme.textTheme.bodySmall),
          ],
          if (_status != null) ...[
            const SizedBox(height: 16),
            Text(_status!),
          ],
          if (_error != null) ...[
            const SizedBox(height: 16),
            Text(_error!,
                style: TextStyle(color: theme.colorScheme.error)),
          ],
          if (exported != null) ...[
            const SizedBox(height: 16),
            Text(ModuStrings.format(
                context,
                '已写回 {count} 本；跳过 {skip} 本（云端更新或读取失败），'
                    '{catalog} 本不在月读书目里。',
                'Wrote {count}; skipped {skip} (newer in cloud or unreadable); '
                    '{catalog} not in the Moon+ catalog.',
                values: {
                  'count': exported.written,
                  'skip': exported.skipped.length,
                  'catalog': exported.notInCatalog,
                })),
            for (final failure in exported.failed.take(5))
              Text(failure, style: theme.textTheme.bodySmall),
            if (exported.failed.length > 5)
              Text(ModuStrings.format(context, '另有 {count} 本写入失败。',
                  '{count} more failed to write.',
                  values: {'count': exported.failed.length - 5})),
          ],
          if (stats != null) ...[
            const SizedBox(height: 16),
            Text(ModuStrings.format(
                context,
                '已写回 {count} 本书的阅读时长，跳过 {skip} 本（云端已是最新）。',
                'Wrote reading time for {count} books; skipped {skip} (already up to date in the cloud).',
                values: {
                  'count': stats.written,
                  'skip': stats.skipped,
                })),
            for (final failure in stats.failed.take(5))
              Text(failure, style: theme.textTheme.bodySmall),
            if (stats.failed.length > 5)
              Text(ModuStrings.format(context, '另有 {count} 本统计写入失败。',
                  '{count} more failed to write.',
                  values: {'count': stats.failed.length - 5})),
          ],
          if (result != null) ...[
            const SizedBox(height: 16),
            Text(ModuStrings.format(
                context, '新增 {count} 本书、{time} 条阅读统计。',
                'Imported {count} books and {time} time records.',
                values: {
                  'count': result.addedBooks,
                  'time': result.addedTimeRecords,
                })),
            if (result.missingBooks.isNotEmpty)
              Text(ModuStrings.format(context, '跳过 {count} 本未取到的书。',
                  'Skipped {count} books that could not be downloaded.',
                  values: {'count': result.missingBooks.length})),
            if (result.warnings.isNotEmpty) Text(result.warnings.join('\n')),
          ],
        ],
      ),
    );
  }
}
