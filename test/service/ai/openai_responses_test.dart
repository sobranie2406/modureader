import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:langchain_core/prompts.dart';
import 'package:langchain_openai/langchain_openai.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/enums/ai_reasoning_effort.dart';
import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/main.dart' show navigatorKey;
import 'package:modu_reader/models/ai_provider.dart';
import 'package:modu_reader/models/book.dart';
import 'package:modu_reader/models/reading_time.dart';
import 'package:modu_reader/service/ai/langchain_ai_config.dart';
import 'package:modu_reader/service/ai/langchain_registry.dart';
import 'package:modu_reader/service/ai/langchain_runner.dart';
import 'package:modu_reader/service/ai/tools/current_time_tool.dart';
import 'package:modu_reader/service/ai/tools/reading_history_tool.dart';
import 'package:modu_reader/utils/ai_reasoning_parser.dart';
import 'package:modu_reader/service/ai/tools/repository/reading_history_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _History extends ReadingHistoryRepository {
  int calls = 0;
  DateTime? start;
  @override
  Future<List<ReadingHistoryRecord>> fetchHistory({
    int? bookId,
    DateTime? from,
    DateTime? to,
    int limit = 20,
  }) async {
    calls++;
    start = from;
    return [
      ReadingHistoryRecord(
        book: Book.mock()..title = '测试书',
        entry: ReadingTime(bookId: 1, date: '2026-12-21', readingTime: 81),
      )
    ];
  }
}

String _event(String type, Map<String, dynamic> fields) =>
    'event: $type\r\ndata: ${jsonEncode({'type': type, ...fields})}\r\n\r\n';

