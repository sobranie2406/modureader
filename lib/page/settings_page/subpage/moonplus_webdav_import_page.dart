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
import 'package:modu_reader/service/moonplus_webdav/moonplus_epub_locator.dart';
import 'package:modu_reader/service/moonplus_webdav/moonplus_exporter.dart';
import 'package:modu_reader/service/moonplus_webdav/moonplus_importer.dart';
import 'package:modu_reader/service/moonplus_webdav/moonplus_webdav_client.dart';
import 'package:modu_reader/service/remote_library/webdav_library.dart';
import 'package:modu_reader/utils/get_path/get_base_path.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 从 Kindle 月读写到坚果云的 `.Moon+/` 数据导入 Modu。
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
 MoonplusImportResult? _result;
 MoonplusExportResult? _exportResult;

 bool get _zh => Localizations.localeOf(context).languageCode == 'zh';

 String _t(String zh, String en) => _zh ? zh : en;

 Future<void> _import() async {
   if (_busy || _result != null) return;
   if (ref.read(syncProvider).isSyncing) {
     setState(() => _error = _t('请等待当前同步完成后再导入。',
         'Wait for the current sync to finish before importing.'));
     return;
   }
   final connection = await LibraryConnectionStore.load();
   if (connection == null) {
     setState(() => _error = _t(
         '请先在「书库 → 远程书库」配置 WebDAV 连接，再执行月读导入。',
         'Configure a WebDAV connection in Library → Remote library first.'));
     return;
   }
   setState(() {
     _busy = true;
     _error = null;
     _status = _t('正在读取坚果云上的月读数据，请勿关闭应用…',
         'Reading Moon+ data from WebDAV. Keep the app open…');
   });
   final client = MoonplusWebdavClient(connection);
   try {
     final result = await MoonplusImporter(
             await DBHelper().database, await getAnxDocumentDir())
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
   } catch (error) {
     if (mounted && _result == null) {
       setState(() => _error = _t('导入失败：$error', 'Import failed: $error'));
     }
   } finally {
     client.close();
     if (mounted) setState(() => _busy = false);
   }
 }

  Future<void> _export() async {
    if (_busy) return;
    final connection = await LibraryConnectionStore.load();
    if (connection == null) {
      setState(() => _error = _t(
          '请先在「书库 → 远程书库」配置 WebDAV 连接，再写回月读进度。',
          'Configure a WebDAV connection in Library → Remote library first.'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _status = _t('正在把默读进度写回坚果云…',
          'Writing Modu progress back to WebDAV…');
    });
    final client = MoonplusWebdavClient(connection);
    try {
      final root = await getAnxDocumentDir();
      final result = await MoonplusExporter(
        await DBHelper().database,
        client,
        (filePath) async {
          final file = File('${root.path}/$filePath');
          if (!await file.exists() || !filePath.toLowerCase().endsWith('.epub')) {
            return null;
          }
          return MoonplusEpubLocator.parse(await file.readAsBytes());
        },
      ).exportAll();
      if (mounted) {
        setState(() {
          _exportResult = result;
          _status = null;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = _t('写回失败：$error', 'Export failed: $error'));
    } finally {
      client.close();
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
   final result = _result;
   return Scaffold(
     appBar: AppBar(
       title: Text(ModuStrings.text(context, '从月读 WebDAV 导入',
           'Import from Moon+ WebDAV')),
     ),
     body: ListView(
       padding: const EdgeInsets.all(20),
       children: [
         Text(ModuStrings.text(
             context,
             'Kindle 上的月读继续同步到坚果云；默读读取同一 WebDAV 目录下的 .Moon+/ 书目、进度和统计。',
             'Moon+ on Kindle keeps syncing to WebDAV. Modu reads .Moon+/ books, progress and statistics from the same directory.')),
         const SizedBox(height: 12),
         Text(ModuStrings.text(
             context,
             '当前只导入百分比与阅读时长；章节定位待用真实 EPUB 验证后启用。重复导入不会覆盖默读已有的较新记录。',
             'This release imports percentages and reading time only. Chapter positioning needs verification with a real EPUB. Repeated imports will not overwrite newer Modu records.')),
         const SizedBox(height: 20),
         FilledButton.icon(
           onPressed: _busy || result != null ? null : _import,
           icon: const Icon(Icons.cloud_download_outlined),
           label: Text(ModuStrings.text(
               context, '从坚果云导入', 'Import from WebDAV')),
         ),
         const SizedBox(height: 12),
         OutlinedButton.icon(
           onPressed: _busy ? null : _export,
           icon: const Icon(Icons.cloud_upload_outlined),
           label: Text(ModuStrings.text(
               context, '把默读进度写回月读', 'Write Modu progress back to Moon+')),
         ),
         if (_exportResult != null) ...[
           const SizedBox(height: 16),
           Text(ModuStrings.format(
               context, '已写回 {count} 本；跳过 {skip} 本（云端更新或无法转换）。',
               'Wrote {count} books; skipped {skip} (newer cloud data or conversion failed).',
               values: {
                 'count': _exportResult!.written,
                 'skip': _exportResult!.skipped.length
               })),
         ],
         if (_status != null) ...[
           const SizedBox(height: 16),
           Text(_status!),
         ],
         if (_error != null) ...[
           const SizedBox(height: 16),
           Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
         ],
         if (result != null) ...[
           const SizedBox(height: 16),
           Text(ModuStrings.format(
               context, '新增 {count} 本书、{time} 条阅读统计。',
               'Imported {count} books and {time} time records.',
               values: {
                 'count': result.addedBooks,
                 'time': result.addedTimeRecords
               })),
           if (result.missingBooks.isNotEmpty)
             Text(ModuStrings.format(context, '跳过 {count} 本未取到的书。',
                 'Skipped {count} books that could not be downloaded.',
                 values: {'count': result.missingBooks.length})),
           if (result.warnings.isNotEmpty)
             Text(result.warnings.join('\n')),
         ],
       ],
     ),
   );
 }
}
