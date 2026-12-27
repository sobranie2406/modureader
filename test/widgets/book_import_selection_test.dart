import 'dart:io';
import 'package:modu_reader/service/receive_file/external_book_inbox.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:modu_reader/service/book_import_source.dart';
import 'package:modu_reader/widgets/bookshelf/book_import_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<BuildContext> smallPhone(WidgetTester tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    return tester.element(find.byType(Scaffold));
  }

  for (final (button, expected) in [
    ('Skip all', ExistingBookAction.skip),
    ('Link all', ExistingBookAction.link),
  ]) {
    testWidgets('$button applies once per import, not to the next batch',
        (tester) async {
      final context = await smallPhone(tester);
      final prompt = ExistingBookPrompt(multiple: true);
      final first = prompt.ask(context, 'folder/first.epub');
      await tester.pumpAndSettle();
      expect(find.text('folder/first.epub'), findsOneWidget);
      await tester.tap(find.text(button));
      await tester.pumpAndSettle();
      expect(await first, expected);
      final second = prompt.ask(context, 'second.pdf');
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(await second, expected);
      final next = ExistingBookPrompt(multiple: true).ask(context, 'next.epub');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel import'));
      await tester.pumpAndSettle();
      expect(await next, ExistingBookAction.cancel);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('individual actions prompt again and back cancels the batch',
      (tester) async {
    final context = await smallPhone(tester);
    final prompt = ExistingBookPrompt(multiple: true);
    for (final (button, expected) in [
      ('Skip', ExistingBookAction.skip),
      ('Link', ExistingBookAction.link),
    ]) {
      final choice = prompt.ask(context, 'book.pdf');
      await tester.pumpAndSettle();
      await tester.tap(find.text(button));
      await tester.pumpAndSettle();
      expect(await choice, expected);
    }
    final last = prompt.ask(context, 'last.pdf');
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(1, 1));
    await tester.pumpAndSettle();
    expect(find.text('last.pdf'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(await last, ExistingBookAction.cancel);
  });

  testWidgets('single original has no batch actions', (tester) async {
    final context = await smallPhone(tester);
    final choice =
        ExistingBookPrompt(multiple: false).ask(context, 'single.pdf');
    await tester.pumpAndSettle();
    expect(find.text('Skip all'), findsNothing);
    expect(find.text('Link all'), findsNothing);
    await tester.tap(find.text('Link'));
    await tester.pumpAndSettle();
    expect(await choice, ExistingBookAction.link);
  });

  testWidgets(
      'dropping a folder queues books without any confirmation or result dialog',
      (tester) async {
    final root = Directory.systemTemp.createTempSync('modu-drop-ui-');
    addTearDown(() {
      externalBookInbox.detach();
      root.deleteSync(recursive: true);
    });
    File('${root.path}/one.epub').writeAsStringSync('one');
    Directory('${root.path}/nested').createSync();
    File('${root.path}/nested/two.pdf').writeAsStringSync('two');
    final received = <String>[];
    externalBookInbox.attach((paths) async {
      received.addAll(paths);
    });
    late BuildContext dropContext;
    late WidgetRef dropRef;
    await tester.pumpWidget(ProviderScope(child: MaterialApp(home: Consumer(
      builder: (context, ref, _) {
        dropContext = context;
        dropRef = ref;
        return const Scaffold(body: Text('shelf'));
      },
    ))));
    await tester.runAsync(() =>
        pickBooksForImport(dropContext, dropRef, droppedPaths: [root.path]));
    await tester.pumpAndSettle();
    expect(received, hasLength(2));
    expect(find.byType(BookImportSelection), findsNothing);
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('in-place notice and selection fit a small phone',
      (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
            body: BookImportSelection(inPlace: true, entries: [
      BookImportEntry(id: 'a', name: 'book.epub', label: 'book.epub'),
    ]))));
    expect(tester.takeException(), isNull);
  });
  testWidgets(
      'in-place selection explains scope, backups and conversion limits',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
            body: BookImportSelection(inPlace: true, entries: [
      BookImportEntry(id: 'a', name: 'book.epub', label: 'book.epub'),
    ]))));
    expect(find.textContaining('without uploading'), findsOneWidget);
    expect(
        find.textContaining('Notes and progress still sync'), findsOneWidget);
    expect(find.textContaining('TXT, Markdown or UMD'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
      'folder defaults to all books, allows individual selection and returns only chosen entries',
      (tester) async {
    const entries = [
      BookImportEntry(id: 'a', name: 'same.epub', label: 'a/same.epub'),
      BookImportEntry(id: 'b', name: 'same.epub', label: 'b/same.epub'),
    ];
    BookImportSelectionResult? result;
    await tester.pumpWidget(MaterialApp(
        home: Builder(
            builder: (context) => Scaffold(
                  body: TextButton(
                      onPressed: () async {
                        result = await showDialog<BookImportSelectionResult>(
                            context: context,
                            builder: (_) => const BookImportSelection(
                                entries: entries, allowCollections: true));
                      },
                      child: const Text('open')),
                ))));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    final collections = find.widgetWithText(
        CheckboxListTile, 'Create collections from subfolders');
    expect(tester.widget<CheckboxListTile>(collections).value, false);
    await tester.tap(collections);
    expect(
        tester.widget<CheckboxListTile>(find.byKey(const ValueKey('a'))).value,
        true);
    await tester.tap(find.byKey(const ValueKey('a')));
    await tester.pump();
    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();
    expect(result!.entries.map((e) => e.id), ['b']);
    expect(result!.createCollections, true);
    expect(tester.takeException(), isNull);
  });
}
