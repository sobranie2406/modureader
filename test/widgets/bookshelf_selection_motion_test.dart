// The standalone shelf harness intentionally overrides its providers at the root.

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/enums/sync_direction.dart';
import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/models/book.dart';
import 'package:modu_reader/models/sync_state_model.dart';
import 'package:modu_reader/models/sync_status.dart';
import 'package:modu_reader/models/tag.dart';
import 'package:modu_reader/models/tb_group.dart';
import 'package:modu_reader/page/home_page/bookshelf_page.dart';
import 'package:modu_reader/providers/book_list.dart';
import 'package:modu_reader/providers/sync.dart';
import 'package:modu_reader/providers/sync_status.dart';
import 'package:modu_reader/providers/tags.dart';
import 'package:modu_reader/providers/tb_groups.dart';
import 'package:modu_reader/widgets/bookshelf/book_item.dart';
import 'package:modu_reader/widgets/bookshelf/book_opened_folder.dart';
import 'package:modu_reader/widgets/bookshelf/selection_chrome_switcher.dart';
import 'package:provider/provider.dart' as legacy;
import 'package:shared_preferences/shared_preferences.dart';

class _IdleSync extends Notifier<SyncStateModel> implements Sync {
  @override
  SyncStateModel build() => const SyncStateModel(
      direction: SyncDirection.both,
      isSyncing: false,
      total: 0,
      count: 0,
      fileName: '');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _SyncStatus extends SyncStatus {
  @override
  Future<SyncStatusModel> build() async => const SyncStatusModel(
      localOnly: [],
      remoteOnly: [],
      both: [],
      nonExistent: [],
      downloading: [],
      uploading: []);
}

class _Groups extends GroupDao {
  @override
  Future<List<TbGroup>> build() async => [const TbGroup(id: 2, name: 'Folder')];
}

class _Tags extends TagList {
  @override
  Future<List<Tag>> build() async => [];
}

class _Books extends BookList {
  _Books(this.entries);
  final List<List<Book>> entries;

