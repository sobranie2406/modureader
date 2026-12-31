import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/widgets/new_year_dialog.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late SharedPreferences prefs;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  Future<BuildContext> open(WidgetTester tester, {bool reduced = false}) async {
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: L10n.supportedLocales,
      localizationsDelegates: L10n.localizationsDelegates,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
        child: child!,
      ),
      home: const Scaffold(body: Text('书架')),
    ));
    await tester.pumpAndSettle();
    return tester
        .state<NavigatorState>(find.byType(Navigator))
        .overlay!
        .context;
  }

  test('only January 1 to 3, 2027 local time', () {
    expect(isNewYearHoliday(DateTime(2026, 12, 31, 23, 59)), isFalse);
    for (final day in [1, 2, 3]) {
      expect(isNewYearHoliday(DateTime(2027, 1, day, 23, 59, 59)), isTrue);
    }
    expect(isNewYearHoliday(DateTime(2027, 1, 4)), isFalse);
    expect(isNewYearHoliday(DateTime(2028, 1, 1)), isFalse);
    expect(isNewYearHoliday(DateTime(2027, 2, 1)), isFalse);
  });

  testWidgets('one greeting per version across launches and days',
      (tester) async {
    final context = await open(tester);
    void launch(int day, String version) =>
        showNewYearGreeting(context, prefs, DateTime(2027, 1, day), version,
            eInk: false);
    launch(1, '1.3.19+10225');
    launch(1, '1.3.19+10225');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 950));
    expect(find.text('元旦快乐'), findsOneWidget);
    expect(find.text('2027'), findsOneWidget);
    expect(find.text('年'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pumpAndSettle();
    await prefs.reload();
    launch(2, '1.3.19+10226');
    await tester.pump();
    expect(find.byType(Dialog), findsNothing);
    launch(3, '1.3.20');
    await tester.pump();
    expect(find.byType(Dialog), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    launch(3, '1.3.19');
    await tester.pump();
    expect(find.byType(Dialog), findsNothing);
    expect(find.text('书架'), findsOneWidget);
  });

  testWidgets('skips e-ink and reduced motion', (tester) async {
    for (final reduced in [false, true]) {
      final context = await open(tester, reduced: reduced);
      showNewYearGreeting(context, prefs, DateTime(2027, 1, 1), '1.3.19',
          eInk: !reduced);
      await tester.pump();
      expect(find.byType(Dialog), findsNothing);
      expect(prefs.getKeys(), isEmpty);
    }
  });

  testWidgets('timeout cannot dismiss another route', (tester) async {
    final context = await open(tester);
    showNewYearGreeting(context, prefs, DateTime(2027, 1, 1), '1.3.19',
        eInk: false);
    await tester.pump();
    showDialog<void>(
        context: context, builder: (_) => const AlertDialog(title: Text('保留')));
    await tester.pumpAndSettle();
    expect(find.text('保留'), findsOneWidget);
    expect(find.text('元旦快乐'), findsNothing);
  });
}
