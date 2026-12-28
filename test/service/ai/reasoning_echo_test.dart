import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:modu_reader/service/ai/langchain_ai_config.dart';
import 'package:modu_reader/service/ai/langchain_registry.dart';
import 'package:modu_reader/service/ai/langchain_runner.dart';
import 'package:modu_reader/service/ai/tools/current_time_tool.dart';
import 'package:langchain_core/chat_models.dart';
import 'package:langchain_core/tools.dart';
import 'package:modu_reader/models/ai_provider.dart';
import 'package:modu_reader/service/ai/ai_reasoning_echo.dart';
import 'package:modu_reader/service/ai/ai_usage_estimator.dart';
import 'package:modu_reader/service/ai/index.dart';

class _RecordingClient extends http.BaseClient {
  Map<String, dynamic>? lastBody;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final bytes = await request.finalize().toBytes();
    lastBody = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
    return http.StreamedResponse(Stream.value(const <int>[]), 200);
  }
}

Future<Map<String, dynamic>?> _send(
  List<ChatMessage> turns,
  Map<String, dynamic> body,
) async {
  final inner = _RecordingClient();
  final client = ReasoningEchoClient(inner);
  final request = http.Request(
    'POST',
    Uri.parse('https://api.deepseek.com/v1/chat/completions'),
  )..bodyBytes = utf8.encode(jsonEncode(body));
  await ReasoningEchoClient.withMessages(turns, () => client.send(request));
  return inner.lastBody;
}