  @override
  Future<List<List<Book>>> build() async {
    ref.keepAlive();
    return entries;
  }
}

Book book(int id, {int group = 0}) => Book.mock().copyWith(
    id: id,
    title: 'Book $id',
    groupId: group,
    filePath: 'file/$id.epub',
    coverPath: 'cover/$id.png');

/// The scope is created directly inside [WidgetTester.pumpWidget] so the
/// providers below are the app-wide ones rather than a nested scope.
Widget shelfHome(Widget home) => legacy.ChangeNotifierProvider<Prefs>.value(
      value: Prefs(),
      child: MaterialApp(
        locale: const Locale('en'),
        supportedLocales: L10n.supportedLocales,
        localizationsDelegates: const [
          L10n.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        home: home,
      ),
    );

Future<void> pumpShelf(WidgetTester tester, List<Book> books) async {
  await tester.pumpWidget(ProviderScope(
    overrides: [
      syncProvider.overrideWith(_IdleSync.new),
      syncStatusProvider.overrideWith(_SyncStatus.new),
      groupDaoProvider.overrideWith(_Groups.new),
      tagListProvider.overrideWith(_Tags.new),
      bookListProvider
          .overrideWith(() => _Books(books.map((e) => [e]).toList())),
    ],
    child: shelfHome(const BookshelfPage()),
  ));
  await tester.pumpAndSettle();
}

Future<void> pumpFolder(WidgetTester tester, List<Book> books) async {
  await tester.pumpWidget(ProviderScope(
    overrides: [
      syncProvider.overrideWith(_IdleSync.new),
      syncStatusProvider.overrideWith(_SyncStatus.new),
      groupDaoProvider.overrideWith(_Groups.new),
      tagListProvider.overrideWith(_Tags.new),
      bookListProvider.overrideWith(() => _Books([books])),
    ],
    child: shelfHome(
        Scaffold(body: BookOpenedFolder(books: books, groupName: 'Folder'))),
  ));
  await tester.pumpAndSettle();
}

Finder slot(String key) => find.byKey(ValueKey<String>(key));

Finder dialogSurface() => find
    .descendant(
        of: find.byType(AlertDialog),
        matching: find.byWidgetPredicate(
            (widget) => widget is Material && widget.type == MaterialType.card))
    .first;

/// Returns the opacity of a layer, or null when that layer is no longer in
/// the tree (the outgoing layer is dropped once the animation settles).
double? maybeLayerOpacity(WidgetTester tester, String slotKey,
    {required bool selection}) {
  final layer = find.descendant(
      of: slot(slotKey),
      matching: find.byKey(
          selection ? selectionChromeSelectionKey : selectionChromeNormalKey));
  if (layer.evaluate().isEmpty) return null;
  final fade =
      find.descendant(of: layer, matching: find.byType(FadeTransition)).first;
  return tester.widget<FadeTransition>(fade).opacity.value;
}

double layerOpacity(WidgetTester tester, String slotKey,
    {required bool selection}) {
  final opacity =
      maybeLayerOpacity(tester, slotKey, selection: selection);
  expect(opacity, isNotNull);
  return opacity!;
}

/// The two layers must never be partially opaque at the same time. That is
/// exactly what made the recorded exit look like a double exposure.
void expectNoGhosting(WidgetTester tester, String slotKey) {
  final normal = maybeLayerOpacity(tester, slotKey, selection: false) ?? 0;
  final selection = maybeLayerOpacity(tester, slotKey, selection: true) ?? 0;
  expect(normal > 0 && selection > 0, isFalse,
      reason: 'normal=$normal selection=$selection in $slotKey');
}

/// Position of the outgoing layer's fade box, used to prove it does not jump
/// when the incoming layer takes over as the stack's sizing child.
Rect layerRect(WidgetTester tester, String slotKey,
    {required bool selection}) {
  final layer = find.descendant(
      of: slot(slotKey),
      matching: find.byKey(
          selection ? selectionChromeSelectionKey : selectionChromeNormalKey));
  expect(layer, findsOneWidget);
  final fade =
      find.descendant(of: layer, matching: find.byType(FadeTransition)).first;
  return tester.getRect(fade);
}

Future<void> secondaryTap(WidgetTester tester, Finder target) async {
  await tester.tap(target,
      buttons: kSecondaryButton, kind: PointerDeviceKind.mouse);
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Prefs().initPrefs();
  });

