import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/main.dart' show navigatorKey;
import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/models/book.dart';
import 'package:modu_reader/page/home_page.dart' show webViewEnvironment;
import 'package:modu_reader/service/ai/tools/repository/book_content_search_repository.dart';
import 'package:modu_reader/service/book_player/book_player_server.dart';
import 'package:modu_reader/service/convert_to_epub/txt/convert_from_txt.dart';
import 'package:modu_reader/service/feedback/crash_journal.dart';
import 'package:modu_reader/utils/get_path/get_base_path.dart';
import 'package:modu_reader/utils/webView/anx_headless_webview.dart';
import 'package:modu_reader/utils/webView/webview_environment_boot.dart';
import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'fixtures/windows_reader_fixtures.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Windows repeatedly extracts EPUB chapters using native WebView2',
      (tester) async {
    if (!Platform.isWindows ||
        !const bool.fromEnvironment('MODU_WINDOWS_READER_TEST')) {
      fail(
          'Run only in isolated Windows CI with MODU_WINDOWS_READER_TEST=true');
    }
    // No real preferences, database, books, keys or synchronization endpoints.
    SharedPreferences.setMockInitialValues({});
    await Prefs().initPrefs();
    final root = await Directory.systemTemp.createTemp('modu-reader-fixture-');
    final evidenceRoot = Platform.environment['GITHUB_WORKSPACE'];
    await CrashJournal.initialize(
        directory: Directory(evidenceRoot == null
            ? '${root.path}/journal'
            : '$evidenceRoot/build/reader-diagnostic/journal'),
        version: 'windows-reader-fixture');
    documentPath = root.path;
    await tester.pumpWidget(MaterialApp(
        navigatorKey: navigatorKey,
        localizationsDelegates: L10n.localizationsDelegates,
        supportedLocales: L10n.supportedLocales,
        home: const Scaffold(body: Text('Synthetic reader integration test'))));
    await tester.pumpAndSettle();
    debugPrint('WINDOWS READER STAGE localized_app_ready');
    try {
      final archive = Archive();
      void add(String name, String text) {
        final bytes = utf8.encode(text);
        archive.addFile(ArchiveFile(name, bytes.length, bytes));
      }

      add('mimetype', 'application/epub+zip');
      add('META-INF/container.xml', '''<?xml version="1.0"?>
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
<rootfiles><rootfile full-path="content.opf" media-type="application/oebps-package+xml"/></rootfiles></container>''');
      add('content.opf', '''<?xml version="1.0"?>
<package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="id">
<metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:identifier id="id">modu-test</dc:identifier><dc:title>Fixture</dc:title><dc:language>en</dc:language><meta property="dcterms:modified">2026-09-11T00:00:00Z</meta></metadata>
<manifest><item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/><item id="one" href="one.xhtml" media-type="application/xhtml+xml"/><item id="two" href="two.xhtml" media-type="application/xhtml+xml"/></manifest>
<spine><itemref idref="one"/><itemref idref="two"/></spine></package>''');
      add('nav.xhtml',
          '''<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops"><head><title>Contents</title></head><body><nav epub:type="toc"><ol><li><a href="one.xhtml">One</a></li><li><a href="two.xhtml">Two</a></li></ol></nav></body></html>''');
      for (final chapter in ['one', 'two']) {
        add('$chapter.xhtml',
            '<html xmlns="http://www.w3.org/1999/xhtml"><head><title>$chapter</title></head><body><h1>$chapter</h1><p>MODU_SENTINEL_$chapter</p></body></html>');
      }
      await File('${root.path}/fixture.epub')
          .writeAsBytes(ZipEncoder().encode(archive)!);
      await Server().start();
      debugPrint('WINDOWS READER STAGE server_ready');
      expect(await WebViewEnvironment.getAvailableVersion(), isNotNull);
      debugPrint('WINDOWS READER STAGE runtime_available');
      // The environment is owned by WebViewEnvironmentBoot now; the old
      // writable global let one failed start latch null for the session, so the
      // test injects through the seam instead of assigning the getter.
      WebViewEnvironmentBoot.instance.debugSetEnvironment(
          await WebViewEnvironment.create(
              settings: WebViewEnvironmentSettings(
                  userDataFolder: '${root.path}/webview')));
      debugPrint('WINDOWS READER STAGE environment_ready');
      await _verifyLateBridgeReply(webViewEnvironment!)
          .timeout(const Duration(seconds: 30));
      debugPrint('WINDOWS WEBVIEW CLOSE WITH PENDING REPLY PASS');
      final book = Book(
          id: 1,
          title: 'Fixture',
          coverPath: '',
          filePath: 'fixture.epub',
          lastReadPosition: '',
          readingPercentage: 0,
          author: '',
          isDeleted: false,
          rating: 0,
          createTime: DateTime(2026),
          updateTime: DateTime(2026));
      for (var cycle = 0; cycle < 3; cycle++) {
        debugPrint('WINDOWS READER STAGE extract_start cycle=${cycle + 1}');
        final chapters = await BookContentSearchRepository()
            .extractChaptersForIndex(book)
            .timeout(const Duration(minutes: 2));
        expect(chapters.values.join('\n'), contains('MODU_SENTINEL_one'));
        expect(chapters.values.join('\n'), contains('MODU_SENTINEL_two'));
        debugPrint('WINDOWS EPUB EXTRACTION PASS cycle=${cycle + 1}');
      }
      // TXT import uses the production TXT-to-EPUB converter. Keep exactly
      // 42 characters to cover the user's size-independent reproduction.
      const tinyText = tinyReaderText;
      expect(tinyText.length, 42);
      final txt = await File('${root.path}/tiny.txt').writeAsString(tinyText);
      final converted = await convertFromTxt(txt);
      await converted.copy('${root.path}/tiny.epub');
      final tinyChapters = await BookContentSearchRepository()
          .extractChaptersForIndex(book.copyWith(id: 2, filePath: 'tiny.epub'))
          .timeout(const Duration(minutes: 2));
      expect(tinyChapters.values.join('\n'), contains(tinyText));
      debugPrint('WINDOWS TXT EXTRACTION PASS chars=42');

      await File('${root.path}/tiny.pdf').writeAsBytes(tinyReaderPdf());
      final pdfChapters = await BookContentSearchRepository()
          .extractChaptersForIndex(book.copyWith(id: 3, filePath: 'tiny.pdf'))
          .timeout(const Duration(minutes: 2));
      expect(pdfChapters.values.join('\n'), contains('MODU_PDF_SENTINEL'));
      debugPrint('WINDOWS PDF EXTRACTION PASS');
      await _verifyReaderViewport(tester, webViewEnvironment!);
    } finally {
      await AnxHeadlessWebView.disposeAll()
          .timeout(const Duration(seconds: 20));
      await Server().stop();
      await webViewEnvironment?.dispose();
      WebViewEnvironmentBoot.instance.debugSetEnvironment(null);
      // WebView2 child processes may retain cache files briefly after close.
      // Leave only this synthetic OS temp directory for the CI runner cleanup.
    }
  }, timeout: const Timeout(Duration(minutes: 8)));
}

