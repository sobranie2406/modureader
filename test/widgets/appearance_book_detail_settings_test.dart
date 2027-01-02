import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/enums/book_detail_reading_data_alignment.dart';
import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/page/settings_page/appearance.dart';
import 'package:modu_reader/widgets/common/anx_segmented_button.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// One book-detail visibility switch and the preference behind it.
class _BookDetailSwitch {
  const _BookDetailSwitch(this.key, this.read, this.write);

  final String key;
  final bool Function() read;
  final void Function(bool value) write;
}

final List<_BookDetailSwitch> _switches = [
  _BookDetailSwitch('book-detail-basic-info',
      () => Prefs().bookDetailShowBasicInfo, (v) => Prefs().bookDetailShowBasicInfo = v),
  _BookDetailSwitch('book-detail-tags', () => Prefs().bookDetailShowTags,
      (v) => Prefs().bookDetailShowTags = v),
  _BookDetailSwitch('book-detail-statistics',
      () => Prefs().bookDetailShowStatistics, (v) => Prefs().bookDetailShowStatistics = v),
  _BookDetailSwitch('book-detail-reading-rounds',
      () => Prefs().bookDetailShowReadingRounds, (v) => Prefs().bookDetailShowReadingRounds = v),
  _BookDetailSwitch('book-detail-review', () => Prefs().bookDetailShowBookReview,
      (v) => Prefs().bookDetailShowBookReview = v),
  _BookDetailSwitch('book-detail-weread', () => Prefs().bookDetailShowWeread,
      (v) => Prefs().bookDetailShowWeread = v),
  _BookDetailSwitch('book-detail-bangumi', () => Prefs().bookDetailShowBangumi,
      (v) => Prefs().bookDetailShowBangumi = v),
  _BookDetailSwitch('book-detail-reading-data',
      () => Prefs().bookDetailShowReadingData, (v) => Prefs().bookDetailShowReadingData = v),
];

