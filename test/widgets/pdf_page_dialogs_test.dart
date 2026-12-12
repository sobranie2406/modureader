import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/models/pdf_page_numbering.dart';
import 'package:modu_reader/widgets/reading_page/pdf_page_dialogs.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:modu_reader/page/book_player/epub_player.dart';
import 'package:modu_reader/widgets/reading_page/pdf_pages.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Prefs().initPrefs();
  });

  test('automatic and manual labels map back to physical pages', () {
    final auto =
        PdfPageNumbering.automatic({'contentsStart': 18, 'bodyStart': 23}, 100);
    expect([
      auto.labelAt(17),
      auto.labelAt(18),
      auto.labelAt(22),
      auto.labelAt(23)
    ], [
      'q',
      'i',
      'v',
      '1'
    ]);
    expect(auto.findPages('1', 100), [23]);
    expect(auto.findPages('I', 100), [9, 18]);
    expect(PdfPageNumberStyle.letters.format(27), 'aa');
    expect(PdfPageNumberStyle.roman.format(49), 'xlix');

    final saved = PdfPageBreak.read([
      const PdfPageBreak(40, PdfPageNumberStyle.decimal, 120).toJson(),
      const PdfPageBreak(23, PdfPageNumberStyle.decimal).toJson(),
    ], 100);
    final manual = PdfPageNumbering(breaks: saved!);
    expect(manual.labelAt(39), '17');
    expect(manual.labelAt(40), '120');
    expect(manual.findPages('120', 100), [40]);
    expect(
        PdfPageBreak.read(
            [const PdfPageBreak(2, PdfPageNumberStyle.roman, 3999).toJson()],
            100),
        isNull);
  });

  testWidgets('jump resolves duplicate book labels and accepts physical page',
      (tester) async {
    const numbering = PdfPageNumbering(embedded: ['i', 'ii', 'i', '1', '2']);
    int? target;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Builder(
      builder: (context) => TextButton(
        onPressed: () async => target = await showPdfPageJump(context,
            numbering: numbering, page: 1, total: 5),
        child: const Text('Open'),
      ),
    ))));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Go'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('PDF page 3'));
    await tester.pumpAndSettle();
    expect(target, 3);

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Book page label'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Physical PDF page').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '4');
    await tester.tap(find.text('Go'));
    await tester.pumpAndSettle();
    expect(target, 4);
  });

  testWidgets('PDF numbering starts on physical pages even with scan labels',
      (tester) async {
    final player = EpubPlayerState();
    player.pdfAutomaticNumbering.value =
        const PdfPageNumbering(embedded: ['000092.pdg', '000093.pdg']);
    ({List<PdfPageBreak>? breaks})? result;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Builder(
      builder: (context) => TextButton(
        onPressed: () async => result = await showPdfNumberingEditor(context,
            saved: player.pdfPageBreaks,
            automatic: player.pdfAutomaticNumbering.value!,
            page: 2,
            total: 2),
        child: const Text('Edit'),
      ),
    ))));
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    expect(find.text('Physical PDF pages'), findsOneWidget);
    await tester.tap(find.text('Physical PDF pages'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Automatic').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(result, isNotNull);
    expect(result!.breaks, isNull);
  });

  testWidgets('manual editor can replace auto numbering at the current page',
      (tester) async {
    List<PdfPageBreak>? breaks;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Builder(
      builder: (context) => TextButton(
        onPressed: () async => breaks = (await showPdfNumberingEditor(context,
                saved: null,
                automatic: const PdfPageNumbering(),
                page: 23,
                total: 50))
            ?.breaks,
        child: const Text('Edit'),
      ),
    ))));
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Automatic'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Custom page breaks').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).last, '7');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(breaks?.single.page, 23);
    expect(breaks?.single.start, 7);
  });

  testWidgets('thumbnail tab opens on the current spread of physical pages',
      (tester) async {
    final player = _PdfPlayer();
    var navigations = 0;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
      body: SizedBox(
          width: 320,
          height: 560,
          child: PdfPages(player: player, onNavigate: () => navigations++)),
    )));
    await tester.pumpAndSettle();
    expect(find.text('PDF page 23 / 40'), findsOneWidget);
    expect(find.text('Page 1'), findsOneWidget);
    expect(player.thumbnailRequests, contains(22));
    expect(find.byType(Image), findsWidgets);
    await tester.tap(find.text('Page 1'));
    expect(player.href, 'pdf-page:22');
    expect(navigations, 1);
  });
}

class _PdfPlayer extends EpubPlayerState {
  _PdfPlayer() {
    currentChapter = 23;
    totalChapters = 40;
    pdfNumbering.value =
        PdfPageNumbering.automatic({'contentsStart': 18, 'bodyStart': 23}, 40);
  }

  final thumbnailRequests = <int>[];
  String? href;

  @override
  bool get mounted => true;

  @override
  Future<Map<String, dynamic>> renderPdfRegion(
      Map<String, dynamic> request) async {
    expect(request['source'], 'pdf-thumbnail');
    thumbnailRequests.add(request['page'] as int);
    return {
      'dataUrl':
          'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVQIHWP4z8DwHwAFgAI/ScLttAAAAABJRU5ErkJggg==',
    };
  }

  @override
  void goToHref(String href) => this.href = href;
}
