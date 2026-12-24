import 'package:modu_reader/service/book_player/epub_toc_settings.dart';
import 'package:modu_reader/models/custom_css_profile.dart';
import 'package:modu_reader/widgets/bookshelf/book_import_picker.dart';
import 'package:modu_reader/service/book_local_sources.dart';
import 'package:modu_reader/service/book_import_source.dart';
import 'package:modu_reader/service/folder_import_collections.dart';
import 'package:modu_reader/utils/get_path/get_temp_dir.dart';
import 'package:modu_reader/utils/app_motion.dart';
import 'dart:io';
import 'package:modu_reader/service/sync/book_cloud_deletions.dart';
import 'dart:async';
import 'package:modu_reader/service/ios_linked_books.dart';
import 'package:modu_reader/l10n/modu_strings.dart';
import 'package:modu_reader/widgets/page_router/reading_route.dart';

import 'package:modu_reader/dao/book.dart';
import 'package:modu_reader/dao/theme.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/enums/sync_direction.dart';
import 'package:modu_reader/enums/sync_trigger.dart';
import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/main.dart';
import 'package:modu_reader/models/book.dart';
import 'package:modu_reader/models/import_file_check.dart';
import 'package:modu_reader/models/current_reading_state.dart';
import 'package:modu_reader/page/home_page.dart';
import 'package:modu_reader/providers/ai_chat.dart';
import 'package:modu_reader/providers/chapter_content_bridge.dart';
import 'package:modu_reader/providers/current_reading.dart';
import 'package:modu_reader/providers/sync.dart';
import 'package:modu_reader/providers/book_list.dart';
import 'package:modu_reader/providers/tb_groups.dart';
import 'package:modu_reader/providers/toc_search.dart';
import 'package:modu_reader/service/convert_to_epub/txt/convert_from_txt.dart';
import 'package:modu_reader/service/convert_to_epub/markdown/convert_from_markdown.dart';
import 'package:modu_reader/service/convert_to_epub/umd/convert_from_umd.dart';
import 'package:modu_reader/service/book_formats.dart';
import 'package:modu_reader/service/book_source_format.dart';
import 'package:modu_reader/service/bookshelf/reading_status_actions.dart';
import 'package:modu_reader/service/book_player/document_reading_mode_store.dart';
import 'package:modu_reader/service/md5_service.dart';
import 'package:modu_reader/service/knowledge/book_knowledge_index_queue.dart';
import 'package:modu_reader/utils/webView/anx_headless_webview.dart';
import 'package:modu_reader/utils/get_path/get_base_path.dart';
import 'package:modu_reader/page/reading_page.dart';
import 'package:modu_reader/service/private_library.dart';
import 'package:modu_reader/page/settings_page/private_library_page.dart';
import 'package:modu_reader/utils/import_book.dart';
import 'package:modu_reader/utils/log/common.dart';
import 'package:modu_reader/utils/toast/common.dart';
import 'package:modu_reader/utils/webView/gererate_url.dart';
import 'package:modu_reader/utils/webView/webview_console_message.dart';
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as path;

import 'book_player/book_player_server.dart';

export 'package:modu_reader/service/book_formats.dart' show allowBookExtensions;

Future<void> importBooksQuietly(
    List<BookImportEntry> entries, WidgetRef ref) async {
  if (entries.isEmpty) return;
  // Capture notifiers before awaiting: the user may leave the drop target page.
  final shelf = ref.read(bookListProvider.notifier);
  final sync = ref.read(syncProvider.notifier);
  late ImportFileCheck staged;
  final imported = await importBookEntriesQuietly(
    entries,
    await getAnxTempDir(),
    isDuplicate: (file) async {
      staged = (await MD5Service.checkImportFiles([file.path])).single;
      return staged.isDuplicate;
    },
    importFile: (file) =>
        importBook(file, ref, staged: staged, onImported: () {}),
    onError: (entry, error, stack) => AnxLog.severe(
        'Automatic book import failed: ${entry.label}: $error\n$stack'),
  );
  if (imported > 0) {
    await shelf.refresh();
    await sync.syncData(SyncDirection.upload, null, trigger: SyncTrigger.auto);
  }
}

