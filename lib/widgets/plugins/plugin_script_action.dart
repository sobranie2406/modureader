import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/l10n/modu_strings.dart';
import 'package:modu_reader/dao/book.dart';
import 'package:modu_reader/dao/book_note.dart';
import 'package:modu_reader/models/book.dart';
import 'package:modu_reader/models/book_note.dart';
import 'package:modu_reader/models/plugin_manifest.dart';
import 'package:modu_reader/models/plugin_permissions.dart';
import 'package:modu_reader/page/plugins/article_capture_page.dart';
import 'package:modu_reader/providers/chapter_content_bridge.dart';
import 'package:modu_reader/providers/sync_database_revision.dart';
import 'package:modu_reader/service/remote_library/moonplus_webdav_source.dart';
import 'package:modu_reader/service/remote_library/webdav_library.dart';
import 'package:modu_reader/service/plugins/plugin_moonplus_import.dart';
import 'package:modu_reader/service/private_library.dart';
import 'package:modu_reader/service/plugins/plugin_script_runtime.dart';
import 'package:modu_reader/service/plugins/plugin_host.dart';
import 'package:modu_reader/service/plugins/plugin_host_api.dart';
import 'package:modu_reader/service/plugins/plugin_private_library_bridge.dart';
import 'package:modu_reader/widgets/plugins/plugin_host_services.dart';
import 'package:modu_reader/widgets/plugins/plugin_permission_sheet.dart';
import 'package:modu_reader/widgets/reading_page/reader_popup.dart';
import 'package:path/path.dart' as p;

