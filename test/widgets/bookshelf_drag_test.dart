import 'dart:async';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/models/book.dart';
import 'package:modu_reader/providers/book_list.dart';
import 'package:modu_reader/widgets/bookshelf/book_bottom_sheet.dart';
import 'package:modu_reader/widgets/bookshelf/book_cover.dart';
import 'package:modu_reader/widgets/bookshelf/book_folder.dart';
import 'package:modu_reader/widgets/bookshelf/book_item.dart';
import 'package:modu_reader/widgets/bookshelf/book_opened_folder.dart';
import 'package:modu_reader/widgets/bookshelf/book_type_badges.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'bookshelf_edit_menu_test.dart' show app;

class _Books extends BookList {
  final moves = <List<int>>[];
  List<List<Book>> entries = [];
  int? destination;
  String? name;
  bool fail = false;
  Completer<void>? pending;
  @override
  Future<List<List<Book>>> build() async {
    ref.keepAlive();
    return entries;
  }

  @override
  Future<void> moveBooksToFolder(Iterable<int> bookIds,
      {int? groupId, String? newFolderName}) async {
    if (fail) throw StateError('fixture');
    moves.add(bookIds.toList());
    destination = groupId;
    name = newFolderName;
    await pending?.future;
  }
}

Book book(int id, {int group = 0}) => Book.mock().copyWith(
    id: id,
    title: 'Book $id',
    groupId: group,
    filePath: 'file/$id.epub',
    coverPath: 'cover/$id.png');
Finder item(int id) =>
    find.byWidgetPredicate((w) => w is BookItem && w.book.id == id);

Future<TestGesture> startDrag(WidgetTester tester, int id) async {
  final gesture = await tester
      .startGesture(tester.getTopLeft(item(id)) + const Offset(40, 40));
  await tester.pump(const Duration(milliseconds: 600));
  return gesture;
}

Future<void> drop(
    WidgetTester tester, TestGesture gesture, Offset target) async {
  await gesture.moveTo(target);
  await tester.pump();
  await gesture.up();
  await tester.pumpAndSettle();
}

final preview = find.byKey(const ValueKey('book-drag-preview'));

Finder coverOf(int id) =>
    find.descendant(of: item(id), matching: find.byType(BookCover));

double _revealOpacity(WidgetTester tester, Finder finder) {
  final fade = find.ancestor(of: finder, matching: find.byType(Opacity)).first;
  return tester.widget<Opacity>(fade).opacity;
}

/// A single shelf tile whose rendered size is controlled by the test.
Future<void> _soloShelf(WidgetTester tester, _Books store,
    {required double width, required double height}) async {
  final entries = [book(1)];
  await tester.pumpWidget(app(
      Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: width,
          height: height,
          child: BookFolder(
            books: entries,
            selectionMode: true,
            selectedBookIds: const {1},
            selectedBooks: entries,
            onSelectionChanged: (_, __) {},
          ),
        ),
      ),
      books: store));
  await tester.pumpAndSettle();
}

