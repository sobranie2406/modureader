import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/dao/book.dart';
import 'package:modu_reader/dao/database.dart';
import 'package:modu_reader/enums/reading_status.dart';
import 'package:modu_reader/enums/sync_direction.dart';
import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/models/book.dart';
import 'package:modu_reader/models/sync_state_model.dart';
import 'package:modu_reader/models/sync_status.dart';
import 'package:modu_reader/models/tag.dart';
import 'package:modu_reader/models/tb_group.dart';
import 'package:modu_reader/page/home_page/bookshelf_page.dart';
import 'package:modu_reader/providers/book_list.dart';
import 'package:modu_reader/providers/sync.dart';
import 'package:modu_reader/providers/sync_status.dart';
import 'package:modu_reader/providers/tags.dart';
import 'package:modu_reader/providers/tb_groups.dart';
import 'package:modu_reader/service/bookshelf/reading_status_actions.dart';
import 'package:modu_reader/utils/get_path/get_base_path.dart';
import 'package:modu_reader/widgets/bookshelf/book_bottom_sheet.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../service/sync/row_sync_test.dart' show bookRow;

class _Paths extends PathProviderPlatform {
  _Paths(this.root);
  final String root;
  @override
  Future<String?> getApplicationDocumentsPath() async => root;
  @override
  Future<String?> getApplicationSupportPath() async => root;
}

class _Groups extends GroupDao {
  @override
  Future<List<TbGroup>> build() async => [];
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
  int refreshCount = 0;
  @override
  Future<List<List<Book>>> build() async => groupBooks(books);
  @override
  Future<void> refresh() async {
    refreshCount++;
    state = AsyncData(groupBooks(books));
  }
}

class _SyncStatus extends SyncStatus {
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
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  Future<void> settle(WidgetTester tester, {int pulses = 10}) async {
    await tester.pump(const Duration(milliseconds: 350));
    for (var i = 0; i < pulses; i++) {
      await tester.pump(const Duration(milliseconds: 20));
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
    }
    await tester.pumpAndSettle();
  }

  bool chipSelected(WidgetTester tester, String name) {
    final chip = tester.widget<FilterChip>(find.descendant(
        of: find.byKey(ValueKey('bookshelf-status-$name')),
        matching: find.byType(FilterChip)));
    return chip.selected;
  }