/// import book list and **delete file**
Future<void> importBookList(
    List<File> fileList, BuildContext context, WidgetRef ref,
    {Map<String, String> collectionNames = const {}}) async {
  AnxLog.info('importBook fileList: ${fileList.toString()}');

  List<File> supportedFiles = fileList.where((file) {
    return allowBookExtensions
        .contains(file.path.split('.').last.toLowerCase());
  }).toList();

  List<File> unsupportedFiles = fileList.where((file) {
    return !allowBookExtensions
        .contains(file.path.split('.').last.toLowerCase());
  }).toList();

  await _checkDuplicatesAndShowDialog(
    supportedFiles,
    unsupportedFiles,
    fileList,
    context,
    ref,
    collectionNames,
  );
}

Future<void> _checkDuplicatesAndShowDialog(
    List<File> supportedFiles,
    List<File> unsupportedFiles,
    List<File> fileList,
    BuildContext context,
    WidgetRef ref,
    Map<String, String> collectionNames) async {
  showDialog(
    animationStyle: AppMotion.style,
    context: context,
    barrierDismissible: false,
    builder: (context) => PopScope(
        canPop: false,
        child: AlertDialog(
          title: Text(L10n.of(context).md5Calculating),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const EinkStaticIndicator(child: CircularProgressIndicator()),
              const SizedBox(height: 16),
              Text(L10n.of(context).md5Calculating),
            ],
          ),
        )),
  );

  List<File> duplicateFiles = [];
  List<File> uniqueFiles = [];
  Map<String, Book> duplicateInfo = {};
  final staged = <String, ImportFileCheck>{};
  try {
    final checkResults = await MD5Service.checkImportFiles(
        supportedFiles.map((file) => file.path).toList());
    for (int i = 0; i < supportedFiles.length; i++) {
      final file = supportedFiles[i];
      final result = checkResults[i];
      staged[file.path] = result;
      if (result.isDuplicate && result.duplicateBook != null) {
        duplicateFiles.add(file);
        duplicateInfo[file.path] = result.duplicateBook!;
      } else {
        uniqueFiles.add(file);
      }
    }
  } catch (e) {
    AnxLog.severe('MD5 check failed: $e');
    uniqueFiles = supportedFiles;
    duplicateFiles = [];
    duplicateInfo = {};
  }
  if (!context.mounted) return;
  Navigator.of(context, rootNavigator: true).pop();
  await _showImportDialog(uniqueFiles, duplicateFiles, duplicateInfo,
      unsupportedFiles, fileList, ref, collectionNames, staged);
}

