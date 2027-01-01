import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/models/document_reading_mode.dart';
import 'package:modu_reader/service/book_player/pdf_reading_state_store.dart';
import 'package:modu_reader/widgets/reading_page/more_settings/style_settings.dart';
import 'package:modu_reader/widgets/reading_page/pdf_reading_controls.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Prefs().initPrefs();
  });

  test('only confirmed PDF/image EPUB can expose the document menu', () {
    for (final path in ['book.txt', 'book.md', 'book.cbz']) {
      for (final mode in ['pdf', 'image-epub', 'standard', null]) {
        expect(DocumentReadingMode.fromDetection(path, mode).hasDocumentMenu,
            isFalse);
      }
    }
    expect(DocumentReadingMode.fromDetection('book.EPUB', 'image-epub'),
        DocumentReadingMode.imageEpub);
    for (final path in ['book.MOBI', 'book.azw3', 'book.fb2']) {
      expect(DocumentReadingMode.fromDetection(path, 'image-epub'),
          DocumentReadingMode.imageEpub);
      expect(DocumentReadingMode.fromDetection(path, 'standard'),
          DocumentReadingMode.standard);
      expect(DocumentReadingMode.fromDetection(path, null),
          DocumentReadingMode.standard);
    }
    expect(DocumentReadingMode.fromDetection('book.PDF', 'pdf'),
        DocumentReadingMode.pdf);
    expect(
        DocumentReadingMode.fromDetection('novel.epub', 'standard')
            .hasDocumentMenu,
        isFalse);
    expect(
        DocumentReadingMode.fromDetection('novel.epub', null).hasDocumentMenu,
        isFalse);
    expect(
        DocumentReadingMode.fromDetection('novel.epub', 'pdf').hasDocumentMenu,
        isFalse);
  });

  test('automatic initial mode is per-book; explicit off survives reopening',
      () async {
    final store = PdfReadingStateStore(Prefs().prefs);
    expect(store.hasSavedMode('image'), isFalse);
    await store.setEnabled('image', true);
    expect(store.hasSavedMode('image'), isTrue);
    await store.setEnabled('image', false);
    final reopened = PdfReadingStateStore(Prefs().prefs);
    expect(reopened.hasSavedMode('image'), isTrue);
    expect(reopened.read('image')['enabled'], isFalse);
    expect(reopened.hasSavedMode('other'), isFalse);
  });

  testWidgets(
      'standard style menu retains Preview 3 controls without document additions',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: L10n.localizationsDelegates,
      supportedLocales: L10n.supportedLocales,
      home: const Scaffold(body: SingleChildScrollView(child: StyleSettings())),
    ));
    await tester.pumpAndSettle();
    expect(find.byType(PdfReadingControls), findsNothing);
    for (final label in [
      'Document type inspection',
      'Scanned image pages',
      'PDF crop and panels',
      'Read cropped panels'
    ]) {
      expect(find.text(label), findsNothing);
    }
    // Preview 3 has five StyleSliders (including heading spacing) plus two margin Sliders.
    expect(find.byType(StyleSlider), findsNWidgets(5));
    expect(find.byType(Slider), findsNWidgets(7));
    expect(find.byType(SwitchListTile), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
