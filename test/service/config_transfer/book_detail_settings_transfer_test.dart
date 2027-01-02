import 'package:flutter_test/flutter_test.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/enums/book_detail_reading_data_alignment.dart';
import 'package:modu_reader/service/config_transfer/global_settings_transfer.dart';
import 'package:modu_reader/service/config_transfer/settings_modules.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _keys = [
  'bookDetailShowBasicInfo',
  'bookDetailShowTags',
  'bookDetailShowStatistics',
  'bookDetailShowReadingRounds',
  'bookDetailShowBookReview',
  'bookDetailShowWeread',
  'bookDetailShowBangumi',
  'bookDetailShowReadingData',
];

const _alignmentKey = 'bookDetailReadingDataAlignment';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> initialize(Map<String, Object> data) async {
    SharedPreferences.setMockInitialValues(data);
    await Prefs().initPrefs();
  }

  test('book-detail switches default to on and are owned by appearance', () async {
    await initialize({});
    expect(Prefs().bookDetailShowBasicInfo, isTrue);
    expect(Prefs().bookDetailShowTags, isTrue);
    expect(Prefs().bookDetailShowStatistics, isTrue);
    expect(Prefs().bookDetailShowReadingRounds, isTrue);
    expect(Prefs().bookDetailShowBookReview, isTrue);
    expect(Prefs().bookDetailShowWeread, isTrue);
    expect(Prefs().bookDetailShowBangumi, isTrue);
    expect(Prefs().bookDetailShowReadingData, isTrue);
    for (final key in _keys) {
      expect(settingsModuleForKey(key), 'appearance', reason: key);
    }
    expect(Prefs().bookDetailReadingDataAlignment,
        BookDetailReadingDataAlignment.center);
    expect(settingsModuleForKey(_alignmentKey), 'appearance');
  });

  test('reading data alignment defaults to center and travels as a string',
      () async {
    await initialize({});
    expect(Prefs().bookDetailReadingDataAlignment,
        BookDetailReadingDataAlignment.center);
    // An untouched profile exports a reset, so importing it into a device
    // that chose another alignment returns to the centered default.
    final fresh = await GlobalSettingsTransfer.decode(
        await GlobalSettingsTransfer.export(Prefs()));
    expect(fresh[_alignmentKey], {'type': 'reset', 'value': null});

    Prefs().bookDetailReadingDataAlignment =
        BookDetailReadingDataAlignment.top;
    final top = await GlobalSettingsTransfer.decode(
        await GlobalSettingsTransfer.export(Prefs()));
    expect(top[_alignmentKey], {'type': 'string', 'value': 'top'});

    await initialize({});
    await GlobalSettingsTransfer.apply(Prefs(), top);
    expect(Prefs().bookDetailReadingDataAlignment,
        BookDetailReadingDataAlignment.top);

    Prefs().bookDetailReadingDataAlignment =
        BookDetailReadingDataAlignment.bottom;
    final bottom = await GlobalSettingsTransfer.decode(
        await GlobalSettingsTransfer.export(Prefs()));
    expect(bottom[_alignmentKey], {'type': 'string', 'value': 'bottom'});

    await initialize({});
    await GlobalSettingsTransfer.apply(Prefs(), fresh);
    expect(Prefs().bookDetailReadingDataAlignment,
        BookDetailReadingDataAlignment.center);
    await GlobalSettingsTransfer.apply(Prefs(), bottom);
    expect(Prefs().bookDetailReadingDataAlignment,
        BookDetailReadingDataAlignment.bottom);

    // Unknown values are rejected from a settings file.
    await expectLater(
        GlobalSettingsTransfer.apply(Prefs(), {
          prefsBackupVersionKey: 1,
          _alignmentKey: {'type': 'string', 'value': 'middle'},
        }),
        throwsFormatException);
    expect(Prefs().bookDetailReadingDataAlignment,
        BookDetailReadingDataAlignment.bottom);

    // A damaged local value falls back to center instead of crashing.
    await initialize({_alignmentKey: 'middle'});
    expect(Prefs().bookDetailReadingDataAlignment,
        BookDetailReadingDataAlignment.center);
  });

  test('book-detail switches round-trip through settings export/import',
      () async {
    await initialize({});
    Prefs().bookDetailShowBasicInfo = false;
    Prefs().bookDetailShowTags = false;
    Prefs().bookDetailShowStatistics = false;
    Prefs().bookDetailShowReadingRounds = false;
    Prefs().bookDetailShowBookReview = false;
    Prefs().bookDetailShowWeread = false;
    Prefs().bookDetailShowBangumi = false;
    Prefs().bookDetailShowReadingData = false;

    final data = await GlobalSettingsTransfer.decode(
        await GlobalSettingsTransfer.export(Prefs()));
    for (final key in _keys) {
      expect(data[key]?['type'], 'bool', reason: key);
      expect(data[key]?['value'], isFalse, reason: key);
    }

    // Importing into a fresh profile restores the off state; switching one
    // back on and importing again reflects the new value.
    await initialize({});
    await GlobalSettingsTransfer.apply(Prefs(), data);
    expect(Prefs().bookDetailShowBasicInfo, isFalse);
    expect(Prefs().bookDetailShowTags, isFalse);
    expect(Prefs().bookDetailShowStatistics, isFalse);
    expect(Prefs().bookDetailShowReadingRounds, isFalse);
    expect(Prefs().bookDetailShowBookReview, isFalse);
    expect(Prefs().bookDetailShowWeread, isFalse);
    expect(Prefs().bookDetailShowBangumi, isFalse);
    expect(Prefs().bookDetailShowReadingData, isFalse);

    Prefs().bookDetailShowTags = true;
    final again = await GlobalSettingsTransfer.decode(
        await GlobalSettingsTransfer.export(Prefs()));
    await initialize({});
    await GlobalSettingsTransfer.apply(Prefs(), again);
    expect(Prefs().bookDetailShowTags, isTrue);
    expect(Prefs().bookDetailShowBasicInfo, isFalse);
  });
}
