import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/service/config_transfer/global_settings_transfer.dart';
import 'package:modu_reader/service/sync/ai_settings_sync.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Prefs().initPrefs();
  });

  test(
      'Bangumi switch defaults off and is device-local, never exported or synced',
      () async {
    expect(Prefs().bangumiEnabled, false);
    await Prefs().saveBangumiEnabled(true);
    expect(Prefs().bangumiEnabled, true);

    final safe = await GlobalSettingsTransfer.export(Prefs());
    final sensitive =
        await GlobalSettingsTransfer.export(Prefs(), includeSecrets: true);
    final appearance = await GlobalSettingsTransfer.export(Prefs(),
        includeSecrets: true, scope: 'appearance');
    expect(safe, isNot(contains('bangumiEnabled')));
    expect(sensitive, isNot(contains('bangumiEnabled')));
    expect(appearance, isNot(contains('bangumiEnabled')));
    expect(
        (jsonDecode(sensitive)['preferences'] as Map)
            .containsKey('bangumiEnabled'),
        false);

    // No credential is stored for the public API, and the switch stays out of the encrypted channel.
    expect(
        collectAiSettingsForSync(Prefs().prefs).containsKey('bangumiEnabled'),
        false);

    final values = <String, dynamic>{
      '__prefsBackupVersion': 1,
      'bangumiEnabled': {'type': 'bool', 'value': false},
    };
    // A hand-crafted backup cannot smuggle the device-local switch either.
    expect(() => GlobalSettingsTransfer.forImport(values, includeSecrets: true),
        throwsA(isA<FormatException>()));
    expect(Prefs().bangumiEnabled, true);

    expect(Prefs().bangumiAccessToken, '');
    await Prefs().saveBangumiAccessToken('  example-secret-pat-123456  ');
    expect(Prefs().bangumiAccessToken, 'example-secret-pat-123456');
    for (final export in [
      await GlobalSettingsTransfer.export(Prefs()),
      await GlobalSettingsTransfer.export(Prefs(), includeSecrets: true),
      await GlobalSettingsTransfer.export(Prefs(),
          includeSecrets: true, scope: 'appearance'),
    ]) {
      expect(export, isNot(contains('example-secret-pat-123456')));
      expect(export, isNot(contains('bangumiAccessToken')));
    }
    expect(
        collectAiSettingsForSync(Prefs().prefs)
            .containsKey('bangumiAccessToken'),
        false);
    final tokenBackup = <String, dynamic>{
      '__prefsBackupVersion': 1,
      'bangumiAccessToken': {'type': 'string', 'value': 'injected'},
    };
    expect(
        () =>
            GlobalSettingsTransfer.forImport(tokenBackup, includeSecrets: true),
        throwsA(isA<FormatException>()));
    expect(Prefs().bangumiAccessToken, 'example-secret-pat-123456');
    await Prefs().saveBangumiAccessToken(null);
    expect(Prefs().bangumiAccessToken, '');

    await Prefs().saveBangumiEndpoints(
        apiBase: 'https://relay.example/api',
        nextBase: 'https://relay.example/next',
        coverBase: '');
    expect(Prefs().bangumiApiBase, 'https://relay.example/api');
    expect(Prefs().bangumiNextBase, 'https://relay.example/next');
    expect(Prefs().bangumiCoverBase, '');
    for (final export in [
      await GlobalSettingsTransfer.export(Prefs()),
      await GlobalSettingsTransfer.export(Prefs(), includeSecrets: true),
      await GlobalSettingsTransfer.export(Prefs(),
          includeSecrets: true, scope: 'appearance'),
    ]) {
      expect(export, isNot(contains('relay.example')));
      expect(export, isNot(contains('bangumiApiBase')));
    }
    expect(
        collectAiSettingsForSync(Prefs().prefs).containsKey('bangumiApiBase'),
        false);
    final endpointBackup = <String, dynamic>{
      '__prefsBackupVersion': 1,
      'bangumiApiBase': {'type': 'string', 'value': 'https://evil.example/api'},
    };
    expect(
        () => GlobalSettingsTransfer.forImport(endpointBackup,
            includeSecrets: true),
        throwsA(isA<FormatException>()));
    expect(Prefs().bangumiApiBase, 'https://relay.example/api');
    await Prefs()
        .saveBangumiEndpoints(apiBase: null, nextBase: null, coverBase: null);
    expect(Prefs().bangumiApiBase, '');
    expect(Prefs().bangumiNextBase, '');
  });
}
