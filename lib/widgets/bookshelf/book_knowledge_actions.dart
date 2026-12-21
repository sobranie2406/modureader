import 'package:modu_reader/providers/sync.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/utils/app_motion.dart';
import 'dart:io';
import 'package:modu_reader/service/book_player/book_player_server.dart';
import 'package:modu_reader/service/sync/book_cloud_deletions.dart';
import 'package:modu_reader/service/book_local_sources.dart';
import 'package:modu_reader/l10n/modu_strings.dart';

import 'package:modu_reader/dao/book.dart';
import 'package:modu_reader/models/book.dart';
import 'package:modu_reader/providers/book_list.dart';
import 'package:modu_reader/service/knowledge/book_knowledge_index_queue.dart';
import 'package:modu_reader/service/knowledge/book_knowledge_index_service.dart';
import 'package:modu_reader/service/knowledge/local_book_requirement.dart';
import 'package:modu_reader/service/knowledge/embedding_provider.dart';
import 'package:modu_reader/utils/log/common.dart';
import 'package:modu_reader/utils/toast/common.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

Future<void> queueBookForVectorization(
  Book book, {
  BookKnowledgeIndexQueue? queue,
  void Function(String)? showMessage,
}) async {
  final notify = showMessage ?? (message) => AnxToast.show(message);
  try {
    await requireLocalBookForIndexing(book);
    await EmbeddingProviderFactory.validateForBook(book);
  } on LocalBookRequiredException {
    notify('《${book.title}》${LocalBookRequiredException.message}');
    return;
  } on StateError catch (error) {
    notify(error.message);
    return;
  } on FormatException {
    notify('向量模型配置无效，请前往「设置 → 离线本地模型设置 → 向量模型」检查模型');
    return;
  }
  final added = (queue ?? bookKnowledgeIndexQueue).enqueue(book);
  notify(
    added ? '《${book.title}》已加入向量化队列' : '《${book.title}》已在向量化队列中',
  );
}

Future<void> queueBooksForVectorization(
  Iterable<Book> books, {
  BookKnowledgeIndexQueue? queue,
  void Function(String)? showMessage,
}) async {
  final notify = showMessage ?? (message) => AnxToast.show(message);
  // Count each book once, even when a selection contains duplicate records.
  final list = {for (final book in books) book.id: book}.values.toList();
  if (list.isEmpty) return;
  try {
    EmbeddingProviderFactory.requireEnabled();
  } on StateError catch (error) {
    notify(error.message);
    return;
  }
  final localBooks = <Book>[];
  var missing = 0;
  var unavailable = 0;
  final modelErrors = <String>{};
  for (final book in list) {
    try {
      await requireLocalBookForIndexing(book);
      await EmbeddingProviderFactory.validateForBook(book);
      localBooks.add(book);
    } on LocalBookRequiredException {
      // Continue with local books; missing files must not become failed jobs.
      missing++;
    } on StateError catch (error) {
      unavailable++;
      modelErrors.add(error.message);
    } on FormatException {
      unavailable++;
      modelErrors.add('向量模型配置无效，请前往「设置 → 离线本地模型设置 → 向量模型」检查模型');
    }
  }
  // Batch validation can take time; do not enqueue if switched off meanwhile.
  try {
    EmbeddingProviderFactory.requireEnabled();
  } on StateError catch (error) {
    notify(error.message);
    return;
  }
  final added = (queue ?? bookKnowledgeIndexQueue).enqueueAll(localBooks);
  if (missing > 0 || unavailable > 0) {
    final queued = added > 0
        ? '已将 $added 本书加入向量化队列。'
        : localBooks.isNotEmpty
            ? '本地书籍已在队列中或队列暂不可用。'
            : '';
    notify([
      queued,
      if (missing > 0) '已跳过 $missing 本尚未下载或本地文件不可用的书籍，请先下载后再向量化。',
      if (unavailable > 0)
        '已跳过 $unavailable 本向量模型不可用的书籍。${modelErrors.join('；')}',
    ].where((text) => text.isNotEmpty).join());
    return;
  }
  if (added == 0) {
    notify('所选书籍已在向量化队列中');
  } else {
    notify('已将 $added 本书加入向量化队列');
  }
}

