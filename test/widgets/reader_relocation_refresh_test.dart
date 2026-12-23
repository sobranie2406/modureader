import 'dart:io';

import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/enums/reading_info.dart';
import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/main.dart' show navigatorKey;
import 'package:modu_reader/models/book.dart';
import 'package:modu_reader/models/reading_info.dart';
import 'package:modu_reader/page/book_player/epub_player.dart';
import 'package:modu_reader/service/book_player/book_player_server.dart';
import 'package:modu_reader/utils/get_path/get_base_path.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Controller extends Fake implements InAppWebViewController {
  final handlers = <String, Function>{};
  final labels = <String>[];

  @override
  void addJavaScriptHandler(
      {required String handlerName, required Function callback}) {
    handlers[handlerName] = callback;
  }

  @override
  Future<dynamic> evaluateJavascript(
      {required String source, ContentWorld? contentWorld}) async {
    labels.add(source);
    return null;
  }
}

class _Player extends EpubPlayer {
  _Player({required super.book, required super.updateParent})
      : super(
            initialThemes: const [],
            onLoadEnd: () {},
            showOrHideAppBarAndBottomBar: (_) {});

  @override
  ConsumerState<EpubPlayer> createState() => _PlayerState();
}

class _PlayerState extends EpubPlayerState {
  int webViewBuilds = 0;

  // Exercise production reader state, metadata and bridge handlers without
  // creating an OS WebView or making requests for a real/private book.
  @override
  Widget buildWebviewWithIOSWorkaround(
      BuildContext context, String url, String initialCfi) {
    webViewBuilds++;
    return const SizedBox.expand(key: ValueKey('native-reader'));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late String previousPath;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Prefs().initPrefs();
    Prefs().readingInfo = const ReadingInfoModel(
        header: ReadingInfoSectionModel(
            left: ReadingInfoEnum.chapterTitle,
            right: ReadingInfoEnum.bookProgress),
        footer: ReadingInfoSectionModel(
            center: ReadingInfoEnum.chapterPageProgress,
            right: ReadingInfoEnum.bookPageProgress));
    root = await Directory.systemTemp.createTemp('modu-reader-refresh-');
    await File('${root.path}/test.epub')
        .writeAsString('synthetic test fixture');
    previousPath = documentPath;
    documentPath = root.path;
    await Server().start();
  });
  tearDown(() async {
    await Server().stop();
    documentPath = previousPath;
    await root.delete(recursive: true);
  });

  testWidgets('E-Ink text EPUB coalesces turns, counts new chapters and respects Off',
      (tester) async {
    const channel = MethodChannel('com.modu.reader/eink_refresh');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var calls = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'refresh') calls++;
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    Prefs().eInkMode = true;
    final controller = _Controller();
    await tester.pumpWidget(ProviderScope(
        child: MaterialApp(
      navigatorKey: navigatorKey,
      localizationsDelegates: L10n.localizationsDelegates,
      supportedLocales: L10n.supportedLocales,
      home: _Player(book: Book.mock()..filePath = 'test.epub', updateParent: () {}),
    )));
    await tester.pumpAndSettle();
    final state = tester.state<_PlayerState>(find.byType(_Player));
    await state.setHandler(controller);
    state.setDocumentReaderActive(true);
    Future<void> relocate(int chapter, int page, {bool action = true}) async {
      controller.handlers['onRelocated']!([
        {
          'cfi': 'ch-$chapter-page-$page',
          'percentage': page / 100,
          'chapterTitle': 'Chapter $chapter',
          'chapterHref': '$chapter.xhtml',
          'chapterCurrentPage': page,
          'chapterTotalPages': 12,
          'currentChapter': chapter,
          'totalChapters': 5,
          'bookCurrentPage': page - 1,
          'bookTotalPages': 100,
          'writingMode': 'horizontal-tb',
          'bookmark': {'exists': false},
          'readingAction': action,
        }
      ]);
      await tester.pump(const Duration(milliseconds: 80));
    }
    await relocate(1, 1, action: false);
    await relocate(1, 2, action: false);
    for (var page = 3; page <= 11; page++) {
      await relocate(1, page);
    }
    await tester.pump(const Duration(seconds: 1));
    expect(calls, 0);
    await relocate(2, 11);
    await relocate(2, 12);
    await tester.pump(const Duration(milliseconds: 250));
    expect(calls, 0);
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pump();
    expect(calls, 1);
    await Prefs().setEInkRefreshPages(0);
    for (var page = 1; page <= 12; page++) {
      await relocate(3, page);
    }
    await tester.pump(const Duration(seconds: 1));
    expect(calls, 1);
    expect(await state.refreshEinkScreen(), isTrue);
    expect(calls, 2);
    Prefs().eInkMode = false;
    expect(await state.refreshEinkScreen(), isFalse);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets(
      'page/chapter relocation updates footer without rebuilding WebView',
      (tester) async {
    final controller = _Controller();
    final bookmarks = <bool>[];
    late _PlayerState state;
    await tester.pumpWidget(ProviderScope(
        child: MaterialApp(
      navigatorKey: navigatorKey,
      localizationsDelegates: L10n.localizationsDelegates,
      supportedLocales: L10n.supportedLocales,
      home: _Player(
        book: Book.mock()..filePath = 'test.epub',
        updateParent: () => bookmarks.add(state.bookmarkExists),
      ),
    )));
    await tester.pumpAndSettle();
    state = tester.state<_PlayerState>(find.byType(_Player));
    await state.setHandler(controller);
    final builds = state.webViewBuilds;
    for (var page = 1; page <= 40; page++) {
      controller.handlers['onRelocated']!([
        {
          'cfi': 'page-$page',
          'percentage': page / 100,
          'chapterTitle': page <= 20 ? 'First chapter' : 'Second chapter',
          'chapterHref': page <= 20 ? 'first.xhtml' : 'second.xhtml',
          'chapterCurrentPage': (page - 1) % 20 + 1,
          'chapterTotalPages': 20,
          'currentChapter': page <= 20 ? 1 : 2,
          'totalChapters': 5,
          'bookCurrentPage': page - 1,
          'bookTotalPages': 100,
          'writingMode': 'horizontal-tb',
          'bookmark': {'exists': page.isEven, 'cfi': 'page-$page'},
          'readingAction': false,
        }
      ]);
      await tester.pump();
      expect(find.text(page <= 20 ? 'First chapter' : 'Second chapter'),
          findsOneWidget);
      expect(find.text('${(page - 1) % 20 + 1}/20'), findsOneWidget);
      expect(find.text('${page.toStringAsFixed(2)}%'), findsOneWidget);
      expect(find.text('$page/100'), findsOneWidget);
      expect(state.webViewBuilds, builds);
      expect(bookmarks.last, page.isEven);
    }
    expect(state.readingProgress.value.currentChapter, 2);
    expect(state.bookTotalPages, 100);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });
}
