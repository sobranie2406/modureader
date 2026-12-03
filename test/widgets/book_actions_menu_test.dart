import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:modu_reader/models/document_reading_mode.dart';
import 'package:modu_reader/service/book_player/document_reading_mode_store.dart';

import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/models/book.dart';
import 'package:modu_reader/models/tb_group.dart';
import 'package:modu_reader/models/tag.dart';
import 'package:modu_reader/providers/tags.dart';
import 'package:modu_reader/providers/book_list.dart';
import 'package:modu_reader/providers/sync.dart';
import 'package:modu_reader/models/sync_state_model.dart';
import 'package:modu_reader/enums/sync_direction.dart';
import 'package:modu_reader/page/home_page/bookshelf_page.dart';
import 'package:modu_reader/providers/tb_groups.dart';
import 'package:modu_reader/models/sync_status.dart';
import 'package:modu_reader/providers/sync_status.dart';
import 'package:modu_reader/providers/bookshelf_pins.dart';
import 'package:modu_reader/widgets/bookshelf/folder_pin_menu.dart';
import 'package:modu_reader/widgets/bookshelf/book_folder.dart';
import 'package:modu_reader/widgets/bookshelf/book_opened_folder.dart';
import 'package:modu_reader/service/knowledge/book_knowledge_index_service.dart';
import 'package:modu_reader/service/knowledge/knowledge_engine.dart';
import 'package:modu_reader/utils/get_path/get_base_path.dart';
import 'package:modu_reader/widgets/bookshelf/book_bottom_sheet.dart';
import 'package:modu_reader/widgets/bookshelf/book_item.dart';
import 'package:modu_reader/widgets/bookshelf/book_cover.dart';
import 'package:modu_reader/widgets/page_router/reader_cover_hero.dart';
import 'package:modu_reader/widgets/page_router/reading_route.dart';
import 'package:modu_reader/widgets/bookshelf/book_embedding_model_dialog.dart';
import 'package:modu_reader/widgets/common/container/filled_container.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:provider/provider.dart' as legacy;

class _Groups extends GroupDao {
  @override
  Future<List<TbGroup>> build() async => [const TbGroup(id: 42, name: '测试文件夹')];
}

class _IdleSync extends Notifier<SyncStateModel> implements Sync {
  @override
  SyncStateModel build() => const SyncStateModel(
      direction: SyncDirection.both,
      isSyncing: false,
      total: 0,
      count: 0,
      fileName: '');
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ShelfTags extends TagList {
  @override
  Future<List<Tag>> build() async => [];
}

class _ShelfBooks extends BookList {
  _ShelfBooks(this.books);
  final List<Book> books;
  List<int>? moved;
  String? createdName;
  int? destination;
  @override
  Future<List<List<Book>>> build() async => groupBooks(books);
  @override
  Future<void> moveBooksToFolder(Iterable<int> ids,
      {int? groupId, String? newFolderName}) async {
    moved = ids.toList();
    createdName = newFolderName;
    destination = groupId;
    state = AsyncData(groupBooks(books
        .map((book) => moved!.contains(book.id)
            ? book.copyWith(groupId: groupId ?? 42)
            : book)
        .toList()));
  }
}

class _SyncStatus extends SyncStatus {
  void syncing(bool active) {
    state = AsyncData(SyncStatusModel(
      localOnly: [],
      remoteOnly: [],
      both: active ? [] : [789],
      nonExistent: [],
      downloading: [],
      uploading: active ? [789] : [],
    ));
  }