Future<bool> confirmAndDeleteBooksFromBookshelf(
  BuildContext context,
  WidgetRef ref,
  Iterable<Book> books,
) async {
  final list = books.toList(growable: false);
  if (list.isEmpty) return false;

  final sync = ref.read(syncProvider.notifier);
  final shelf = ref.read(bookListProvider.notifier);
  final target = Prefs().syncsBookFiles ? sync.cloudDeletionTarget : null;
  final cloudWarning = ModuStrings.text(context, '已从本机删除，请核对云端副本，删除请求未能确认。',
      'Removed locally. Could not confirm cloud deletion. Please check your cloud copies.');
  var deleteCloud = false;
  final confirmed = await showDialog<bool>(
        animationStyle: AppMotion.style,
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(list.length == 1
              ? ModuStrings.text(dialogContext, '删除书籍', 'Delete book')
              : ModuStrings.format(
                  dialogContext, '删除 {count} 本书', 'Delete {count} books',
                  values: {'count': list.length})),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(
              list.any((book) => book.isLinked)
                  ? ModuStrings.text(
                      dialogContext,
                      '确定删除所选书籍吗？将删除书架记录、封面、本地索引及默读内的副本。原位添加的外部原书会保留。',
                      'Delete the selected books, covers, local indexes and copies stored in Modu? External originals added in place are kept.')
                  : (list.length == 1
                      ? ModuStrings.format(
                          dialogContext,
                          '确定删除《{title}》吗？书籍文件及本地向量索引也会被删除。',
                          'Delete “{title}”? The book file and local vector index will also be deleted.',
                          values: {
                              'title': list.first.title
                            })
                      : ModuStrings.format(
                          dialogContext,
                          '确定删除所选 {count} 本书吗？书籍文件及本地向量索引也会被删除。',
                          'Delete the {count} selected books? Their files and local vector indexes will also be deleted.',
                          values: {'count': list.length})),
            ),
            if (target != null)
              StatefulBuilder(
                  builder: (context, setState) => CheckboxListTile(
                        value: deleteCloud,
                        onChanged: (value) =>
                            setState(() => deleteCloud = value ?? false),
                        title: Text(ModuStrings.text(
                            context, '同时删除云端副本', 'Also delete cloud copies')),
                        subtitle: Text(ModuStrings.text(
                            context,
                            '外部原书保留；离线时在下次同步处理。',
                            'External originals are kept. Offline deletions run on the next sync.')),
                      )),
          ]),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(ModuStrings.text(dialogContext, '取消', 'Cancel')),
            ),
            TextButton(
              style: TextButton.styleFrom(foregroundColor: Colors.red),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(ModuStrings.text(dialogContext, '删除', 'Delete')),
            ),
          ],
        ),
      ) ??
      false;
  if (!confirmed) return false;

  final deleted = <Book>[];
  await BookCloudDeletions.local().cancel(list);
  for (final book in list) {
    await bookKnowledgeIndexQueue.cancelAndRemove(book.id);
    deleted.add(await bookDao.deleteFromShelf(book));
    // Revoke the old WebView URL before releasing the linked source.
    Server().forgetBookFile(File(book.fileFullPath));
    // Delete only owned storage, never the security-scoped original.
    if (!book.isLinked) await _deleteIfPresent(File(book.fileFullPath));
    await BookSources.forget(book.md5, book.filePath);
    await _deleteIfPresent(File(book.coverFullPath));
    await BookKnowledgeIndexService().deleteIndex(book);
  }
  var message = list.length == 1 ? '书籍已删除' : '已删除 ${list.length} 本书';
  if (deleteCloud) {
    try {
      await sync.queueCloudBookDeletion(deleted, target);
    } on Object catch (error) {
      AnxLog.warning('Cannot confirm cloud deletion: ${error.runtimeType}');
      message = cloudWarning;
    }
  }
  await shelf.refresh();
  AnxToast.show(message);
  return true;
}

Future<void> _deleteIfPresent(File file) async {
  try {
    if (await file.exists()) await file.delete();
  } on Object catch (error, stackTrace) {
    AnxLog.severe('Failed to delete ${file.path}: $error\n$stackTrace');
  }
}
