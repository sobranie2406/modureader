import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/dao/search_repository.dart';
import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/models/search_result_data.dart';
import 'package:modu_reader/page/search/search_page.dart';
import 'package:modu_reader/providers/search.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ScopeCall {
  const ScopeCall(this.books, this.notes, this.bookmarks, this.bookId);

  final bool books;
  final bool notes;
  final bool bookmarks;
  final int? bookId;
}

class ScopeFixture extends SearchRepository {
  final calls = <ScopeCall>[];
  @override
  Future<SearchResultData> search(String keyword,
      {int? bookId,
      DateTime? from,
      DateTime? to,
      int? limit,
      bool includeBooks = true,
      bool includeNotes = true,
      bool? includeBookmarks}) async {
    calls.add(ScopeCall(
        includeBooks, includeNotes, includeBookmarks ?? includeNotes, bookId));
    return SearchResultData.empty;
  }
}

void main() {
  late ScopeFixture repository;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Prefs().initPrefs();
    repository = ScopeFixture();
  });

  Future<void> pumpSearch(WidgetTester tester,
      {bool notesOnly = false, int? bookId}) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [searchRepositoryProvider.overrideWithValue(repository)],
      child: MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: L10n.supportedLocales,
        localizationsDelegates: const [
          L10n.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        home: SearchPage(notesOnly: notesOnly, bookId: bookId),
      ),
    ));
    await tester.pumpAndSettle();
  }

  bool chipSelected(WidgetTester tester, String key) =>
      tester.widget<FilterChip>(find.byKey(ValueKey(key))).selected;

  testWidgets('all sources default on and can be narrowed independently',
      (tester) async {
    await pumpSearch(tester);
    const sources = ['books', 'notes', 'bookmarks', 'settings'];
    for (final source in sources) {
      expect(chipSelected(tester, 'search-scope-$source'), isTrue);
    }
    await tester.enterText(find.byType(TextField), '关键词');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();

    // Check all 16 combinations, including settings alone and no selection.
    for (var mask = 15; mask >= 0; mask--) {
      bool enabled(int index) => (mask & (1 << index)) != 0;
      for (final (index, source) in sources.indexed) {
        final key = 'search-scope-$source';
        if (chipSelected(tester, key) == enabled(index)) continue;
        final calls = repository.calls.length;
        await tester.tap(find.byKey(ValueKey(key)));
        await tester.pumpAndSettle();
        if (source == 'settings' || mask == 0 || mask == 8) {
          expect(repository.calls.length, calls);
        }
      }
      for (final (index, source) in sources.indexed) {
        expect(chipSelected(tester, 'search-scope-$source'), enabled(index));
        expect(find.byKey(ValueKey('search-section-$source')),
            enabled(index) ? findsOneWidget : findsNothing);
      }
      if (mask == 4) {
        expect(
            tester
                .widget<TextField>(find.byType(TextField))
                .decoration!
                .hintText,
            '搜索书签、备注或章节');
      }
      if (enabled(0) || enabled(1) || enabled(2)) {
        final call = repository.calls.last;
        expect(call.books, enabled(0));
        expect(call.notes, enabled(1));
        expect(call.bookmarks, enabled(2));
        expect(call.bookId, isNull);
      }
    }
    expect(find.byKey(const ValueKey('search-scope-empty')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('in-book search stays notes-only without a scope bar',
      (tester) async {
    await pumpSearch(tester, notesOnly: true, bookId: 42);
    expect(find.byKey(const ValueKey('search-scope-books')), findsNothing);
    expect(find.byKey(const ValueKey('search-scope-notes')), findsNothing);
    await tester.enterText(find.byType(TextField), '关键词');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(repository.calls.single.books, isFalse);
    expect(repository.calls.single.notes, isTrue);
    expect(repository.calls.single.bookmarks, isTrue);
    expect(repository.calls.single.bookId, 42);
    expect(tester.takeException(), isNull);
  });
  for (final mode in [(true, null), (false, 42)]) {
    testWidgets('note search scope stays consistent for $mode', (tester) async {
      await pumpSearch(tester, notesOnly: mode.$1, bookId: mode.$2);
      await tester.enterText(find.byType(TextField), 'keyword');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(repository.calls.single.books, isFalse);
      expect(repository.calls.single.notes, isTrue);
      expect(repository.calls.single.bookId, mode.$2);
      expect(find.byKey(const ValueKey('search-section-books')), findsNothing);
      expect(
          find.byKey(const ValueKey('search-section-notes')), findsOneWidget);
      expect(find.byType(FilterChip), findsNothing);
    });
  }
}
