import 'package:modu_reader/service/read_only_book_file.dart';
import 'package:modu_reader/utils/get_path/get_temp_dir.dart';
import 'package:modu_reader/service/book_source_actions.dart';
import 'package:modu_reader/widgets/bookshelf/book_import_picker.dart';
import 'package:modu_reader/utils/app_motion.dart';
import 'package:modu_reader/l10n/modu_strings.dart';
import 'package:modu_reader/service/plugins/handlers/book_action_handler.dart';
import 'package:modu_reader/service/plugins/plugin_host.dart';
import 'package:modu_reader/service/private_library.dart';
import 'package:modu_reader/widgets/plugins/plugin_book_action.dart';
import 'dart:async';
import 'dart:io';
import 'package:modu_reader/service/book_local_sources.dart';
import 'dart:math';

import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/dao/book.dart';
import 'package:modu_reader/enums/hint_key.dart';
import 'package:modu_reader/enums/reading_status.dart';
import 'package:modu_reader/service/bookshelf/reading_status_actions.dart';
import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/models/book.dart';
import 'package:modu_reader/models/document_reading_mode.dart';
import 'package:modu_reader/service/book_player/document_reading_mode_store.dart';
import 'package:modu_reader/service/book_player/pdf_reading_state_store.dart';
import 'package:modu_reader/models/custom_css_profile.dart';
import 'package:modu_reader/page/book_detail.dart';
import 'package:modu_reader/providers/sync.dart';
import 'package:modu_reader/providers/book_list.dart';
import 'package:modu_reader/providers/bookshelf_pins.dart';
import 'package:modu_reader/enums/sync_direction.dart';
import 'package:modu_reader/providers/sync_status.dart';
import 'package:modu_reader/service/convert_to_epub/txt/convert_from_txt.dart';
import 'package:modu_reader/service/convert_to_epub/markdown/convert_from_markdown.dart';
import 'package:modu_reader/service/convert_to_epub/umd/convert_from_umd.dart';
import 'package:modu_reader/service/book_source_format.dart';
import 'package:modu_reader/service/book_formats.dart';
import 'package:modu_reader/service/md5_service.dart';
import 'package:modu_reader/service/knowledge/book_knowledge_index_queue.dart';
import 'package:modu_reader/service/knowledge/book_knowledge_index_service.dart';
import 'package:modu_reader/utils/get_path/get_base_path.dart';
import 'package:modu_reader/utils/share_file.dart';
import 'package:modu_reader/utils/toast/common.dart';
import 'package:modu_reader/widgets/bookshelf/book_cover.dart';
import 'package:modu_reader/widgets/bookshelf/book_knowledge_actions.dart';
import 'package:modu_reader/widgets/bookshelf/book_embedding_model_dialog.dart';
import 'package:modu_reader/service/knowledge/book_embedding_preferences.dart';
import 'package:modu_reader/widgets/icon_and_text.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:icons_plus/icons_plus.dart';
import 'package:path/path.dart' as p;

enum BookAction {
  details,
  scanned,
  pin,
  markStatus,
  vectorize,
  vectorModel,
  share,
  replace,
  release,
  relink,
  copyInternal,
  removeDevice,
  downloadInternal,
  delete
}

class BookBottomSheet extends ConsumerWidget {
  const BookBottomSheet({
    super.key,
    required this.book,
    this.menuOnly = false,
    this.menuKey,
    this.child,
  });

  final Book book;

  /// Both the cover button and the drag bottom bar use this same menu.
  final bool menuOnly;
  final GlobalKey<PopupMenuButtonState<BookAction>>? menuKey;
  final Widget? child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Future<void> handleDelete(BuildContext context) async {
      final deleted =
          await confirmAndDeleteBooksFromBookshelf(context, ref, [book]);
      if (deleted && !menuOnly && context.mounted) Navigator.pop(context);
    }

    void handleDetail(BuildContext context) {
      final navigator = Navigator.of(context);
      if (!menuOnly) navigator.pop();
      navigator.push(
        MaterialPageRoute(
          builder: (context) => BookDetail(book: book),
        ),
      );
    }

