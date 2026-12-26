import 'dart:async';

import 'package:modu_reader/page/book_player/image_viewer.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const pixel =
    'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAACAAAAAgCAYAAABzenr0AAAAK0lEQVR4nO3OIQEAAAwEoetfeovxBoGnq1tKQEBAQEBAQEBAQEBAQEBgHXhUDfhqRFDd3gAAAABJRU5ErkJggg==';

Future<void> ready(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
  // Native image decoding needs the real event loop, outside the fake clock.
  await tester
      .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Prefs().initPrefs();
  });
  test(
      'gallery bridge accepts integer-valued numbers and rejects invalid indices',
      () {
    for (final count in [127, 127.0]) {
      final index =
          ImageGalleryIndex.fromBridge({'count': count, 'initialIndex': 10.0});
      expect([index.count, index.initialIndex], [127, 10]);
    }
    for (final payload in [
      null,
      {'count': 0, 'initialIndex': 0},
      {'count': 127, 'initialIndex': 127},
      {'count': 127, 'initialIndex': -1},
      {'count': 127, 'initialIndex': 10.5},
      {'count': 127.5, 'initialIndex': 10},
      {'count': 127, 'initialIndex': '10'},
      {'count': double.infinity, 'initialIndex': 10},
      {'count': 127, 'initialIndex': double.nan},
      {'count': 9007199254740992, 'initialIndex': 10},
    ]) {
      expect(
          () => ImageGalleryIndex.fromBridge(payload), throwsFormatException);
    }
  });

  testWidgets('toolbar opens the first image lazily without a clicked cover',
      (tester) async {
    final loaded = <int>[];
    final index = Completer<ImageGalleryIndex>();
    await tester.pumpWidget(MaterialApp(
        home: ImageViewer(
            image: null,
            bookName: 'test',
            loadIndex: () => index.future,
            loadImage: (i) async {
              loaded.add(i);
              return pixel;
            })));
    expect(find.text('Loading image list…'), findsOneWidget);
    expect(loaded, isEmpty);
    index.complete(const ImageGalleryIndex(1200, 0));
    await ready(tester);
    expect(loaded, [0]);
    expect(find.text('1 / 1200'), findsOneWidget);
    expect(find.byType(RawImage), findsOneWidget);
    await tester.tap(find.byIcon(Icons.chevron_right));
    await ready(tester);
    expect(loaded, [0, 1]);
    expect(find.text('2 / 1200'), findsOneWidget);
  });

  testWidgets('empty book shows a message instead of a broken image',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: ImageViewer(
            image: null,
            bookName: 'test',
            loadIndex: () async =>
                ImageGalleryIndex.fromBridge({'empty': true}))));
    await tester.pumpAndSettle();
    expect(find.text('No images in this book'), findsOneWidget);
    expect(find.byIcon(Icons.close), findsOneWidget);
    expect(find.byType(PageView), findsNothing);
    expect(find.byIcon(Icons.download), findsNothing);
  });

  testWidgets('late gallery index keeps the displayed image on every frame',
      (tester) async {
    final index = Completer<ImageGalleryIndex>();
    await tester.pumpWidget(MaterialApp(
      home: ImageViewer(
        image: pixel,
        bookName: 'Test',
        loadIndex: () => index.future,
        loadImage: (_) async => pixel,
      ),
    ));
    await ready(tester);
    final image = tester.widget<RawImage>(find.byType(RawImage)).image;
    expect(image, isNotNull);

    index.complete(const ImageGalleryIndex(2830, 385));
    for (var frame = 0; frame < 5; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(tester.widget<RawImage>(find.byType(RawImage)).image, same(image));
    }
    expect(find.text('386 / 2830'), findsOneWidget);
  });

  testWidgets('starts at sixth image and swipes to both neighbors',
      (tester) async {
    final loaded = <int>[];
    await tester.pumpWidget(MaterialApp(
        home: ImageViewer(
      image: pixel,
      bookName: 'Test',
      loadIndex: () async =>
          ImageGalleryIndex.fromBridge({'count': 10.0, 'initialIndex': 5.0}),
      loadImage: (index) async {
        loaded.add(index);
        return pixel;
      },
    )));
    await ready(tester);
    expect(find.text('6 / 10'), findsOneWidget);
    await tester.drag(find.byType(PageView), const Offset(-700, 0));
    await ready(tester);
    expect(find.text('7 / 10'), findsOneWidget);
    expect(loaded, contains(6));
    await tester.drag(find.byType(PageView), const Offset(700, 0));
    await ready(tester);
    await tester.drag(find.byType(PageView), const Offset(700, 0));
    await ready(tester);
    expect(find.text('5 / 10'), findsOneWidget);
    expect(loaded, contains(4));
    expect(find.byIcon(Icons.share), findsWidgets);
    expect(find.byIcon(Icons.download), findsWidgets);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
      'long press locates the displayed image, keeps viewer on failure and closes on success',
      (tester) async {
    final visited = <int?>[];
    await tester.pumpWidget(MaterialApp(
        home: Builder(
            builder: (context) => Scaffold(
                body: TextButton(
                    child: const Text('open'),
                    onPressed: () =>
                        Navigator.of(context).push(MaterialPageRoute<void>(
                            builder: (_) => ImageViewer(
                                  image: pixel,
                                  bookName: 'test',
                                  loadIndex: () async =>
                                      const ImageGalleryIndex(3, 0),
                                  loadImage: (_) async => pixel,
                                  locateImage: (i) async {
                                    visited.add(i);
                                    return visited.length > 1;
                                  },
                                ))))))));
    await tester.tap(find.text('open'));
    await ready(tester);
    await tester.tap(find.byIcon(Icons.chevron_right));
    await ready(tester);
    expect(find.text('2 / 3'), findsOneWidget);
    await tester.longPressAt(const Offset(400, 300));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Show in book'));
    await tester.pumpAndSettle();
    expect(visited, [1]);
    expect(find.byType(ImageViewer), findsOneWidget);
    await tester.tapAt(const Offset(400, 300),
        buttons: kSecondaryMouseButton, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Show in book'));
    await tester.pumpAndSettle();
    expect(visited, [1, 1]);
    expect(find.byType(ImageViewer), findsNothing);
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('failed index leaves the clicked image and close control usable',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: ImageViewer(
      image: pixel,
      bookName: 'Test',
      loadIndex: () async => throw StateError('index failed'),
    )));
    await ready(tester);
    expect(find.byIcon(Icons.close), findsOneWidget);
    expect(find.byIcon(Icons.share), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
