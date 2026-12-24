import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/models/book.dart';
import 'package:modu_reader/models/current_reading_state.dart';
import 'package:modu_reader/models/custom_css_profile.dart';
import 'package:modu_reader/models/toc_item.dart';
import 'package:modu_reader/page/book_detail.dart';
import 'package:modu_reader/providers/book_toc.dart';
import 'package:modu_reader/providers/current_reading.dart';
import 'package:modu_reader/service/book_player/epub_toc_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('null group links are safe and changing books clears old chapters', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final current = container.read(currentReadingProvider.notifier);
    current.start(CurrentReadingState(book: Book.mock()));
    final group = TocItem.fromJson({
      'label': 'Part One',
      'href': null,
      'subitems': [
        {'label': 'Chapter 1', 'href': 'a.xhtml'}
      ],
    });
    expect(group.href, isEmpty);
    expect(group.subitems.single.href, 'a.xhtml');
    container.read(bookTocProvider.notifier).setToc([group]);
    current.update(percentage: 0.3);
    expect(container.read(bookTocProvider), [group]);
    current.start(CurrentReadingState(book: Book.mock()..id = 2));
    expect(container.read(bookTocProvider), isEmpty);
  });

  testWidgets(
      'book details can override and restore automatic detection for one EPUB',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await Prefs().initPrefs();
    final book = Book.mock()..filePath = 'test.epub';
    final settings = EpubTocSettings(Prefs().prefs, customCssBookKey(book));
    await settings.rememberLanguage('zh');
    await tester
        .pumpWidget(MaterialApp(home: Scaffold(body: EpubTocMenu(book: book))));
    Future<void> choose(String label) async {
      await tester.tap(find.byType(EpubTocMenu));
      await tester.pumpAndSettle();
      await tester
          .tap(find.widgetWithText(CheckedPopupMenuItem<String>, label));
      await tester.pumpAndSettle();
    }

    await choose('Rebuild from English headings');
    await settings.rememberLanguage('zh');
    expect(settings.mode, 'en');
    expect(EpubTocSettings(Prefs().prefs, 'other').mode, 'auto');
    await choose('Automatic (Chinese)');
    expect(settings.mode, 'auto');
    expect(settings.detected, 'zh');
  });
}