String _complete(List output) => _event('response.completed', {
      'response': {
        'id': 'resp_1',
        'object': 'response',
        'created_at': 1,
        'status': 'completed',
        'output': output,
        'model': 'gpt-6.2-sol',
      }
    });

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
      'Sol answers a seven-day history query using the clock and history tools',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await Prefs().initPrefs();
    await tester.pumpWidget(MaterialApp(
      navigatorKey: navigatorKey,
      locale: const Locale('zh'),
      localizationsDelegates: L10n.localizationsDelegates,
      supportedLocales: L10n.supportedLocales,
      home: const Scaffold(),
    ));
    await tester.pumpAndSettle();
    expect(navigatorKey.currentContext, isNotNull);
    final history = _History();
    final requests = <Map<String, dynamic>>[];
    const question = '我过去7天读了哪些书？';
    const answer = '这周读了《测试书》。';
    const reasoning = {
      'type': 'reasoning',
      'id': 'rs_1',
      'summary': [],
      'encrypted_content': 'opaque'
    };
    const clock = {
      'id': 'fc_0',
      'type': 'function_call',
      'call_id': 'call_0',
      'name': 'current_time',
      'arguments': '{}',
    };
    const call = {
      'id': 'fc_1',
      'type': 'function_call',
      'call_id': 'call_1',
      'name': 'reading_history',
      'arguments': '{"from":"2026-12-17","to":"2026-12-23"}',
    };
    final registry = LangchainAiRegistry(null,
        clientFactory: () => MockClient((request) async {
              expectSync(request.url.toString(),
                  'https://api.openai.com/v1/responses');
              expectSync(request.headers['authorization'], 'Bearer fixture');
              requests.add(jsonDecode(utf8.decode(request.bodyBytes))
                  as Map<String, dynamic>);
              final wire = requests.length == 1
                  ? _complete([clock])
                  : requests.length == 2
                      ? _event('response.output_item.added', {
                            'output_index': 1,
                            'item': {...call, 'arguments': ''}
                          }) +
                          _event('response.function_call_arguments.delta', {
                            'item_id': 'fc_1',
                            'output_index': 1,
                            'delta': call['arguments']
                          }) +
                          _complete([reasoning, call])
                      : _event('response.output_text.delta', {
                            'output_index': 0,
                            'content_index': 0,
                            'delta': answer
                          }) +
                          _complete([
                            {
                              'id': 'msg_1',
                              'type': 'message',
                              'role': 'assistant',
                              'status': 'completed',
                              'content': [
                                {
                                  'type': 'output_text',
                                  'text': answer,
                                  'annotations': []
                                }
                              ]
                            }
                          ]);
              return http.Response.bytes(utf8.encode(wire), 200,
                  headers: {'content-type': 'text/event-stream'});
            }));
    final model = registry
        .resolveByProtocol(
            AiProtocol.openai,
            LangchainAiConfig.fromProvider(
                providerId: 'openai',
                model: 'gpt-6.2-sol',
                url: 'https://api.openai.com/v1/chat/completions',
                apiKey: 'fixture',
                temperature: 0.7,
                maxTokens: 2048))
        .model;
    final replies = await tester.runAsync(() => CancelableLangchainRunner()
        .streamAgent(
            model: model,
            tools: [CurrentTimeTool().tool, ReadingHistoryTool(history).tool],
            history: [],
            input: question,
            maxIterations: 3)
        .toList()
        .timeout(const Duration(seconds: 6)));
    expect(requests, hasLength(3));
    for (final body in requests) {
      expect(body['store'], false);
      expect(body['max_output_tokens'], 2048);
      expect(
          body.keys,
          isNot(contains(
              anyOf('temperature', 'top_p', 'reasoning', 'reasoning_effort'))));
      expect(body['tools'].last['strict'], false);
      expect(body['tools'].last['name'], 'reading_history');
    }
    expect(history.calls, 1);
    expect(history.start, DateTime(2026, 12, 17));
    final input = requests.last['input'] as List;
    expect(input.take(5), [...requests[1]['input'] as List, reasoning, call]);
    expect(input[1], clock);
    expect(input[2]['call_id'], 'call_0');
    expect(input[2]['output'], contains('localIso'));
    expect(input.last['type'], 'function_call_output');
    expect(input.last['call_id'], 'call_1');
    expect(input.last['output'], contains('测试书'));
    expect(replies!.last, isNot(contains('opaque')));
    expect(parseReasoningContent(replies.last).copyableAnswer, answer);
  });

  test('other models and compatible providers retain Chat Completions', () {
    for (final pair in [
      ('gpt-4o', 'api.openai.com'),
      ('gpt-6.2-sol', 'api.openai.com.example')
    ]) {
      final model = const LangchainAiRegistry(null)
          .resolve(LangchainAiConfig(
              identifier: 'openai',
              model: pair.$1,
              apiKey: 'fixture',
              baseUrl: 'https://${pair.$2}/v1'))
          .model;
      addTearDown(model.close);
      expect(model, isA<ChatOpenAI>());
    }
  });

  test('explicit off does not silently enable reasoning or send a request', () {
    expect(
        () => const LangchainAiRegistry(null).resolve(LangchainAiConfig(
            identifier: 'openai',
            model: 'gpt-6.2-sol',
            apiKey: 'fixture',
            reasoningEffort: AiReasoningEffort.none)),
        throwsUnsupportedError);
  });

  test('truncated tool arguments cannot trigger a tool', () async {
    final history = _History();
    final wire = _event('response.output_item.added', {
      'output_index': 0,
      'item': {
        'type': 'function_call',
        'id': 'fc_1',
        'call_id': 'call_1',
        'name': 'reading_history',
        'arguments': ''
      }
    });
    final model = LangchainAiRegistry(null,
            clientFactory: () => MockClient((_) async => http.Response(
                wire, 200, headers: {'content-type': 'text/event-stream'})))
        .resolve(LangchainAiConfig(
            identifier: 'openai', apiKey: 'fixture', model: 'gpt-6.2-sol'))
        .model;
    await expectLater(
        CancelableLangchainRunner().streamAgent(
            model: model,
            input: 'test',
            history: [],
            tools: [ReadingHistoryTool(history).tool]).drain<void>(),
        throwsA(isA<FormatException>()));
    expect(history.calls, 0);
  });

  test('an incomplete response fails without executing partial calls',
      () async {
    final model = LangchainAiRegistry(null,
            clientFactory: () => MockClient((request) async {
                  final body = jsonDecode(request.body);
                  expect(body['reasoning'], {'effort': 'low'});
                  return http.Response(
                      _event('response.incomplete', {
                        'response': {
                          'incomplete_details': {'reason': 'max_output_tokens'}
                        }
                      }),
                      200,
                      headers: {'content-type': 'text/event-stream'});
                }))
        .resolve(LangchainAiConfig(
            identifier: 'openai',
            model: 'gpt-6.3-astra',
            apiKey: 'fixture',
            reasoningEffort: AiReasoningEffort.low))
        .model;
    addTearDown(model.close);
    await expectLater(model.stream(PromptValue.string('test')).drain<void>(),
        throwsA(predicate((e) => e.toString().contains('max_output_tokens'))));
  });
}