    void handleUpload(BuildContext context) {
      Future<void> core() async {
        await ref.read(syncProvider.notifier).releaseBook(book);
        ref.read(syncStatusProvider.notifier).refresh();
      }

      if (Prefs().shouldShowHint(HintKey.releaseLocalSpace)) {
        SmartDialog.show(
          builder: (context) => AlertDialog(
            title: Text(L10n.of(context).bookSyncStatusReleaseSpaceDialogTitle),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(L10n.of(context).bookSyncStatusReleaseSpaceDialogContent),
                Row(
                  children: [
                    StatefulBuilder(builder: (context, setState) {
                      return Checkbox(
                          value: !Prefs()
                              .shouldShowHint(HintKey.releaseLocalSpace),
                          onChanged: (value) {
                            value = !(value ?? false);
                            Prefs()
                                .setShowHint(HintKey.releaseLocalSpace, value);
                            setState(() {});
                          });
                    }),
                    Text(L10n.of(context).bookSyncStatusDoNotShowAgain),
                  ],
                )
              ],
            ),
            actions: [
              TextButton(
                onPressed: () {
                  SmartDialog.dismiss();
                },
                child: Text(L10n.of(context).commonCancel),
              ),
              TextButton(
                onPressed: () {
                  SmartDialog.dismiss();
                  core();
                },
                child: Text(L10n.of(context).commonConfirm),
              ),
            ],
          ),
        );
      } else {
        ref.read(syncProvider.notifier).releaseBook(book);
      }
    }

    Future<void> handleShare() async {
      var sharePath = book.fileFullPath;
      if (book.isLinked) {
        // Recipients cannot use this process's read-only descriptor/bookmark.
        final folder = await (await getAnxTempDir()).createTemp('share-book-');
        sharePath = (await readOnlyBookFile(sharePath)
                .copy(p.join(folder.path, p.basename(book.filePath))))
            .path;
      }
      await shareFile(
        title: '${book.title}.${book.filePath.split('.').last}',
        filePath: sharePath,
      );
    }

    String formatSize(int bytes) {
      if (bytes <= 0) return '0 B';
      const suffixes = ['B', 'KB', 'MB', 'GB', 'TB'];
      var i = (log(bytes) / log(1024)).floor();
      return '${(bytes / pow(1024, i)).toStringAsFixed(2)} ${suffixes[i]}';
    }

    Future<void> handleReplace(BuildContext context) async {
      FilePickerResult? result = await FilePicker.platform.pickFiles(
        type: FileType.any,
        allowMultiple: false,
      );

      if (result == null) return;
      if (!context.mounted) return;
      PlatformFile newFile = result.files.first;
      String extension =
          p.extension(newFile.name).replaceAll('.', '').toLowerCase();
      if (!allowBookExtensions.contains(extension)) {
        AnxToast.show(
            L10n.of(context).bookBottomSheetUnsupportedFileFormat(extension));
        return;
      }

      File newFileObj = File(newFile.path!);

      if (!context.mounted) return;

      int newSize = await newFileObj.length();
      int oldSize = 0;
      if (await File(book.fileFullPath).exists()) {
        oldSize = await File(book.fileFullPath).length();
      }

      bool? confirm = await SmartDialog.show(
        builder: (context) => AlertDialog(
          title: Text(L10n.of(context).commonAttention),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(L10n.of(context)
                  .bookBottomSheetOriginalFileSize(formatSize(oldSize))),
              Text(L10n.of(context)
                  .bookBottomSheetNewFileSize(formatSize(newSize))),
              const SizedBox(height: 10),
              Text(
                L10n.of(context).bookBottomSheetReplaceWarning,
                style: const TextStyle(color: Colors.red),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () {
                SmartDialog.dismiss(result: false);
              },
              child: Text(L10n.of(context).commonCancel),
            ),
            TextButton(
              onPressed: () {
                SmartDialog.dismiss(result: true);
              },
              child: Text(L10n.of(context).commonConfirm),
            ),
          ],
        ),
      );

      if (confirm != true) return;

      try {
        String extension = p.extension(newFile.name);
        File fileToProcess = newFileObj;

        // Text books use the same EPUB reader and sync pipeline.
        if (extension.toLowerCase() == '.txt' ||
            extension.toLowerCase() == '.umd' ||
            isMarkdownExtension(extension.substring(1))) {
          fileToProcess = extension.toLowerCase() == '.umd'
              ? await convertFromUmd(newFileObj)
              : isMarkdownExtension(extension.substring(1))
                  ? await convertFromMarkdown(newFileObj)
                  : await convertFromTxt(newFileObj);
          extension = '.epub';
        }

        String title = book.title;
        String nameWithoutExtension =
            '${title.length > 20 ? title.substring(0, 20) : title}-${DateTime.now().millisecondsSinceEpoch}'
                .replaceAll(RegExp(r'[<>:"/\\|?*]'), '_')
                .replaceAll('\n', '')
                .replaceAll('\r', '')
                .trim();
        String newFileName = '$nameWithoutExtension$extension';
        String newRelativePath = 'file/$newFileName';
        String newDestPath = getBasePath(newRelativePath);

        // Copy new file
        await fileToProcess.copy(newDestPath);

        // Calculate MD5
        String? newMd5 = await MD5Service.calculateFileMd5(newDestPath);

        // Drain the old file's worker before changing its identity.
        await bookKnowledgeIndexQueue.cancelAndRemove(book.id);
        final replacement = book.copyWith(
          filePath: newRelativePath,
          md5: newMd5,
          updateTime: DateTime.now(),
        );
        await bookDao.updateBook(replacement);
        try {
          await BookSourceFormat(Prefs().prefs)
              .remember(replacement, p.extension(newFile.name).substring(1));
        } catch (_) {
          // Display-cache failure must not interrupt a committed replacement.
        }
        await BookKnowledgeIndexService().deleteIndex(book);
        enqueueImportedBookForAutomaticIndexing(
          book: replacement,
          vectorModelEnabled: Prefs().vectorModelEnabled,
          autoVectorizeOnImport: Prefs().autoVectorizeOnImport,
        );

        // Delete old file if path is different
        if (book.fileFullPath != newDestPath) {
          final oldFile = File(getBasePath(book.filePath));
          if (await oldFile.exists()) {
            await oldFile.delete();
          }
          await BookSources.forget(book.md5, book.filePath);
        }

        // Clean up temporary file if text conversion happened
        if (fileToProcess != newFileObj) {
          if (await fileToProcess.exists()) {
            await fileToProcess.delete();
          }
        }

        ref.read(bookListProvider.notifier).refresh();
        if (!menuOnly && context.mounted) Navigator.pop(context);

        if (Prefs().webdavStatus) {
          ref.read(syncProvider.notifier).syncData(SyncDirection.upload, ref);
        }
      } catch (e) {
        if (!context.mounted) return;
        AnxToast.show(
            L10n.of(context).bookBottomSheetReplaceFailed(e.toString()));
      }
    }

    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final pinned = ref.watch(bookshelfPinsProvider).contains(bookPinKey(book));
    // The selected book can disappear as unlocking changes the shelf filter.
    final actionContext =
        Scaffold.maybeOf(context)?.context ?? Navigator.of(context).context;
    final menu = AnimatedBuilder(
      animation: Listenable.merge([
        bookKnowledgeIndexQueue,
        PluginBookActionRegistry.instance,
        PluginHost.instance,
        PrivateLibrary.instance,
      ]),
      builder: (context, _) => FutureBuilder<bool>(
        future: BookKnowledgeIndexService().hasIndex(book),
        builder: (context, snapshot) {
          final item = bookKnowledgeIndexQueue.itemFor(book.id);
          final active = item?.status.isActive ?? false;
          final indexed = snapshot.data == true ||
              item?.status == BookKnowledgeQueueStatus.completed;
          final local = File(book.fileFullPath).existsSync();
          PopupMenuItem<BookAction> entry(
                  BookAction action, IconData icon, String label,
                  {bool enabled = true, String? subtitle}) =>
              PopupMenuItem<BookAction>(
                key: ValueKey('book-action-${action.name}'),
                value: action,
                enabled: enabled,
                child: ListTile(
                  dense: true,
                  enabled: enabled,
                  textColor: action == BookAction.delete ? Colors.red : null,
                  iconColor: action == BookAction.delete ? Colors.red : null,
                  leading: Icon(icon),
                  title: Text(label),
                  subtitle: subtitle == null ? null : Text(subtitle),
                ),
              );
          return PopupMenuButton<BookAction>(
            popUpAnimationStyle: AppMotion.style,
            key: menuKey,
            tooltip: ModuStrings.text(context, '书籍操作', 'Book actions'),
            color: Theme.of(context).colorScheme.surfaceContainer,
            onSelected: (action) async {
              try {
                switch (action) {
                  case BookAction.relink:
                    await pickBooksForImport(context, ref,
                        inPlace: true, relinkBook: book);
                    break;
                  case BookAction.copyInternal:
                    await copyLinkedBookToLibrary(book);
                    await ref.read(bookListProvider.notifier).refresh();
                    ref.invalidate(syncStatusProvider);
                    break;
                  case BookAction.downloadInternal:
                    await ref
                        .read(syncProvider.notifier)
                        .downloadBook(book, asInternalCopy: true);
                    break;
                  case BookAction.removeDevice:
                    final confirmed = await showDialog<bool>(
                        context: context,
                        builder: (context) => AlertDialog(
                              title: Text(ModuStrings.text(context, '仅从本机移除',
                                  'Remove from this device')),
                              content: Text(ModuStrings.text(
                                  context,
                                  book.isLinked
                                      ? '解除本机关联，外部原书、笔记和进度保留。'
                                      : '删除本机副本，笔记和进度保留。请先确认其他位置有原书。',
                                  'Remove local access or the internal copy. Notes and progress are kept. Keep another copy of the book.')),
                              actions: [
                                TextButton(
                                    onPressed: () =>
                                        Navigator.pop(context, false),
                                    child: Text(ModuStrings.text(
                                        context, '取消', 'Cancel'))),
                                TextButton(
                                    onPressed: () =>
                                        Navigator.pop(context, true),
                                    child: Text(ModuStrings.text(
                                        context, '移除', 'Remove')))
                              ],
                            ));
                    if (confirmed == true) {
                      await removeBookFromDevice(book);
                      await ref.read(bookListProvider.notifier).refresh();
                      ref.invalidate(syncStatusProvider);
                    }
                    break;
                  case BookAction.details:
                    handleDetail(context);
                    break;
                  case BookAction.pin:
                    try {
                      await ref
                          .read(bookshelfPinsProvider.notifier)
                          .setPinned(bookPinKey(book), !pinned);
                    } catch (_) {
                      if (!context.mounted) return;
                      AnxToast.show(ModuStrings.text(context, '置顶设置保存失败，请重试',
                          'Could not save pin. Please retry.'));
                    }
                    break;
                  case BookAction.markStatus:
                    await showBookReadingStatusMenu(context, ref, book);
                    break;
                  case BookAction.vectorize:
                    await queueBookForVectorization(book);
                    break;
                  case BookAction.scanned:
                    try {
                      final store = DocumentReadingModeStore(Prefs().prefs);
                      final enabled =
                          store.read(book) != DocumentReadingMode.imageEpub;
                      if (enabled) {
                        await PdfReadingStateStore(Prefs().prefs)
                            .setEnabled(customCssBookKey(book), true);
                      }
                      await store.setScanned(book, enabled);
                      Prefs().notifyExternalChange();
                      ref.read(bookListProvider.notifier).refresh();
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                            content: Text(ModuStrings.text(
                                context,
                                '阅读类型已保存，下次打开书籍时生效',
                                'Reading type saved. Applies when you reopen the book.'))));
                      }
                    } catch (_) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                            content: Text(ModuStrings.text(
                                context,
                                '阅读类型保存失败，请重试',
                                'Could not save reading type. Please retry.'))));
                      }
                    }
                    break;
                  case BookAction.vectorModel:
                    await showBookEmbeddingModelDialog(context, book);
                    break;
                  case BookAction.share:
                    await handleShare();
                    break;
                  case BookAction.replace:
                    await handleReplace(context);
                    break;
                  case BookAction.release:
                    handleUpload(context);
                    break;
                  case BookAction.delete:
                    await handleDelete(context);
                    break;
                }
              } catch (error) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context)
                      .showSnackBar(SnackBar(content: Text('$error')));
                }
              }
            },
            itemBuilder: (context) => [
              entry(BookAction.details, Icons.info_outline,
                  ModuStrings.text(context, '书籍详情', 'Book details')),
              if (DocumentReadingMode.supportsImageBook(book.filePath))
                entry(
                    BookAction.scanned,
                    Icons.document_scanner_outlined,
                    DocumentReadingModeStore(Prefs().prefs).read(book) ==
                            DocumentReadingMode.imageEpub
                        ? ModuStrings.text(
                            context, '恢复普通书籍阅读', 'Use standard book reading')
                        : ModuStrings.text(
                            context, '设为扫描图片书籍', 'Set as scanned image book')),
              entry(
                  BookAction.pin,
                  pinned ? Icons.push_pin : Icons.push_pin_outlined,
                  zh
                      ? (pinned ? '取消置顶' : '置顶')
                      : (pinned ? 'Unpin' : 'Pin to top')),
              entry(
                  BookAction.markStatus,
                  Icons.bookmark_outline,
                  ModuStrings.text(context, '标记状态', 'Mark status')),
              for (final action in PluginBookActionRegistry.instance.all.where(
                  (action) => isPluginBookActionAvailable(action, book: book)))
                PopupMenuItem<BookAction>(
                  key: ValueKey('book-plugin-action-${action.id}'),
                  onTap: () =>
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (actionContext.mounted) {
                      unawaited(runPluginBookAction(actionContext,
                          item: action, book: book));
                    }
                  }),
                  child: ListTile(
                    dense: true,
                    leading: const Icon(Icons.extension_outlined),
                    title: Text(action.action.name.resolve(
                        Localizations.localeOf(context).toLanguageTag())),
                  ),
                ),
              entry(
                  BookAction.vectorize,
                  active
                      ? Icons.hourglass_top_rounded
                      : indexed
                          ? Icons.refresh
                          : Icons.hub_outlined,
                  _vectorActionLabel(indexed, item, context),
                  enabled: !active),
              entry(BookAction.vectorModel, Icons.tune,
                  ModuStrings.text(context, '向量化模型', 'Embedding model'),
                  enabled: !active,
                  subtitle: BookEmbeddingPreferences.labelFor(book)),
              const PopupMenuDivider(),
              entry(
                  BookAction.share, EvaIcons.share, L10n.of(context).shareFile,
                  enabled: local),
              entry(BookAction.replace, EvaIcons.refresh,
                  L10n.of(context).bookBottomSheetReplaceFile),
              entry(BookAction.release, EvaIcons.cloud_upload,
                  L10n.of(context).bookSyncStatusReleaseSpace,
                  enabled: local &&
                      Prefs().syncsBookFiles &&
                      PrivateLibrary.instance.canSyncBook(book) &&
                      !active &&
                      !book.isLinked),
              const PopupMenuDivider(),
              if (Prefs().inPlaceImportEnabled) ...[
                entry(
                    BookAction.relink,
                    Icons.link,
                    ModuStrings.text(
                        context,
                        book.isLinked ? '重新关联原文件' : '关联本地原书',
                        book.isLinked
                            ? 'Relink original'
                            : 'Link local original'),
                    enabled: !active),
                if (book.isLinked && local)
                  entry(BookAction.copyInternal, Icons.copy_outlined,
                      ModuStrings.text(context, '复制到默读', 'Copy into Modu'),
                      enabled: !active),
                if (!local &&
                    Prefs().syncsBookFiles &&
                    PrivateLibrary.instance.canSyncBook(book))
                  entry(
                      BookAction.downloadInternal,
                      Icons.download,
                      ModuStrings.text(
                          context, '下载内部副本', 'Download internal copy')),
                entry(
                    BookAction.removeDevice,
                    Icons.link_off,
                    ModuStrings.text(
                        context, '仅从本机移除', 'Remove from this device'),
                    enabled: !active),
              ],
              entry(BookAction.delete, Icons.delete_outline,
                  L10n.of(context).commonDelete),
            ],
            child: child ??
                IconAndText(
                  icon: const Icon(EvaIcons.more_vertical),
                  text: L10n.of(context).more,
                ),
          );
        },
      ),
    );
    if (menuOnly) return menu;
    return Container(
      padding: const EdgeInsets.all(20),
      constraints: const BoxConstraints(minHeight: 112),
      child: Row(
        children: [
          SizedBox(height: 60, child: BookCover(book: book, width: 40)),
          const SizedBox(width: 10),
          Expanded(
              child: SingleChildScrollView(
            child: Text(book.title,
                style: Theme.of(context).textTheme.titleMedium),
          )),
          menu,
        ],
      ),
    );
  }
}

