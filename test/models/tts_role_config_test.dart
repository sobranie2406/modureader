import 'dart:convert';

import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/models/tts_role_config.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Prefs().initPrefs();
  });

  test('config survives a JSON round trip', () {
    const config = TtsRoleConfig(
      enabled: true,
      narrationVoice: 'zh-CN-YunxiNeural',
      dialogueVoice: 'zh-CN-XiaoxiaoNeural',
      narrationRate: .9,
      dialogueRate: 1.2,
      characters: [
        TtsCharacterRole(id: 'c1', name: '小明', voice: 'zh-CN-YunjianNeural'),
      ],
    );
    final decoded =
        TtsRoleConfig.fromMap(jsonDecode(jsonEncode(config.toMap())));
    expect(decoded, config);
  });

  test('AI preprocess switch is off by default and survives a round trip', () {
    expect(const TtsRoleConfig().aiPreprocess, isFalse);
    const config = TtsRoleConfig(enabled: true, aiPreprocess: true);
    final decoded = TtsRoleConfig.fromMap(jsonDecode(jsonEncode(config.toMap())));
    expect(decoded.aiPreprocess, isTrue);
    expect(TtsRoleConfig.fromMap({'aiPreprocess': 'yes'}).aiPreprocess, isFalse);
    expect(config.copyWith(aiPreprocess: false).aiPreprocess, isFalse);
  });

  test('AI preprocess character cap defaults and round trips', () {
    expect(const TtsRoleConfig().aiPreprocessMaxChars, 6000);
    const config = TtsRoleConfig(
        enabled: true, aiPreprocess: true, aiPreprocessMaxChars: 12000);
    final decoded = TtsRoleConfig.fromMap(jsonDecode(jsonEncode(config.toMap())));
    expect(decoded.aiPreprocessMaxChars, 12000);
    expect(config.copyWith(aiPreprocessMaxChars: 800).aiPreprocessMaxChars, 800);
    // Out-of-range and malformed values clamp to the documented range.
    expect(
        TtsRoleConfig.fromMap({'aiPreprocessMaxChars': 1}).aiPreprocessMaxChars,
        TtsRoleConfig.minAiPreprocessMaxChars);
    expect(
        TtsRoleConfig.fromMap({'aiPreprocessMaxChars': 999999})
            .aiPreprocessMaxChars,
        TtsRoleConfig.maxAiPreprocessMaxChars);
    expect(
        TtsRoleConfig.fromMap({'aiPreprocessMaxChars': 'bad'})
            .aiPreprocessMaxChars,
        6000);
    expect(const TtsRoleConfig().toMap(), isNot(contains('aiPreprocessMaxChars')));
  });

  test('dedicated preprocessing provider defaults off and round trips', () {
    const plain = TtsRoleConfig();
    expect(plain.aiPreprocessProviderEnabled, isFalse);
    expect(plain.aiPreprocessProviderId, '');
    expect(plain.toMap(), isNot(contains('aiPreprocessProviderEnabled')));
    expect(plain.toMap(), isNot(contains('aiPreprocessProviderId')));

    const config = TtsRoleConfig(
      enabled: true,
      aiPreprocess: true,
      aiPreprocessProviderEnabled: true,
      aiPreprocessProviderId: 'prep-provider',
    );
    final decoded = TtsRoleConfig.fromMap(jsonDecode(jsonEncode(config.toMap())));
    expect(decoded.aiPreprocessProviderEnabled, isTrue);
    expect(decoded.aiPreprocessProviderId, 'prep-provider');
    expect(decoded, config);
    expect(decoded.hashCode, config.hashCode);

    // A non-empty id stored without enabling the switch stays but has no effect.
    final unenabled = TtsRoleConfig.fromMap({'aiPreprocessProviderId': 'x'});
    expect(unenabled.aiPreprocessProviderEnabled, isFalse);
    expect(unenabled.aiPreprocessProviderId, 'x');
    expect(unenabled.toMap(), isNot(contains('aiPreprocessProviderId')));

    expect(
        TtsRoleConfig.fromMap({'aiPreprocessProviderEnabled': 'yes'})
            .aiPreprocessProviderEnabled,
        isFalse);
    expect(
        TtsRoleConfig.fromMap({'aiPreprocessProviderId': 7})
            .aiPreprocessProviderId,
        '');
    expect(
        config.copyWith(aiPreprocessProviderEnabled: false)
            .aiPreprocessProviderEnabled,
        isFalse);
    expect(
        config.copyWith(aiPreprocessProviderId: 'other').aiPreprocessProviderId,
        'other');
  });

  test('per-role speeds clamp and default to the global speed', () {
    final decoded =
        TtsRoleConfig.fromMap({'narrationRate': 9.0, 'dialogueRate': 0.0});
    expect(decoded.narrationRate, TtsRoleConfig.maxRate);
    expect(decoded.dialogueRate, TtsRoleConfig.minRate);
    expect(TtsRoleConfig.fromMap({'narrationRate': 'fast'}).narrationRate, 1.0);
    expect(const TtsRoleConfig().toMap(), isNot(contains('narrationRate')));
    const config = TtsRoleConfig(narrationRate: 0.9, dialogueRate: 1.2);
    expect(config.rateFor(TtsSpeakerRole.narration), 0.9);
    expect(config.rateFor(TtsSpeakerRole.dialogue), 1.2);
    expect(config.rateFor(TtsSpeakerRole.character), 1.2);
  });

  test('malformed values fall back to a disabled configuration', () {
    expect(TtsRoleConfig.fromMap(null).enabled, isFalse);
    expect(TtsRoleConfig.fromMap('bad'), TtsRoleConfig.disabled);
    expect(
        TtsRoleConfig.fromMap({
          'enabled': 'yes',
          'narrationVoice': 7,
          'characters': [
            {'id': 'c1'},
            'junk'
          ],
        }),
        const TtsRoleConfig());
  });

  test('distinct voices require both a switch and two different voices', () {
    expect(const TtsRoleConfig(narrationVoice: 'a').isDistinct, isFalse);
    expect(
        const TtsRoleConfig(
                enabled: true, narrationVoice: 'a', dialogueVoice: 'a')
            .isDistinct,
        isFalse);
    expect(
        const TtsRoleConfig(
                enabled: true, narrationVoice: 'a', dialogueVoice: 'b')
            .isDistinct,
        isTrue);
    expect(const TtsRoleConfig(enabled: true).isDistinct, isFalse);
  });

  test('book override only replaces the fields it sets', () {
    const global = TtsRoleConfig(
      enabled: true,
      narrationVoice: 'narrator',
      dialogueVoice: 'dialogue',
    );
    expect(
      const TtsRoleBookOverride(dialogueVoice: 'other').resolve(global),
      const TtsRoleConfig(
        enabled: true,
        narrationVoice: 'narrator',
        dialogueVoice: 'other',
      ),
    );
    expect(const TtsRoleBookOverride().resolve(global), global);
  });

  test('prefs persist the global config and per-book deltas separately',
      () async {
    final prefs = Prefs();
    await prefs.saveTtsRoleConfig(const TtsRoleConfig(
      enabled: true,
      narrationVoice: 'narrator',
      dialogueVoice: 'dialogue',
    ));
    expect(prefs.ttsRoleConfig.narrationVoice, 'narrator');
    expect(prefs.ttsRoleConfigForBook(7).dialogueVoice, 'dialogue');

    await prefs.saveTtsRoleBookOverride(
        7, const TtsRoleBookOverride(dialogueVoice: 'book-voice'));
    expect(prefs.ttsRoleConfigForBook(7).dialogueVoice, 'book-voice');
    expect(prefs.ttsRoleConfigForBook(8).dialogueVoice, 'dialogue');

    await prefs.saveTtsRoleBookOverride(7, const TtsRoleBookOverride());
    expect(prefs.ttsRoleConfigForBook(7).dialogueVoice, 'dialogue');
  });

  test(
      'global and per-book voices are isolated by service and restored on return',
      () async {
    final prefs = Prefs();
    prefs.ttsService = 'edge';
    await prefs.saveTtsRoleConfig(
        const TtsRoleConfig(enabled: true, dialogueVoice: 'edge-voice'));
    await prefs.saveTtsRoleBookOverride(
        7, const TtsRoleBookOverride(dialogueVoice: 'edge-book'));
    prefs.ttsService = 'xiaomi-mimo';
    expect(prefs.ttsRoleConfig.enabled, isFalse);
    expect(prefs.ttsRoleBookOverride(7).isEmpty, isTrue);
    await prefs.saveTtsRoleConfig(
        const TtsRoleConfig(enabled: true, dialogueVoice: 'mimo-voice'));
    prefs.ttsService = 'edge';
    expect(prefs.ttsRoleConfig.dialogueVoice, 'edge-voice');
    expect(prefs.ttsRoleConfigForBook(7).dialogueVoice, 'edge-book');
    await prefs.saveTtsRoleConfig(TtsRoleConfig.disabled);
    prefs.ttsService = 'xiaomi-mimo';
    expect(prefs.ttsRoleConfig.dialogueVoice, 'mimo-voice');
  });

  test('a corrupt stored value never breaks narration', () async {
    SharedPreferences.setMockInitialValues({'ttsRoleConfig': '{oops'});
    await Prefs().initPrefs();
    expect(Prefs().ttsRoleConfig, TtsRoleConfig.disabled);
  });
}
