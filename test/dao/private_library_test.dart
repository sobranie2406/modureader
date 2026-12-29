import 'dart:io';
import 'package:modu_reader/main.dart' show navigatorKey;
import 'package:flutter/material.dart';
import 'package:modu_reader/page/search/search_page.dart';
import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/providers/bookmark.dart';
import 'package:modu_reader/models/bookmark.dart';
import 'package:modu_reader/providers/search.dart';
import 'package:modu_reader/widgets/reading_page/widgets/bookmark.dart';
import 'package:modu_reader/widgets/book_notes/book_notes_list.dart';
import 'package:modu_reader/widgets/book_notes/book_note_tile.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/dao/database.dart';
import 'package:modu_reader/dao/book.dart';
import 'package:modu_reader/dao/book_note.dart';
import 'package:modu_reader/dao/reading_time.dart';
import 'package:modu_reader/dao/search_repository.dart';
import 'package:modu_reader/models/book.dart';
import 'package:modu_reader/providers/book_list.dart';
import 'package:modu_reader/providers/ai_history.dart';
import 'package:modu_reader/providers/ai_chat.dart';
import 'package:modu_reader/service/ai/ai_history.dart';
import 'package:modu_reader/service/ai/reading_request_snapshot.dart';
import 'package:modu_reader/service/ai/reading_skill_execution.dart';
import 'package:langchain_core/chat_models.dart';
import 'package:modu_reader/service/private_library.dart';
import 'package:modu_reader/service/plugins/plugin_host_api.dart';
import 'package:modu_reader/service/plugins/plugin_script_runtime.dart';
import 'package:modu_reader/service/statistic/reading_insights.dart';
import 'package:modu_reader/service/ai/tools/repository/books_repository.dart';
import 'package:modu_reader/service/ai/tools/repository/notes_repository.dart';
import 'package:modu_reader/service/ai/tools/repository/reading_history_repository.dart';
import 'package:modu_reader/service/sync/row_sync_store.dart';
import 'package:modu_reader/utils/get_path/get_base_path.dart';
import '../service/sync/row_sync_test.dart' show bookRow;

class _Paths extends PathProviderPlatform {
  _Paths(this.root);
  final String root;
  @override
  Future<String?> getApplicationCachePath() async => '$root/cache';
  @override
  Future<String?> getApplicationDocumentsPath() async => root;
  @override
  Future<String?> getApplicationSupportPath() async => root;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  final library = PrivateLibrary.instance;
  late Directory root;
  late PathProviderPlatform oldPaths;
  late String oldDocumentPath;
  late Book secret;
  setUp(() async {
    await DBHelper.close();
    root = await Directory.systemTemp.createTemp('modu-private-dao-');
    oldPaths = PathProviderPlatform.instance;
    oldDocumentPath = documentPath;
    PathProviderPlatform.instance = _Paths(root.path);
    SharedPreferences.setMockInitialValues({});
    await Prefs().initPrefs();
    await initBasePath();
    final db = await DBHelper().database;
    await db.insert(
        'tb_books', {...bookRow(1, md5: 'public'), 'title': 'Public book'});
    await db.insert(
        'tb_books', {...bookRow(2, md5: 'private'), 'title': 'Private book'});
    for (final id in [1, 2]) {
      await db.insert('tb_notes', {
        'book_id': id,
        'content': 'Matching note $id',
        'cfi': 'epubcfi(/6/2)',
        'chapter': 'Chapter',
        'type': 'highlight',
        'color': 'FFFF00',
        'create_time': '2026-11-01',
        'update_time': '2026-11-0$id'
      });
      await readingTimeDao.insertReadingSession(
          bookId: id, readingTime: id * 60, startedAt: DateTime(2026, 11, id));
    }
    secret = await bookDao.selectBookById(2);
    library.setPluginActive(true);
    await library.unlock();
    await library.setBooksPrivate([secret], true);
    library.lock();
  });
  tearDown(() async {
    library.setPluginActive(false);
    await DBHelper.close();
    PathProviderPlatform.instance = oldPaths;
    documentPath = oldDocumentPath;
    await root.delete(recursive: true);
  });