Future<void> _showImportDialog(
    List<File> uniqueFiles,
    List<File> duplicateFiles,
    Map<String, Book> duplicateInfo,
    List<File> unsupportedFiles,
    List<File> fileList,
    WidgetRef ref,
    Map<String, String> collectionNames,
    Map<String, ImportFileCheck> staged) async {
  // delete unsupported files
  for (var file in unsupportedFiles) {
    if (file.existsSync()) file.deleteSync();
  }

  BuildContext context = navigatorKey.currentContext!;

  Widget bookItem(
    String filePath,
    Widget icon, {
    bool isDuplicate = false,
    String? duplicateTitle,
    String? errorMessage,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            SizedBox(
              width: 24,
              height: 24,
              child: icon,
            ),
            Expanded(
              child: Text(
                path.basename(filePath),
                style: TextStyle(
                  fontWeight: FontWeight.w300,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            if (errorMessage != null)
              IconButton(
                icon: const Icon(Icons.info_outline, size: 16),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                onPressed: () {
                  showDialog(
                    animationStyle: AppMotion.style,
                    context: context,
                    builder: (context) => AlertDialog(
                      title: Text(L10n.of(context).commonError),
                      content: SelectableText(errorMessage),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: Text(L10n.of(context).commonOk),
                        ),
                      ],
                    ),
                  );
                },
              ),
          ],
        ),
        if (isDuplicate && duplicateTitle != null)
          Padding(
            padding: const EdgeInsets.only(left: 28, top: 2),
            child: Text(
              L10n.of(context).duplicateOf(duplicateTitle),
              style: const TextStyle(
                fontSize: 12,
                color: Colors.grey,
              ),
            ),
          ),
        if (errorMessage != null)
          Padding(
            padding: const EdgeInsets.only(left: 28, top: 2),
            child: Text(
              'Error: ${errorMessage.length > 50 ? "${errorMessage.substring(0, 50)}..." : errorMessage}',
              style: const TextStyle(
                fontSize: 12,
                color: Colors.red,
              ),
            ),
          ),
      ],
    );
  }

  final supportedFiles = [...uniqueFiles, ...duplicateFiles];
  final collections =
      collectionNames.isEmpty ? null : FolderImportCollections();
  bool skipDuplicates = true;

  await showDialog(
      animationStyle: AppMotion.style,
      context: context,
      barrierDismissible: false,
      builder: (BuildContext context) {
        String currentHandlingFile = '';
        bool running = false;
        final succeeded = <String>{};
        List<String> errorFiles = [];
        bool finished = false;
        Map<String, String> errorMessages = {};

        return StatefulBuilder(builder: (context, setState) {
          Future<void> startImport() async {
            if (finished) {
              Navigator.of(context).pop('dialog');
              return;
            }
            setState(() => running = true);

            List<File> filesToImport = [...uniqueFiles];
            if (!skipDuplicates) {
              filesToImport.addAll(duplicateFiles);
            }

            for (var file in filesToImport) {
              AnxToast.show(path.basename(file.path));
              setState(() {
                currentHandlingFile = file.path;
              });
              try {
                await importBook(file, ref,
                    staged: staged[file.path],
                    collections: collections,
                    collectionName: collectionNames[file.path]);
                succeeded.add(file.path);
              } catch (e, stackTrace) {
                AnxLog.severe('Failed to import ${file.path}: $e');
                AnxLog.severe('Stack trace: $stackTrace');
                setState(() {
                  errorFiles.add(file.path);
                  errorMessages[file.path] = e.toString();
                });
              } finally {
                if (context.mounted) {
                  setState(() => currentHandlingFile = '');
                }
              }
            }

            // dumplicateFiles will be deleted if skipDuplicates is true
            // if skipDuplicates is false, they will be imported
            // and then deleted in the importBook function
            if (skipDuplicates) {
              for (var file in duplicateFiles) {
                if (file.existsSync()) file.deleteSync();
              }
            }

            setState(() {
              finished = true;
              running = false;
            });
            if (succeeded.isNotEmpty) {
              ref.read(syncProvider.notifier).syncData(
                  SyncDirection.upload, ref,
                  trigger: SyncTrigger.auto);
            }
          }

          return PopScope(
              canPop: !running,
              child: AlertDialog(
                title: Text(
                    L10n.of(context).importNBooksSelected(fileList.length)),
                contentPadding: const EdgeInsets.all(16),
                content: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(L10n.of(context)
                          .importSupportTypes(allowBookExtensions.join(' / '))),

                      const SizedBox(height: 10),

                      // show unique files
                      for (var file in uniqueFiles)
                        file.path == currentHandlingFile
                            ? bookItem(
                                file.path,
                                Container(
                                  padding: const EdgeInsets.all(3),
                                  width: 20,
                                  height: 20,
                                  child: const EinkStaticIndicator(
                                      child: CircularProgressIndicator()),
                                ))
                            : bookItem(
                                file.path,
                                errorFiles.contains(file.path)
                                    ? const Icon(Icons.error)
                                    : Icon(succeeded.contains(file.path)
                                        ? Icons.done
                                        : Icons.schedule),
                                errorMessage: errorFiles.contains(file.path)
                                    ? errorMessages[file.path]
                                    : null,
                              ),

                      // show unsupported files
                      if (unsupportedFiles.isNotEmpty) ...[
                        Divider(),
                        SizedBox(height: 10),
                        Text(L10n.of(context)
                            .importNBooksNotSupport(unsupportedFiles.length))
                      ],
                      for (var file in unsupportedFiles)
                        bookItem(file.path, const Icon(Icons.error)),

                      // show duplicate files
                      if (duplicateFiles.isNotEmpty) ...[
                        Divider(),
                        const SizedBox(height: 10),
                        Text(L10n.of(context).duplicateFile),
                      ],
                      for (var file in duplicateFiles)
                        if (skipDuplicates)
                          bookItem(
                            file.path,
                            const Icon(Icons.double_arrow_rounded),
                            isDuplicate: true,
                            duplicateTitle: duplicateInfo[file.path]?.title,
                          )
                        else
                          file.path == currentHandlingFile
                              ? bookItem(
                                  file.path,
                                  Container(
                                    padding: const EdgeInsets.all(3),
                                    width: 20,
                                    height: 20,
                                    child: const EinkStaticIndicator(
                                        child: CircularProgressIndicator()),
                                  ),
                                  isDuplicate: true,
                                  duplicateTitle:
                                      duplicateInfo[file.path]?.title,
                                )
                              : bookItem(
                                  file.path,
                                  errorFiles.contains(file.path)
                                      ? const Icon(Icons.error)
                                      : Icon(succeeded.contains(file.path)
                                          ? Icons.done
                                          : Icons.schedule),
                                  isDuplicate: true,
                                  duplicateTitle:
                                      duplicateInfo[file.path]?.title,
                                  errorMessage: errorFiles.contains(file.path)
                                      ? errorMessages[file.path]
                                      : null,
                                ),

                      // select skip duplicates
                      if (duplicateFiles.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Checkbox(
                              value: skipDuplicates,
                              onChanged: running || finished
                                  ? null
                                  : (value) {
                                      setState(() {
                                        skipDuplicates = value ?? true;
                                      });
                                    },
                            ),
                            Expanded(
                              child: Text(L10n.of(context).skipDuplicateFiles),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: running
                        ? null
                        : () {
                            Navigator.pop(context);
                            for (var file in supportedFiles) {
                              if (file.existsSync()) file.deleteSync();
                            }
                          },
                    child: Text(L10n.of(context).commonCancel),
                  ),
                  if (finished ||
                      uniqueFiles.isNotEmpty ||
                      (duplicateFiles.isNotEmpty && !skipDuplicates))
                    TextButton(
                        onPressed: running
                            ? null
                            : () async {
                                await startImport();
                              },
                        child: Text(finished
                            ? L10n.of(context).commonOk
                            : L10n.of(context).importImportNBooks(uniqueFiles
                                    .length +
                                (skipDuplicates ? 0 : duplicateFiles.length) -
                                errorFiles.length))),
                ],
              ));
        });
      });
}

