import 'dart:convert';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/enums/page_turning_type.dart';
import 'package:modu_reader/widgets/reading_page/more_settings/page_turning/types_and_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:modu_reader/models/reader_shortcuts.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('default vertical arrows respect tap sides and explicit bindings',
      () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = Prefs();
    await prefs.initPrefs();
    expect(readerPageShortcuts(vertical: true)['0:arrowleft'], 'previous');
    prefs.swapPageTurnArea = true;
    final keys = readerPageShortcuts(vertical: true);
    expect(keys['0:arrowleft'], 'next');
    expect(keys['0:arrowright'], 'previous');
    expect(keys['0:pageup'], 'previous');
    expect(readerPageShortcuts()['0:arrowleft'], 'previous');
    prefs.keyboardShortcutTurnPage = true;
    expect(readerPageShortcuts(vertical: true)['0:arrowleft'], 'previous');
    prefs.keyboardShortcutTurnPage = false;
    prefs.swapPageTurnArea = false;
    prefs.pageTurnMode = 'custom';
    prefs.customPageTurnConfig = List.filled(9, PageTurningType.menu.index)
      ..[3] = PageTurningType.next.index
      ..[5] = PageTurningType.prev.index;
    expect(readerPageShortcuts(vertical: true)['0:arrowleft'], 'next');
    prefs.readerShortcuts = ReaderShortcuts.decode(
        '{"previous":[],"menu":[{"key":"arrowleft","modifiers":0}]}');
    expect(readerPageShortcuts(vertical: true)['0:arrowleft'], 'menu');
    expect(readerPageShortcuts(vertical: true)['0:arrowright'], 'next');
  });
  testWidgets('shifted symbol capture matches native and DOM key names',
      (tester) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    for (final (logical, physical, key) in [
      (LogicalKeyboardKey.exclamation, PhysicalKeyboardKey.digit1, '1'),
      (LogicalKeyboardKey.braceLeft, PhysicalKeyboardKey.bracketLeft, '['),
    ]) {
      final binding = ReaderKey.fromEvent(KeyDownEvent(
          logicalKey: logical,
          physicalKey: physical,
          timeStamp: Duration.zero));
      expect(binding?.id, '2:$key');
    }
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  });
  test('default marks stay selection-scoped while paging keys reach native',
      () {
    final defaults = ReaderShortcuts.defaults();
    expect(defaults.bindings[ReaderAction.previous], hasLength(3));
    expect(defaults.bindings[ReaderAction.next], hasLength(4));
    expect(defaults.actions()['0:enter'], 'menu');
    expect(defaults.actions()['0:p'], 'playPause');
    expect(defaults.actions()['0:o'], isNull);
    expect(defaults.actions(ctrlBrackets: true)['1:['], 'previous');
    expect(defaults.nativeBindings().length, defaults.actions().length - 3);
    expect(defaults.nativeBindings(selection: true).length,
        defaults.actions().length);
    expect(defaults.actions()['0:1'], 'highlight');
    expect(defaults.actions()['0:2'], 'underline');
    expect(defaults.actions()['0:3'], 'squiggly');
    final legacy =
        ReaderShortcuts.decode('{"next":[{"key":"1","modifiers":0}]}');
    expect(legacy.actions()['0:1'], 'next');
    expect(legacy.bindings[ReaderAction.highlight], isEmpty);
    expect(
        ReaderShortcuts.decode(defaults.encode()).encode(), defaults.encode());
  });
  test('legacy play migrates to toggle without changing other bindings', () {
    final migrated = ReaderShortcuts.decode(jsonEncode({
      'play': [
        {'key': 'j', 'modifiers': 1}
      ],
      'pause': [
        {'key': 'k', 'modifiers': 2}
      ],
      'next': [
        {'key': 'n', 'modifiers': 0}
      ],
    }));
    expect(migrated.actions()['1:j'], 'playPause');
    expect(migrated.actions()['2:k'], isNull);
    expect(migrated.actions()['0:n'], 'next');
    expect(jsonDecode(migrated.encode()).keys, isNot(contains('play')));
    expect(jsonDecode(migrated.encode()).keys, isNot(contains('pause')));
    expect(migrated.nativeBindings(),
        contains(equals({'keyCode': 38, 'modifiers': 1, 'action': 4})));
    expect(
        ReaderShortcuts.decode('{"play":[]}').bindings[ReaderAction.playPause],
        isEmpty);
    expect(
        ReaderShortcuts.decode(
                '{"playPause":[],"play":[{"key":"j","modifiers":0}]}')
            .bindings[ReaderAction.playPause],
        isEmpty);
    expect(
        ReaderShortcuts.decode('{"pause":[{"key":"k","modifiers":0}]}')
            .actions()['0:k'],
        'playPause');
  });
  test(
      'invalid data is bounded; removed defaults stay removed and conflicts deduplicate',
      () {
    expect(ReaderShortcuts.decode('bad').actions(),
        ReaderShortcuts.defaults().actions());
    final config = ReaderShortcuts.decode(jsonEncode({
      'previous': [],
      'next': [
        {'key': 'x', 'modifiers': 3},
        {'key': 'bad', 'modifiers': 0}
      ],
      'menu': [
        {'key': 'x', 'modifiers': 3},
        {'key': 'm', 'modifiers': 16}
      ],
    }));
    expect(config.bindings[ReaderAction.previous], isEmpty);
    expect(config.actions()['3:x'], 'next');
    expect(config.bindings[ReaderAction.menu], isEmpty);
    expect(config.nativeBindings().first,
        {'keyCode': 52, 'modifiers': 3, 'action': 1});
  });
}