  testWidgets(
      'shelf selection chrome never shows both layers at once and fades out with its last count',
      (tester) async {
    final books = [book(1), book(2)];
    await pumpShelf(tester, books);
    final titleSlot = 'bookshelf-title-chrome';
    final actionsSlot = 'bookshelf-actions-chrome';
    final bodySlot = 'bookshelf-body-chrome';
    final heightBefore = tester.getSize(slot(bodySlot)).height;
    expect(layerOpacity(tester, titleSlot, selection: false), 1);
    expect(find.text('New folder'), findsNothing);

    await secondaryTap(tester, find.byType(BookItem).first);
    await tester.pump();
    expect(layerOpacity(tester, titleSlot, selection: true), 0);
    expect(layerOpacity(tester, bodySlot, selection: true), 0);
    expectNoGhosting(tester, titleSlot);
    expectNoGhosting(tester, bodySlot);

    // The outgoing rows fade away first while the incoming rows stay at zero.
    await tester.pump(const Duration(milliseconds: 30));
    final normalEarly = layerOpacity(tester, titleSlot, selection: false);
    expect(normalEarly, inExclusiveRange(0, 1));
    expect(normalEarly, lessThan(1));
    expect(layerOpacity(tester, titleSlot, selection: true), 0);
    expect(layerOpacity(tester, actionsSlot, selection: true), 0);
    expect(layerOpacity(tester, bodySlot, selection: true), 0);
    expectNoGhosting(tester, titleSlot);
    expectNoGhosting(tester, actionsSlot);
    expectNoGhosting(tester, bodySlot);

    // Empty window: neither layer is visible (t ~= 66ms of 160ms).
    await tester.pump(const Duration(milliseconds: 36));
    expect(layerOpacity(tester, titleSlot, selection: false), 0);
    expect(layerOpacity(tester, titleSlot, selection: true), 0);
    expectNoGhosting(tester, titleSlot);

    // Then the incoming rows fade in; the outgoing ones are already gone.
    await tester.pump(const Duration(milliseconds: 44));
    final titleMid = layerOpacity(tester, titleSlot, selection: true);
    expect(titleMid, inExclusiveRange(0, 1));
    expect(layerOpacity(tester, titleSlot, selection: false), 0);
    expectNoGhosting(tester, titleSlot);
    expectNoGhosting(tester, bodySlot);

    await tester.pump(const Duration(milliseconds: 30));
    final heightMid = tester.getSize(slot(bodySlot)).height;
    await tester.pumpAndSettle();
    final heightAfter = tester.getSize(slot(bodySlot)).height;
    expect(heightAfter, greaterThan(heightBefore));
    expect(heightMid, inExclusiveRange(heightBefore, heightAfter));
    expect(layerOpacity(tester, titleSlot, selection: true), 1);
    expect(layerOpacity(tester, actionsSlot, selection: true), 1);
    expect(layerOpacity(tester, bodySlot, selection: true), 1);
    // The outgoing regular chrome is gone once the transition settles.
    expect(
        find.descendant(
            of: slot(titleSlot),
            matching: find.byKey(selectionChromeNormalKey)),
        findsNothing);
    expect(find.text('New folder'), findsOneWidget);
    expect(find.byTooltip('Exit selection'), findsOneWidget);

    // Selecting another book updates the count without replaying the reveal.
    await tester.tap(find.byType(BookItem).last);
    await tester.pump();
    expect(find.text('2 books selected'), findsOneWidget);
    expect(layerOpacity(tester, titleSlot, selection: true), 1);
    expect(layerOpacity(tester, bodySlot, selection: true), 1);
    expect(
        find.descendant(
            of: slot(titleSlot),
            matching: find.byKey(selectionChromeNormalKey)),
        findsNothing);

    // Exiting keeps the old count readable while the controls fade out, but
    // the outgoing buttons cannot be hit.
    await tester.tap(find.byTooltip('Exit selection'));
    await tester.pump();
    expect(find.text('2 books selected'), findsOneWidget);
    expect(find.text('0 books selected'), findsNothing);
    expect(find.text('New folder').hitTestable(), findsNothing);
    expect(layerOpacity(tester, titleSlot, selection: false), 0);
    expectNoGhosting(tester, titleSlot);

    await tester.pump(const Duration(milliseconds: 70));
    // Still fading out; the normal layer has not appeared yet.
    expect(layerOpacity(tester, titleSlot, selection: true),
        inExclusiveRange(0, 1));
    expect(layerOpacity(tester, titleSlot, selection: false), 0);
    expectNoGhosting(tester, titleSlot);

    await tester.pump(const Duration(milliseconds: 40));
    // Now the normal layer fades in; the selection layer is already gone.
    expect(layerOpacity(tester, titleSlot, selection: false),
        inExclusiveRange(0, 1));
    expect(layerOpacity(tester, titleSlot, selection: true), 0);
    expectNoGhosting(tester, titleSlot);

    await tester.pumpAndSettle();
    expect(find.text('2 books selected'), findsNothing);
    expect(find.text('New folder'), findsNothing);
    expect(find.byTooltip('Exit selection'), findsNothing);
    expect(layerOpacity(tester, titleSlot, selection: false), 1);
    expect(tester.getSize(slot(bodySlot)).height, heightBefore);
    expect(tester.takeException(), isNull);
  });

