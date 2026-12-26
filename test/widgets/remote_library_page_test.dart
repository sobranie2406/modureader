import 'dart:async';
import 'dart:io';
import 'package:modu_reader/utils/toast/common.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/widgets/common/container/filled_container.dart';

import 'package:modu_reader/page/home_page/remote_library_page.dart';
import 'package:modu_reader/page/settings_page/remote_library.dart';
import 'package:modu_reader/widgets/bookshelf/book_import_picker.dart';
import 'package:modu_reader/service/remote_library/ftp_connection.dart';
import 'package:modu_reader/service/remote_library/ftp_library.dart';
import 'package:modu_reader/service/remote_library/webdav_library.dart';
import 'package:modu_reader/service/remote_library/library_view_options.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.path);
  final String path;
  @override
  Future<String?> getTemporaryPath() async => path;
}

class _Library extends WebdavLibrary {
  _Library({String url = 'https://example.com/books/'})
      : super(LibraryConnection(url: url));
  int listings = 0;
  bool failFolder = false;
  Completer<List<LibraryEntry>>? scan;
  CancelToken? scanToken;
  Uri? scannedDirectory;
  final downloads = <Uri>[];
  @override
  Future<List<LibraryEntry>> discoverBooks(Uri directory,
      {required CancelToken cancelToken}) async {
    scannedDirectory = directory;
    scanToken = cancelToken;
    if (scan != null) {
      cancelToken.whenCancel.then((error) {
        if (!scan!.isCompleted) scan!.completeError(error);
      });
      return scan!.future;
    }
    return [
      LibraryEntry(directory.resolve('one.txt'), 'one.txt', false, 10),
      LibraryEntry(
          directory.resolve('sub/child/two.umd'), 'two.umd', false, 10),
      LibraryEntry(directory.resolve('three.pdf'), 'three.pdf', false, 10),
    ];
  }

  @override
  Future<void> download(LibraryEntry entry, File target, CancelToken cancel,
      void Function(int, int) onProgress) async {
    downloads.add(entry.uri);
    throw const FormatException('Synthetic failed download');
  }

  @override
  Future<List<LibraryEntry>> list(Uri directory,
      {CancelToken? cancelToken}) async {
    listings++;
    if (failFolder && directory != root) {
      throw const LibraryListingException('tooLarge');
    }
    return [
      LibraryEntry(root.resolve('folder/'), 'folder', true, null),
      LibraryEntry(root.resolve('B.pdf'), 'B.pdf', false, 10,
          createdAt: DateTime.utc(2026, 9, 1)),
      LibraryEntry(root.resolve('A.epub'), 'A.epub', false, 100,
          createdAt: DateTime.utc(2026, 9, 10)),
      LibraryEntry(root.resolve('unknown.txt'), 'unknown.txt', false, null),
    ];
  }
}

class _FtpLibrary extends FtpLibrary {
  _FtpLibrary(FtpConnection connection) : super(connection.root);

  Completer<List<LibraryEntry>>? pending;
  CancelToken? listingToken;

  @override
  Future<List<LibraryEntry>> list(Uri directory,
      {CancelToken? cancelToken}) async {
    listingToken = cancelToken;
    return pending?.future ??
        [
          LibraryEntry(root.resolve('archive/'), 'archive', true, null),
          LibraryEntry(root.resolve('FTP.epub'), 'FTP.epub', false, 16),
          LibraryEntry(root.resolve('misc.zip'), 'misc.zip', false, 12),
        ];
  }
}

Finder _sourceItem(RemoteLibrarySource source) => find.byWidgetPredicate(
    (widget) =>
        widget is CheckedPopupMenuItem<RemoteLibrarySource> &&
        widget.value == source);