  test(
      'bookmark search excludes locked books and preserves a co-located highlight',
      () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final now = DateTime.now();
    final draft = BookmarkModel(
        bookId: 1,
        content: 'Matching bookmark',
        cfi: 'epubcfi(/6/2)',
        chapter: 'Chapter',
        percentage: .25,
        createTime: now,
        updateTime: now);
    await container.read(bookmarkProvider(1).future);
    final provider = container.read(bookmarkProvider(1).notifier);
    final saved = await provider.addBookmark(draft);
    saved.readerNote = 'Matching comment';
    saved.color = 'FF0000';
    await bookNoteDao.updateBookNoteById(saved);
    final duplicate = await provider.addBookmark(draft);
    expect(duplicate.id, saved.id);
    expect(duplicate.readerNote, saved.readerNote);
    expect(duplicate.bookmarkPercentage, .25);
    await container
        .read(bookmarkProvider(2).notifier)
        .addBookmark(draft.copyWith(bookId: 2));
    final result = await const SearchRepository().search('Matching',
        includeBooks: false, includeNotes: false, includeBookmarks: true);
    expect(result.noteGroups.single.notes.single.id, saved.id);
    expect(result.noteGroups.single.notes.single.color, 'FF0000');
    final notes = await const SearchRepository()
        .search('Matching', includeBooks: false, includeBookmarks: false);
    expect(notes.noteGroups.single.notes.single.type, 'highlight');
    final both = await const SearchRepository().search('Matching');
    expect(both.noteGroups.single.notes.map((note) => note.type),
        unorderedEquals(['highlight', 'bookmark']));
    final booksOnly =
        await const SearchRepository().search('Matching', includeNotes: false);
    expect(booksOnly.noteGroups, isEmpty);
    final mark =
        (await bookNoteDao.selectBookNoteByCfiAndBookId(saved.cfi, 1)).single;
    expect(mark.type, 'highlight');
    expect(await bookNoteDao.deletePlainMark(1, mark.id!, mark.cfi), isTrue);
    expect((await bookNoteDao.selectBookNotesByBookId(1)).single.id, saved.id);
    mark.id = null;
    await bookNoteDao.save(mark);
    await provider.removeBookmark(cfi: saved.cfi);
    expect((await bookNoteDao.selectBookNotesByBookId(1)).single.type,
        'highlight');
  });

  testWidgets('PDF add, edit, filter, navigate and search by bookmark comment',
      (t) async {
    await t.binding.setSurfaceSize(const Size(360, 640));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final c = ProviderContainer();
    addTearDown(c.dispose);
    late Book book;
    late int id;
    await t.runAsync(() async {
      final db = await DBHelper().database;
      await db.update('tb_books', {'file_path': 'file/sample.pdf'},
          where: 'id=1');
      await db.update('tb_notes', {'chapter': '地貌'}, where: 'book_id=1');
      book = await bookDao.selectBookById(1);
      final now = DateTime.now();
      final note = await c.read(bookmarkProvider(1).notifier).addBookmark(
          BookmarkModel(
              bookId: 1,
              content: '第 25 页',
              chapter: '地貌',
              cfi: 'epubcfi(/6/50)',
              percentage: .25,
              createTime: now,
              updateTime: now));
      id = note.id!;
      await c.read(bookmarkProvider(1).future);
    });
    Widget app(Widget home) => UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
            navigatorKey: navigatorKey,
            locale: const Locale('zh'),
            localizationsDelegates: L10n.localizationsDelegates,
            supportedLocales: L10n.supportedLocales,
            home: home));
    Future<void> waitFor(Finder target) async {
      for (int i = 0; i < 60 && target.evaluate().isEmpty; i++) {
        await t.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        });
        await t.pump(const Duration(milliseconds: 60));
      }
      expect(target, findsOneWidget);
      await t.pumpAndSettle();
    }

    String? jumped;
    await t.pumpWidget(app(Scaffold(
        body: Consumer(
            builder: (context, ref, _) => Column(children: [
                  TextButton(
                      onPressed: () => BookNotesList.bookmarkSaved(context, ref,
                          book, c.read(bookmarkProvider(1)).requireValue.single,
                          edit: false),
                      child: const Text('add')),
                  Expanded(
                      child: BookmarkWidget(
                          book: book, onNavigate: (value) => jumped = value)),
                ])))));
    await t.pumpAndSettle();
    await t.tap(find.text('add'));
    await t.pumpAndSettle();
    await t.tap(find.text('编辑'));
    await t.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    await t.enterText(
        find.descendant(
            of: find.byType(AlertDialog), matching: find.byType(TextField)),
        '古代地理勘误');
    await t.tap(find.byTooltip('红色').last);
    await t.tap(find.text('保存'));
    await waitFor(find.descendant(
        of: find.byType(BookmarkItem), matching: find.text('古代地理勘误')));
    expect(find.text('25.00%'), findsOneWidget);
    expect(c.read(bookmarkProvider(1)).requireValue.single.color, 'FF0000');
    await t.ensureVisible(find.byTooltip('蓝色'));
    await t.tap(find.byTooltip('蓝色'));
    await t.pump();
    expect(find.byType(BookmarkItem), findsNothing);
    await t.ensureVisible(find.byTooltip('红色'));
    await t.tap(find.byTooltip('红色'));
    for (final term in ['无匹配', '地貌', '25', '地理勘误']) {
      await t.enterText(find.byType(TextField), term);
      await t.pump();
      expect(find.byType(BookmarkItem),
          term == '无匹配' ? findsNothing : findsOneWidget);
    }
    await t.tap(find.text('古代地理勘误'));
    expect(jumped, 'epubcfi(/6/50)');
    await t.pumpWidget(app(const SearchPage()));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), '地理勘误');
    await t.pump(const Duration(milliseconds: 330));
    await waitFor(find.text('古代地理勘误'));
    expect(
        c
            .read(searchResultProvider(null))
            .requireValue
            .noteGroups
            .single
            .notes
            .single
            .id,
        id);
    expect(
        find.byKey(const ValueKey('search-section-bookmarks')), findsOneWidget);
    await t.enterText(find.byType(TextField), '地貌');
    await t.pump(const Duration(milliseconds: 330));
    await waitFor(find.text('Matching note 1'));
    final tiles = find.byType(BookNoteTile);
    expect(t.widgetList<BookNoteTile>(tiles).map((tile) => tile.note.type),
        ['highlight', 'bookmark']);
    await t.tap(find.byKey(const ValueKey('search-scope-notes')));
    await t.pump();
    await waitFor(find.text('古代地理勘误'));
    expect(find.byKey(const ValueKey('search-section-notes')), findsNothing);
    await t.pumpWidget(const SizedBox.shrink());
  });

  test('plugin-wide queries exclude private data even when unlocked', () async {
    final api = PluginHostApi(
        pluginId: 'com.example.privacy-test',
        services: const PluginHostServices());
    final db = await DBHelper().database;
    for (final id in [1, 2]) {
      await db.insert('tb_groups', {'id': id, 'name': 'Folder $id'});
      await db.update('tb_books', {'group_id': id},
          where: 'id = ?', whereArgs: [id]);
      await readingTimeDao.insertReadingSession(
          bookId: id,
          readingTime: id * 40,
          startedAt: DateTime.now().subtract(const Duration(minutes: 5)));
    }
    await db.insert('tb_groups', {'id': 3, 'name': 'Empty folder'});
    await db
        .insert('tb_groups', {'id': 4, 'name': 'Hidden child', 'parent_id': 2});
    await library.unlock();

    final groups = await api.call('library.groups', {}) as List;
    final groupIds = groups.map((group) => (group as Map)['id']);
    expect(groupIds, containsAll([1, 3]));
    expect(groupIds, isNot(contains(2)));
    expect(groupIds, isNot(contains(4)));
    final matches = await api.call('search.library', {'query': 'book'}) as Map;
    expect((matches['books'] as List).map((book) => (book as Map)['id']), [1]);
    final notes = await api.call('notes.list', {}) as List;
    expect(notes.map((note) => (note as Map)['bookId']), [1]);
    final stats = await api.call('reading.stats', {'days': 1}) as Map;
    expect(stats['totalSeconds'], 40);
    final history = await api.call('reading.history', {}) as List;
    expect(history.every((entry) => (entry as Map)['bookId'] == 1), isTrue);

    final denied = throwsA(isA<PluginScriptFailure>()
        .having((error) => error.code, 'code', 'permission'));
    await expectLater(api.call('library.tags', {'bookId': 2}), denied);
    await expectLater(
        api.call('library.move', {
          'bookIds': [1],
          'groupId': 2
        }),
        denied);
    expect(
        await api.call('library.move', {
          'bookIds': [1],
          'groupId': 3
        }),
        {'moved': 1});
  });

  test('shelf policy refreshes on unlock while raw sync keeps every book',
      () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(
        (await container.read(bookListProvider.future))
            .expand((b) => b)
            .map((b) => b.id),
        [1]);
    expect(await bookDao.selectNotDeleteBooks(), hasLength(2));
    expect(await bookDao.selectBooks(), hasLength(2));
    await library.unlock();
    expect((await container.read(bookListProvider.future)).expand((b) => b),
        hasLength(2));
    await library.setOptions(privateOnly: true);
    expect(
        (await container.read(bookListProvider.future))
            .expand((b) => b)
            .single
            .id,
        2);
    library.lock();
    expect(
        (await container.read(bookListProvider.future))
            .expand((b) => b)
            .single
            .id,
        1);
  });

  test('reading plugins get a sampled identity and a one-use position receipt',
      () async {
    final db = await DBHelper().database;
    await db.update('tb_books', {'file_path': 'file/public.pdf'},
        where: 'id = ?', whereArgs: [1]);
    final book = await bookDao.selectBookById(1);
    final file = File(book.fileFullPath);
    await file.writeAsBytes(
        List.generate(4101, (index) => (index ^ (index >> 8)) & 0xff));
    late int appliedPage;
    var currentPage = 2;
    final api = PluginHostApi(
      pluginId: 'com.example.position',
      services: PluginHostServices(
        reader: PluginReaderSnapshot(
          book: book,
          chapter: '',
          isCurrent: () => true,
          readingPosition: () async => PluginReadingPosition(
              position: 'epubcfi(/6/${2 * currentPage})',
              percentage: currentPage / 10,
              revision: 'native-position',
              updatedAtMs: 1700000000000,
              page: currentPage,
              pageCount: 10),
          applyReadingPosition: (expected,
              {required isCurrent, page, cfi, percentage}) async {
            expect(isCurrent(), isTrue);
            expect(expected.revision, 'native-position');
            appliedPage = page!;
          },
        ),
      ),
    );
    final result = await api.call('reading.position', {}) as Map;
    expect(result, {
      'format': 'pdf',
      'fingerprint': '16fd62089bc41e460b9ab4f9e098a6ef',
      'position': 'epubcfi(/6/4)',
      'percentage': .2,
      'updatedAtMs': 1700000000000,
      'page': 2,
      'pageCount': 10,
      'revision': isA<String>(),
    });
    final originalRevision = result['revision'];
    expect((await api.call('reading.position', {}) as Map)['revision'],
        originalRevision);
    currentPage = 3;
    final revised = await api.call('reading.position', {}) as Map;
    final revision = revised['revision'];
    expect(revision, isNot(originalRevision));
    await expectLater(
        api.call(
            'reading.applyPosition', {'revision': originalRevision, 'page': 8}),
        throwsA(
            isA<PluginScriptFailure>().having((e) => e.code, 'code', 'stale')));
    final args = {'revision': revision, 'page': 8};
    await expectLater(
        api.call('reading.applyPosition', {'revision': revision, 'page': 11}),
        throwsA(isA<PluginScriptFailure>()
            .having((e) => e.code, 'code', 'permission')));
    expect(await api.call('reading.applyPosition', args), {'applied': true});
    expect(appliedPage, 8);
    await expectLater(
        api.call('reading.applyPosition', args),
        throwsA(
            isA<PluginScriptFailure>().having((e) => e.code, 'code', 'stale')));
  });

  test('reading plugin positions exclude a private book while unlocked',
      () async {
    await library.unlock();
    final book = await bookDao.selectBookById(2);
    final api = PluginHostApi(
      pluginId: 'com.example.position',
      services: PluginHostServices(
        reader: PluginReaderSnapshot(
          book: book,
          chapter: '',
          isCurrent: () => true,
          readingPosition: () async => throw StateError('Private book read'),
          applyReadingPosition: (expected,
                  {required isCurrent, page, cfi, percentage}) async =>
              throw StateError('Private book write'),
        ),
      ),
    );
    final denied = throwsA(
        isA<PluginScriptFailure>().having((e) => e.code, 'code', 'permission'));
    await expectLater(api.call('reading.position', {}), denied);
    await expectLater(
        api.call('reading.applyPosition', {'revision': '1', 'percentage': .5}),
        denied);
  });

  test(
      'protected AI history remains on disk and lock clears restored book content',
      () async {
    const id = 'existing-conversation';
    final entry = AiChatHistoryEntry(
        id: id,
        scope: 'knowledge',
        serviceId: 'fake',
        model: 'fake',
        createdAt: 1,
        updatedAt: 1,
        messages: [ChatMessage.ai('PRIVATE ANSWER')],
        completed: true);
    await AiHistoryStore.upsertEntry(entry);
    await AiHistoryStore.upsertEntry(AiChatHistoryEntry(
        id: 'legacy-without-book-id',
        scope: 'library',
        serviceId: 'fake',
        model: 'fake',
        createdAt: 1,
        updatedAt: 1,
        messages: [ChatMessage.ai('UNATTRIBUTED ANSWER')],
        completed: true));
    await AiHistoryStore.upsertEntry(AiChatHistoryEntry(
        id: 'public-conversation',
        scope: 'reader',
        serviceId: 'fake',
        model: 'fake',
        createdAt: 2,
        updatedAt: 2,
        messages: [ChatMessage.ai('PUBLIC ANSWER')],
        completed: true,
        readingRequest: ReadingRequestSnapshot(
            bookId: 1,
            request: ReadingSkillRequest(
                messages: [ChatMessage.humanText('Public question')],
                useAgent: false))));
    await library.unlock();
    await library.protectHistory(id);
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await container.read(aiHistoryProvider.notifier).refresh();
    expect(container.read(aiHistoryProvider).value, hasLength(3));
    library.lock();
    await container.read(aiHistoryProvider.notifier).refresh();
    expect(container.read(aiHistoryProvider).value!.single.id,
        'public-conversation');
    expect(await AiHistoryStore.readHistory(), hasLength(3));
    await library.unlock();
    await container.read(aiHistoryProvider.notifier).refresh();
    expect(container.read(aiHistoryProvider).value, hasLength(3));
    await container.read(aiChatProvider(AiChatScope.knowledge).future);
    final chat = container.read(aiChatProvider(AiChatScope.knowledge).notifier);
    chat.loadHistoryEntry(entry);
    library.lock();
    expect(
        container.read(aiChatProvider(AiChatScope.knowledge)).value, isEmpty);
    expect(await AiHistoryStore.readHistory(), hasLength(3));
  });

  test('search, note lists, counts and random selection exclude locked books',
      () async {
    final result = await const SearchRepository().search('book');
    expect(result.books.map((b) => b.id), [1]);
    final notes = await const SearchRepository().search('Matching');
    expect(notes.noteGroups.map((g) => g.book.id), [1]);
    expect(await bookNoteDao.selectBookNotesByBookId(2), isEmpty);
    expect((await bookNoteDao.selectAllBookIdAndNotes()).single['bookId'], 1);
    expect(await bookNoteDao.selectNumberOfNotesAndBooks(),
        {'numberOfNotes': 1, 'numberOfBooks': 1});
    expect((await bookNoteDao.selectRandomNote())!.bookId, 1);
    expect(
        (await bookNoteDao.searchBookNotesAdvanced(
                keyword: 'Matching', limit: 1))
            .single
            .bookId,
        1);
  });

  test('reading history and insights filter before limit and aggregation',
      () async {
    expect(
        (await readingTimeDao.queryReadingHistory(limit: 1)).single.bookId, 1);
    expect((await readingTimeDao.selectLatestReadingRecord())!['book_id'], 1);
    expect(await readingTimeDao.selectTotalReadingTime(), 60);
    expect(
        (await readingTimeDao.selectBookReadingTimeOfAll())
            .single
            .keys
            .single
            .id,
        1);
    final insights = await ReadingInsights.load(await DBHelper().database,
        now: DateTime(2026, 11, 3));
    expect(insights.totalSeconds, 60);
  });

  test('AI book, note and history repositories cannot bypass the same policy',
      () async {
    expect((await const BooksRepository().searchBooks(limit: 1)).single.book.id,
        1);
    expect(await const BooksRepository().fetchByIds([2]), isEmpty);
    expect((await const NotesRepository().searchNotes(limit: 1)).single.book.id,
        1);
    expect(
        (await const ReadingHistoryRepository().fetchHistory(limit: 1))
            .single
            .book
            .id,
        1);
    await library.unlock();
    final cached =
        (await const BooksRepository().searchBooks(keyword: 'Private')).single;
    library.lock();
    expect(cached.toMap, throwsStateError);
  });

  test('privacy does not alter row sync schema or remove synchronized data',
      () async {
    final db = await DBHelper().database;
    final before =
        (await RowSyncStore(db).snapshot()).map((r) => r.toMap()).toList();
    expect(before.where((r) => r['kind'] == 'book'), hasLength(2));
    await bookDao.selectNotDeleteBooks(visibleOnly: true);
    await bookNoteDao.searchBookNotesAdvanced(keyword: 'Matching');
    await readingTimeDao.queryReadingHistory();
    expect((await RowSyncStore(db).snapshot()).map((r) => r.toMap()).toList(),
        before);
    expect(
        (await db.rawQuery('PRAGMA table_info(tb_books)'))
            .map((r) => r['name']),
        isNot(contains('is_private')));
  });
}
