import 'dart:ui' show Locale;

import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/models/tts_role_config.dart';
import 'package:modu_reader/service/tts/ai_role_preprocess.dart';
import 'package:modu_reader/service/tts/base_tts.dart';
import 'package:modu_reader/service/tts/system_tts.dart';
import 'package:modu_reader/service/tts/system_voice_identity.dart';
import 'package:modu_reader/service/tts/tts_factory.dart';
import 'package:modu_reader/service/tts/tts_handler.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final calls = <MethodCall>[];
  late SystemTts tts;

  const narrator = {
    'name': 'Narrator Voice',
    'locale': 'zh-CN',
    'gender': 'female'
  };
  const dialogue = {
    'name': 'Dialogue Voice',
    'locale': 'zh-CN',
    'gender': 'male'
  };
  const narratorArgs = {'name': 'Narrator Voice', 'locale': 'zh-CN'};
  const dialogueArgs = {'name': 'Dialogue Voice', 'locale': 'zh-CN'};
  final narratorId = systemVoiceId(narrator);
  final dialogueId = systemVoiceId(dialogue);

  List<String> spokenTexts() => calls
      .where((call) => call.method == 'speak')
      .map((call) => call.arguments as String)
      .toList();

  List<double> rates() => calls
      .where((call) => call.method == 'setSpeechRate')
      .map((call) => (call.arguments as num).toDouble())
      .toList();

  List<Map<String, dynamic>> appliedVoices() => calls
      .where((call) => call.method == 'setVoice')
      .map((call) => Map<String, dynamic>.from(call.arguments as Map))
      .toList();

  List<String> methods() => calls.map((call) => call.method).toList();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Prefs().initPrefs();
    calls.clear();
    tts = SystemTts.forTesting(supported: true);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('flutter_tts'),
            (call) async {
      calls.add(call);
      if (call.method == 'getVoices') return [narrator, dialogue];
      return 1;
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('flutter_tts'), null);
  });

  test(
      'narration and dialogue use their system voices and speeds, advancing once',
      () async {
    Prefs().ttsRate = 1.5;
    var advances = 0;
    tts.roleConfigResolver = () => TtsRoleConfig(
          enabled: true,
          narrationVoice: narratorId,
          dialogueVoice: dialogueId,
          narrationRate: 0.8,
          dialogueRate: 1.2,
        );
    await tts.init(() async => '他说：“走吧。”', () async {
      advances++;
      return '';
    }, () async => '');
    tts.updateTtsState(TtsStateEnum.playing);

    await tts.speak().timeout(const Duration(seconds: 5));

    expect(spokenTexts(), ['他说：', '“走吧。”']);
    expect(appliedVoices(), [narratorArgs, dialogueArgs]);
    expect(methods().where((method) => method == 'getVoices'), hasLength(1));
    expect(rates(), [closeTo(1.2, 0.0001), closeTo(1.8, 0.0001)]);
    // Two role runs still consume one reader paragraph.
    expect(advances, 1);
    expect(tts.playbackError, isNull);
    expect(tts.ttsStateNotifier.value, TtsStateEnum.stopped);
  });

  test('a disabled configuration still speaks one untouched paragraph',
      () async {
    Prefs().ttsRate = 1.0;
    tts.roleConfigResolver = () => TtsRoleConfig.disabled;
    await tts.init(() async => '他说：“走吧。”', () async => '', () async => '');
    tts.updateTtsState(TtsStateEnum.playing);

    await tts.speak().timeout(const Duration(seconds: 5));

    expect(spokenTexts(), ['他说：“走吧。”']);
    expect(rates(), [1.0]);
    expect(appliedVoices(), isEmpty);
    expect(methods(), isNot(contains('clearVoice')));
  });

  test('one shared voice still splits passages when role speeds differ',
      () async {
    Prefs().ttsRate = 1.0;
    tts.roleConfigResolver = () => TtsRoleConfig(
          enabled: true,
          narrationVoice: narratorId,
          dialogueVoice: narratorId,
          narrationRate: 1.0,
          dialogueRate: 1.5,
        );
    await tts.init(() async => '他说：“走吧。”然后起身。', () async => '', () async => '');
    tts.updateTtsState(TtsStateEnum.playing);

    await tts.speak().timeout(const Duration(seconds: 5));

    expect(spokenTexts(), ['他说：', '“走吧。”', '然后起身。']);
    expect(rates(),
        [closeTo(1.0, 0.0001), closeTo(1.5, 0.0001), closeTo(1.0, 0.0001)]);
    expect(appliedVoices(), [narratorArgs, narratorArgs, narratorArgs]);
  });

  test('AI role labels select voices even when the passage has no quotes',
      () async {
    Prefs().ttsRate = 1.0;
    var looks = 0;
    tts.aiRoleOverride = (config, paragraph) async {
      looks++;
      expect(config.aiPreprocess, isTrue);
      return {
        AiRolePreprocessor.normalize('甲句。'): TtsSpeakerRole.narration,
        AiRolePreprocessor.normalize('乙句。'): TtsSpeakerRole.dialogue,
      };
    };
    tts.roleConfigResolver = () => TtsRoleConfig(
          enabled: true,
          narrationVoice: narratorId,
          dialogueVoice: dialogueId,
          aiPreprocess: true,
        );
    await tts.init(() async => '甲句。乙句。', () async => '', () async => '');
    tts.updateTtsState(TtsStateEnum.playing);

    await tts.speak().timeout(const Duration(seconds: 5));

    expect(looks, 1);
    expect(spokenTexts(), ['甲句。', '乙句。']);
    expect(appliedVoices(), [narratorArgs, dialogueArgs]);
  });

  test('AI preprocessing failure falls back to quote detection', () async {
    Prefs().ttsRate = 1.0;
    tts.aiRoleOverride = (config, paragraph) async => null;
    tts.roleConfigResolver = () => TtsRoleConfig(
          enabled: true,
          narrationVoice: narratorId,
          dialogueVoice: dialogueId,
          aiPreprocess: true,
        );
    await tts.init(() async => '甲句。乙句。', () async => '', () async => '');
    tts.updateTtsState(TtsStateEnum.playing);

    await tts.speak().timeout(const Duration(seconds: 5));

    expect(spokenTexts(), ['甲句。乙句。']);
    expect(appliedVoices(), [narratorArgs]);
    expect(tts.playbackError, isNull);
  });

  test(
      'AI preprocessing is skipped while the roles have nothing distinct to do',
      () async {
    Prefs().ttsRate = 1.0;
    var looks = 0;
    tts.aiRoleOverride = (config, paragraph) async {
      looks++;
      return const {};
    };
    tts.roleConfigResolver = () => TtsRoleConfig(
          enabled: true,
          narrationVoice: narratorId,
          dialogueVoice: narratorId,
          aiPreprocess: true,
        );
    await tts.init(() async => '甲句。乙句。', () async => '', () async => '');
    tts.updateTtsState(TtsStateEnum.playing);

    await tts.speak().timeout(const Duration(seconds: 5));

    expect(looks, 0);
    expect(spokenTexts(), ['甲句。乙句。']);
  });

  group('iOS system speech rate', () {
    setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.iOS);
    tearDown(() => debugDefaultTargetPlatformOverride = null);

    test('defaults to normal speed only for system speech', () async {
      expect(Prefs().ttsRate, 1.0);
      await tts.speak(content: '正常速度。');
      expect(rates(), [0.5]);
      Prefs().ttsService = 'openai';
      expect(Prefs().ttsRate, 0.6);
    });

    test('converts playback and preview without overwriting the slider',
        () async {
      for (final rate in [0.1, 0.8, 1.0, 1.5, 2.0, 4.0]) {
        Prefs().ttsRate = rate;
        await tts.speak(content: '测试语速。');
      }
      await tts.speakWithVoice('试听。', '', rate: 1.0);
      expect(rates(), [
        0.0,
        closeTo(0.278, 0.001),
        0.5,
        closeTo(0.583, 0.001),
        closeTo(0.667, 0.001),
        1.0,
        0.5,
      ]);
      expect(Prefs().ttsRate, 4.0);
    });

    test('applies role multipliers before converting the native rate',
        () async {
      Prefs().ttsRate = 2.0;
      tts.roleConfigResolver = () => TtsRoleConfig(
            enabled: true,
            narrationVoice: narratorId,
            dialogueVoice: dialogueId,
            narrationRate: 0.5,
            dialogueRate: 1.5,
          );
      await tts.speak(content: '他说：“走吧。”');
      expect(rates(), [0.5, closeTo(0.833, 0.001)]);
    });
  });

  for (final platform in [TargetPlatform.iOS, TargetPlatform.macOS]) {
    test('restores the device language after foreign dialogue on $platform',
        () async {
      debugDefaultTargetPlatformOverride = platform;
      final dispatcher = TestWidgetsFlutterBinding.instance.platformDispatcher;
      dispatcher.localeTestValue = const Locale.fromSubtags(
          languageCode: 'en', scriptCode: 'Latn', countryCode: 'US');
      addTearDown(() {
        dispatcher.clearLocaleTestValue();
        debugDefaultTargetPlatformOverride = null;
      });
      tts.roleConfigResolver =
          () => TtsRoleConfig(enabled: true, dialogueVoice: dialogueId);
      await tts.init(() async => 'She said “走吧。” and left.', () async => '',
          () async => '');
      tts.updateTtsState(TtsStateEnum.playing);
      await tts.speak();

      expect(spokenTexts(), ['She said', '“走吧。”', 'and left.']);
      expect(calls.singleWhere((c) => c.method == 'setLanguage').arguments,
          'en-US');
      expect(methods().indexOf('setLanguage'),
          greaterThan(methods().indexOf('setVoice')));
      expect(methods().indexOf('setLanguage'),
          lessThan(methods().lastIndexOf('speak')));
    });
  }

  test(
      'an inherited narration voice returns to the native default between runs',
      () async {
    Prefs().ttsRate = 1.0;
    tts.roleConfigResolver = () => TtsRoleConfig(
          enabled: true,
          dialogueVoice: dialogueId,
        );
    await tts.init(() async => '他说：“走吧。”然后起身。', () async => '', () async => '');
    tts.updateTtsState(TtsStateEnum.playing);

    await tts.speak().timeout(const Duration(seconds: 5));

    expect(spokenTexts(), ['他说：', '“走吧。”', '然后起身。']);
    // Only the dialogue run needs an explicit voice; the narration runs keep
    // the installed default, so the second narration run must clear the
    // dialogue voice instead of reusing it.
    expect(appliedVoices(), [dialogueArgs]);
    final order = methods();
    final voiceAt = order.indexOf('setVoice');
    final clearAt = order.indexOf('clearVoice');
    final speakAt = [
      for (var i = 0; i < order.length; i++)
        if (order[i] == 'speak') i
    ];
    expect(voiceAt, greaterThanOrEqualTo(0));
    expect(speakAt[1], greaterThan(voiceAt));
    expect(clearAt, greaterThan(speakAt[1]));
    expect(speakAt[2], greaterThan(clearAt));
    expect(tts.playbackError, isNull);
  });

  test('per-role multipliers stay inside the system engine speed range',
      () async {
    Prefs().ttsRate = 4.0;
    tts.roleConfigResolver = () => TtsRoleConfig(
          enabled: true,
          narrationVoice: narratorId,
          dialogueVoice: dialogueId,
          narrationRate: 0.5,
          dialogueRate: 2.0,
        );
    await tts.init(() async => '他说：“走吧。”', () async => '', () async => '');
    tts.updateTtsState(TtsStateEnum.playing);

    await tts.speak().timeout(const Duration(seconds: 5));
    expect(rates(), [closeTo(2.0, 0.0001), closeTo(4.0, 0.0001)]);

    calls.clear();
    Prefs().ttsRate = 0.1;
    await tts.speak(content: '他说：“走吧。”');
    // 0.1 × 0.5 would be 0.05 and is clamped to the engine floor; 0.1 × 2.0 stays 0.2.
    expect(rates(), [closeTo(0.1, 0.0001), closeTo(0.2, 0.0001)]);
  });

  test('a missing role voice falls back to the selected voice without failing',
      () async {
    Prefs().ttsRate = 1.0;
    Prefs().setTtsVoiceModel('system', narratorId);
    tts.roleConfigResolver = () => TtsRoleConfig(
          enabled: true,
          narrationVoice: narratorId,
          dialogueVoice: 'system:["Uninstalled","zh-cn"]',
        );
    await tts.init(() async => '他说：“走吧。”', () async => '', () async => '');
    tts.updateTtsState(TtsStateEnum.playing);

    await tts.speak().timeout(const Duration(seconds: 5));

    expect(spokenTexts(), ['他说：', '“走吧。”']);
    expect(appliedVoices(), [narratorArgs, narratorArgs]);
    expect(tts.playbackError, isNull);
  });

  test('the transport binds the role resolver for the system backend',
      () async {
    final backend = SystemTts.forTesting(supported: true);
    final handler = TtsHandler.forTesting(
      factory: TtsFactory.forTesting(() => backend),
      activateSession: () async => true,
    );
    await Prefs().saveTtsRoleConfig(const TtsRoleConfig(
      enabled: true,
      narrationVoice: 'narrator-role',
      dialogueVoice: 'dialogue-role',
    ));

    await handler.init(() async => '', () async => '', () async => '');

    expect(backend.roleConfigResolver, isNotNull);
    expect(backend.roleConfig.enabled, isTrue);
    expect(backend.roleConfig.narrationVoice, 'narrator-role');
    expect(backend.roleConfig.dialogueVoice, 'dialogue-role');
  });
}
