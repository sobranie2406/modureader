import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/models/reader_shortcuts.dart';
import 'package:modu_reader/page/settings_page/reader_shortcuts.dart';
import 'package:modu_reader/page/settings_page/reading.dart';
import 'package:modu_reader/widgets/reading_page/more_settings/scroll_page_percent_tile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({'scrollPagePercent': 93});
    await Prefs().initPrefs();
    await L10n.delegate.load(const Locale('en'));
    await L10n.delegate.load(const Locale('zh'));
  });
  testWidgets(
      'global reading settings open shortcuts without resetting bindings',
      (tester) async {
    final custom = Prefs().readerShortcuts;
    custom.bindings[ReaderAction.next]!.clear();
    Prefs().readerShortcuts = custom;
    await tester.pumpWidget(ProviderScope(
        child: MaterialApp(
            locale: const Locale('zh'),
            supportedLocales: L10n.supportedLocales,
            localizationsDelegates: L10n.localizationsDelegates,
            home: const Scaffold(body: ReadingSettings()))));
    await tester.pumpAndSettle();
    final list = find.byType(Scrollable).first;
    final entry = find.text('自定义按键');
    await tester.scrollUntilVisible(entry, 400,
        scrollable: list, maxScrolls: 40);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(entry).dy,
        greaterThan(tester.getTopLeft(find.text('翻页方式')).dy));
    expect(tester.getTopLeft(entry).dy,
        lessThan(tester.getTopLeft(find.byType(ScrollPagePercentTile)).dy));
    await tester.tap(entry);
    await tester.pumpAndSettle();
    expect(find.byType(ReaderShortcutsSettings), findsOneWidget);
    expect(Prefs().readerShortcuts.encode(), custom.encode());
    expect(tester.takeException(), isNull);
  });
  testWidgets(
      'capture multiple keys, report conflict, delete and confirm reset',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        supportedLocales: L10n.supportedLocales,
        localizationsDelegates: L10n.localizationsDelegates,
        home: const ReaderShortcutsSettings()));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ActionChip, 'Add shortcut').first);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.textContaining('Already assigned to'), findsOneWidget);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyJ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(Prefs().readerShortcuts.actions()['1:j'], 'previous');
    final chip = find.widgetWithText(InputChip, 'Ctrl + J');
    expect(chip, findsOneWidget);
    tester.widget<InputChip>(chip).onDeleted!();
    await tester.pumpAndSettle();
    expect(Prefs().readerShortcuts.actions()['1:j'], isNull);
    final custom = Prefs().readerShortcuts;
    custom.bindings[ReaderAction.next]!.clear();
    Prefs().readerShortcuts = custom;
    // Reopen to check persistence and the reset confirmation.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        supportedLocales: L10n.supportedLocales,
        localizationsDelegates: L10n.localizationsDelegates,
        home: const ReaderShortcutsSettings()));
    await tester.pumpAndSettle();
    final restore = find.text('Restore default shortcuts');
    await tester.scrollUntilVisible(restore, 250);
    await tester.pumpAndSettle();
    await tester.tap(restore);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(Prefs().readerShortcuts.bindings[ReaderAction.next], isEmpty);
    await tester.tap(restore);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Restore defaults'));
    await tester.pumpAndSettle();
    expect(
        Prefs().readerShortcuts.encode(), ReaderShortcuts.defaults().encode());
    expect(Prefs().prefs.getInt('scrollPagePercent'), 93);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Chinese narrow layout and Escape cancel leave bindings unchanged',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: L10n.supportedLocales,
        localizationsDelegates: L10n.localizationsDelegates,
        home: const ReaderShortcutsSettings()));
    await tester.pumpAndSettle();
    expect(find.text('自定义按键'), findsOneWidget);
    await tester.tap(find.widgetWithText(ActionChip, '添加按键').first);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(
        Prefs().readerShortcuts.encode(), ReaderShortcuts.defaults().encode());
    final restore = find.text('恢复默认按键');
    await tester.scrollUntilVisible(find.text('朗读：播放 / 暂停'), 250);
    expect(find.text('朗读：播放 / 暂停'), findsOneWidget);
    expect(find.text('朗读：播放'), findsNothing);
    expect(find.text('朗读：暂停'), findsNothing);
    for (final label in ['划选高亮', '划选下划线', '划选波浪线', '立即开始阅读提醒插件', '暂停或恢复阅读提醒']) {
      await tester.scrollUntilVisible(find.text(label), 180);
      expect(find.text(label), findsOneWidget);
    }
    await tester.scrollUntilVisible(restore, 250);
    expect(restore, findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
