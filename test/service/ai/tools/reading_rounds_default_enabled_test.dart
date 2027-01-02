import 'package:flutter_test/flutter_test.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/service/ai/tools/ai_tool_registry.dart';
import 'package:modu_reader/service/config_transfer/global_settings_transfer.dart';
import 'package:modu_reader/service/config_transfer/settings_modules.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _toolsKey = 'enabledAiTools';
const _markerKey = 'aiToolsReadingRoundsDefaulted';
const _readingRounds = 'reading_rounds';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> initialize(Map<String, Object> data) async {
    SharedPreferences.setMockInitialValues(data);
    await Prefs().initPrefs();
  }

  List<String> stored() => Prefs().prefs.getStringList(_toolsKey) ?? const [];

  test('fresh install enables all built-in tools including reading rounds',
      () async {
    await initialize({});
    final defaults = AiToolRegistry.current.defaultEnabledToolIds();
    expect(defaults, hasLength(18));
    expect(defaults, contains(_readingRounds));
    expect(Prefs().enabledAiToolIds, defaults);
    expect(Prefs().enabledAiToolIds,
        containsAll(['groups_list', 'reading_stats']));
    // Nothing was persisted: the defaults stay implicit.
    expect(Prefs().prefs.containsKey(_toolsKey), isFalse);
    expect(Prefs().prefs.containsKey(_markerKey), isFalse);
  });

  test('old non-empty selection gains reading rounds once and is persisted',
      () async {
    await initialize({
      _toolsKey: <String>['calculator', 'search_books'],
    });
    final upgraded = Prefs().enabledAiToolIds;
    expect(upgraded, ['calculator', 'search_books', _readingRounds]);
    expect(stored(), ['calculator', 'search_books', _readingRounds]);
    expect(Prefs().prefs.getBool(_markerKey), isTrue);

    // Reading again neither duplicates the tool nor changes the saved order.
    expect(Prefs().enabledAiToolIds, upgraded);
    expect(stored(), ['calculator', 'search_books', _readingRounds]);
  });

  test('an old selection that already listed reading rounds is left as is',
      () async {
    await initialize({
      _toolsKey: <String>['calculator', _readingRounds, 'calculator'],
    });
    expect(Prefs().enabledAiToolIds, ['calculator', _readingRounds]);
    expect(stored(), ['calculator', _readingRounds]);
    expect(Prefs().prefs.getBool(_markerKey), isTrue);
  });

  test('turning reading rounds off after the upgrade stays off', () async {
    await initialize({
      _toolsKey: <String>['calculator', 'current_time'],
    });
    expect(Prefs().enabledAiToolIds, contains(_readingRounds));

    Prefs().enabledAiToolIds =
        Prefs().enabledAiToolIds.where((id) => id != _readingRounds).toList();
    expect(Prefs().isAiToolEnabled(_readingRounds), isFalse);
    expect(Prefs().prefs.getBool(_markerKey), isTrue);
    expect(stored(), isNot(contains(_readingRounds)));

    // Simulate the next app start with the saved preferences.
    final saved = <String, Object>{
      _toolsKey: stored(),
      _markerKey: Prefs().prefs.getBool(_markerKey) ?? false,
    };
    await initialize(saved);
    expect(Prefs().enabledAiToolIds, ['calculator', 'current_time']);
    expect(Prefs().isAiToolEnabled(_readingRounds), isFalse);
  });

  test('an explicitly empty selection stays empty', () async {
    await initialize({_toolsKey: <String>[]});
    expect(Prefs().enabledAiToolIds, isEmpty);
    expect(Prefs().prefs.getBool(_markerKey), isTrue);
    expect(stored(), isEmpty);

    final saved = <String, Object>{
      _toolsKey: <String>[],
      _markerKey: Prefs().prefs.getBool(_markerKey) ?? false,
    };
    await initialize(saved);
    expect(Prefs().enabledAiToolIds, isEmpty);
    expect(stored(), isEmpty);
  });

  test('turning every tool off then reading keeps the empty list', () async {
    await initialize({});
    expect(Prefs().enabledAiToolIds, contains(_readingRounds));
    Prefs().enabledAiToolIds = const [];
    expect(Prefs().enabledAiToolIds, isEmpty);
    expect(Prefs().prefs.getBool(_markerKey), isTrue);
    expect(stored(), isEmpty);
  });

  test('exported manual opt-out is not forced back on after import', () async {
    await initialize({
      _toolsKey: <String>['calculator'],
    });
    // Upgrade, then the user turns reading rounds off again.
    expect(Prefs().enabledAiToolIds, ['calculator', _readingRounds]);
    Prefs().enabledAiToolIds = ['calculator'];
    expect(Prefs().isAiToolEnabled(_readingRounds), isFalse);

    final exported = await GlobalSettingsTransfer.export(Prefs());
    final data = await GlobalSettingsTransfer.decode(exported);
    expect(data[_toolsKey], {
      'type': 'stringList',
      'value': ['calculator'],
    });
    expect(data[_markerKey], {'type': 'bool', 'value': true});

    await initialize({});
    await GlobalSettingsTransfer.apply(Prefs(), data);
    expect(Prefs().enabledAiToolIds, ['calculator']);
    expect(Prefs().isAiToolEnabled(_readingRounds), isFalse);
    expect(Prefs().prefs.getBool(_markerKey), isTrue);
  });

  test('exported upgraded selection keeps reading rounds after import',
      () async {
    await initialize({
      _toolsKey: <String>['calculator'],
    });
    expect(Prefs().enabledAiToolIds, ['calculator', _readingRounds]);

    final exported = await GlobalSettingsTransfer.export(Prefs());
    final data = await GlobalSettingsTransfer.decode(exported);
    expect(data[_toolsKey], {
      'type': 'stringList',
      'value': ['calculator', _readingRounds],
    });
    expect(data[_markerKey], {'type': 'bool', 'value': true});

    await initialize({});
    await GlobalSettingsTransfer.apply(Prefs(), data);
    expect(Prefs().enabledAiToolIds, ['calculator', _readingRounds]);
    expect(Prefs().isAiToolEnabled(_readingRounds), isTrue);
  });

  test('fresh defaults export as resets and import as the full default set',
      () async {
    await initialize({});
    final data = await GlobalSettingsTransfer.decode(
        await GlobalSettingsTransfer.export(Prefs()));
    expect(data[_toolsKey], {'type': 'reset', 'value': null});
    expect(data[_markerKey], {'type': 'reset', 'value': null});

    await initialize({
      _toolsKey: <String>['calculator'],
      _markerKey: true,
    });
    await GlobalSettingsTransfer.apply(Prefs(), data);
    expect(Prefs().prefs.containsKey(_toolsKey), isFalse);
    expect(Prefs().prefs.containsKey(_markerKey), isFalse);
    expect(Prefs().enabledAiToolIds,
        AiToolRegistry.current.defaultEnabledToolIds());
    expect(Prefs().isAiToolEnabled(_readingRounds), isTrue);
  });

  test('an older backup without the marker migrates on read', () async {
    await initialize({});
    await GlobalSettingsTransfer.apply(Prefs(), {
      prefsBackupVersionKey: 1,
      _toolsKey: {
        'type': 'stringList',
        'value': ['calculator'],
      },
    });
    expect(Prefs().enabledAiToolIds, ['calculator', _readingRounds]);
    expect(Prefs().prefs.getBool(_markerKey), isTrue);
  });

  test('reset removes both keys and restores every default tool', () async {
    await initialize({
      _toolsKey: <String>['calculator'],
    });
    Prefs().enabledAiToolIds = ['calculator'];
    expect(Prefs().prefs.getBool(_markerKey), isTrue);

    Prefs().resetEnabledAiTools();
    expect(Prefs().prefs.containsKey(_toolsKey), isFalse);
    expect(Prefs().prefs.containsKey(_markerKey), isFalse);
    expect(Prefs().enabledAiToolIds,
        AiToolRegistry.current.defaultEnabledToolIds());
    expect(Prefs().isAiToolEnabled(_readingRounds), isTrue);
  });

  test('the migration marker belongs to the transferable AI module', () {
    expect(settingsModuleForKey(_toolsKey), 'ai');
    expect(settingsModuleForKey(_markerKey), 'ai');
  });
}