void main() {
  test('sanitizeMessagesForPrompt keeps reasoning only when asked', () {
    const message = AIChatMessage(content: 'answer', reasoningContent: 'think');
    final stripped =
        sanitizeMessagesForPrompt([message]).single as AIChatMessage;
    expect(stripped.reasoningContent, isEmpty);
    final kept = sanitizeMessagesForPrompt([message], keepReasoning: true)
        .single as AIChatMessage;
    expect(kept.reasoningContent, 'think');
  });

  test('requests carrying tools echo recorded reasoning_content', () async {
    final turns = <ChatMessage>[
      const AIChatMessage(content: 'answer', reasoningContent: 'think hard'),
      const AIChatMessage(
        content: '',
        reasoningContent: 'calling tool',
        toolCalls: [
          AIChatMessageToolCall(
            id: 'call_1',
            name: 'lookup',
            argumentsRaw: '{"q":"x"}',
            arguments: {'q': 'x'},
          ),
        ],
      ),
    ];
    final body = await _send(turns, {
      'model': 'deepseek-flash',
      'messages': [
        {'role': 'assistant', 'content': 'answer'},
        {
          'role': 'assistant',
          'content': '',
          'tool_calls': [
            {
              'id': 'call_1',
              'type': 'function',
              'function': {'name': 'lookup', 'arguments': '{"q":"x"}'},
            },
          ],
        },
        {'role': 'user', 'content': 'next'},
      ],
      'tools': [
        {
          'type': 'function',
          'function': {'name': 'lookup'},
        },
      ],
    });
    final messages = body!['messages'] as List;
    expect((messages[0] as Map)['reasoning_content'], 'think hard');
    expect((messages[1] as Map)['reasoning_content'], 'calling tool');
    expect((messages[2] as Map).containsKey('reasoning_content'), isFalse);
  });

  test('requests without tools are forwarded unchanged', () async {
    final turns = <ChatMessage>[
      const AIChatMessage(content: 'answer', reasoningContent: 'think hard'),
    ];
    final body = await _send(turns, {
      'model': 'deepseek-flash',
      'messages': [
        {'role': 'assistant', 'content': 'answer'},
        {'role': 'user', 'content': 'next'},
      ],
    });
    final messages = body!['messages'] as List;
    expect((messages[0] as Map).containsKey('reasoning_content'), isFalse);
  });

  test('other OpenAI-compatible models are not injected', () async {
    final turns = <ChatMessage>[
      const AIChatMessage(content: 'answer', reasoningContent: 'think hard'),
    ];
    final body = await _send(turns, {
      'model': 'gpt-4o',
      'messages': [
        {'role': 'assistant', 'content': 'answer'},
        {'role': 'user', 'content': 'next'},
      ],
      'tools': [
        {
          'type': 'function',
          'function': {'name': 'lookup'},
        },
      ],
    });
    final messages = body!['messages'] as List;
    expect((messages[0] as Map).containsKey('reasoning_content'), isFalse);
  });

  test('concurrent tool requests keep repeated answers isolated per turn',
      () async {
    Future<List<dynamic>> run(String text) async {
      final turns = [
        AIChatMessage(content: 'ok', reasoningContent: text),
        const AIChatMessage(content: 'ok'),
        AIChatMessage(content: 'ok', reasoningContent: '$text again'),
      ];
      final body = await _send(turns, {
        'model': 'deepseek/deepseek-flash',
        'messages': [
          for (final turn in turns)
            {'role': 'assistant', 'content': turn.content}
        ],
        'tools': [
          {'type': 'function'}
        ],
      });
      return [
        for (final entry in body!['messages']) entry['reasoning_content']
      ];
    }

    expect(await Future.wait([run('one'), run('two')]), [
      ['one', null, 'one again'],
      ['two', null, 'two again'],
    ]);
    expect(usesDeepSeekReasoningEcho('not-deepseek-chat'), isFalse);
  });

  test(
      'actual Chat Completions stream echoes the tool step on the next request',
      () async {
    final requests = <Map<String, dynamic>>[];
    final registry = LangchainAiRegistry(null,
        clientFactory: () => MockClient((request) async {
              requests.add(jsonDecode(utf8.decode(request.bodyBytes))
                  as Map<String, dynamic>);
              final tool = requests.length == 1;
              final chunk = {
                'id': 'fixture',
                'object': 'chat.completion.chunk',
                'created': 1,
                'model': 'deepseek-flash',
                'choices': [
                  {
                    'index': 0,
                    'delta': {
                      'role': 'assistant',
                      if (tool) ...{
                        'reasoning_content': 'need the time',
                        'tool_calls': [
                          {
                            'index': 0,
                            'id': 'call_1',
                            'type': 'function',
                            'function': {
                              'name': 'current_time',
                              'arguments': '{}'
                            },
                          }
                        ],
                      } else
                        'content': 'done',
                    },
                    'finish_reason': tool ? 'tool_calls' : 'stop',
                  }
                ],
              };
              return http.Response(
                  'data: ${jsonEncode(chunk)}\n\ndata: [DONE]\n\n', 200,
                  headers: {
                    'content-type': 'text/event-stream; charset=utf-8'
                  });
            }));
    final model = registry
        .resolveByProtocol(
            AiProtocol.openai,
            LangchainAiConfig(
                identifier: 'deepseek',
                model: 'deepseek-flash',
                apiKey: 'fixture',
                temperature: 0.4,
                maxTokens: 512))
        .model;
    await CancelableLangchainRunner()
        .streamAgent(
          model: model,
          tools: [CurrentTimeTool().tool],
          history: [
            const AIChatMessage(content: 'ok', reasoningContent: 'previous')
          ],
          input: 'time?',
          echoReasoning: true,
          maxIterations: 2,
        )
        .toList();
    expect(requests, hasLength(2));
    final messages = requests.last['messages'] as List;
    expect(messages.first['reasoning_content'], 'previous');
    expect(messages[2]['reasoning_content'], 'need the time');
    expect(messages.last['role'], 'tool');
  });

  test(
      'prefix includes the first retained conversation turn after system context',
      () {
    String key(String question) {
      final messages = limitConversationHistory([
        ChatMessage.system('context'),
        ChatMessage.humanText('discarded'),
        ChatMessage.humanText(question),
        ChatMessage.ai('ok'),
        ChatMessage.humanText('more'),
        ChatMessage.ai('yes'),
      ], 2);
      expect(messages.map((m) => m.contentAsString),
          ['context', question, 'ok', 'more', 'yes']);
      return AiTokenEstimator.requestPrefixFingerprint(messages: messages);
    }

    expect(key('one'), isNot(key('two')));
  });

  test('prefix fingerprint changes with tools, system prompt and first message',
      () {
    final messages = [ChatMessage.humanText('question')];
    final a = AiTokenEstimator.requestPrefixFingerprint(messages: messages);
    expect(AiTokenEstimator.requestPrefixFingerprint(messages: messages), a);
    expect(
        AiTokenEstimator.requestPrefixFingerprint(
            messages: messages, systemMessage: ChatMessage.system('sys')),
        isNot(a));
    expect(
        AiTokenEstimator.requestPrefixFingerprint(
            messages: messages,
            tools: const [
              ToolSpec(
                  name: 't',
                  description: 'd',
                  inputJsonSchema: <String, dynamic>{}),
            ]),
        isNot(a));
    expect(
        AiTokenEstimator.requestPrefixFingerprint(
            messages: [ChatMessage.humanText('other')]),
        isNot(a));
  });
}