void main() {
  tearDown(() => AnxToast.fToast.removeQueuedCustomToasts());
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Prefs().initPrefs();
    await LibraryConnectionStore.clear();
  });
  testWidgets(
      'host-root library renders and opens folders without negative skip',
      (tester) async {
    await LibraryConnectionStore.save(
        const LibraryConnection(url: 'https://example.com/'));
    final library = _Library(url: 'https://example.com/');
    await tester.pumpWidget(ProviderScope(
        child: MaterialApp(
            home: RemoteLibraryPage(clientFactory: (_) => library))));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('A.epub'), findsOneWidget);
    await tester.tap(find.text('folder'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('/folder/'), findsOneWidget);
  });
  testWidgets(
      'folder import uses multi-select, downloads only after confirmation, and continues after failure',
      (tester) async {
    final temp =
        Directory.systemTemp.createTempSync('modu-remote-folder-test-');
    final oldPaths = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _Paths(temp.path);
    addTearDown(() {
      PathProviderPlatform.instance = oldPaths;
      temp.deleteSync(recursive: true);
    });
    await LibraryConnectionStore.save(
        const LibraryConnection(url: 'https://example.com/books/'));
    final library = _Library();
    await tester.pumpWidget(ProviderScope(
        child: MaterialApp(
            home: RemoteLibraryPage(clientFactory: (_) => library))));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Import folder'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(library.scannedDirectory, library.root.resolve('folder/'));
    expect(find.text('Select books to import'), findsOneWidget);
    expect(find.text('sub/child/two.umd'), findsOneWidget);
    final picker =
        tester.widget<BookImportSelection>(find.byType(BookImportSelection));
    expect(picker.allowCollections, isTrue);
    expect(
        {for (final entry in picker.entries) entry.name: entry.collectionName},
        {'one.txt': null, 'two.umd': 'sub', 'three.pdf': null});
    final collections = find.widgetWithText(
        CheckboxListTile, 'Create collections from subfolders');
    expect(tester.widget<CheckboxListTile>(collections).value, isFalse);
    await tester.tap(collections);
    await tester.pump();
    expect(tester.widget<CheckboxListTile>(collections).value, isTrue);
    expect(library.downloads, isEmpty);
    await tester.tap(find
        .byKey(ValueKey(library.root.resolve('folder/one.txt').toString())));
    await tester.pump();
    expect(find.text('2 books selected'), findsOneWidget);
    await tester.tap(find.text('Import selected'));
    await tester.pump();
    for (var i = 0;
        i < 100 &&
            find
                .textContaining('Imported 0, skipped 0 duplicates, failed 2.')
                .evaluate()
                .isEmpty;
        i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump();
    }
    expect(library.downloads.length, 2);
    await tester.pumpAndSettle();
    expect(library.downloads, [
      library.root.resolve('folder/sub/child/two.umd'),
      library.root.resolve('folder/three.pdf')
    ]);
    expect(find.textContaining('Imported 0, skipped 0 duplicates, failed 2.'),
        findsOneWidget);
    expect(temp.listSync(), isEmpty);
    expect(find.byType(SnackBar), findsNothing);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.textContaining('Imported 0, skipped 0 duplicates, failed 2.'),
        findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('current folder selection can be cancelled without downloading',
      (tester) async {
    await LibraryConnectionStore.save(
        const LibraryConnection(url: 'https://example.com/books/'));
    final library = _Library();
    await tester.pumpWidget(ProviderScope(
        child: MaterialApp(
            home: RemoteLibraryPage(clientFactory: (_) => library))));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Import current folder'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(library.scannedDirectory, library.root);
    await tester.tap(find.descendant(
        of: find.byType(AlertDialog), matching: find.text('Cancel')));
    await tester.pumpAndSettle();
    expect(library.downloads, isEmpty);
    expect(find.byType(AlertDialog), findsNothing);
    expect(
        tester
            .widget<IconButton>(find.widgetWithIcon(
                IconButton, Icons.drive_folder_upload_outlined))
            .onPressed,
        isNotNull);
  });

  testWidgets('cancelling a folder scan stops work and restores controls',
      (tester) async {
    await LibraryConnectionStore.save(
        const LibraryConnection(url: 'https://example.com/books/'));
    final library = _Library()..scan = Completer<List<LibraryEntry>>();
    await tester.pumpWidget(ProviderScope(
        child: MaterialApp(
            home: RemoteLibraryPage(clientFactory: (_) => library))));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Import current folder'));
    await tester.pump();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(library.scanToken!.isCancelled, isTrue);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(library.downloads, isEmpty);
    expect(find.byType(AlertDialog), findsNothing);
    expect(
        tester
            .widget<IconButton>(find.widgetWithIcon(
                IconButton, Icons.drive_folder_upload_outlined))
            .onPressed,
        isNotNull);
  });

  testWidgets(
      'failed directory keeps its own breadcrumb and a directory-specific error',
      (tester) async {
    await LibraryConnectionStore.save(
        const LibraryConnection(url: 'https://example.com/books/'));
    final library = _Library()..failFolder = true;
    await tester.pumpWidget(ProviderScope(
        child: MaterialApp(
            home: RemoteLibraryPage(clientFactory: (_) => library))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('folder'));
    await tester.pumpAndSettle();
    expect(find.textContaining('folder/'), findsOneWidget);
    expect(find.textContaining('32 MiB'), findsOneWidget);
    expect(find.textContaining('512 MiB'), findsNothing);
    expect(
        tester
            .widget<IconButton>(find.widgetWithIcon(
                IconButton, Icons.drive_folder_upload_outlined))
            .onPressed,
        isNull);
  });
  testWidgets('unconfigured remote library links to its own settings',
      (tester) async {
    await tester.pumpWidget(
        const ProviderScope(child: MaterialApp(home: RemoteLibraryPage())));
    await tester.pumpAndSettle();
    expect(find.text('Remote library'), findsOneWidget);
    await tester.tap(find.text('Configure library WebDAV'));
    await tester.pumpAndSettle();
    expect(find.byType(RemoteLibrarySettings), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Test connection'), 180,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    expect(find.text('Test connection'), findsOneWidget);
    expect(find.text('Save'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('FTP switches independently and shares the file filter',
      (tester) async {
    const webdav = LibraryConnection(url: 'https://example.com/books/');
    const ftp = FtpConnection(address: 'nas.local:2121', directory: '/书架');
    await LibraryConnectionStore.save(webdav);
    await FtpConnectionStore.save(ftp);

    Widget page() => ProviderScope(
            child: MaterialApp(
                home: RemoteLibraryPage(
          clientFactory: (connection) => _Library(url: connection.url),
          ftpClientFactory: (connection) {
            expect(connection.root, ftp.root);
            return _FtpLibrary(connection);
          },
        )));
    Future<void> select(RemoteLibrarySource source) async {
      await tester.tap(find.byTooltip('Library source'));
      await tester.pumpAndSettle();
      await tester.tap(_sourceItem(source));
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(page());
    await tester.pumpAndSettle();
    expect(find.text('A.epub'), findsOneWidget);
    await select(RemoteLibrarySource.ftp);
    expect(find.text('A.epub'), findsNothing);
    expect(find.text('FTP.epub'), findsOneWidget);
    expect(find.text('misc.zip'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('library-file-filter')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('EPUB').last);
    await tester.pumpAndSettle();
    expect(find.text('FTP.epub'), findsOneWidget);
    expect(find.text('archive'), findsOneWidget);
    expect(find.text('misc.zip'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(page());
    await tester.pumpAndSettle();
    expect(find.text('FTP.epub'), findsOneWidget);
    await select(RemoteLibrarySource.webdav);
    expect(find.text('A.epub'), findsOneWidget);
    expect(find.text('FTP.epub'), findsNothing);
    expect((await LibraryConnectionStore.load())?.root, webdav.root);
    expect((await FtpConnectionStore.load())?.root, ftp.root);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a late FTP response cannot replace the WebDAV listing',
      (tester) async {
    await LibraryConnectionStore.save(
        const LibraryConnection(url: 'https://example.com/books/'));
    const ftp = FtpConnection(address: 'nas.local');
    await FtpConnectionStore.save(ftp);
    await LibraryViewOptionsStore.saveSource(RemoteLibrarySource.ftp);
    final pending = Completer<List<LibraryEntry>>();
    final client = _FtpLibrary(ftp)..pending = pending;
    await tester.pumpWidget(ProviderScope(
        child: MaterialApp(
            home: RemoteLibraryPage(
      clientFactory: (_) => _Library(),
      ftpClientFactory: (_) => client,
    ))));
    await tester.pump();
    await tester.pump();
    expect(client.listingToken, isNotNull);
    await tester.tap(find.byTooltip('Library source'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(_sourceItem(RemoteLibrarySource.webdav));
    await tester.pumpAndSettle();
    expect(client.listingToken?.isCancelled, isTrue);
    pending.complete(
        [LibraryEntry(ftp.root.resolve('stale.pdf'), 'stale.pdf', false, 1)]);
    await tester.pumpAndSettle();
    expect(find.text('A.epub'), findsOneWidget);
    expect(find.text('stale.pdf'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('S3 library uses an independent read-only form', (tester) async {
    final prefs = await SharedPreferences.getInstance();
    final before = prefs.getKeys();
    await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: RemoteLibrarySettings())));
    await tester.pumpAndSettle();
    await tester.tap(find.text('S3'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Sensitive data sync shares'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('remote-library-s3')));
    await tester.pumpAndSettle();
    expect(find.text('Read-only S3 library'), findsWidgets);
    expect(find.text('Sync prefix'), findsNothing);
    expect(find.text('Test connection'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(prefs.getKeys(), before);
    expect(tester.takeException(), isNull);
  });

  testWidgets('settings save persists the password without enabling sync',
      (tester) async {
    final baselineKeys = (await SharedPreferences.getInstance()).getKeys();
    await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: RemoteLibrarySettings())));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('remote-library-settings-frame')),
        findsOneWidget);
    expect(
        find.ancestor(
            of: find.byType(TextField).first,
            matching: find.byType(FilledContainer)),
        findsOneWidget);
    await tester.enterText(
        find.byType(TextField).at(0), 'https://example.com/books/');
    await tester.enterText(find.byType(TextField).at(1), 'reader');
    await tester.enterText(find.byType(TextField).at(2), 'session-secret');
    await tester.scrollUntilVisible(find.text('Save'), 180,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getKeys(), {...baselineKeys, LibraryConnectionStore.key});
    expect(prefs.getString(LibraryConnectionStore.key),
        contains('session-secret'));
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: RemoteLibrarySettings())));
    await tester.pumpAndSettle();
    expect(
        tester.widget<TextField>(find.byType(TextField).at(2)).controller!.text,
        'session-secret');
    expect(tester.widget<TextField>(find.byType(TextField).at(2)).obscureText,
        isTrue);
    await tester.scrollUntilVisible(find.text('Clear connection'), 180,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear connection'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear'));
    await tester.pumpAndSettle();
    expect(prefs.getString(LibraryConnectionStore.key), '');
    expect(await LibraryConnectionStore.load(), isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'library sorting, filtering, refresh and saved preferences work on a narrow screen',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 800);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await LibraryConnectionStore.save(
        const LibraryConnection(url: 'https://example.com/books/'));
    final library = _Library();
    Widget page() => ProviderScope(
        child: MaterialApp(
            home: RemoteLibraryPage(clientFactory: (_) => library)));
    Future<List<String>> names() async {
      final scrollable = find
          .descendant(
              of: find.byType(ListView), matching: find.byType(Scrollable))
          .first;
      final position = tester.state<ScrollableState>(scrollable).position;
      position.jumpTo(0);
      await tester.pump();
      final found = <String>{};
      for (var i = 0; i < 10; i++) {
        found.addAll(tester
            .widgetList<ListTile>(find.byType(ListTile))
            .map((tile) => (tile.title! as Text).data!));
        if (position.pixels >= position.maxScrollExtent) break;
        position.jumpTo((position.pixels + position.viewportDimension)
            .clamp(0, position.maxScrollExtent));
        await tester.pump();
      }
      expect(position.pixels, position.maxScrollExtent);
      position.jumpTo(0);
      await tester.pump();
      return found.toList();
    }

    await tester.pumpWidget(page());
    await tester.pumpAndSettle();
    expect(await names(), ['folder', 'A.epub', 'B.pdf', 'unknown.txt']);
    await tester.tap(find.byKey(const ValueKey('library-sort-field')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Date added').last);
    await tester.pumpAndSettle();
    expect(await names(), ['folder', 'B.pdf', 'A.epub', 'unknown.txt']);
    expect(find.textContaining('server creation time'), findsOneWidget);
    expect(find.textContaining('Not provided'), findsWidgets);
    await tester.tap(find.byKey(const ValueKey('library-sort-direction')));
    await tester.pumpAndSettle();
    expect(await names(), ['folder', 'A.epub', 'B.pdf', 'unknown.txt']);
    expect(find.text('Descending'), findsOneWidget);
    expect(library.listings, 1); // Sort is local, not another network request.
    await tester.tap(find.byKey(const ValueKey('library-file-filter')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('PDF').last);
    await tester.pumpAndSettle();
    expect(await names(), ['folder', 'B.pdf']);
    await tester.enterText(find.byType(TextField), 'b.PDF');
    await tester.pumpAndSettle();
    expect(await names(), ['B.pdf']);
    await tester.enterText(find.byType(TextField), '');
    await tester.tap(find.byTooltip('Refresh'));
    await tester.pumpAndSettle();
    expect(await names(), ['folder', 'B.pdf']);
    expect(library.listings, 2);
    final saved = await LibraryViewOptionsStore.load();
    expect(saved.sort, LibrarySortField.createdAt);
    expect(saved.ascending, isFalse);
    expect(saved.filter, LibraryFileFilter.pdf);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(page());
    await tester.pumpAndSettle();
    expect(find.text('Descending'), findsOneWidget);
    expect(find.text('Date added'), findsOneWidget);
    expect(await names(), ['folder', 'B.pdf']);
    expect(tester.takeException(), isNull);
  });
}