Future<void> importBook(File file, WidgetRef ref,
    {void Function()? onImported,
    ImportFileCheck? staged,
    FolderImportCollections? collections,
    String? collectionName}) async {
  if (await FileSystemEntity.type(file.path) != FileSystemEntityType.file) {
    throw FileSystemException('Book source is not a regular file', file.path);
  }
  var md5 = await staged?.stagedDigest(file) ??
      await MD5Service.importDigest(file.path);
  String? sourceMd5;

  final extension =
      path.extension(file.path).replaceFirst('.', '').toLowerCase();
  if (extension == 'txt' ||
      extension == 'umd' ||
      isMarkdownExtension(extension)) {
    final tempFile = extension == 'umd'
        ? await convertFromUmd(file)
        : isMarkdownExtension(extension)
            ? await convertFromMarkdown(file)
            : await convertFromTxt(file);
    sourceMd5 = md5;
    md5 = await MD5Service.importDigest(tempFile.path);
    file.deleteSync();
    file = tempFile;
  }

  await getBookMetadata(file,
      md5: md5,
      sourceMd5: sourceMd5,
      sourceFormat: extension,
      collections: collections,
      collectionName: collectionName,
      inspectDocumentOnImport:
          {'epub', 'pdf', 'mobi', 'azw3', 'fb2'}.contains(extension));
  if (await file.exists()) await file.delete();
  if (onImported != null) {
    onImported();
  } else {
    if (collections?.groupIds.isNotEmpty == true) {
      ref.invalidate(groupDaoProvider);
    }
    ref.read(bookListProvider.notifier).refresh();
  }
}