  testWidgets(
      'bookshelf chips follow 未开始→正在读→已读完→搁置→弃读 with exclusive groups stacking',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await Prefs().initPrefs();
    final books = _ShelfBooks([]);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        syncProvider.overrideWith(_IdleSync.new),
        syncStatusProvider.overrideWith(_SyncStatus.new),
        groupDaoProvider.overrideWith(_Groups.new),
        tagListProvider.overrideWith(_ShelfTags.new),
        bookListProvider.overrideWith(() => books),
      ],
      child: MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: L10n.supportedLocales,
        localizationsDelegates: const [
          L10n.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: const Scaffold(body: BookshelfPage()),
      ),
    ));
    await settle(tester, pulses: 5);

    final labels = tester
        .widgetList<FilterChip>(find.byType(FilterChip))
        .map((chip) => (chip.label as Text).data)
        .toList();
    expect(labels, ['未开始', '正在读', '已读完', '搁置', '弃读']);

    for (final name in [
      'notStarted',
      'reading',
      'finished',
      'shelved',
      'abandoned'
    ]) {
      expect(chipSelected(tester, name), isFalse, reason: name);
    }

    // Tap 正在读.
    await tester.tap(find.byKey(const ValueKey('bookshelf-status-reading')));
    await tester.pump();
    expect(chipSelected(tester, 'reading'), isTrue);

    // 主状态组互斥：点 已读完 会取消 正在读。
    await tester.tap(find.byKey(const ValueKey('bookshelf-status-finished')));
    await tester.pump();
    expect(chipSelected(tester, 'reading'), isFalse);
    expect(chipSelected(tester, 'finished'), isTrue);

    // 两组可叠加：再点 搁置，保持 已读完 选中。
    await tester.tap(find.byKey(const ValueKey('bookshelf-status-shelved')));
    await tester.pump();
    expect(chipSelected(tester, 'finished'), isTrue);
    expect(chipSelected(tester, 'shelved'), isTrue);

    // 特殊状态组互斥：点 弃读 会取消 搁置，仍保持 已读完。
    await tester.tap(find.byKey(const ValueKey('bookshelf-status-abandoned')));
    await tester.pump();
    expect(chipSelected(tester, 'shelved'), isFalse);
    expect(chipSelected(tester, 'abandoned'), isTrue);
    expect(chipSelected(tester, 'finished'), isTrue);

    // 再点当前项取消；主状态取消不影响特殊状态。
    await tester.tap(find.byKey(const ValueKey('bookshelf-status-finished')));
    await tester.pump();
    expect(chipSelected(tester, 'finished'), isFalse);
    expect(chipSelected(tester, 'abandoned'), isTrue);

    await tester.tap(find.byKey(const ValueKey('bookshelf-status-abandoned')));
    await tester.pump();
    for (final name in [
      'notStarted',
      'reading',
      'finished',
      'shelved',
      'abandoned'
    ]) {
      expect(chipSelected(tester, name), isFalse, reason: name);
    }
    expect(books.refreshCount, greaterThanOrEqualTo(6));
    expect(tester.takeException(), isNull);
  });

  testWidgets('bookshelf status filter bar can be hidden from preferences',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await Prefs().initPrefs();
    final books = _ShelfBooks([]);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        syncProvider.overrideWith(_IdleSync.new),
        syncStatusProvider.overrideWith(_SyncStatus.new),
        groupDaoProvider.overrideWith(_Groups.new),
        tagListProvider.overrideWith(_ShelfTags.new),
        bookListProvider.overrideWith(() => books),
      ],
      child: MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: L10n.supportedLocales,
        localizationsDelegates: const [
          L10n.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: const Scaffold(body: BookshelfPage()),
      ),
    ));
    await settle(tester, pulses: 5);
    expect(find.byKey(const ValueKey('bookshelf-status-reading')),
        findsOneWidget);

    Prefs().showReadingStatusFilter = false;
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('bookshelf-status-reading')), findsNothing);

    Prefs().showReadingStatusFilter = true;
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('bookshelf-status-reading')),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('with database', () {
    late Directory root;
    late PathProviderPlatform previousPaths;
    late String previousDocumentPath;

    Future<void> setUpDb(WidgetTester tester) async {
      await tester.runAsync(() async {
        await DBHelper.close();
        root = await Directory.systemTemp.createTemp('modu-status-ui-');
        previousPaths = PathProviderPlatform.instance;
        previousDocumentPath = documentPath;
        PathProviderPlatform.instance = _Paths(root.path);
        SharedPreferences.setMockInitialValues({});
        await Prefs().initPrefs();
        await initBasePath();
        final db = await DBHelper().database;
        await db.insert('tb_books', bookRow(1, md5: 'one'));
        await Directory('${root.path}/file').create(recursive: true);
        await File('${root.path}/file/one.epub').writeAsString('synthetic');
      });
    }

    Future<void> tearDownDb(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() async {
        await DBHelper.close();
        if (root.existsSync()) await root.delete(recursive: true);
        PathProviderPlatform.instance = previousPaths;
        documentPath = previousDocumentPath;
      });
    }

    testWidgets(
        'book menu 标记状态 submenu checks current item, persists choice and refreshes',
        (tester) async {
      await setUpDb(tester);
      try {
        final initialBook =
            await tester.runAsync(() => bookDao.selectBookById(1));
        final books = _ShelfBooks([initialBook!]);
        await tester.pumpWidget(ProviderScope(
          overrides: [
            syncProvider.overrideWith(_IdleSync.new),
            syncStatusProvider.overrideWith(_SyncStatus.new),
            groupDaoProvider.overrideWith(_Groups.new),
            tagListProvider.overrideWith(_ShelfTags.new),
            bookListProvider.overrideWith(() => books),
          ],
          child: MaterialApp(
            locale: const Locale('zh'),
            supportedLocales: L10n.supportedLocales,
            localizationsDelegates: const [
              L10n.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            home: Scaffold(
              body: BookBottomSheet(book: books.books.single),
            ),
          ),
        ));
        await settle(tester);

        Future<void> openMarkStatusMenu() async {
          await tester.tap(find.byTooltip('书籍操作').first);
          await settle(tester, pulses: 6);
          expect(
              find.byKey(const ValueKey('book-action-markStatus')),
              findsOneWidget);
          expect(find.text('标记状态'), findsOneWidget);
          await tester
              .tap(find.byKey(const ValueKey('book-action-markStatus')));
          await settle(tester, pulses: 8);
          expect(find.byKey(const ValueKey('book-status-followProgress')),
              findsOneWidget);
          expect(find.byKey(const ValueKey('book-status-shelved')),
              findsOneWidget);
          expect(find.byKey(const ValueKey('book-status-abandoned')),
              findsOneWidget);
          expect(find.text('跟随进度（自动）'), findsOneWidget);
          expect(find.text('搁置'), findsOneWidget);
          expect(find.text('弃读'), findsOneWidget);
        }

        bool hasCheckInside(String statusName) => find
            .descendant(
              of: find.byKey(ValueKey('book-status-$statusName')),
              matching: find.byIcon(Icons.check),
            )
            .evaluate()
            .isNotEmpty;

        // Initial state: follow progress checked.
        await openMarkStatusMenu();
        expect(hasCheckInside('followProgress'), isTrue);
        expect(hasCheckInside('shelved'), isFalse);
        expect(hasCheckInside('abandoned'), isFalse);

        // Pick 搁置.
        await tester.tap(find.byKey(const ValueKey('book-status-shelved')));
        await settle(tester, pulses: 15);
        expect(
            await tester.runAsync(() => bookDao.selectManualReadingStatus(1)),
            ManualReadingStatus.shelved);
        expect(books.books.single.manualReadingStatus,
            ManualReadingStatus.shelved);
        expect(books.books.single.readingStatus, ReadingStatus.shelved);
        expect(books.refreshCount, 1);

        // Reopen: shelved now checked.
        await openMarkStatusMenu();
        expect(hasCheckInside('followProgress'), isFalse);
        expect(hasCheckInside('shelved'), isTrue);
        expect(hasCheckInside('abandoned'), isFalse);

        // Pick 弃读.
        await tester.tap(find.byKey(const ValueKey('book-status-abandoned')));
        await settle(tester, pulses: 15);
        expect(
            await tester.runAsync(() => bookDao.selectManualReadingStatus(1)),
            ManualReadingStatus.abandoned);
        expect(books.books.single.manualReadingStatus,
            ManualReadingStatus.abandoned);

        // Reopen and return to 跟随进度（自动）.
        await openMarkStatusMenu();
        expect(hasCheckInside('abandoned'), isTrue);
        await tester
            .tap(find.byKey(const ValueKey('book-status-followProgress')));
        await settle(tester, pulses: 15);
        expect(
            await tester.runAsync(() => bookDao.selectManualReadingStatus(1)),
            ManualReadingStatus.followProgress);
        expect(books.books.single.manualReadingStatus,
            ManualReadingStatus.followProgress);
        expect(tester.takeException(), isNull);
      } finally {
        await tearDownDb(tester);
      }
    });

    for (final manual in [
      ManualReadingStatus.shelved,
      ManualReadingStatus.abandoned,
    ]) {
      testWidgets('continuing to read clears ${manual.name} to follow progress',
          (tester) async {
        await setUpDb(tester);
        try {
          await tester.runAsync(() async {
            await bookDao.updateManualReadingStatus(1, manual);
          });
          final book =
              (await tester.runAsync(() => bookDao.selectBookById(1)))!;
          expect(book.manualReadingStatus, manual);
          final books = _ShelfBooks([book]);
          late WidgetRef capturedRef;
          await tester.pumpWidget(ProviderScope(
            overrides: [bookListProvider.overrideWith(() => books)],
            child: Consumer(builder: (context, ref, _) {
              capturedRef = ref;
              return const SizedBox();
            }),
          ));
          await tester.runAsync(() async {
            await clearManualReadingStatusOnContinueReading(capturedRef, book);
          });
          expect(book.manualReadingStatus, ManualReadingStatus.followProgress);
          expect(book.readingStatus, ReadingStatus.notStarted);
          expect(books.refreshCount, 1);
          expect(
              await tester.runAsync(
                  () => bookDao.selectManualReadingStatus(1)),
              ManualReadingStatus.followProgress);
        } finally {
          await tearDownDb(tester);
        }
      });
    }
  });
}