Future<void> _verifyLateBridgeReply(WebViewEnvironment environment) async {
  final ready = Completer<InAppWebViewController>();
  final started = Completer<void>();
  final reply = Completer<String>();
  final view = HeadlessInAppWebView(
    webViewEnvironment: environment,
    initialData: InAppWebViewInitialData(data: '<p>Reader fixture</p>'),
    onWebViewCreated: (controller) {
      controller.addJavaScriptHandler(
          handlerName: 'deferredReaderResult',
          callback: (_) {
            if (!started.isCompleted) started.complete();
            return reply.future;
          });
    },
    onLoadStop: (controller, _) {
      if (!ready.isCompleted) ready.complete(controller);
    },
  );
  try {
    await view.run();
    final controller = await ready.future;
    await controller.evaluateJavascript(
        source:
            "void window.flutter_inappwebview.callHandler('deferredReaderResult');");
    await started.future;
  } finally {
    await view.dispose();
    if (!reply.isCompleted) reply.complete('reader result');
  }
}

Future<void> _verifyReaderViewport(
    WidgetTester tester, WebViewEnvironment environment) async {
  final ready = Completer<InAppWebViewController>();
  final webView = InAppWebView(
    webViewEnvironment: environment,
    initialSettings: InAppWebViewSettings(supportZoom: false),
    initialData: InAppWebViewInitialData(data: '<!doctype html><p>Reader</p>'),
    onLoadStop: (controller, _) {
      if (!ready.isCompleted) ready.complete(controller);
    },
  );
  try {
    // Keep the WebView's logical size independent of the CI desktop resolution.
    for (final (width, scale) in [(1920, 1), (1920, 2), (720, 2), (960, 1)]) {
      tester.view.devicePixelRatio = scale.toDouble();
      await tester.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: OverflowBox(
          alignment: Alignment.topLeft,
          minWidth: width.toDouble(),
          maxWidth: width.toDouble(),
          minHeight: 1080,
          maxHeight: 1080,
          child: webView,
        ),
      ));
      final controller =
          await ready.future.timeout(const Duration(seconds: 30));
      final expected = '${width}x1080@$scale';
      Object? actual;
      for (var i = 0; i < 50; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        actual = await controller.evaluateJavascript(
            source: "innerWidth + 'x' + innerHeight + '@' + devicePixelRatio");
        if (actual == expected) break;
      }
      expect(actual, expected);
      debugPrint('WINDOWS WEBVIEW VIEWPORT PASS $actual');
    }
  } finally {
    await tester.pumpWidget(const SizedBox.shrink());
    tester.view.resetDevicePixelRatio();
  }
}