void main() {
  late _Books store;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Prefs().initPrefs();
    store = _Books();
  });

  Future<void> shelf(WidgetTester tester,
      {bool list = false,
      bool folder = false,
      Set<int> selected = const {}}) async {
    final entries = [book(1), book(2), book(3, group: folder ? 2 : 0)];
    final selectedIds = {...selected};
    var editing = selected.isNotEmpty;
    await tester.pumpWidget(app(
        StatefulBuilder(
            builder: (context, setState) => Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: entries
                      .map((entry) => SizedBox(
                            width: 200,
                            height: 320,
                            child: BookFolder(
                              key: ValueKey(entry.id),
                              books: [entry],
                              listMode: list,
                              selectionMode: editing,
                              selectedBookIds: selectedIds,
                              selectedBooks: entries
                                  .where((b) => selectedIds.contains(b.id))
                                  .toList(),
                              onSelectionChanged: (b, value) => setState(() {
                                editing = true;
                                value
                                    ? selectedIds.add(b.id)
                                    : selectedIds.remove(b.id);
                              }),
                            ),
                          ))
                      .toList(),
                )),
        books: store));
    await tester.pumpAndSettle();
  }

  testWidgets(
      'long-press drag creates a named folder; cancelling writes nothing',
      (tester) async {
    await shelf(tester);
    await drop(tester, await startDrag(tester, 1), tester.getCenter(item(3)));
    expect(find.text('New folder'), findsWidgets);
    expect(store.moves, isEmpty);
    await tester.tap(find.text('Cancel').last);
    await tester.pumpAndSettle();
    expect(store.moves, isEmpty);
    await drop(tester, await startDrag(tester, 1), tester.getCenter(item(3)));
    await tester.enterText(find.byType(TextField), 'Literature');
    await tester.tap(find.text('Create and move'));
    await tester.pumpAndSettle();
    expect(store.moves, [
      [1, 3]
    ]);
    expect(store.name, 'Literature');
    expect(tester.takeException(), isNull);
  });

  for (final list in [false, true]) {
    testWidgets('batch drag into folder, list=$list', (tester) async {
      await shelf(tester, list: list, folder: true, selected: {1, 2});
      final gesture = await startDrag(tester, 1);
      expect(find.byType(Badge), findsOneWidget);
      await drop(
          tester, gesture, tester.getCenter(find.byKey(const ValueKey(3))));
      expect(store.moves, [
        [1, 2]
      ]);
      expect(store.destination, 2);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('batch onto an unselected book includes that book once',
      (tester) async {
    await shelf(tester, selected: {1, 2});
    await drop(tester, await startDrag(tester, 1), tester.getCenter(item(3)));
    await tester.enterText(find.byType(TextField), 'Batch');
    await tester.tap(find.text('Create and move'));
    await tester.pumpAndSettle();
    expect(store.moves, [
      [1, 2, 3]
    ]);
  });

  testWidgets('dragging unselected book never moves unrelated checked books',
      (tester) async {
    await shelf(tester, folder: true, selected: {2});
    await drop(tester, await startDrag(tester, 1),
        tester.getCenter(find.byKey(const ValueKey(3))));
    expect(store.moves, [
      [1]
    ]);
  });

  testWidgets('self/selected target and ordinary swipe never move books',
      (tester) async {
    await shelf(tester, selected: {1, 2});
    await drop(tester, await startDrag(tester, 1), tester.getCenter(item(2)));
    expect(find.byType(TextField), findsNothing);
    expect(store.moves, isEmpty);
    await tester.drag(item(1), const Offset(400, 0));
    await tester.pumpAndSettle();
    expect(store.moves, isEmpty);
  });

  Future<void> openFolder(WidgetTester tester) async {
    store.entries = [
      [book(1, group: 2), book(2, group: 2)]
    ];
    await tester.pumpWidget(app(
        Builder(
            builder: (context) => TextButton(
                  onPressed: () => showDialog<void>(
                      context: context,
                      builder: (_) => BookOpenedFolder(
                          books: [book(1, group: 2), book(2, group: 2)],
                          groupName: 'Folder')),
                  child: const Text('Open'),
                )),
        books: store));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  testWidgets('folder with many books can scroll to its last book',
      (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await Prefs().prefs.setString('sortField', 'title');
    await Prefs().prefs.setString('sortOrder', 'ascending');
    final books = List.generate(9, (index) => book(index + 1, group: 2));
    store.entries = [books];
    await tester.pumpWidget(app(
        Center(
          child: SizedBox(
            width: 160,
            height: 320,
            child: BookFolder(books: books),
          ),
        ),
        books: store));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(BookFolder));
    await tester.pumpAndSettle();
    // Flutter OH otherwise wraps this already-scrollable grid in another view.
    expect(
        tester.widget<AlertDialog>(find.byType(AlertDialog)).scrollable, false);
    final scrollable = find
        .descendant(
            of: find.byType(BookOpenedFolder),
            matching: find.byType(Scrollable))
        .first;
    await tester.drag(scrollable, const Offset(0, -500));
    await tester.pumpAndSettle();
    final position = tester.state<ScrollableState>(scrollable).position;
    expect(position.pixels, greaterThan(0));
    expect(item(9).hitTestable(), findsOneWidget);
    expect(tester.getBottomLeft(item(9)).dy,
        lessThanOrEqualTo(tester.getBottomLeft(scrollable).dy + 1));
    expect(tester.takeException(), isNull);
    expect(store.moves, isEmpty);
  });

  testWidgets(
      'drop outside moves out, final drop on shelf target closes folder',
      (tester) async {
    await openFolder(tester);
    await drop(tester, await startDrag(tester, 1), const Offset(5, 5));
    expect(store.moves, [
      [1]
    ]);
    expect(store.destination, 0);
    expect(item(1), findsNothing);
    expect(item(2), findsOneWidget);
    final gesture = await startDrag(tester, 2);
    await drop(tester, gesture,
        tester.getCenter(find.byKey(const ValueKey('folder-shelf-drop'))));
    expect(store.moves, [
      [1],
      [2]
    ]);
    expect(find.byType(BookOpenedFolder), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('batch out failure retains selection and allows retry',
      (tester) async {
    await openFolder(tester);
    await tester.longPress(item(1));
    await tester.pumpAndSettle();
    // In the compact folder the lower half may scroll under the action area.
    await tester.tapAt(tester.getTopLeft(item(2)) + const Offset(40, 40));
    await tester.pumpAndSettle();
    store.fail = true;
    await drop(tester, await startDrag(tester, 1), const Offset(5, 5));
    expect(find.textContaining('Could not move the book'), findsOneWidget);
    expect(item(1), findsOneWidget);
    expect(item(2), findsOneWidget);
    store.fail = false;
    await drop(tester, await startDrag(tester, 1), const Offset(5, 5));
    expect(store.moves.single.toSet(), {1, 2});
    expect(find.byType(BookOpenedFolder), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('narrow folder keeps batch drop target reachable',
      (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await openFolder(tester);
    await tester.longPress(item(1));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Select all'));
    await tester.pumpAndSettle();
    final gesture = await startDrag(tester, 1);
    await drop(tester, gesture,
        tester.getCenter(find.byKey(const ValueKey('folder-shelf-drop'))));
    expect(store.moves.single.toSet(), {1, 2});
    expect(find.byType(BookOpenedFolder), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('pending folder move rejects duplicate drop', (tester) async {
    await shelf(tester, folder: true, selected: {1, 2});
    store.pending = Completer<void>();
    final destination = tester.getCenter(find.byKey(const ValueKey(3)));
    await drop(tester, await startDrag(tester, 1), destination);
    await drop(tester, await startDrag(tester, 2), destination);
    expect(store.moves, [
      [1, 2]
    ]);
    store.pending!.complete();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  for (final (width, height) in [
    (58.4, 122.6), // 80px cover preference on a narrow phone.
    (110.7, 232.4), // 120px (default) preference.
    (300.0, 520.0), // 260px preference.
  ]) {
    testWidgets(
        'drag preview keeps the rendered cover size and grab point at ${width}x$height',
        (tester) async {
      tester.view.physicalSize = const Size(500, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await _soloShelf(tester, store, width: width, height: height);
      final originalCover = coverOf(1);
      expect(originalCover, findsOneWidget);
      final originalSize = tester.getSize(originalCover);
      final originalCenter = tester.getCenter(originalCover);
      expect(originalSize, Size(width, height - 60));

      final gesture = await tester.startGesture(tester.getTopLeft(item(1)) +
          Offset(width * 0.45, (height - 60) * 0.45));
      // Long-press starts the drag, then the lift settles before we measure.
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 250));
      expect(preview, findsOneWidget);
      expect(tester.getSize(preview), originalSize);
      final lifted = tester.getRect(preview);
      expect(lifted.center.dx, closeTo(originalCenter.dx, 0.01));
      expect(lifted.center.dy, closeTo(originalCenter.dy, 0.01));
      expect(lifted.width, closeTo(originalSize.width * 1.035, 0.01));
      expect(lifted.height, closeTo(originalSize.height * 1.035, 0.01));

      const delta = Offset(37, -23);
      await gesture.moveBy(delta);
      await tester.pump();
      final moved = tester.getRect(preview);
      expect(moved.center.dx, closeTo(lifted.center.dx + delta.dx, 0.01));
      expect(moved.center.dy, closeTo(lifted.center.dy + delta.dy, 0.01));
      expect(tester.getSize(preview), originalSize);

      await gesture.up();
      await tester.pumpAndSettle();
      expect(preview, findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('releasing before the first drag frame restores the book',
      (tester) async {
    await _soloShelf(tester, store, width: 200, height: 320);
    final gesture = await tester.startGesture(tester.getCenter(coverOf(1)));
    // Fire the long-press timer without giving the overlay a frame to mount.
    await tester.binding.delayed(const Duration(milliseconds: 501));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(preview, findsNothing);
    expect(_revealOpacity(tester, coverOf(1)), 1);
    expect(store.moves, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'drag cover lifts smoothly and returns to its slot when cancelled',
      (tester) async {
    await _soloShelf(tester, store, width: 200, height: 320);
    final originalRect = tester.getRect(coverOf(1));
    final gesture = await tester
        .startGesture(tester.getTopLeft(item(1)) + const Offset(80, 80));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    expect(preview, findsOneWidget);
    final startWidth = tester.getRect(preview).width;
    expect(startWidth, lessThan(originalRect.width * 1.02));

    await tester.pump(const Duration(milliseconds: 60));
    final midWidth = tester.getRect(preview).width;
    expect(midWidth, greaterThan(startWidth));
    expect(midWidth, lessThan(originalRect.width * 1.035));
    await tester.pumpAndSettle();
    expect(tester.getRect(preview).width,
        closeTo(originalRect.width * 1.035, 0.01));

    await gesture.moveBy(const Offset(40, 30));
    await tester.pump();
    final droppedCenter = tester.getRect(preview).center;
    await gesture.up();
    await tester.pump();
    expect(preview, findsOneWidget);
    final returning = tester.getRect(preview);
    expect(returning.center.dx, greaterThan(originalRect.center.dx));
    expect(returning.center.dy, greaterThan(originalRect.center.dy));
    await tester.pump(const Duration(milliseconds: 80));
    final midway = tester.getRect(preview);
    expect(midway.center.dx, lessThan(returning.center.dx));
    expect(midway.center.dx, greaterThan(originalRect.center.dx));
    expect(midway.center.dy, lessThan(returning.center.dy));
    expect(midway.center.dy, greaterThan(originalRect.center.dy));
    expect(droppedCenter.dx, greaterThan(midway.center.dx));
    await tester.pumpAndSettle();
    expect(preview, findsNothing);
    expect(item(1), findsOneWidget);
    expect(tester.getRect(coverOf(1)), originalRect);
    expect(store.moves, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('reduced motion keeps the drag geometry without animating',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'eInkMode': true,
      'eInkDisableAnimations': true,
    });
    await Prefs().initPrefs();
    await _soloShelf(tester, store, width: 180, height: 300);
    final originalRect = tester.getRect(coverOf(1));
    final gesture = await tester
        .startGesture(tester.getTopLeft(item(1)) + const Offset(72, 72));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    expect(preview, findsOneWidget);
    expect(tester.getRect(preview).width,
        closeTo(originalRect.width * 1.035, 0.01));
    await gesture.moveBy(const Offset(30, 20));
    await tester.pump();
    expect(tester.getRect(preview).center.dx,
        closeTo(originalRect.center.dx + 30, 0.01));
    await gesture.up();
    await tester.pump();
    await tester.pump();
    expect(preview, findsNothing);
    expect(tester.getRect(coverOf(1)), originalRect);
    expect(tester.takeException(), isNull);
  });

  testWidgets('dropping on a folder fades the lifted cover in place',
      (tester) async {
    await shelf(tester, folder: true, selected: {1});
    final gesture = await startDrag(tester, 1);
    await tester.pumpAndSettle();
    expect(preview, findsOneWidget);
    final liftedCenter = tester.getRect(preview).center;
    await gesture.moveTo(tester.getCenter(find.byKey(const ValueKey(3))));
    await tester.pump();
    expect(
        tester.getRect(preview).center.dx, greaterThan(liftedCenter.dx + 20));
    final dropCenter = tester.getRect(preview).center;
    await gesture.up();
    await tester.pump();
    expect(preview, findsOneWidget);
    final fade =
        find.ancestor(of: preview, matching: find.byType(Opacity)).first;
    expect(tester.widget<Opacity>(fade).opacity, 1.0);
    await tester.pump(const Duration(milliseconds: 70));
    final midOpacity = tester.widget<Opacity>(fade).opacity;
    expect(midOpacity, inExclusiveRange(0.0, 1.0));
    expect(tester.getRect(preview).center.dx, closeTo(dropCenter.dx, 0.01));
    expect(tester.getRect(preview).center.dy, closeTo(dropCenter.dy, 0.01));
    await tester.pumpAndSettle();
    expect(preview, findsNothing);
    expect(store.moves, [
      [1]
    ]);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'only the clean cover travels; chrome is absent and then staggers back in',
      (tester) async {
    await _soloShelf(tester, store, width: 200, height: 320);
    final check = find.byIcon(Icons.check);
    final menu = find.byIcon(Icons.more_vert);
    expect(find.byType(BookTypeBadges), findsOneWidget);
    expect(check, findsOneWidget);
    expect(menu, findsOneWidget);

    final gesture = await tester
        .startGesture(tester.getTopLeft(item(1)) + const Offset(80, 80));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    expect(preview, findsOneWidget);
    // One complete cover travels, with no shelf chrome on the preview.
    expect(find.descendant(of: preview, matching: find.byType(BookCover)),
        findsOneWidget);
    expect(find.byType(BookTypeBadges), findsNothing);
    expect(find.byType(BookBottomSheet), findsNothing);
    expect(check, findsNothing);
    expect(menu, findsNothing);
    // The original slot is fully concealed, not a faded ghost with overlays.
    expect(_revealOpacity(tester, coverOf(1)), 0.0);

    await gesture.moveBy(const Offset(46, 18));
    await tester.pump();
    expect(find.descendant(of: preview, matching: find.byType(BookCover)),
        findsOneWidget);
    expect(find.byType(BookTypeBadges), findsNothing);
    expect(_revealOpacity(tester, coverOf(1)), 0.0);

    await gesture.up();
    await tester.pump();
    expect(preview, findsOneWidget);
    expect(find.byType(BookTypeBadges), findsNothing);
    await tester.pump(const Duration(milliseconds: 220));
    await tester.pump();
    expect(preview, findsNothing);
    expect(_revealOpacity(tester, coverOf(1)), 1.0);
    expect(find.byType(BookTypeBadges), findsOneWidget);
    expect(check, findsOneWidget);
    expect(menu, findsOneWidget);
    // The landing frame has the clean cover only; chrome starts at zero.
    expect(_revealOpacity(tester, find.byType(BookTypeBadges)), 0.0);
    expect(_revealOpacity(tester, check), 0.0);
    expect(_revealOpacity(tester, menu), 0.0);

    await tester.pump(const Duration(milliseconds: 30));
    expect(_revealOpacity(tester, find.byType(BookTypeBadges)), greaterThan(0));
    expect(_revealOpacity(tester, check), 0.0);
    expect(_revealOpacity(tester, menu), 0.0);
    await tester.pump(const Duration(milliseconds: 60));
    final format = _revealOpacity(tester, find.byType(BookTypeBadges));
    final tick = _revealOpacity(tester, check);
    final dots = _revealOpacity(tester, menu);
    expect(format, inExclusiveRange(0.0, 1.0));
    expect(tick, inExclusiveRange(0.0, format));
    expect(dots, inExclusiveRange(0.0, tick));
    await tester.pumpAndSettle();
    expect(_revealOpacity(tester, find.byType(BookTypeBadges)), 1.0);
    expect(_revealOpacity(tester, check), 1.0);
    expect(_revealOpacity(tester, menu), 1.0);
    expect(store.moves, isEmpty);
    expect(tester.takeException(), isNull);
  });
}
