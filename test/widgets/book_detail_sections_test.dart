import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/dao/book.dart';
import 'package:modu_reader/dao/database.dart';
import 'package:modu_reader/enums/book_detail_reading_data_alignment.dart';
import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/models/book.dart';
import 'package:modu_reader/page/book_detail.dart';
import 'package:modu_reader/utils/get_path/get_base_path.dart';
import 'package:modu_reader/widgets/bangumi/bangumi_book_card.dart';
import 'package:modu_reader/widgets/book_review/book_review_card.dart';
import 'package:modu_reader/widgets/markdown/styled_markdown.dart';
import 'package:modu_reader/widgets/reading_round/reading_rounds_card.dart';
import 'package:modu_reader/widgets/weread/weread_book_card.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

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
  late Directory root;
  late PathProviderPlatform oldPaths;
  late String oldDocumentPath;
  late Book book;

  setUp(() async {
    await DBHelper.close();
    // Load the deferred language library before pumping, as the other
    // appearance/detail widget tests do (setUp runs outside fake async).
    await L10n.delegate.load(const Locale('en'));
    root = await Directory.systemTemp.createTemp('modu-book-detail-');
    oldPaths = PathProviderPlatform.instance;
    oldDocumentPath = documentPath;
    PathProviderPlatform.instance = _Paths(root.path);
    SharedPreferences.setMockInitialValues({});
    await Prefs().initPrefs();
    await initBasePath();
    final db = await DBHelper().database;
    await db.insert('tb_books', {
      ...bookRow(1, md5: 'public'),
      'title': 'Visibility Book',
      'reading_percentage': 0.5,
      'current_round': 1,
      'create_time': '2026-09-01T12:00:00Z',
      'update_time': '2026-09-01T12:00:00Z',
    });
    // Load the book in setUp (real async) so widget tests never await a
    // database future inside the fake-async test zone.
    book = await bookDao.selectBookById(1);
  });

  tearDown(() async {
    await DBHelper.close();
    PathProviderPlatform.instance = oldPaths;
    documentPath = oldDocumentPath;
    try {
      await root.delete(recursive: true);
    } catch (_) {
      // Windows may briefly keep a handle on the temp database.
    }
  });

  void hideAll() {
    Prefs().bookDetailShowBasicInfo = false;
    Prefs().bookDetailShowTags = false;
    Prefs().bookDetailShowStatistics = false;
    Prefs().bookDetailShowReadingRounds = false;
    Prefs().bookDetailShowBookReview = false;
    Prefs().bookDetailShowWeread = false;
    Prefs().bookDetailShowBangumi = false;
    Prefs().bookDetailShowReadingData = false;
  }

  // Wide enough for the two-column desktop layout (content width > 600) while
  // tall enough that the synthetic book's default full-width cover backdrop
  // does not overflow its own decorative title/author layout.
  Future<void> pumpBookDetail(WidgetTester tester, Book book,
      {Size size = const Size(900, 1600)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        locale: const Locale('en'),
        supportedLocales: L10n.supportedLocales,
        localizationsDelegates: L10n.localizationsDelegates,
        home: BookDetail(book: book),
      ),
    ));
    await tester.pump();
    // The deferred locale library resolves on the next frame; without this
    // pump the MaterialApp only contains the loading Localizations widget and
    // the home route has not been built yet.
    await tester.pump(const Duration(milliseconds: 100));
    // Let the sqflite FFI queries behind the cards finish before asserting.
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(() => Future<void>.delayed(
          const Duration(milliseconds: 120)));
      await tester.pump();
    }
  }

  testWidgets(
      'desktop detail shows every section and center-aligns reading data by default',
      (tester) async {
    await pumpBookDetail(tester, book);
    final l10n = L10n.of(tester.element(find.byType(BookDetail)));

    expect(find.byType(TextFormField), findsNWidgets(2));
    expect(find.text(l10n.tagsSectionTitle), findsOneWidget);
    expect(find.textContaining('book you', findRichText: true), findsOneWidget);
    expect(find.byType(ReadingRoundsCard), findsOneWidget);
    expect(find.byType(BookReviewCard), findsOneWidget);
    expect(find.byType(WereadBookCard), findsOneWidget);
    expect(find.byType(BangumiBookCard), findsOneWidget);

    final importDate = find.textContaining(l10n.bookDetailImportDate);
    expect(importDate, findsOneWidget);
    final layoutRow = find.ancestor(
        of: importDate, matching: find.byType(Row));
    expect(layoutRow, findsOneWidget,
        reason: 'reading data sits beside the main column on desktop');
    expect(tester.widget<Row>(layoutRow).crossAxisAlignment,
        CrossAxisAlignment.center,
        reason: 'desktop reading data must default to center alignment');
    expect(
        find.ancestor(of: importDate, matching: find.byType(Expanded)),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('desktop reading data alignment follows the preference',
      (tester) async {
    await pumpBookDetail(tester, book);
    final l10n = L10n.of(tester.element(find.byType(BookDetail)));
    final importDate = find.textContaining(l10n.bookDetailImportDate);
    Row layoutRow() => tester.widget<Row>(
        find.ancestor(of: importDate, matching: find.byType(Row)));
    Future<void> apply(BookDetailReadingDataAlignment alignment) async {
      Prefs().bookDetailReadingDataAlignment = alignment;
      await tester.pump();
      // Changing the preference rebuilds the whole detail body, whose cards
      // re-query sqflite. Let those futures and their timers finish.
      for (var i = 0; i < 3; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 120)));
        await tester.pump();
      }
    }

    expect(layoutRow().crossAxisAlignment, CrossAxisAlignment.center,
        reason: 'default is centered');

    await apply(BookDetailReadingDataAlignment.top);
    expect(layoutRow().crossAxisAlignment, CrossAxisAlignment.start,
        reason: 'top maps to the start edge of the row');

    await apply(BookDetailReadingDataAlignment.bottom);
    expect(layoutRow().crossAxisAlignment, CrossAxisAlignment.end,
        reason: 'bottom maps to the end edge of the row');

    await apply(BookDetailReadingDataAlignment.center);
    expect(layoutRow().crossAxisAlignment, CrossAxisAlignment.center,
        reason: 'the open page reacts to the setting');
    expect(tester.takeException(), isNull);
  });

  testWidgets('narrow detail keeps the stacked layout and shows reading data',
      (tester) async {
    Prefs().bookDetailReadingDataAlignment =
        BookDetailReadingDataAlignment.bottom;
    await pumpBookDetail(tester, book, size: const Size(500, 1000));
    final l10n = L10n.of(tester.element(find.byType(BookDetail)));

    final importDate = find.textContaining(l10n.bookDetailImportDate);
    expect(importDate, findsOneWidget);
    expect(
        find.ancestor(of: importDate, matching: find.byType(Expanded)),
        findsNothing,
        reason: 'narrow screens keep the single-column stack');
    expect(Prefs().bookDetailReadingDataAlignment,
        BookDetailReadingDataAlignment.bottom,
        reason: 'the preference is set but never rewrites the narrow layout');
    expect(find.byType(ReadingRoundsCard), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('turning every switch off hides all eight detail sections',
      (tester) async {
    hideAll();
    await pumpBookDetail(tester, book);
    final l10n = L10n.of(tester.element(find.byType(BookDetail)));

    expect(find.byType(TextFormField), findsNothing,
        reason: 'basic information (title/author fields) hidden');
    expect(find.text(l10n.tagsSectionTitle), findsNothing);
    expect(find.textContaining('book you', findRichText: true), findsNothing);
    expect(find.byType(ReadingRoundsCard), findsNothing);
    expect(find.byType(BookReviewCard), findsNothing);
    expect(find.byType(StyledMarkdown), findsNothing,
        reason: 'book review card is hidden too');
    expect(find.byType(WereadBookCard), findsNothing);
    expect(find.byType(BangumiBookCard), findsNothing);
    expect(find.textContaining(l10n.bookDetailImportDate), findsNothing);
    expect(find.widgetWithText(OutlinedButton, l10n.bookDetailEdit),
        findsOneWidget,
        reason: 'the edit action is not a content section');
    expect(tester.takeException(), isNull);
  });

  testWidgets('an open detail page reacts when a switch changes',
      (tester) async {
    hideAll();
    await pumpBookDetail(tester, book);
    expect(find.byType(ReadingRoundsCard), findsNothing);

    Prefs().bookDetailShowReadingRounds = true;
    await tester.pump();
    expect(find.byType(ReadingRoundsCard), findsOneWidget);

    Prefs().bookDetailShowReadingRounds = false;
    await tester.pump();
    expect(find.byType(ReadingRoundsCard), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
