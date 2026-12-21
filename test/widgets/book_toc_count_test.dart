import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modu_reader/models/toc_item.dart';
import 'package:modu_reader/page/book_player/epub_player.dart';
import 'package:modu_reader/providers/book_toc.dart' show bookTocProvider;
import 'package:modu_reader/widgets/reading_page/widgets/book_toc.dart';

class _Reader extends EpubPlayerState {
  final requests = <String>[];
  @override
  Future<int?> chapterWordCount(String href) async {
    requests.add(href);
    return href == 'c0' ? 3214 : null;
  }
}

class _ReaderKey extends Fake implements GlobalKey<EpubPlayerState> {
  @override
  final _Reader currentState = _Reader();
}

void main() {
  testWidgets('TOC counts visible text chapters once and skips distant rows',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await Prefs().initPrefs();
    final key = _ReaderKey();
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.read(bookTocProvider.notifier).setToc(List.generate(
        100,
        (i) => TocItem(
            id: '$i',
            href: 'c$i',
            label: 'Chapter $i',
            subitems: [],
            level: 1,
            startPage: 1,
            startPercentage: 0)));
    await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
            home: Scaffold(
                body: BookToc(
                    epubPlayerKey: key,
                    hideAppBarAndBottomBar: (_) {},
                    closeDrawer: () {})))));
    await tester.pumpAndSettle();
    expect(find.text('Chapter 0 · 3,214 words'), findsOneWidget);
    expect(find.text('Chapter 1'), findsOneWidget);
    expect(key.currentState.requests.where((e) => e == 'c0'), hasLength(1));
    expect(key.currentState.requests, isNot(contains('c99')));
  });
}
