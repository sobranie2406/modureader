import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:langchain_core/chat_models.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/models/ai_provider.dart';
import 'package:modu_reader/service/ai/ai_call_purpose.dart';
import 'package:modu_reader/service/ai/ai_usage_estimator.dart';
import 'package:modu_reader/service/ai/ai_usage_store.dart';
import 'package:modu_reader/service/ai/index.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

const _provider = AiProvider(
  id: 'fixture',
  title: 'Fixture',
  url: 'https://example.test/v1',
  protocol: AiProtocol.openai,
  model: 'fixture-model',
  apiKeys: [AiApiKey(id: 'fixture', key: 'not-a-real-key')],
  pricing: AiModelPricing(
    inputPerMillion: 1,
    outputPerMillion: 2,
    currency: 'USD',
  ),
);

String _chunk(Map<String, dynamic> json) => 'data: ${jsonEncode(json)}\n\n';

Map<String, dynamic> _textChunk(
  String text, {
  String? finishReason,
  Map<String, dynamic>? usage,
}) {
  return {
    'id': 'fixture',
    'object': 'chat.completion.chunk',
    'created': 1,
    'model': 'fixture-model',
    'choices': [
      {
        'index': 0,
        'delta': {'content': text},
        'finish_reason': finishReason,
      }
    ],
    if (usage != null) 'usage': usage,
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late AiUsageStore store;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Prefs().initPrefs();
    tempDir = await Directory.systemTemp.createTemp('modu_ai_usage_integration');
    store = AiUsageStore(
      fileProvider: () async => File(p.join(tempDir.path, 'ai_usage_log.json')),
    );
  });

  tearDown(() async {
    store.dispose();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('records provider-reported usage, purpose, model and cost', () async {
    final sse = [
      _chunk(_textChunk('你好')),
      _chunk(_textChunk(
        '，世界',
        finishReason: 'stop',
        usage: {'prompt_tokens': 10, 'completion_tokens': 5, 'total_tokens': 15},
      )),
      'data: [DONE]\n\n',
    ].join();

    final visible = await http.runWithClient(() async {
      final chunks = <String>[];
      await for (final text in aiGenerateStream(
        [ChatMessage.humanText('你好')],
        providerOverride: _provider,
        purpose: AiCallPurpose.connectionTest,
        usageStore: store,
      )) {
        chunks.add(text);
      }
      return chunks;
    },
        () => MockClient((_) async => http.Response(sse, 200,
            headers: {'content-type': 'text/event-stream; charset=utf-8'})));

    expect(visible.last, '你好，世界');
    await store.ensureLoaded();
    final record = store.records.single;
    expect(record.providerId, 'fixture');
    expect(record.providerTitle, 'Fixture');
    expect(record.model, 'fixture-model');
    expect(record.protocol, 'openai');
    expect(record.purpose, 'connectionTest');
    expect(record.promptTokens, 10);
    expect(record.completionTokens, 5);
    expect(record.totalTokens, 15);
    expect(record.promptEstimated, isFalse);
    expect(record.completionEstimated, isFalse);
    expect(record.requestCount, 1);
    expect(record.success, isTrue);
    expect(record.cancelled, isFalse);
    expect(record.currency, 'USD');
    expect(record.cost, closeTo(10 / 1000000 * 1 + 5 / 1000000 * 2, 1e-12));

    // The store keeps the record across a reload.
    final reloaded = AiUsageStore(
      fileProvider: () async => File(p.join(tempDir.path, 'ai_usage_log.json')),
    );
    await reloaded.ensureLoaded();
    expect(reloaded.records.single.cost, closeTo(record.cost!, 1e-12));
    reloaded.dispose();
  });

  test('estimates and marks tokens when the provider reports no usage',
      () async {
    final sse = [
      _chunk(_textChunk('你好世界', finishReason: 'stop')),
      'data: [DONE]\n\n',
    ].join();

    await http.runWithClient(() async {
      await aiGenerateStream(
        [ChatMessage.humanText('你好')],
        providerOverride: _provider,
        usageStore: store,
      ).drain<void>();
    },
        () => MockClient((_) async => http.Response(sse, 200,
            headers: {'content-type': 'text/event-stream; charset=utf-8'})));

    await store.ensureLoaded();
    final record = store.records.single;
    expect(record.estimated, isTrue);
    expect(record.promptEstimated, isTrue);
    expect(record.completionEstimated, isTrue);
    expect(record.promptTokens, greaterThan(0));
    expect(record.completionTokens, AiTokenEstimator.estimateText('你好世界'));
    expect(record.totalTokens,
        record.promptTokens + record.completionTokens);
    expect(record.cost, isNotNull);
    expect(record.purpose, 'chat');
    expect(record.success, isTrue);
  });

  test('records failed calls with estimated prompt tokens', () async {
    final visible = await http.runWithClient(() async {
      final chunks = <String>[];
      await for (final text in aiGenerateStream(
        [ChatMessage.humanText('你好')],
        providerOverride: _provider,
        usageStore: store,
      )) {
        chunks.add(text);
      }
      return chunks;
    }, () => MockClient((_) async => http.Response('server error', 500)));

    expect(visible.join(), contains('Error:'));
    await store.ensureLoaded();
    final record = store.records.single;
    expect(record.success, isFalse);
    expect(record.cancelled, isFalse);
    expect(record.promptEstimated, isTrue);
    expect(record.promptTokens, greaterThan(0));
    expect(record.completionTokens, 0);
    expect(record.requestCount, 1);
    expect(store.lifetime.failedCalls, 1);
  });

  test('prices cached and reasoning tokens with the built-in OpenAI rule',
      () async {
    const provider = AiProvider(
      id: 'fixture-openai',
      title: 'OpenAI fixture',
      url: 'https://example.test/v1',
      protocol: AiProtocol.openai,
      model: 'gpt-6.2-sol',
      apiKeys: [AiApiKey(id: 'fixture', key: 'not-a-real-key')],
    );
    final sse = [
      _chunk(_textChunk('你好', finishReason: 'stop', usage: {
        'prompt_tokens': 1000,
        'completion_tokens': 500,
        'total_tokens': 1500,
        'prompt_tokens_details': {'cached_tokens': 400},
        'completion_tokens_details': {'reasoning_tokens': 300},
      })),
      'data: [DONE]\n\n',
    ].join();

    await http.runWithClient(() async {
      await aiGenerateStream(
        [ChatMessage.humanText('你好')],
        providerOverride: provider,
        usageStore: store,
      ).drain<void>();
    },
        () => MockClient((_) async => http.Response(sse, 200,
            headers: {'content-type': 'text/event-stream; charset=utf-8'})));

    await store.ensureLoaded();
    final record = store.records.single;
    expect(record.currency, 'USD');
    expect(record.ruleSource, 'builtin');
    expect(record.ruleName, 'GPT-6.2 Sol');
    expect(record.cacheReadTokens, 400);
    expect(record.reasoningTokens, 300);
    expect(record.uncachedInputTokens, 600);
    // 600*2.00 + 400*0.10 + (200+300)*10.00, per million.
    expect(record.cost, closeTo(0.00624, 1e-12));
    final request = record.requests.single;
    expect(request.tokens.outputTokens, 200);
    expect(request.tokens.cacheReadTokens, 400);
    expect(request.cost?.ruleId, 'builtin:gpt-6.2-sol');
  });

  test('prices Anthropic cache reads and 5m/1h cache writes from SSE usage',
      () async {
    const provider = AiProvider(
      id: 'fixture-claude',
      title: 'Claude fixture',
      url: 'https://example.test/v1',
      protocol: AiProtocol.claude,
      model: 'claude-sonnet-5-5',
      apiKeys: [AiApiKey(id: 'fixture', key: 'not-a-real-key')],
    );
    String event(String name, Map<String, dynamic> data) =>
        'event: $name\ndata: ${jsonEncode(data)}\n\n';
    final sse = [
      event('message_start', {
        'type': 'message_start',
        'message': {
          'id': 'msg_fixture',
          'type': 'message',
          'role': 'assistant',
          'model': 'claude-sonnet-5-5',
          'content': [],
          'stop_reason': null,
          'stop_sequence': null,
          'usage': {
            'input_tokens': 100,
            'output_tokens': 1,
            'cache_read_input_tokens': 300,
            'cache_creation_input_tokens': 150,
            'cache_creation': {
              'ephemeral_5m_input_tokens': 100,
              'ephemeral_1h_input_tokens': 50,
            },
          },
        },
      }),
      event('content_block_start', {
        'type': 'content_block_start',
        'index': 0,
        'content_block': {'type': 'text', 'text': ''},
      }),
      event('content_block_delta', {
        'type': 'content_block_delta',
        'index': 0,
        'delta': {'type': 'text_delta', 'text': '你好'},
      }),
      event('content_block_stop', {'type': 'content_block_stop', 'index': 0}),
      event('message_delta', {
        'type': 'message_delta',
        'delta': {'stop_reason': 'end_turn', 'stop_sequence': null},
        'usage': {'output_tokens': 200},
      }),
      event('message_stop', {'type': 'message_stop'}),
    ].join();

    final chunks = await http.runWithClient(() async {
      final out = <String>[];
      await for (final text in aiGenerateStream(
        [ChatMessage.humanText('你好')],
        providerOverride: provider,
        usageStore: store,
      )) {
        out.add(text);
      }
      return out;
    },
        () => MockClient((_) async => http.Response(sse, 200,
            headers: {'content-type': 'text/event-stream; charset=utf-8'})));

    expect(chunks.join(), contains('你好'));
    await store.ensureLoaded();
    final record = store.records.single;
    expect(record.currency, 'USD');
    expect(record.ruleSource, 'builtin');
    expect(record.ruleName, 'Claude Sonnet 5.5');
    expect(record.uncachedInputTokens, 100);
    expect(record.cacheReadTokens, 300);
    expect(record.cacheWriteTokens, 150);
    // 100*2 + 300*0.10 + 100*2.50 + 50*4 + 200*10, per million.
    expect(record.cost, closeTo(0.00268, 1e-12));
    final request = record.requests.single;
    expect(request.tokens.cacheWriteTokens, {'5m': 100, '1h': 50});
    expect(request.tokens.outputTokens, 200);
    expect(request.cost?.ruleId, 'builtin:claude-sonnet-5-5');
  });
}