  testWidgets('outgoing selection actions keep their position while fading out',
      (tester) async {
    await pumpShelf(tester, [book(1), book(2)]);
    await secondaryTap(tester, find.byType(BookItem).first);
    await tester.pumpAndSettle();
    final bodySlot = 'bookshelf-body-chrome';
    final before = layerRect(tester, bodySlot, selection: true);

    await tester.tap(find.byTooltip('Exit selection'));
    final positions = <Rect>[before];
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 12));
      expectNoGhosting(tester, bodySlot);
      positions.add(layerRect(tester, bodySlot, selection: true));
    }
    await tester.pumpAndSettle();

    // Same origin throughout: no one-frame jump from centred to left edge.
    for (final rect in positions.skip(1)) {
      expect(rect.left, closeTo(before.left, 0.5));
      expect(rect.top, closeTo(before.top, 0.5));
      expect(rect.size, before.size);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'folder dialog animates title, actions and height in both directions',
      (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final books = [for (var id = 1; id <= 4; id++) book(id, group: 2)];
    await pumpFolder(tester, books);
    final titleSlot = 'folder-title-chrome';
    final actionsSlot = 'folder-actions-chrome';
    final surfaceBefore = tester.getSize(dialogSurface());
    expect(find.text('Folder'), findsOneWidget);
    expect(find.text('New folder'), findsNothing);

    await secondaryTap(tester, find.byType(BookItem).first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 30));
    final normalEarly = layerOpacity(tester, titleSlot, selection: false);
    expect(normalEarly, inExclusiveRange(0, 1));
    expect(layerOpacity(tester, titleSlot, selection: true), 0);
    expect(layerOpacity(tester, actionsSlot, selection: true), 0);
    expectNoGhosting(tester, titleSlot);
    expectNoGhosting(tester, actionsSlot);

    await tester.pump(const Duration(milliseconds: 36));
    expect(layerOpacity(tester, titleSlot, selection: false), 0);
    expect(layerOpacity(tester, titleSlot, selection: true), 0);

    await tester.pump(const Duration(milliseconds: 44));
    expect(layerOpacity(tester, titleSlot, selection: true),
        inExclusiveRange(0, 1));
    expect(layerOpacity(tester, actionsSlot, selection: true),
        inExclusiveRange(0, 1));
    expect(layerOpacity(tester, titleSlot, selection: false), 0);
    expectNoGhosting(tester, titleSlot);
    expectNoGhosting(tester, actionsSlot);

    await tester.pump(const Duration(milliseconds: 30));
    final heightMid = tester.getSize(dialogSurface()).height;
    await tester.pumpAndSettle();
    final surfaceAfter = tester.getSize(dialogSurface());
    expect(surfaceAfter.width, surfaceBefore.width);
    expect(surfaceAfter.height, greaterThan(surfaceBefore.height));
    expect(
        heightMid, inExclusiveRange(surfaceBefore.height, surfaceAfter.height));
    expect(find.text('1 books selected'), findsOneWidget);
    expect(find.text('New folder'), findsOneWidget);
    expect(find.text('Folder'), findsNothing);

    await tester.tap(find.text('Cancel'));
    await tester.pump();
    expect(find.text('1 books selected'), findsOneWidget);
    expect(find.text('New folder').hitTestable(), findsNothing);
    expectNoGhosting(tester, titleSlot);
    await tester.pump(const Duration(milliseconds: 70));
    expect(layerOpacity(tester, titleSlot, selection: true),
        inExclusiveRange(0, 1));
    expect(layerOpacity(tester, titleSlot, selection: false), 0);
    expectNoGhosting(tester, titleSlot);
    await tester.pump(const Duration(milliseconds: 40));
    expect(layerOpacity(tester, titleSlot, selection: false),
        inExclusiveRange(0, 1));
    expect(layerOpacity(tester, titleSlot, selection: true), 0);
    expectNoGhosting(tester, titleSlot);
    await tester.pumpAndSettle();
    expect(find.text('1 books selected'), findsNothing);
    expect(find.text('New folder'), findsNothing);
    expect(find.text('Folder'), findsOneWidget);
    expect(layerOpacity(tester, titleSlot, selection: false), 1);
    expect(tester.getSize(dialogSurface()), surfaceBefore);
    expect(tester.takeException(), isNull);
  });

  testWidgets('transparent toolbar controls cannot intercept taps',
      (tester) async {
    await pumpShelf(tester, [book(1), book(2)]);
    await secondaryTap(tester, find.byType(BookItem).first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    final exit = find.byTooltip('Exit selection');
    expect(layerOpacity(tester, 'bookshelf-actions-chrome', selection: true), 0);
    await tester.tapAt(tester.getCenter(exit));
    await tester.pumpAndSettle();
    expect(exit, findsOneWidget);

    await tester.tap(exit);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    expect(layerOpacity(tester, 'bookshelf-actions-chrome', selection: false), 0);
    final sort = find.byIcon(Icons.sort);
    expect(sort, findsOneWidget);
    expect(sort.hitTestable(), findsNothing);
    await tester.pumpAndSettle();
    expect(sort.hitTestable(), findsOneWidget);
  });

  testWidgets('the shelf shrinks during the exit fade and finishes with it',
      (tester) async {
    await pumpShelf(tester, [book(1), book(2)]);
    final bar = slot('bookshelf-body-chrome');
    final normal = tester.getSize(bar).height;
    await secondaryTap(tester, find.byType(BookItem).first);
    await tester.pumpAndSettle();
    final selected = tester.getSize(bar).height;
    await tester.tap(find.byTooltip('Exit selection'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(tester.getSize(bar).height, inExclusiveRange(normal, selected));
    await tester.pump(const Duration(milliseconds: 80));
    expect(tester.getSize(bar).height, closeTo(normal, 0.1));
    await tester.pumpAndSettle();
    expect(tester.getSize(bar).height, normal);
  });

  testWidgets('reversing selection mid-reveal leaves no ghost controls',
      (tester) async {
    await pumpShelf(tester, [book(1), book(2)]);
    await secondaryTap(tester, find.byType(BookItem).first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 110));
    expect(layerOpacity(tester, 'bookshelf-actions-chrome', selection: true),
        inExclusiveRange(0, 1));
    expect(find.byTooltip('Exit selection').hitTestable(), findsOneWidget);
    await tester.tap(find.byTooltip('Exit selection'));
    await tester.pump(const Duration(milliseconds: 30));
    expectNoGhosting(tester, 'bookshelf-title-chrome');
    await tester.pumpAndSettle();
    expect(find.byTooltip('Exit selection'), findsNothing);
    expect(find.text('New folder'), findsNothing);
    expect(find.text('1 books selected'), findsNothing);
    expect(layerOpacity(tester, 'bookshelf-title-chrome', selection: false), 1);
    expect(find.byIcon(Icons.search), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'E-Ink motion setting swaps shelf chrome without intermediate frames',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'eInkMode': true,
      'eInkDisableAnimations': true,
    });
    await Prefs().initPrefs();
    await pumpShelf(tester, [book(1)]);
    await secondaryTap(tester, find.byType(BookItem).first);
    await tester.pump();
    expect(find.text('New folder'), findsOneWidget);
    expect(find.byTooltip('Exit selection'), findsOneWidget);
    expect(
        find.descendant(
            of: slot('bookshelf-title-chrome'),
            matching: find.byType(FadeTransition)),
        findsNothing);
    await tester.tap(find.byTooltip('Exit selection'));
    await tester.pump();
    expect(find.text('New folder'), findsNothing);
    expect(find.byIcon(Icons.search), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