Future<void> pushToReadingPage(
  WidgetRef ref,
  BuildContext context,
  Book book, {
  String? cfi,
  String? heroTag,
  bool waitForClose = true,
}) async {
  if (book.isDeleted) {
    AnxToast.show(L10n.of(context).bookDeleted);
    return;
  }

  if (!PrivateLibrary.instance.canRead(book)) {
    if (!await PrivateLibrary.instance.requestUnlock(context) ||
        !context.mounted ||
        !PrivateLibrary.instance.canRead(book)) {
      return;
    }
  }

  if (!File(book.fileFullPath).existsSync()) {
    if (book.isLinked) {
      final relink = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
                title: Text(ModuStrings.text(
                    context, '原书不可访问', 'Original unavailable')),
                content: Text(ModuStrings.text(context, '选择同一本书重新关联，笔记和进度会保留。',
                    'Select the same book to restore access. Notes and progress are kept.')),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: Text(ModuStrings.text(context, '取消', 'Cancel'))),
                  TextButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: Text(ModuStrings.text(context, '重新关联', 'Relink')))
                ],
              ));
      if (relink == true && context.mounted) {
        await pickBooksForImport(context, ref, inPlace: true, relinkBook: book);
      }
      return;
    }
    ref.read(syncProvider.notifier).downloadBook(book);
    return;
  }

  if (book.isLinked && book.md5 != null) {
    final currentHash = await MD5Service.calculateFileMd5(book.fileFullPath);
    if (currentHash?.toLowerCase() != book.md5!.toLowerCase()) {
      if (context.mounted) {
        AnxToast.show(ModuStrings.text(context, '原文件内容已改变，请重新添加为新书；原有笔记和进度已保留。',
            'The original has changed. Add it as a new book; existing notes and progress are kept.'));
      }
      return;
    }
    if (!context.mounted) return;
  }

  ref.read(aiChatProvider(AiChatScope.reader).notifier).clear();
  final initialThemes = await themeDao.selectThemes();
  if (!context.mounted) return;
  ref.read(currentReadingProvider.notifier).start(
        CurrentReadingState(
          book: book,
          cfi: cfi,
        ),
      );

  final currentReading = ref.read(currentReadingProvider.notifier);
  final chapterContentBridge = ref.read(chapterContentBridgeProvider.notifier);
  final tocSearch = ref.read(tocSearchProvider.notifier);

  final closed = Navigator.push(
    navigatorKey.currentContext!,
    readingRoute<void>(
      animate: Prefs().openBookAnimation,
      builder: (c) => PrivateBookGate(
          key: desktopReaderRouteKey,
          book: book,
          reader: true,
          builder: (c) => ReadingPage(
                key: readingPageKey,
                book: book,
                cfi: cfi,
                initialThemes: initialThemes,
                heroTag: heroTag,
              )),
    ),
  ).then((_) {
    AnxLog.info('ReadingPage: poped: ${book.title}');
    currentReading.finish();
    chapterContentBridge.state = null;
    tocSearch.clear();
    AnxLog.info('Pop successfully ReadingPage: ${book.title}');
  });
  // 刷新会从「搁置/弃读」筛选结果中移除当前书籍，先完成导航再刷新。
  await clearManualReadingStatusOnContinueReading(ref, book);
  if (waitForClose) {
    await closed;
  } else {
    unawaited(closed);
  }
}

void updateBookRating(Book book, double rating) {
  book.rating = rating;
  bookDao.updateBook(book);
}

Future<void> resetBookCover(Book book) async {
  File file = File(book.fileFullPath);
  await getBookMetadata(file, book: book, md5: book.md5, coverOnly: true);
}

