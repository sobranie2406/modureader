import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/models/book.dart';
import 'package:modu_reader/models/book_note.dart';
import 'package:modu_reader/widgets/book_notes/book_notes_list.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUpAll(() async {
    await L10n.delegate.load(const Locale('zh'));
    await L10n.delegate.load(const Locale('en'));
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Prefs().initPrefs();
  });

  testWidgets('bookmark toast dismisses itself after five seconds',
      (tester) async {
    final book = Book.mock();
    final note = BookNote(
      bookId: book.id,
      content: '第 1 页',
      cfi: 'epubcfi(/6/2)',
      chapter: '第一章',
      type: 'bookmark',
      color: 'FF0000',
      createTime: DateTime(2026),
      updateTime: DateTime(2026),
    );
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: L10n.supportedLocales,
        localizationsDelegates: L10n.localizationsDelegates,
        home: Scaffold(
          body: Consumer(
            builder: (context, ref, _) => TextButton(
              key: const ValueKey('add-bookmark'),
              onPressed: () => BookNotesList.bookmarkSaved(context, ref, book,
                  note,
                  edit: false),
              child: const Text('add'),
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('add-bookmark')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final snackBar = find.byType(SnackBar);
    expect(snackBar, findsOneWidget);
    final widget = tester.widget<SnackBar>(snackBar);
    expect(widget.duration, const Duration(seconds: 5));
    // Flutter 3.47 defaults persist to true when the SnackBar has an action;
    // the bookmark toast must opt out or it stays until manually dismissed.
    expect(widget.persist, isFalse);
    expect(find.text('已添加书签'), findsOneWidget);
    expect(find.text('编辑'), findsOneWidget);

    // Still visible one second before the timer fires, then auto-dismissed.
    await tester.pump(const Duration(seconds: 4));
    expect(snackBar, findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1200));
    await tester.pumpAndSettle();
    expect(snackBar, findsNothing);
    expect(tester.takeException(), isNull);
  });
}
