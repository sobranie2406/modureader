import 'dart:convert';
import 'dart:typed_data';

import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/models/tts_role_config.dart';
import 'package:modu_reader/service/tts/deepseek_tts_backend.dart';
import 'package:modu_reader/service/tts/deepseek_wave.dart';
import 'package:modu_reader/service/tts/models/tts_sentence.dart';
import 'package:modu_reader/service/tts/online_tts.dart';
import 'package:modu_reader/service/tts/tts_synthesis_error.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Two complete 16-bit mono PCM samples.
final wave = <int>[
  ...ascii.encode('RIFF'),
  0x28,
  0x00,
  0x00,
  0x00,
  ...ascii.encode('WAVE'),
  ...ascii.encode('fmt '),
  0x10,
  0x00,
  0x00,
  0x00,
  0x01,
  0x00,
  0x01,
  0x00,
  0x80,
  0x3e,
  0x00,
  0x00,
  0x00,
  0x7d,
  0x00,
  0x00,
  0x02,
  0x00,
  0x10,
  0x00,
  ...ascii.encode('data'),
  0x04,
  0x00,
  0x00,
  0x00,
  1,
  0,
  2,
  0,
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late DeepSeekTtsProvider provider;
  late Map<String, dynamic> body;
  late Uri requestUrl;
  late Map<String, String> requestHeaders;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Prefs().initPrefs();
    provider =
        DeepSeekTtsProvider.forTesting(client: MockClient((request) async {
      requestUrl = request.url;
      requestHeaders = request.headers;
      body = jsonDecode(request.body) as Map<String, dynamic>;
      return http.Response.bytes(wave, 200,
          headers: {'content-type': 'audio/wav'});
    }));
  });

  Future<void> config(Map<String, dynamic> values) => Prefs()
      .saveOnlineTtsConfig('deepseek', {'key': 'fixture-key', ...values});

  test('posts the documented request to the DeepSeek TTS endpoint', () async {
    await config({});
    final audio = await provider.speak('你好，我是 DeepSeek。', null, 1, 1);

    expect(audio, wave);
    expect(requestUrl.toString(), 'https://api.deepseek.com/v1/tools/tts');
    expect(requestHeaders['Authorization'], 'Bearer fixture-key');
    expect(body['text'], '你好，我是 DeepSeek。');
    expect(body['voice_id'], 'stella');
    expect(body['format'], 'wav');
    expect(body['filter_markdown'], isTrue);
    // The service has no speed or pitch parameter.
    expect(body.containsKey('speed'), isFalse);
    expect(body.containsKey('rate'), isFalse);
    expect(body.containsKey('pitch'), isFalse);
  });

  test('sends the tide voice and a disabled markdown filter', () async {
    await config({'voice': 'tide', 'filterMarkdown': 'false'});
    await provider.speak('正文', null, 1, 1);
    expect(body['voice_id'], 'tide');
    expect(body['filter_markdown'], isFalse);
  });

  test('an unknown stored voice falls back to stella', () async {
    await config({'voice': 'alloy'});
    expect(provider.getSelectedVoice(), 'stella');
    await provider.speak('正文', null, 1, 1);
    expect(body['voice_id'], 'stella');
  });

  test('a per-run voice overrides the selection but stays in the catalog',
      () async {
    await config({});
    await provider.speak('正文', 'tide', 1, 1);
    expect(body['voice_id'], 'tide');
    await expectLater(
        provider.speak('正文', 'alloy', 1, 1),
        throwsA(isA<TtsSynthesisError>().having(
            (e) => e.reason, 'reason', TtsFailureReason.configuration)));
  });

  test('a missing key fails before any request', () async {
    await Prefs().saveOnlineTtsConfig('deepseek', {'voice': 'stella'});
    await expectLater(
        provider.speak('正文', null, 1, 1),
        throwsA(isA<TtsSynthesisError>().having(
            (e) => e.reason, 'reason', TtsFailureReason.configuration)));
  });

  test('DeepSeek uses the selected voice for a role from another engine',
      () async {
    await config({'voice': 'stella'});
    OnlineTts.clearCachedAudio();
    addTearDown(OnlineTts.clearCachedAudio);
    final voices = <String?>[];
    final tts = OnlineTts.forTesting(
      backend: provider,
      collect: (_) async => const [
        TtsSentence(text: '他说：“走吧。”', cfi: 'a'),
      ],
      play: (segment) async => voices.add(segment.sentence.voice),
    )..roleConfigResolver = () => const TtsRoleConfig(
          enabled: true,
          narrationVoice: 'zh-CN-XiaoxiaoNeural',
          dialogueVoice: 'tide',
        );
    await tts.init(() async => '他说：“走吧。”', () async => '', () async => '');
    await tts.speak().timeout(const Duration(seconds: 5));

    expect(voices, ['stella', 'tide']);
  });

  test('documented error codes keep their retry policy without echoing bodies',
      () async {
    await config({});
    const reasons = {
      400: TtsFailureReason.http,
      429: TtsFailureReason.http,
      503: TtsFailureReason.http,
      504: TtsFailureReason.http,
    };
    for (final entry in reasons.entries) {
      final client = MockClient((_) async => http.Response(
          'PRIVATE_BOOK fixture-key', entry.key,
          headers: {'retry-after': '3'}));
      addTearDown(client.close);
      final failing = DeepSeekTtsProvider.forTesting(client: client);
      await expectLater(
          failing.speak('正文', null, 1, 1),
          throwsA(isA<TtsSynthesisError>()
              .having((e) => e.statusCode, 'status', entry.key)
              .having((e) => e.reason, 'reason', entry.value)
              .having((e) => e.retryable, 'retryable',
                  [429, 503, 504].contains(entry.key))
              .having(
                  (e) => e.retryAfter, 'cooldown', const Duration(seconds: 3))
              .having((e) => e.toString(), 'no content',
                  isNot(contains('PRIVATE_BOOK')))
              .having((e) => e.toString(), 'no key',
                  isNot(contains('fixture-key')))));
    }
  });

  test('a non-WAV body is rejected as invalid audio', () async {
    await config({});
    final client = MockClient((_) async => http.Response.bytes(
        ascii.encode('{"error":"not audio"}'), 200,
        headers: {'content-type': 'application/json'}));
    addTearDown(client.close);
    await expectLater(
        DeepSeekTtsProvider.forTesting(client: client).speak('正文', null, 1, 1),
        throwsA(isA<TtsSynthesisError>()
            .having((e) => e.reason, 'reason', TtsFailureReason.invalidAudio)));
  });

  test('a body shorter than content-length is a truncated stream', () async {
    await config({});
    final client =
        MockClient((_) async => http.Response.bytes(wave, 200, headers: {
              'content-type': 'audio/wav',
              'content-length': '${wave.length + 64}',
            }));
    addTearDown(client.close);
    await expectLater(
        DeepSeekTtsProvider.forTesting(client: client).speak('正文', null, 1, 1),
        throwsA(isA<TtsSynthesisError>()
            .having((e) => e.reason, 'reason', TtsFailureReason.invalidAudio)
            .having((e) => e.retryable, 'retryable', isTrue)));
  });

  test('chunked WAV checks declared sizes, sample frames and padded metadata',
      () async {
    await config({});
    var bytes = wave;
    final client = MockClient((_) async => http.Response.bytes(bytes, 200,
        headers: {'transfer-encoding': 'chunked'}));
    addTearDown(client.close);
    final backend = DeepSeekTtsProvider.forTesting(client: client);
    for (final broken in [
      wave.sublist(0, 12),
      wave.sublist(0, 46),
      [...wave]..[40] = 8,
      [...wave]..[40] = 3,
      [...wave]..[32] = 0,
      [...wave]..[32] = 1,
      [...wave]..[16] = 2,
      wave.sublist(0, 44)
        ..[4] = 36
        ..[40] = 0,
    ]) {
      bytes = broken;
      await expectLater(
          backend.speak('测试。', null, 1, 1),
          throwsA(isA<TtsSynthesisError>()
              .having((e) => e.retryable, 'retryable', true)));
    }
    bytes = [...wave]
      ..fillRange(4, 8, 255)
      ..fillRange(40, 44, 255);
    expect(await backend.speak('测试。', null, 1, 1), bytes);
    bytes = [
      ...wave.take(36),
      ...ascii.encode('JUNK'),
      1,
      0,
      0,
      0,
      7,
      0,
      ...wave.skip(36)
    ]..[4] = 50;
    expect(await backend.speak('测试。', null, 1, 1), bytes);
  });

  test(
      'retry incomplete audio before playback and cache only the successful response',
      () async {
    await config({});
    OnlineTts.clearCachedAudio();
    addTearDown(OnlineTts.clearCachedAudio);
    var requests = 0;
    final client = MockClient((request) async {
      expect(jsonDecode(request.body)['text'], '最后三个字。');
      return http.Response.bytes(
          ++requests == 1 ? wave.sublist(0, 46) : wave, 200);
    });
    addTearDown(client.close);
    final played = <List<int>>[];
    final tts = OnlineTts.forTesting(
      backend: DeepSeekTtsProvider.forTesting(client: client),
      collect: (_) async =>
          const [TtsSentence(text: '最后三个字。', endsParagraph: true)],
      play: (segment) async => played.add(segment.audio!),
    );
    await tts.init(() async => '最后三个字。', () async => '', () async => '');
    await tts.speak().timeout(const Duration(seconds: 6));
    expect(requests, 2);
    expect(played, [wave]);
    await tts.speak().timeout(const Duration(seconds: 6));
    expect(requests, 2);
    expect(played, [wave, wave]);
    await tts.stop();
  });

  test(
      'playback guard follows speed, preserves speech and never pads the cache',
      () {
    final original = Uint8List.fromList(wave)..[46] = 127;
    final snapshot = Uint8List.fromList(original);
    expect(checkedDeepSeekWave(original), same(original));
    for (final rate in [0.5, 1.0, 2.0, 4.0]) {
      final bytes = checkedDeepSeekWave(original, androidPlaybackRate: rate)!;
      final header = ByteData.sublistView(bytes);
      expect(bytes.length, original.length + (16000 * 2 * 0.3 * rate).round());
      expect(header.getUint32(4, Endian.little), bytes.length - 8);
      expect(header.getUint32(40, Endian.little), bytes.length - 44);
      expect(bytes.sublist(44, 48), original.sublist(44));
      expect(bytes.skip(48), everyElement(0));
      expect(
          checkedDeepSeekWave(bytes, androidPlaybackRate: rate), same(bytes));
      expect(original, snapshot);
    }
  });

  test(
      'only missing tail silence is added, including stereo and trailing metadata',
      () {
    final metadata = [...ascii.encode('JUNK'), 2, 0, 0, 0, 9, 8];
    final input =
        Uint8List.fromList([...wave, ...List.filled(6400, 0), ...metadata])
          ..[22] = 2
          ..[32] = 4
          ..[44] = 80;
    ByteData.sublistView(input)
      ..setUint32(28, 64000, Endian.little)
      ..setUint32(4, input.length - 8, Endian.little)
      ..setUint32(40, 6404, Endian.little);
    final output = checkedDeepSeekWave(input, androidPlaybackRate: 1)!;
    expect(output.length - input.length, 12800);
    expect(output.sublist(output.length - metadata.length), metadata);
    expect(output.sublist(44, 48), input.sublist(44, 48));
    expect(checkedDeepSeekWave(output), same(output));
    expect(checkedDeepSeekWave(output, androidPlaybackRate: 0.5), same(output));
  });

  test(
      'streaming headers get real lengths, corrupt and unsupported formats are not padded',
      () {
    final input = Uint8List.fromList(wave)
      ..fillRange(4, 8, 255)
      ..fillRange(40, 44, 255)
      ..[46] = 127;
    final output = checkedDeepSeekWave(input, androidPlaybackRate: 1)!;
    expect(ByteData.sublistView(output).getUint32(4, Endian.little),
        output.length - 8);
    expect(ByteData.sublistView(output).getUint32(40, Endian.little),
        output.length - 44);
    expect(checkedDeepSeekWave(input.sublist(0, 47), androidPlaybackRate: 1),
        isNull);
    final other = Uint8List.fromList(wave)..[20] = 6;
    expect(checkedDeepSeekWave(other, androidPlaybackRate: 1), same(other));
  });

  test('a custom endpoint and boolean config survive a save round-trip',
      () async {
    final saved = provider.getConfig();
    expect(saved['voice'], 'stella');
    expect(saved['filterMarkdown'], 'true');
    provider.saveConfig({
      'url': 'https://proxy.test/v1/tools/tts',
      'key': 'k',
      'voice': 'tide',
      'filterMarkdown': false,
    });
    final reloaded = provider.getConfig();
    expect(reloaded['url'], 'https://proxy.test/v1/tools/tts');
    expect(reloaded['voice'], 'tide');
    // Provider config values are strings, matching every other service.
    expect(reloaded['filterMarkdown'], 'false');
  });

  test('the bundled voice list contains exactly the two documented voices',
      () async {
    final voices = await provider.getVoices();
    expect(voices.map((v) => v.shortName), ['stella', 'tide']);
    expect(voices.map((v) => v.locale), ['zh-CN', 'zh-CN']);
  });
}