  @override
  Future<SyncStatusModel> build() async => const SyncStatusModel(
        localOnly: [],
        remoteOnly: [],
        both: [],
        nonExistent: [],
        downloading: [],
        uploading: [],
      );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory temporary;
  late String oldPath;
  final book =
      Book.mock().copyWith(id: 789, title: '菜单测试书', filePath: 'file/menu.epub');
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Prefs().initPrefs();
    oldPath = documentPath;
    temporary = await Directory.systemTemp.createTemp('modu-book-menu-');
    documentPath = temporary.path;
    await Directory('${temporary.path}/file').create();
    await File(book.fileFullPath).writeAsString('测试书籍');
  });
  tearDown(() async {
    documentPath = oldPath;
    await temporary.delete(recursive: true);
  });

  Future<void> mount(WidgetTester tester,
      {bool bottom = false,
      bool folder = false,
      bool singleInFolder = false,
      bool shelf = false,
      bool selection = false,
      List<Book>? shelfBooks,
      GlobalKey? captureKey,
      void Function(Book, bool)? select}) async {
    await tester.runAsync(() async {
      await tester.pumpWidget(ProviderScope(
        overrides: [
          syncProvider.overrideWith(_IdleSync.new),
          syncStatusProvider.overrideWith(_SyncStatus.new),
          groupDaoProvider.overrideWith(_Groups.new),
          tagListProvider.overrideWith(_ShelfTags.new),
          bookListProvider.overrideWith(() => _ShelfBooks(shelfBooks ??
              [
                book.copyWith(groupId: folder ? 42 : 0),
                if (!folder || !singleInFolder)
                  book.copyWith(
                      id: 790,
                      groupId: folder ? 42 : 0,
                      coverPath: 'cover/second.png'),
              ])),
        ],
        child: legacy.ChangeNotifierProvider<Prefs>.value(
            value: Prefs(),
            child: StatefulBuilder(
                builder: (context, setState) => MaterialApp(
                      theme: captureKey == null
                          ? null
                          : ThemeData(
                              useMaterial3: true,
                              fontFamily: 'ShelfPreview',
                              colorScheme: ColorScheme.fromSeed(
                                  seedColor: const Color(0xFF38638A)),
                              scaffoldBackgroundColor: const Color(0xFFF2F2F7),
                            ),
                      locale: const Locale('zh'),
                      supportedLocales: L10n.supportedLocales,
                      localizationsDelegates: const [
                        L10n.delegate,
                        GlobalMaterialLocalizations.delegate,
                        GlobalWidgetsLocalizations.delegate,
                        GlobalCupertinoLocalizations.delegate
                      ],
                      home: shelf
                          ? RepaintBoundary(
                              key: captureKey,
                              child: const ColoredBox(
                                color: Color(0xFFF2F2F7),
                                child: BookshelfPage(),
                              ))
                          : Scaffold(
                              body: Center(
                                  child: bottom
                                      ? BookBottomSheet(book: book)
                                      : SizedBox(
                                          width: 160,
                                          height: 340,
                                          child: folder
                                              ? BookFolder(
                                                  books: [
                                                    book.copyWith(groupId: 42),
                                                    if (!singleInFolder)
                                                      book.copyWith(
                                                          id: 790,
                                                          groupId: 42,
                                                          coverPath:
                                                              'cover/second.png')
                                                  ],
                                                  selectionMode: selection,
                                                  onSelectionChanged:
                                                      (book, value) {
                                                    setState(
                                                        () => selection = true);
                                                    select?.call(book, value);
                                                  },
                                                )
                                              : BookItem(
                                                  book: book,
                                                  selectionMode: selection,
                                                  onSelectionChanged:
                                                      (book, value) {
                                                    setState(
                                                        () => selection = true);
                                                    select?.call(book, value);
                                                  })))),
                    ))),
      ));
      // Index badges read real file metadata; let that I/O complete outside the
      // widget test's fake clock before taking a menu snapshot.
      for (var i = 0; i < 3; i++) {
        await BookKnowledgeIndexService().hasIndex(book);
        await Future<void>.delayed(const Duration(milliseconds: 30));
        await tester.pump();
      }
    });
    await tester.pumpAndSettle();
  }

  for (final eink in [false, true]) {
    testWidgets('shelf search ink stays inside its rounded surface eink=$eink',
        (tester) async {
      Prefs().eInkMode = eink;
      await mount(tester, shelf: true, shelfBooks: []);
      final label = find.text(
          L10n.of(tester.element(find.byType(BookshelfPage)))
              .searchBooksOrNotes);
      final inkFinder =
          find.ancestor(of: label, matching: find.byType(InkWell)).first;
      final inkContext = tester.element(inkFinder);
      final ancestors = <Widget>[];
      inkContext.visitAncestorElements((element) {
        ancestors.add(element.widget);
        return element.widget is! FilledContainer;
      });
      expect(ancestors.whereType<FilledContainer>(), hasLength(1));
      expect(ancestors.whereType<ClipRSuperellipse>(), hasLength(1));
      expect(ancestors.whereType<Material>().single.type,
          MaterialType.transparency);
      final gesture = await tester.startGesture(tester.getCenter(label));
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull);
      await gesture.cancel();
      await tester.pumpAndSettle();
    });
  }

  List<BookAction> actions(WidgetTester tester) => tester
      .widgetList<PopupMenuItem<BookAction>>(
          find.byType(PopupMenuItem<BookAction>))
      .map((w) => w.value!)
      .toList();

  Future<void> openBookMenu(WidgetTester tester) async {
    if (find.byTooltip('书籍操作').evaluate().isEmpty) {
      await tester.longPress(find.byType(BookItem).first);
      await tester.pumpAndSettle();
      expect(find.byType(PopupMenuItem<BookAction>), findsNothing);
    }
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('书籍操作').first);
    await tester.pumpAndSettle();
  }

  testWidgets(
      'list toggle hides covers, remembers choice and retains batch actions',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    expect(Prefs().bookshelfListMode, false);
    await mount(tester, shelf: true);
    expect(find.byType(BookCover), findsWidgets);
    await tester.tap(find.byKey(const ValueKey('bookshelf-view-toggle')));
    await tester.pumpAndSettle();
    expect(Prefs().bookshelfListMode, true);
    expect(find.byKey(const ValueKey('bookshelf-list')), findsOneWidget);
    expect(find.byType(BookCover), findsNothing);
    expect(find.byTooltip('书籍操作'), findsNothing);
    await openBookMenu(tester);
    expect(actions(tester), BookAction.values.where((action) => ![BookAction.relink, BookAction.copyInternal, BookAction.removeDevice, BookAction.downloadInternal].contains(action)).toList());
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(find.byType(PopupMenuItem<BookAction>), findsNothing);
    expect(find.text('新建文件夹'), findsOneWidget);
    expect(find.text('移入文件夹'), findsOneWidget);
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消').last);
    await tester.pumpAndSettle();
    expect(find.byType(BookItem), findsNWidgets(2));
    await tester.tap(find.byTooltip('退出选择'));
    await tester.pumpAndSettle();
    await Prefs().initPrefs();
    expect(Prefs().bookshelfListMode, true);
    await tester.tap(find.byKey(const ValueKey('bookshelf-view-toggle')));
    await tester.pumpAndSettle();
    expect(find.byType(BookCover), findsWidgets);
    expect(Prefs().bookshelfListMode, false);
    expect(tester.takeException(), isNull);
  });

  testWidgets('list folders show names and counts without thumbnail previews',
      (tester) async {
    Prefs().bookshelfListMode = true;
    await mount(tester, shelf: true, shelfBooks: [
      book.copyWith(groupId: 42),
      book.copyWith(id: 790, groupId: 42),
    ]);
    expect(find.text('测试文件夹'), findsOneWidget);
    expect(find.text('2 本书'), findsOneWidget);
    expect(find.byType(BookCover), findsNothing);
    await tester.longPress(find.text('测试文件夹'));
    await tester.pumpAndSettle();
    expect(find.text('已选 2 本'), findsOneWidget);
    expect(find.byTooltip('文件夹操作'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  if (Platform.environment['MODU_SHELF_PREVIEW'] case final String output) {
    testWidgets('capture list and long-press preview with fictional books',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(420, 720));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      Prefs().bookshelfListMode = true;
      await tester.runAsync(() async {
        final font = FontLoader('ShelfPreview')
          ..addFont(File(Platform.environment['MODU_PREVIEW_FONT']!)
              .readAsBytes()
              .then(ByteData.sublistView));
        await font.load();
        final icons = FontLoader('MaterialIcons')
          ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
        await icons.load();
        final eva = FontLoader('packages/icons_plus/EvaIcons')
          ..addFont(
              rootBundle.load('packages/icons_plus/assets/fonts/EvaIcons.ttf'));
        await eva.load();
        const chunk = KnowledgeChunk(
            id: 'preview', bookId: '789', chapterId: '1', text: '山河笔记');
        await (await BookKnowledgeIndexService().storeFor(book))
            .save(KnowledgeIndexSnapshot(
          bookId: '789',
          contentHash: 'preview',
          chunks: [chunk],
          vectors: [
            VectorEntry(chunk: chunk, vector: [1, 0])
          ],
          embeddingMode: 'local',
          embeddingModelId: 'preview',
          embeddingDimensions: 2,
        ));
      });
      final key = GlobalKey();
      await mount(tester, shelf: true, captureKey: key, shelfBooks: [
        book.copyWith(title: '山河笔记', author: '林远', readingPercentage: .36),
        book.copyWith(
            id: 790,
            title: '城市漫游',
            author: '许青',
            readingPercentage: .72,
            filePath: 'file/city.pdf'),
        book.copyWith(
            id: 791,
            title: '时间里的微光',
            author: '陈夏',
            readingPercentage: .12,
            filePath: 'file/time.txt'),
        book.copyWith(
            id: 792,
            title: '沿途的风景',
            author: '江舟',
            readingPercentage: 0,
            filePath: 'file/wind.md'),
        book.copyWith(id: 793, groupId: 42),
        book.copyWith(id: 794, groupId: 42),
      ]);
      Future<void> capture(String suffix) async {
        await tester.pumpAndSettle();
        await tester.runAsync(() async {
          final boundary =
              key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          final image = await boundary.toImage(pixelRatio: 2);
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          await File('$output-$suffix.png')
              .writeAsBytes(data!.buffer.asUint8List());
          image.dispose();
        });
      }

      await capture('list');
      await tester.longPress(find.text('山河笔记'));
      await capture('selection');
      expect(find.text('已选 1 本'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  for (final createNew in [true, false]) {
    testWidgets('narrow bookshelf batch folder action create=$createNew',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await mount(tester, shelf: true);
      expect(find.widgetWithIcon(IconButton, Icons.checklist), findsOneWidget);
      await tester.tap(find.byTooltip('选择'));
      await tester.pumpAndSettle();
      expect(
          tester
              .widget<TextButton>(find.widgetWithText(TextButton, '新建文件夹'))
              .onPressed,
          isNull);
      await tester.tap(find.text('全选'));
      await tester.pumpAndSettle();
      expect(find.text('已选 2 本'), findsOneWidget);
      await tester.tap(find.text(createNew ? '新建文件夹' : '移入文件夹'));
      await tester.pumpAndSettle();
      if (createNew) {
        await tester.enterText(find.byType(TextField), '批量新建');
      } else {
        await tester.tap(find.text('测试文件夹'));
        await tester.pump();
      }
      await tester.tap(find.text(createNew ? '创建并移入' : '移入'));
      await tester.pumpAndSettle();
      final container =
          ProviderScope.containerOf(tester.element(find.byType(BookshelfPage)));
      final books = container.read(bookListProvider.notifier) as _ShelfBooks;
      expect(books.moved, [789, 790]);
      expect(createNew ? books.createdName : books.destination,
          createNew ? '批量新建' : 42);
      expect(find.byTooltip('选择'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
      'cover long press enters batch selection without a persistent sheet',
      (tester) async {
    await mount(tester, shelf: true);
    await tester.longPress(find.byType(BookItem).first);
    await tester.pumpAndSettle();
    expect(find.text('已选 1 本'), findsOneWidget);
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.byType(PopupMenuItem<BookAction>), findsNothing);
    await tester.tap(find.byType(BookItem).last);
    await tester.pumpAndSettle();
    expect(find.text('已选 2 本'), findsOneWidget);
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.text('已选 2 本'), findsOneWidget);
    expect(File(book.fileFullPath).existsSync(), isTrue);
    final context = tester.element(find.byType(BookshelfPage));
    await Navigator.of(context).maybePop();
    await tester.pumpAndSettle();
    expect(find.byTooltip('选择'), findsOneWidget);
    expect(find.byTooltip('书籍操作'), findsNothing);
    await openBookMenu(tester);
    expect(actions(tester), BookAction.values.where((action) => ![BookAction.relink, BookAction.copyInternal, BookAction.removeDevice, BookAction.downloadInternal].contains(action)).toList());
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(find.byType(PopupMenuItem<BookAction>), findsNothing);
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.all());

  testWidgets('folder books long press supports batch selection and cancel',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await mount(tester, folder: true);
    await tester.tap(find.byType(BookFolder));
    await tester.pumpAndSettle();
    await tester.longPress(find.byType(BookItem).first);
    await tester.pumpAndSettle();
    expect(find.text('已选 1 本'), findsOneWidget);
    await tester.tap(find.text('全选'));
    await tester.pumpAndSettle();
    expect(find.text('已选 2 本'), findsOneWidget);
    expect(find.text('新建文件夹'), findsOneWidget);
    expect(find.text('移入文件夹'), findsOneWidget);
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消').last);
    await tester.pumpAndSettle();
    expect(find.text('已选 2 本'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('书籍操作'), findsNothing);
    await openBookMenu(tester);
    expect(actions(tester), BookAction.values.where((action) => ![BookAction.relink, BookAction.copyInternal, BookAction.removeDevice, BookAction.downloadInternal].contains(action)).toList());
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(File(book.fileFullPath).existsSync(), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('one-book folder still opens as folder and exposes folder menu',
      (tester) async {
    await mount(tester, folder: true, singleInFolder: true);
    expect(find.text('测试文件夹'), findsOneWidget);
    expect(find.byTooltip('文件夹操作'), findsNothing);
    expect(find.byType(BookItem), findsNothing);
    await tester.tap(find.byType(BookFolder));
    await tester.pumpAndSettle();
    expect(find.byType(BookOpenedFolder), findsOneWidget);
    expect(find.byType(BookItem), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final eink in [false, true]) {
    testWidgets(
        'folder cover flies to reader and returns to folder; eink=$eink',
        (tester) async {
      Prefs().eInkMode = eink;
      await mount(tester, folder: true);
      await tester.tap(find.byType(BookFolder));
      await tester.pumpAndSettle();
      final context = tester.element(find.byType(BookItem).first);
      final folderRoute = ModalRoute.of(context)!;
      expect(folderRoute, isA<PageRoute<void>>());
      expect(folderRoute.barrierDismissible, true);
      if (eink) expect(folderRoute.transitionDuration, Duration.zero);
      final navigator = Navigator.of(context);
      navigator.push(readingRoute<void>(
        animate: Prefs().openBookAnimation,
        builder: (_) => ReaderCoverHero(
          tag: book.coverFullPath,
          cover: const Text('flying folder cover'),
          child: const Scaffold(body: Text('reader body')),
        ),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('flying folder cover'),
          eink ? findsNothing : findsOneWidget);
      await tester.pumpAndSettle();
      navigator.pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('flying folder cover'),
          eink ? findsNothing : findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.byType(BookOpenedFolder), findsOneWidget);
      // Modal dismissal still works after returning from the reader.
      await tester.tapAt(const Offset(2, 2));
      await tester.pumpAndSettle();
      expect(find.byType(BookOpenedFolder), findsNothing);
      expect(tester.takeException(), isNull);
    },
        variant: TargetPlatformVariant(
            {TargetPlatform.android, TargetPlatform.iOS}));
  }

  testWidgets('folder tile long press selects and reveals the pin menu',
      (tester) async {
    await mount(tester, folder: true);
    void expectTranslucentCoverMenu(IconData icon) {
      final menu = find.byType(FolderPinMenu);
      final decoration = tester.widget<DecoratedBox>(find.descendant(
        of: menu,
        matching: find.byType(DecoratedBox),
      ));
      expect((decoration.decoration as BoxDecoration).color,
          Colors.black.withAlpha(150));
      expect(tester.getSize(menu), const Size(28, 28));
      final iconWidget = tester.widget<Icon>(find.descendant(
        of: menu,
        matching: find.byIcon(icon),
      ));
      expect(iconWidget.color, Colors.white);
      expect(iconWidget.size, 18);
    }

    expect(find.byTooltip('文件夹操作'), findsNothing);
    await tester.longPress(find.byType(BookFolder));
    await tester.pumpAndSettle();
    expect(find.text('置顶'), findsNothing);
    expectTranslucentCoverMenu(Icons.more_vert);
    await tester.tap(find.byTooltip('文件夹操作'));
    await tester.pumpAndSettle();
    expect(find.text('置顶'), findsOneWidget);
    await tester.tap(find.text('置顶'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.push_pin), findsOneWidget);
    expectTranslucentCoverMenu(Icons.push_pin);
    await tester.tap(find.byTooltip('文件夹操作'));
    await tester.pumpAndSettle();
    expect(find.text('取消置顶'), findsOneWidget);
    await tester.tap(find.text('取消置顶'));
    await tester.pumpAndSettle();
    var selected = 0;
    await mount(tester, folder: true, selection: true, select: (_, value) {
      if (value) selected++;
    });
    expect(find.byTooltip('文件夹操作'), findsOneWidget);
    await tester.tap(find.byType(BookFolder));
    await tester.pumpAndSettle();
    expect(selected, 2);
    expect(tester.takeException(), isNull);
  });

  for (final platform in [
    TargetPlatform.android,
    TargetPlatform.iOS,
    TargetPlatform.windows,
    TargetPlatform.macOS
  ]) {
    testWidgets(
        '$platform: open menu remains actionable through sync start and completion',
        (tester) async {
      debugDefaultTargetPlatformOverride = platform;
      try {
        await mount(tester);
        final container =
            ProviderScope.containerOf(tester.element(find.byType(BookItem)));
        final status =
            container.read(syncStatusProvider.notifier) as _SyncStatus;
        await openBookMenu(tester);
        await tester.pumpAndSettle();
        status.syncing(true);
        await tester.pump();
        status.syncing(false);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('book-action-vectorModel')));
        await tester.pumpAndSettle();
        expect(find.byType(BookEmbeddingModelDialog), findsOneWidget);
        await tester.tap(find.text('关闭'));
        await tester.pumpAndSettle();
        expect(find.byType(BookEmbeddingModelDialog), findsNothing);
        expect(tester.takeException(), isNull);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }

  testWidgets('editing cover dots and drag bottom bar share all actions',
      (tester) async {
    await mount(tester);
    await openBookMenu(tester);
    await tester.pumpAndSettle();
    expect(actions(tester), BookAction.values.where((action) => ![BookAction.relink, BookAction.copyInternal, BookAction.removeDevice, BookAction.downloadInternal].contains(action)).toList());
    final labels = tester
        .widgetList<PopupMenuItem<BookAction>>(
            find.byType(PopupMenuItem<BookAction>))
        .map((w) => ((w.child as ListTile).title as Text).data)
        .toList();
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    await tester.longPress(find.byType(BookItem));
    await tester.pumpAndSettle();
    expect(actions(tester), isEmpty);
    await openBookMenu(tester);
    expect(actions(tester), BookAction.values.where((action) => ![BookAction.relink, BookAction.copyInternal, BookAction.removeDevice, BookAction.downloadInternal].contains(action)).toList());
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    await mount(tester, bottom: true);
    await openBookMenu(tester);
    await tester.pumpAndSettle();
    expect(actions(tester), BookAction.values.where((action) => ![BookAction.relink, BookAction.copyInternal, BookAction.removeDevice, BookAction.downloadInternal].contains(action)).toList());
    expect(
        tester
            .widgetList<PopupMenuItem<BookAction>>(
                find.byType(PopupMenuItem<BookAction>))
            .map((w) => ((w.child as ListTile).title as Text).data)
            .toList(),
        labels);
    expect(find.textContaining('更多操作（'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('book menu toggles persistent pin without changing reading data',
      (tester) async {
    await mount(tester);
    final position = book.lastReadPosition;
    final time = book.updateTime;
    final container =
        ProviderScope.containerOf(tester.element(find.byType(BookItem)));
    await openBookMenu(tester);
    await tester.pumpAndSettle();
    expect(find.text('置顶'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('book-action-pin')));
    await tester.pumpAndSettle();
    expect(container.read(bookshelfPinsProvider), contains(bookPinKey(book)));
    expect(book.lastReadPosition, position);
    expect(book.updateTime, time);
    await openBookMenu(tester);
    await tester.pumpAndSettle();
    expect(find.text('取消置顶'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('book-action-pin')));
    await tester.pumpAndSettle();
    expect(container.read(bookshelfPinsProvider),
        isNot(contains(bookPinKey(book))));
    expect(tester.takeException(), isNull);
  });
  testWidgets(
      'book menu can set scanned mode and restore standard without changing progress',
      (tester) async {
    await mount(tester);
    final position = book.lastReadPosition;
    final store = DocumentReadingModeStore(Prefs().prefs);
    await openBookMenu(tester);
    await tester.pumpAndSettle();
    expect(find.text('设为扫描图片书籍'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('book-action-scanned')));
    await tester.pumpAndSettle();
    expect(store.read(book), DocumentReadingMode.imageEpub);
    await openBookMenu(tester);
    await tester.pumpAndSettle();
    expect(find.text('恢复普通书籍阅读'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('book-action-scanned')));
    await tester.pumpAndSettle();
    expect(store.read(book), DocumentReadingMode.standard);
    expect(book.lastReadPosition, position);
    expect(tester.takeException(), isNull);
  });

  testWidgets('folder menu can pin and unpin independently of a book',
      (tester) async {
    await tester.pumpWidget(ProviderScope(
        child: MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: L10n.supportedLocales,
      localizationsDelegates: const [
        L10n.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate
      ],
      home: const Scaffold(body: FolderPinMenu(groupId: 789)),
    )));
    await tester.pumpAndSettle();
    final container =
        ProviderScope.containerOf(tester.element(find.byType(FolderPinMenu)));
    await tester.tap(find.byTooltip('文件夹操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('置顶'));
    await tester.pumpAndSettle();
    expect(container.read(bookshelfPinsProvider), {folderPinKey(789)});
    await tester.tap(find.byTooltip('文件夹操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消置顶'));
    await tester.pumpAndSettle();
    expect(container.read(bookshelfPinsProvider), isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'index status and unavailable file operations are consistent in both entrances',
      (tester) async {
    const chunk = KnowledgeChunk(
        id: 'chunk', bookId: '789', chapterId: '1', text: '测试书籍');
    await tester.runAsync(() async =>
        (await BookKnowledgeIndexService().storeFor(book))
            .save(KnowledgeIndexSnapshot(
          bookId: '789',
          contentHash: 'fixture',
          chunks: [chunk],
          vectors: [
            VectorEntry(chunk: chunk, vector: [1, 0])
          ],
          embeddingMode: 'local',
          embeddingModelId: 'fixture',
          embeddingDimensions: 2,
        )));
    expect(
        await tester.runAsync(() => BookKnowledgeIndexService().hasIndex(book)),
        isTrue);
    for (final bottom in [false, true]) {
      // Mount the editable menu before awaiting its real index metadata.
      await mount(tester, bottom: bottom, selection: true);
      await openBookMenu(tester);
      await tester.pumpAndSettle();
      expect(find.text('重新向量化'), findsOneWidget,
          reason:
              'bottom=$bottom; ${tester.widgetList<Text>(find.byType(Text)).map((w) => w.data).toList()}');
      expect(
          tester
              .widget<PopupMenuItem<BookAction>>(
                  find.byKey(const ValueKey('book-action-release')))
              .enabled,
          isFalse);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
    }
    File(book.fileFullPath).deleteSync();
    for (final bottom in [false, true]) {
      await mount(tester, bottom: bottom, selection: true);
      await openBookMenu(tester);
      await tester.pumpAndSettle();
      expect(
          tester
              .widget<PopupMenuItem<BookAction>>(
                  find.byKey(const ValueKey('book-action-share')))
              .enabled,
          isFalse);
      expect(
          tester
              .widget<PopupMenuItem<BookAction>>(
                  find.byKey(const ValueKey('book-action-release')))
              .enabled,
          isFalse);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
    }
  });

  testWidgets('selection-mode long press selects instead of opening actions',
      (tester) async {
    var selected = false;
    await mount(tester,
        selection: true, select: (_, value) => selected = value);
    await tester.longPress(find.byType(BookItem));
    await tester.pumpAndSettle();
    expect(selected, isTrue);
    expect(find.byType(PopupMenuItem<BookAction>), findsNothing);
  });

  testWidgets('delete requires confirmation and cancel preserves the book',
      (tester) async {
    await mount(tester);
    await openBookMenu(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('book-action-delete')));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(File(book.fileFullPath).existsSync(), isTrue);
    expect(find.byType(BookItem), findsOneWidget);
  });
}