String _vectorActionLabel(
    bool indexed, BookKnowledgeQueueItem? item, BuildContext context) {
  final status = item?.status;
  if (status == BookKnowledgeQueueStatus.queued) {
    return ModuStrings.text(context, '排队中', 'Queued');
  }
  if (status == BookKnowledgeQueueStatus.cancelling) {
    return ModuStrings.text(context, '正在取消', 'Cancelling');
  }
  if (status?.isActive == true) {
    return ModuStrings.text(context, '正在向量化', 'Indexing');
  }
  if (status == BookKnowledgeQueueStatus.failed) {
    return ModuStrings.text(context, '重新排队', 'Retry indexing');
  }
  return indexed
      ? (ModuStrings.text(context, '重新向量化', 'Reindex'))
      : (ModuStrings.text(context, '向量化', 'Vectorize'));
}

/// 「标记状态」子菜单：跟随进度（自动）/ 搁置 / 弃读，当前项带勾选标记。
/// 选择后持久化到书籍并刷新书架列表。
Future<void> showBookReadingStatusMenu(
  BuildContext context,
  WidgetRef ref,
  Book book,
) async {
  final current = book.manualReadingStatus;
  String label(ManualReadingStatus status) => switch (status) {
        ManualReadingStatus.followProgress =>
          ModuStrings.text(context, '跟随进度（自动）', 'Follow progress (auto)'),
        ManualReadingStatus.shelved =>
          L10n.of(context).bookshelfFilterShelved,
        ManualReadingStatus.abandoned =>
          L10n.of(context).bookshelfFilterAbandoned,
      };
  final selected = await showMenu<ManualReadingStatus>(
    context: context,
    position: _menuPosition(context),
    items: [
      for (final status in ManualReadingStatus.values)
        PopupMenuItem<ManualReadingStatus>(
          key: ValueKey('book-status-${status.name}'),
          value: status,
          child: Row(
            children: [
              SizedBox(
                width: 24,
                child: status == current
                    ? const Icon(Icons.check, size: 18)
                    : null,
              ),
              const SizedBox(width: 8),
              Flexible(child: Text(label(status))),
            ],
          ),
        ),
    ],
  );
  if (selected == null || selected == current) return;
  try {
    await setManualReadingStatus(ref, book, selected);
  } catch (error) {
    if (context.mounted) {
      AnxToast.show(ModuStrings.text(context, '状态保存失败，请重试',
          'Could not save status. Please retry.'));
    }
  }
}

/// 把子菜单定位在当前书籍菜单按钮附近；无法获取布局时退回左上角。
RelativeRect _menuPosition(BuildContext context) {
  final box = context.findRenderObject();
  final overlay =
      Overlay.maybeOf(context)?.context.findRenderObject() as RenderBox?;
  if (box is RenderBox && box.hasSize && overlay != null && overlay.hasSize) {
    return RelativeRect.fromRect(
      Rect.fromPoints(
        box.localToGlobal(Offset.zero, ancestor: overlay),
        box.localToGlobal(box.size.bottomRight(Offset.zero),
            ancestor: overlay),
      ),
      Offset.zero & overlay.size,
    );
  }
  return const RelativeRect.fromLTRB(0, 0, 0, 0);
}
