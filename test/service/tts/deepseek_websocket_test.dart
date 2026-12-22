import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/service/config_transfer/tts_config_transfer.dart';
import 'package:modu_reader/service/tts/deepseek_tts_backend.dart';
import 'package:modu_reader/service/tts/deepseek_wave.dart';
import 'package:modu_reader/service/tts/deepseek_websocket.dart';
import 'package:modu_reader/service/tts/models/tts_sentence.dart';
import 'package:modu_reader/service/tts/online_tts.dart';
import 'package:modu_reader/service/tts/tts_service.dart';
import 'package:modu_reader/service/tts/tts_synthesis_error.dart';
import 'package:modu_reader/utils/log/common.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'tts_page_follow_test.dart' show ProgressPlayer;

class _PreviewPlayer extends ProgressPlayer {
  @override
  Future<void> setPlaybackRate(double rate) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final provider = DeepSeekTtsProvider.webSocket();
  const success = '{"event":"finish","code":"success"}';
  const sentence = '最后三个字。';
  late HttpServer server;
  late String url;
  late HttpRequest request;
  late void Function(WebSocket) respond;
  late List<Object?> messages;
  late int connections;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Prefs().initPrefs();
    final previous = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() => HttpOverrides.global = previous);
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    messages = [];
    connections = 0;
    url = 'ws://127.0.0.1:${server.port}/v1/tools/tts';
    server.listen((incoming) async {
      connections++;
      request = incoming;
      if (incoming.uri.path == '/unauthorized') {
        incoming.response.statusCode = HttpStatus.unauthorized;
        await incoming.response.close();
        return;
      }
      final ws = await WebSocketTransformer.upgrade(incoming);
      await for (final frame in ws) {
        final msg = jsonDecode(frame as String);
        messages.add(msg);
        if (msg['event'] == 'finish_text') respond(ws);
      }
    });
    await Prefs().saveOnlineTtsConfig('deepseekWs', {
      'url': url,
      'key': 'fixture-key',
      'voice': 'tide',
      'filterMarkdown': 'false',
    });
  });

  Future<Uint8List> speak() => provider.speak(sentence, null, 1, 1);
  Matcher fails(TtsFailureReason reason) => throwsA(
      isA<TtsSynthesisError>().having((e) => e.reason, 'reason', reason));

  test('separate WebSocket service and settings survive backup and restore',
      () async {
    expect(getTtsService('deepseekWs').provider, same(provider));
    expect(provider.cacheConfiguration(), isNot(contains('fixture-key')));
    Prefs().ttsService = 'deepseekWs';
    final snapshot = TtsConfigTransfer.snapshot(Prefs());
    await Prefs().saveOnlineTtsConfig('deepseekWs', {});
    expect(provider.getConfig()['url'], 'wss://api.deepseek.com/v1/tools/tts');
    await expectLater(speak(), fails(TtsFailureReason.configuration));
    await TtsConfigTransfer.apply(Prefs(), snapshot);
    expect(provider.getSelectedVoice(), 'tide');
    expect(DeepSeekTtsProvider().getSelectedVoice(), 'stella');
    expect(provider.getConfig()['filterMarkdown'], 'false');
    await Prefs().saveOnlineTtsConfig(
        'deepseekWs', {'url': 'ws://example.org', 'key': 'dummy'});
    await expectLater(speak(), fails(TtsFailureReason.configuration));
    expect(connections, 0);
  });

  test('old settings keep WebSocket optional and HTTP-only providers unchanged',
      () async {
    final old = TtsConfigTransfer.defaults();
    old['providers'].remove('deepseekWs');
    old['providers']['deepseek'] = {
      'voice': 'stella',
      'config': {'key': 'old-http'}
    };
    await TtsConfigTransfer.apply(Prefs(), old);
    expect(provider.getConfig()['key'], 'fixture-key');
    expect(DeepSeekTtsProvider().getConfig()['key'], 'old-http');
    for (final id in ['xiaomi', 'openai', 'edge', 'deepseek']) {
      final config = TtsConfigTransfer.defaults();
      config['providers'][id]['config']['url'] = 'wss://example.org';
      expect(() => TtsConfigTransfer.validate(config), throwsFormatException);
    }
  });

  test('authentication failure is not retried as a network error', () async {
    await Prefs().saveOnlineTtsConfig('deepseekWs', {
      'url': 'ws://127.0.0.1:${server.port}/unauthorized',
      'key': 'fixture-key',
    });
    await expectLater(
        speak(),
        throwsA(isA<TtsSynthesisError>()
            .having((e) => e.statusCode, 'status', 401)
            .having((e) => e.retryable, 'retryable', false)));
    expect(messages, isEmpty);
  });

  test('preview records the last nonzero position and releases the listener',
      () async {
    final player = _PreviewPlayer();
    final tts = OnlineTts.forTesting(
        backend: provider,
        createPlayer: () => player,
        collect: (_) async => []);
    final logs = <String>[];
    final sub = AnxLog.log.onRecord.listen((r) => logs.add(r.message));
    addTearDown(sub.cancel);
    respond = (ws) => ws
      ..add(Uint8List(48000))
      ..add(success);
    await tts.speakWithVoice(sentence, 'stella');
    player.positions.add(const Duration(milliseconds: 990));
    player.positions.add(Duration.zero);
    player.completed.add(null);
    expect(logs.join(), contains('audioMs=1000'));
    expect(logs.join(), contains('lastObservedMs=990'));
    await tts.dispose();
    expect(player.positions.hasListener, isFalse);
  });

  test(
      'complete PCM frames become one 24 kHz mono WAV without waiting for close',
      () async {
    respond = (ws) => ws
      ..add([1])
      ..add([2, 3, 4])
      ..add(success);
    final audio = await speak().timeout(const Duration(seconds: 3));
    expect(request.headers.value('authorization'), 'Bearer fixture-key');
    expect(request.uri.path, '/v1/tools/tts');
    expect(request.uri.queryParameters,
        {'voice_id': 'tide', 'format': 'pcm', 'filter_markdown': 'false'});
    expect(messages, [
      {'event': 'text', 'text': sentence},
      {'event': 'finish_text'},
    ]);
    expect(checkedDeepSeekWave(audio), same(audio));
    final data = ByteData.sublistView(audio);
    expect(data.getUint32(4, Endian.little), 40);
    expect(data.getUint16(22, Endian.little), 1);
    expect(data.getUint32(24, Endian.little), 24000);
    expect(data.getUint32(28, Endian.little), 48000);
    expect(data.getUint16(34, Endian.little), 16);
    expect(data.getUint32(40, Endian.little), 4);
    expect(audio.sublist(44), [1, 2, 3, 4]);
    expect(
        checkedDeepSeekWave(audio, androidPlaybackRate: 2)!.length, 48 + 28800);
  });

  test('reject empty, incomplete samples and malformed finish events',
      () async {
    respond = (ws) => ws.add(success);
    await expectLater(speak(), fails(TtsFailureReason.invalidAudio));
    respond = (ws) => ws
      ..add([1])
      ..add(success);
    await expectLater(speak(), fails(TtsFailureReason.invalidAudio));
    respond = (ws) => ws
      ..add([1, 2])
      ..add('{');
    await expectLater(speak(), fails(TtsFailureReason.invalidAudio));
  });

  test(
      'reject unsuccessful finish without logging text, secrets or server details',
      () async {
    final logs = <String>[];
    final sub = AnxLog.log.onRecord.listen((r) => logs.add(r.message));
    addTearDown(sub.cancel);
    for (final entry in {
      'content_filter': TtsFailureReason.blocked,
      'invalid_input': TtsFailureReason.configuration,
      'input_timeout': TtsFailureReason.timeout,
      'service_error': TtsFailureReason.network,
      'private-code': TtsFailureReason.network,
    }.entries) {
      respond = (ws) => ws
        ..add([1, 2])
        ..add(jsonEncode({
          'event': 'finish',
          'code': entry.key,
          'message': 'private-message',
        }));
      await expectLater(speak(), fails(entry.value));
    }
    expect(logs.join(), contains('finish=content_filter'));
    for (final value in [
      sentence,
      url,
      'fixture-key',
      'private-code',
      'private-message'
    ]) {
      expect(logs.join(), isNot(contains(value)));
    }
  });

  test('a stalled stream times out and closes the connection', () async {
    final closed = Completer<void>();
    respond = (ws) {
      ws.add([1, 2]);
      ws.done.then((_) => closed.complete());
    };
    await expectLater(
        synthesizeDeepSeekWebSocket(
          url: url,
          key: 'fixture-key',
          text: sentence,
          voice: 'tide',
          filterMarkdown: true,
          timeout: const Duration(milliseconds: 500),
        ),
        fails(TtsFailureReason.timeout));
    await closed.future.timeout(const Duration(seconds: 2));
  });

  test('close without finish never plays or caches the partial sentence',
      () async {
    OnlineTts.clearCachedAudio();
    addTearDown(OnlineTts.clearCachedAudio);
    final played = <List<int>>[];
    final tts = OnlineTts.forTesting(
      backend: provider,
      collect: (_) async =>
          const [TtsSentence(text: sentence, endsParagraph: true)],
      play: (segment) async => played.add(segment.audio!.sublist(44)),
    );
    addTearDown(tts.stop);
    await tts.init(() async => sentence, () async => '', () async => '');
    respond = (ws) {
      ws.add([1, 2]);
      unawaited(ws.close());
    };
    await tts.speak();
    expect(played, isEmpty);
    expect(tts.playbackError, isNotNull);
    respond = (ws) => ws
      ..add([3, 4])
      ..add(success);
    await tts.resume();
    await tts.speak();
    expect(connections, 2);
    expect(played, [
      [3, 4],
      [3, 4]
    ]);
  });
}