Future<void> saveBook(
  File file,
  String title,
  String author,
  String description,
  String? md5,
  String cover, {
  Book? provideBook,
  String? sourceMd5,
  String? sourceFormat,
  Object? documentReadingMode,
  Object? epubTocLanguage,
  String? linkedPath,
  String? sourceName,
  FolderImportCollections? collections,
  String? collectionName,
}) async {
  final effectiveTitle = importedBookTitle(sourceName ?? file.path, title);

  final newBookName =
      '${effectiveTitle.length > 20 ? effectiveTitle.substring(0, 20) : effectiveTitle}-${DateTime.now().microsecondsSinceEpoch}'
          .replaceAll(RegExp(r'[<>:"/\\|?*]'), '_')
          .replaceAll('\n', '')
          .replaceAll('\r', '')
          .trim();

  final extension = file.path.split('.').last;

  if (linkedPath != null && IosLinkedBooks.resolve(linkedPath) != file.path) {
    throw const FileSystemException('Invalid linked book access');
  }
  // The cloud asset key must not encode this device's source or permission.
  final dbFilePath = 'file/$newBookName.$extension';
  final filePath = getBasePath(dbFilePath);
  // Preserve the source until both file and database writes have succeeded.
  if (linkedPath == null) {
    final timer = Stopwatch()..start();
    await file.copy(filePath);
    AnxLog.info('Import library copy: ${timer.elapsedMilliseconds} ms');
  }
  var dbCoverPath = '';
  if (cover.isNotEmpty) {
    try {
      dbCoverPath = await saveImageToLocal(cover, 'cover/$newBookName');
    } on Object catch (error) {
      AnxLog.warning('Import cover skipped: ${error.runtimeType}');
    }
  }
  if (md5 != null) {
    provideBook ??= await bookDao.getBookByMd5(sourceMd5 ?? md5);
  }

  Book book = Book(
      id: provideBook != null ? provideBook.id : -1,
      title: provideBook?.title ?? effectiveTitle,
      coverPath:
          dbCoverPath.isEmpty ? provideBook?.coverPath ?? '' : dbCoverPath,
      filePath: dbFilePath,
      lastReadPosition: provideBook?.lastReadPosition ?? '',
      readingPercentage: provideBook?.readingPercentage ?? 0,
      author: provideBook?.author ?? author,
      isDeleted: false,
      rating: provideBook?.rating ?? 0.0,
      groupId: provideBook?.groupId ?? 0,
      review: provideBook?.review ?? '',
      currentRound: provideBook?.currentRound ?? 1,
      description: provideBook?.description ?? description,
      md5: md5,
      createTime: provideBook?.createTime ?? DateTime.now(),
      updateTime: DateTime.now());

  try {
    if (provideBook != null) {
      await PrivateLibrary.instance.registerImportedId(provideBook);
    }
    await PrivateLibrary.instance.onImported(book, isNew: provideBook == null);
    book.id = await bookDao.insertBook(book,
        sourceMd5: sourceMd5,
        collections: collections,
        collectionName: collectionName);
  } catch (_) {
    // Only remove newly created staging artifacts; never the imported source.
    final copied = File(filePath);
    if (await copied.exists()) await copied.delete();
    if (dbCoverPath.isNotEmpty) {
      final savedCover = File(getBasePath(dbCoverPath));
      if (await savedCover.exists()) await savedCover.delete();
    }
    rethrow;
  }
  try {
    await PrivateLibrary.instance.registerImportedId(book);
  } catch (_) {
    // The source mark still protects this successfully imported book.
    AnxLog.warning('Imported private book identity could not be cached');
  }
  if (linkedPath != null) {
    await BookSources.store?.save(md5, dbFilePath,
        kind: 'linked',
        locator:
            (Platform.isWindows || Platform.isLinux) ? file.path : linkedPath);
  } else {
    await BookSources.store
        ?.save(md5, dbFilePath, kind: 'internal', locator: dbFilePath);
  }
  try {
    await BookCloudDeletions.local().cancel([book]);
  } on Object catch (error) {
    // The generation check still protects the reimported book at sync time.
    AnxLog.warning('Could not clear stale deletion: ${error.runtimeType}');
  }
  // Persist only after database identity and the final local path are known.
  // A cache failure must not discard an otherwise successfully imported book.
  if (sourceFormat != null) {
    try {
      await BookSourceFormat(Prefs().prefs)
          .remember(book, sourceFormat, sourceMd5: sourceMd5);
    } catch (_) {
      AnxLog.warning('Imported source format could not be cached');
    }
  }
  try {
    await EpubTocSettings(Prefs().prefs, customCssBookKey(book))
        .rememberLanguage(epubTocLanguage);
    await DocumentReadingModeStore(Prefs().prefs)
        .save(book, documentReadingMode);
  } catch (_) {
    AnxLog.warning('Imported document classification could not be saved');
  }
  AnxToast.show(L10n.of(navigatorKey.currentContext!).serviceImportSuccess);
  final queued = enqueueImportedBookForAutomaticIndexing(
    book: book,
    vectorModelEnabled: Prefs().vectorModelEnabled,
    autoVectorizeOnImport: Prefs().autoVectorizeOnImport,
  );
  if (queued) {
    AnxLog.info('Imported book ${book.id} joined the vectorization queue');
  }
  return;
}