Future<void> runPluginAction(BuildContext context,
    {required String pluginId,
    required ScriptActionContribution action,
    String selection = '',
    String contextText = '',
    int? bookId,
    String cfi = '',
    String chapter = '',
    CurrentChapterContentFetcher? chapterContent,
    ChapterContentByHrefFetcher? chapterByHref,
    Future<PluginReadingPosition> Function()? readingPosition,
    PluginReadingPositionApplier? applyReadingPosition,
    Future<String?> Function(String)? currentEpubXPointer,
    Future<String?> Function(String)? resolveEpubXPointer,
    bool Function()? isReaderCurrent,
    ValueChanged<int>? onNoteCreated,
    PluginScriptRuntime? scriptRuntime,
    PrivateLibrary? privateLibrary,
    PrivateLibraryBookPicker? pickPrivateBooks,
    Future<List<Book>> Function()? selectBooks}) async {
  final runtime = scriptRuntime ?? PluginHost.runtimeFor(pluginId);
  final ownerManifest = runtime.host.manifestFor(pluginId);
  var invocationActive = true;
  var privateDataUsed = false, contextRevoked = false;
  final privacy = privateLibrary ?? PrivateLibrary.instance;
  final messenger = ScaffoldMessenger.maybeOf(context);
  String t(String zh, String en) => ModuStrings.text(context, zh, en);
  bool current() =>
      invocationActive &&
      !contextRevoked &&
      context.mounted &&
      identical(runtime.host.manifestFor(pluginId), ownerManifest) &&
      runtime.isRunning(pluginId) &&
      runtime.host.isScriptRunnable(pluginId);
  Book? book;
  PluginPrivateLibraryBridge? privateBridge;
  PluginMoonplusImport? moonplus;
  final exposedBooks = <Book>[];
  ModalRoute<dynamic>? resultRoute;
  NavigatorState? resultNavigator;
  bool readable() =>
      !contextRevoked &&
      (isReaderCurrent?.call() ?? true) &&
      (book == null ||
          (readingPosition == null
              ? privacy.canRead(book)
              : !privacy.corrupt && !privacy.isPrivate(book))) &&
      (privateBridge?.canReadExposedData ?? true) &&
      (!privateDataUsed || privacy.unlocked);
  void dismissResult() {
    final route = resultRoute, navigator = resultNavigator;
    if (route == null ||
        navigator == null ||
        !navigator.mounted ||
        !route.isActive) {
      return;
    }
    try {
      navigator.removeRoute(route);
    } catch (_) {
      WidgetsBinding.instance.addPostFrameCallback((_) => dismissResult());
    }
  }

  void policyChanged() {
    if (contextRevoked) return;
    if (exposedBooks.any(privacy.isPrivate)) privateDataUsed = true;
    if (!readable()) {
      contextRevoked = true;
      runtime.cancelPlugin(pluginId);
      dismissResult();
    }
  }

  void ownerChanged() {
    if (!identical(runtime.host.manifestFor(pluginId), ownerManifest) ||
        !runtime.host.isScriptRunnable(pluginId)) {
      contextRevoked = true;
      runtime.cancelPlugin(pluginId);
      dismissResult();
    }
  }

  runtime.host.addListener(ownerChanged);
  privacy.addListener(policyChanged);
  try {
    if (bookId != null) {
      final selected = await bookDao.selectBookById(bookId);
      book = selected;
      if (selected.isDeleted || !readable()) {
        throw const PluginScriptFailure('permission');
      }
    }
    if (!context.mounted) return;
    privateBridge = PluginPrivateLibraryBridge(
        context: context,
        host: runtime.host,
        pluginId: pluginId,
        isCurrent: current,
        book: book,
        pickBooks: pickPrivateBooks,
        library: privacy);
    messenger?.showSnackBar(SnackBar(
      content: Text(t('正在运行插件…', 'Running plugin…')),
      duration: const Duration(seconds: 10),
      action: SnackBarAction(
          label: t('取消', 'Cancel'),
          onPressed: () => runtime.cancelPlugin(pluginId)),
    ));
    final result = await runtime.run(
        pluginId: pluginId,
        action: action,
        isContextValid: readable,
        input: {
          'locale': Localizations.localeOf(context).toLanguageTag(),
          'selection': selection,
          'context': contextText,
          if (book != null) 'book': _summary(book),
        },
        // Native surfaces the Dart-side host API needs. The reading page adds
        // chapter access through [chapterContent] when it has a reader.
        hostApi: PluginHostApi(
          pluginId: pluginId,
          storageRoot: runtime.host.paths.dataDir(pluginId),
          privacy: privacy,
          services: buildPluginHostServices(
            context,
            host: runtime.host,
            pluginId: pluginId,
            book: book,
            chapter: chapter,
            currentChapter: chapterContent,
            chapterByHref: chapterByHref,
            readingPosition: readingPosition,
            applyReadingPosition: applyReadingPosition,
            currentEpubXPointer: currentEpubXPointer,
            resolveEpubXPointer: resolveEpubXPointer,
            isCurrent: () => current() && readable(),
          ),
        ),
        hostCall: (method, args) async {
          if (!current() || !readable()) {
            throw const PluginScriptFailure('cancelled');
          }
          switch (method) {
            case 'library.moonplusRead':
            case 'library.moonplusImport':
              if (action.surface != PluginScriptSurface.library) {
                throw const PluginScriptFailure('permission');
              }
              if (moonplus == null) {
                try {
                  final host = runtime.host;
                  final settings = host.requestSettingsFor(pluginId);
                  final username = settings.headers['username'] ?? '';
                  final password =
                      host.requestSecretFor(pluginId, 'password', settings);
                  if (username.isNotEmpty && password == null) {
                    return {'status': 'configuration'};
                  }
                  moonplus = PluginMoonplusImport(
                    MoonplusWebdavSource(LibraryConnection(
                        url: settings.base.toString(),
                        username: username,
                        password: password ?? '')),
                    isCurrent: () {
                      if (!current() ||
                          !host.hasPermission(
                              pluginId, kMoonplusImportCapability)) {
                        return false;
                      }
                      try {
                        final active = host.requestSettingsFor(pluginId);
                        return active.scope == settings.scope &&
                            host.requestSecretFor(
                                    pluginId, 'password', active) ==
                                password;
                      } on FormatException {
                        return false;
                      }
                    },
                  );
                } on FormatException {
                  return {'status': 'configuration'};
                }
              }
              if (method == 'library.moonplusRead') return moonplus!.read(args);
              final container =
                  ProviderScope.containerOf(context, listen: false);
              final result =
                  await moonplus!.importBook(args, confirm: (filename) async {
                if (!context.mounted) return false;
                return await showDialog<bool>(
                      context: context,
                      builder: (dialog) => AlertDialog(
                        title: Text(t('从月读导入', 'Import from Moon+')),
                        content: Text(filename),
                        actions: [
                          TextButton(
                              onPressed: () => Navigator.pop(dialog, false),
                              child: Text(t('取消', 'Cancel'))),
                          FilledButton(
                              onPressed: () => Navigator.pop(dialog, true),
                              child: Text(t('导入', 'Import'))),
                        ],
                      ),
                    ) ==
                    true;
              });
              if (context.mounted &&
                  const {'imported', 'updated'}.contains(result['status'])) {
                container.read(syncDatabaseRevisionProvider.notifier).state++;
              }
              return result;
            case 'articles.capture':
              if (args.isNotEmpty) {
                throw const PluginScriptFailure('permission');
              }
              unawaited(showArticleCapturePage(context,
                  pluginId: pluginId, host: runtime.host));
              return {'opened': true};
            case 'privateLibrary.open':
              if (!privacy.active) {
                throw const PluginScriptFailure('permission');
              }
              unawaited(privacy.open(context,
                  optionsOwner: runtime.host.development ? runtime.host : null,
                  showPolicyOptions: !(ownerManifest?.capabilities
                          .contains(kLibraryPrivateControlCapability) ??
                      false)));
              return {'opened': true};
            case 'privateLibrary.state':
            case 'privateLibrary.updateOptions':
            case 'privateLibrary.selectBooks':
            case 'privateLibrary.setPrivate':
              return privateBridge!.call(method, args);
            case 'privateLibrary.lock':
              if (!privacy.active) {
                throw const PluginScriptFailure('permission');
              }
              privacy.lock();
              return {'locked': true};
            case 'library.list':
              final offset = args['offset'] ?? 0, limit = args['limit'] ?? 20;
              if (args.keys.any((key) => !{'offset', 'limit'}.contains(key)) ||
                  offset is! int ||
                  offset < 0 ||
                  offset > 10000 ||
                  limit is! int ||
                  limit < 1 ||
                  limit > 50) {
                throw const PluginScriptFailure('permission');
              }
              final books = await (selectBooks?.call() ??
                  bookDao.selectBooks(includeDeleted: false));
              if (!current() || !readable()) {
                throw const PluginScriptFailure('cancelled');
              }
              final selected = books
                  .where(privacy.canRead)
                  .skip(offset)
                  .take(limit)
                  .toList();
              exposedBooks.addAll(selected);
              if (selected.any(privacy.isPrivate)) privateDataUsed = true;
              if (!readable()) throw const PluginScriptFailure('cancelled');
              return selected.map(_summary).toList();
            case 'notes.save':
              final text = args['text'];
              if (args.length != 1 ||
                  text is! String ||
                  text.trim().isEmpty ||
                  text.length > 8000 ||
                  book == null ||
                  cfi.isEmpty ||
                  selection.trim().isEmpty) {
                throw const PluginScriptFailure('permission');
              }
              final confirmed = await showDialog<bool>(
                  context: context,
                  barrierColor: Colors.transparent,
                  builder: (dialog) => AlertDialog(
                        title: Text(t('保存为笔记？', 'Save as a note?')),
                        content:
                            SingleChildScrollView(child: SelectableText(text)),
                        actions: [
                          TextButton(
                              onPressed: () => Navigator.pop(dialog, false),
                              child: Text(t('取消', 'Cancel'))),
                          FilledButton(
                              onPressed: () => Navigator.pop(dialog, true),
                              child: Text(t('保存', 'Save'))),
                        ],
                      ));
              if (confirmed != true) return {'saved': false};
              if (!current() || !privacy.canRead(book!)) {
                throw const PluginScriptFailure('cancelled');
              }
              final notes =
                  await bookNoteDao.selectBookNoteByCfiAndBookId(cfi, book.id);
              if (!current() || !privacy.canRead(book!)) {
                throw const PluginScriptFailure('cancelled');
              }
              final existing = notes.isEmpty ? null : notes.last;
              final now = DateTime.now();
              final note = BookNote(
                  id: existing?.id,
                  bookId: book.id,
                  content: existing?.content ?? selection,
                  cfi: cfi,
                  chapter: existing?.chapter ?? chapter,
                  type: existing?.type ?? Prefs().annotationType,
                  color: existing?.color ?? Prefs().annotationColor,
                  readerNote: [
                    if (existing?.readerNote?.trim().isNotEmpty == true)
                      existing!.readerNote!,
                    text.trim()
                  ].join('\n\n'),
                  createTime: existing?.createTime ?? now,
                  updateTime: now);
              if (existing != null) note.inheritVersion(existing);
              final id = await bookNoteDao.save(note);
              onNoteCreated?.call(id);
              return {'saved': true, 'id': id};
          }
          throw const PluginScriptFailure('permission');
        });
    invocationActive = false;
    messenger?.hideCurrentSnackBar();
    if (!context.mounted || !readable()) return;
    final text = result['text'] as String? ?? '';
    if (text.isEmpty) return;
    final title = result['title'] as String? ??
        action.name.resolve(Localizations.localeOf(context).toLanguageTag());
    await showReaderPopup(context,
        dimContent: book != null,
        allowWindowAdjustment: book != null,
        compactChrome: true, builder: (popup) {
      resultRoute = ModalRoute.of(popup);
      resultNavigator = Navigator.of(popup);
      if (!readable()) {
        WidgetsBinding.instance.addPostFrameCallback((_) => dismissResult());
      }
      return AnimatedBuilder(
          animation: privacy,
          builder: (_, __) => !readable()
              ? const SizedBox.shrink()
              : Column(children: [
                  ListTile(
                      title: Text(title),
                      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                        IconButton(
                            tooltip: t('复制', 'Copy'),
                            icon: const Icon(Icons.copy_outlined),
                            onPressed: () => readable()
                                ? Clipboard.setData(ClipboardData(text: text))
                                : null),
                        IconButton(
                            tooltip: t('关闭', 'Close'),
                            icon: const Icon(Icons.close),
                            onPressed: () => Navigator.pop(popup)),
                      ])),
                  Expanded(
                      child: SingleChildScrollView(
                          padding: const EdgeInsets.all(16),
                          child: SelectableText(text))),
                ]));
    });
  } catch (error) {
    messenger?.hideCurrentSnackBar();
    if (!context.mounted) return;
    final code = error is PluginScriptFailure ? error.code : 'execution';
    final message = switch (code) {
      'cancelled' when privateBridge?.didCommit == true =>
        t('私密书籍已更新。', 'Private books updated.'),
      'cancelled' => t('插件任务已取消。', 'Plugin task cancelled.'),
      'busy' => t('插件正在运行，请稍后再试。', 'A plugin is running. Try again shortly.'),
      'stale' =>
        t('阅读位置已变化，请重新同步。', 'The reading position changed. Please sync again.'),
      'timeout' => t('插件运行超时，已停止。', 'Plugin timed out and was stopped.'),
      'permission' =>
        t('插件无法执行此操作。', 'This plugin cannot perform that action.'),
      // The package declares the capability; the user has not switched it on.
      // Offer the consent sheet right here rather than sending the reader to a
      // settings page — the plugin already failed, so the ask must be one tap.
      'denied' =>
        t('插件需要授权后才能继续。', 'This plugin needs your permission to continue.'),
      'size' ||
      'result' =>
        t('插件内容过大或结果无效。', 'Plugin input or result is invalid or too large.'),
      _ => t('插件未能运行，请检查插件是否已启用。',
          'Could not run the plugin. Check that it is enabled.'),
    };
    final offerPermission = code == 'denied' && context.mounted;
    messenger?.showSnackBar(SnackBar(
      content: Text(message),
      duration: Duration(seconds: offerPermission ? 10 : 4),
      action: !offerPermission
          ? null
          : SnackBarAction(
              label: t('去授权', 'Review'),
              onPressed: () async {
                bool canRequest() =>
                    context.mounted &&
                    readable() &&
                    identical(
                        runtime.host.manifestFor(pluginId), ownerManifest);
                if (!canRequest()) return;
                final pending = <String>[
                  for (final capability
                      in runtime.host.manifestFor(pluginId)?.capabilities ??
                          const <String>{})
                    if (isRuntimePermission(capability) &&
                        !runtime.host.hasPermission(pluginId, capability))
                      capability,
                ]..sort();
                final actionName = action.name
                    .resolve(Localizations.localeOf(context).toLanguageTag());
                final granted = await showPluginPermissionRequest(
                  context,
                  host: runtime.host,
                  pluginId: pluginId,
                  capabilities: pending,
                  reason: t('“$actionName” 需要这些权限才能运行。',
                      '“$actionName” needs these permissions to run.'),
                  isCurrent: canRequest,
                );
                if (!context.mounted || granted.isEmpty) return;
                ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
                    content: Text(t('权限已更新，请再次运行该动作。',
                        'Permissions updated. Run the action again.'))));
              },
            ),
    ));
  } finally {
    moonplus?.close();
    invocationActive = false;
    privateBridge?.dispose();
    runtime.host.removeListener(ownerChanged);
    privacy.removeListener(policyChanged);
  }
}

Map<String, Object?> _summary(Book book) => {
      'id': book.id,
      'title': book.title,
      'author': book.author,
      'format': p.extension(book.filePath).replaceFirst('.', '').toLowerCase()
    };