void main() {
  setUpAll(() async {
    await L10n.delegate.load(const Locale('zh', 'CN'));
    await L10n.delegate.load(const Locale('en'));
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Prefs().initPrefs();
  });

  Future<void> pumpAppearance(WidgetTester tester, Locale locale) async {
    tester.view.physicalSize = const Size(500, 6000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      locale: locale,
      supportedLocales: L10n.supportedLocales,
      localizationsDelegates: L10n.localizationsDelegates,
      home: const Scaffold(body: AppearanceSetting()),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('appearance settings place 书籍详情 between 书籍资料 and 底部导航栏',
      (tester) async {
    await pumpAppearance(tester, const Locale('zh', 'CN'));
    final l10n = L10n.of(tester.element(find.byType(AppearanceSetting)));
    final bookInfo = find.text('书籍资料');
    final bookDetails = find.text('书籍详情');
    final bottomNav = find.text(l10n.settingsAppearanceBottomNavigatorShow);
    expect(bookInfo, findsOneWidget);
    expect(bookDetails, findsOneWidget);
    expect(bottomNav, findsOneWidget);
    final infoY = tester.getTopLeft(bookInfo).dy;
    final detailsY = tester.getTopLeft(bookDetails).dy;
    final bottomY = tester.getTopLeft(bottomNav).dy;
    expect(detailsY, greaterThan(infoY));
    expect(bottomY, greaterThan(detailsY));
    expect(tester.takeException(), isNull);
  });

  for (final locale in [const Locale('zh', 'CN'), const Locale('en')]) {
    testWidgets(
        'all eight book-detail switches start enabled and save toggles: $locale',
        (tester) async {
      await pumpAppearance(tester, locale);
      for (final item in _switches) {
        expect(item.read(), isTrue, reason: '${item.key} should default to on');
        final tile = find.byKey(ValueKey(item.key));
        await tester.scrollUntilVisible(tile, 300,
            scrollable: find.byType(Scrollable).first, maxScrolls: 80);
        await tester.pumpAndSettle();
        final control = find.descendant(of: tile, matching: find.byType(Switch));
        expect(control, findsOneWidget, reason: item.key);
        expect(tester.widget<Switch>(control).value, isTrue, reason: item.key);

        await tester.tap(control);
        await tester.pumpAndSettle();
        expect(item.read(), isFalse, reason: '${item.key} should turn off');
        expect(tester.widget<Switch>(control).value, isFalse, reason: item.key);

        await tester.tap(control);
        await tester.pumpAndSettle();
        expect(item.read(), isTrue, reason: '${item.key} should turn back on');
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
      'reading data alignment selector shows only while detailed reading data is on',
      (tester) async {
    await pumpAppearance(tester, const Locale('zh', 'CN'));
    const selectorKey = ValueKey('book-detail-reading-data-alignment');
    const switchKey = ValueKey('book-detail-reading-data');
    expect(find.byKey(selectorKey), findsOneWidget);
    expect(Prefs().bookDetailShowReadingData, isTrue);

    final control = find.descendant(
        of: find.byKey(switchKey), matching: find.byType(Switch));
    await tester.scrollUntilVisible(control, 300,
        scrollable: find.byType(Scrollable).first, maxScrolls: 80);
    await tester.pumpAndSettle();
    await tester.tap(control);
    await tester.pumpAndSettle();
    expect(Prefs().bookDetailShowReadingData, isFalse);
    expect(find.byKey(selectorKey), findsNothing,
        reason: 'hidden together with the detailed reading data switch');

    await tester.tap(control);
    await tester.pumpAndSettle();
    expect(Prefs().bookDetailShowReadingData, isTrue);
    expect(find.byKey(selectorKey), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final locale in [const Locale('zh', 'CN'), const Locale('en')]) {
    testWidgets(
        'reading data alignment defaults to center and saves all three choices: $locale',
        (tester) async {
      await pumpAppearance(tester, locale);
      expect(Prefs().bookDetailReadingDataAlignment,
          BookDetailReadingDataAlignment.center);
      expect(Prefs().prefs.getString('bookDetailReadingDataAlignment'), isNull,
          reason: 'the centered default needs no stored value');

      const selectorKey = ValueKey('book-detail-reading-data-alignment');
      final selector = find.byKey(selectorKey);
      await tester.scrollUntilVisible(selector, 300,
          scrollable: find.byType(Scrollable).first, maxScrolls: 80);
      await tester.pumpAndSettle();
      expect(selector, findsOneWidget);

      AnxSegmentedButton<BookDetailReadingDataAlignment> button() =>
          tester.widget<AnxSegmentedButton<BookDetailReadingDataAlignment>>(
              find.descendant(
                  of: selector,
                  matching: find
                      .byType(AnxSegmentedButton<BookDetailReadingDataAlignment>)));
      expect(button().selected, {BookDetailReadingDataAlignment.center});

      final labels = locale.languageCode == 'zh'
          ? const [
              ('顶对齐', BookDetailReadingDataAlignment.top),
              ('居中对齐', BookDetailReadingDataAlignment.center),
              ('底对齐', BookDetailReadingDataAlignment.bottom),
            ]
          : const [
              ('Top', BookDetailReadingDataAlignment.top),
              ('Center', BookDetailReadingDataAlignment.center),
              ('Bottom', BookDetailReadingDataAlignment.bottom),
            ];
      for (final (label, expected) in labels) {
        final option = find.descendant(
            of: selector, matching: find.text(label));
        expect(option, findsOneWidget, reason: label);
        await tester.ensureVisible(option);
        await tester.pumpAndSettle();
        await tester.tap(option);
        await tester.pumpAndSettle();
        expect(Prefs().bookDetailReadingDataAlignment, expected, reason: label);
        expect(Prefs().prefs.getString('bookDetailReadingDataAlignment'),
            expected.code,
            reason: label);
        expect(button().selected, {expected}, reason: label);
      }
      expect(tester.takeException(), isNull);
    });
  }
}