Future<void> getBookMetadata(
  File file, {
  Book? book,
  String? md5,
  String? sourceMd5,
  String? sourceFormat,
  WidgetRef? ref,
  bool coverOnly = false,
  bool classificationOnly = false,
  bool inspectDocumentOnImport = true,
  String? linkedPath,
  String? sourceName,
  FolderImportCollections? collections,
  String? collectionName,
}) async {
  if (classificationOnly && (book == null || coverOnly)) {
    throw ArgumentError('Classification requires an existing book');
  }
  final serverFileName = Server().setTempFile(file);
  final result = Completer<Map<String, dynamic>>();
  void fail(Object error) {
    if (!result.isCompleted) result.completeError(error);
  }

  final loading = Stopwatch()..start();
  final webview = AnxHeadlessWebView(
    webViewEnvironment: webViewEnvironment,
    initialUrlRequest: URLRequest(
        url: WebUri(generateUrl(
      'http://127.0.0.1:${Server().port}/$serverFileName',
      '',
      importing: true,
      inspectDocumentOnImport: inspectDocumentOnImport &&
          !coverOnly &&
          {'.pdf', '.epub', '.mobi', '.azw3', '.fb2'}
              .contains(path.extension(file.path).toLowerCase()),
    ))),
    onWebViewCreated: (controller) {
      AnxLog.info('Import WebView startup: ${loading.elapsedMilliseconds} ms');
      controller.addJavaScriptHandler(
          handlerName: 'onMetadata',
          callback: (args) {
            if (result.isCompleted) return;
            try {
              result.complete(Map<String, dynamic>.from(args.single as Map));
            } catch (error) {
              fail(error);
            }
          });
      controller.addJavaScriptHandler(
          handlerName: 'onImportError',
          callback: (args) {
            final error = args.isEmpty ? null : args.first;
            final password =
                error is Map && error['name'] == 'PasswordException';
            fail(FormatException(password
                ? '此 PDF 需要密码，暂不支持加密 PDF。请先解密后导入。'
                : '书籍解析失败：${error is Map ? error['message'] : error}'));
          });
    },
    onLoadError: (_, __, ___, message) => fail(StateError('导入页面加载失败：$message')),
    onLoadHttpError: (_, __, status, ___) =>
        fail(StateError('导入页面请求失败：HTTP $status')),
    onConsoleMessage: (controller, consoleMessage) {
      if (consoleMessage.messageLevel == ConsoleMessageLevel.ERROR) {
        AnxLog.warning('Import WebView: ${consoleMessage.message}');
      }
      webviewConsoleMessage(controller, consoleMessage);
    },
  );

  try {
    final metadata = await waitForImportMetadata(webview.run, result.future);
    AnxLog.info('Import metadata: ${loading.elapsedMilliseconds} ms, '
        'parse: ${metadata['parseMs']} ms, cover: ${metadata['coverMs']} ms');
    if (classificationOnly) {
      // Downloaded bookshelf entries already have their identity and progress.
      // Only attach local evidence; never import a duplicate or enqueue indexing.
      await DocumentReadingModeStore(Prefs().prefs)
          .save(book!, metadata['documentReadingMode']);
      await EpubTocSettings(Prefs().prefs, customCssBookKey(book))
          .rememberLanguage(metadata['epubTocLanguage']);
      return;
    }
    if (coverOnly) {
      final cover = metadata['cover']?.toString() ?? '';
      if (book == null || cover.isEmpty) {
        throw const FormatException('书籍没有可恢复的封面');
      }
      final coverPath = await saveImageToLocal(
          cover, 'cover/${book.id}-${DateTime.now().microsecondsSinceEpoch}');
      try {
        await bookDao.updateExternalMetadata(book.id, coverPath: coverPath);
      } catch (_) {
        await File(getBasePath(coverPath)).delete();
        rethrow;
      }
      return;
    }
    final rawAuthor = metadata['author'];
    final author = rawAuthor is List
        ? rawAuthor
            .map((a) => a is Map ? a['name'] : a)
            .whereType<Object>()
            .join(', ')
        : rawAuthor?.toString() ?? 'Unknown';
    await saveBook(
        file,
        metadata['title']?.toString() ?? 'Unknown',
        author,
        metadata['description']?.toString() ?? '',
        md5,
        metadata['cover']?.toString() ?? '',
        provideBook: book,
        sourceMd5: sourceMd5,
        sourceFormat: sourceFormat,
        linkedPath: linkedPath,
        sourceName: sourceName,
        collections: collections,
        collectionName: collectionName,
        epubTocLanguage: metadata['epubTocLanguage'],
        documentReadingMode: metadata['documentReadingMode']);
    ref?.read(bookListProvider.notifier).refresh();
  } finally {
    if (!result.isCompleted) fail(StateError('导入已结束'));
    Server().releaseTempFile(serverFileName);
    try {
      await webview.dispose().timeout(const Duration(seconds: 6));
    } on TimeoutException {
      AnxLog.warning('Import WebView cleanup still pending');
    }
  }
}
