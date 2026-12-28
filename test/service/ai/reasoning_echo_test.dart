import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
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
  _RecordingClient inner,
  Map<String, dynamic> body,
) async {
  final client = ReasoningEchoClient(inner: inner, protocol: AiProtocol.openai);
  final request = http.Request(
    'POST',
    Uri.parse('https://api.deepseek.com/v1/chat/completions'),
  )..bodyBytes = utf8.encode(jsonEncode(body));
  await client.send(request);
  return inner.lastBody;
}

void main() {
  test('sanitizeMessagesForPrompt keeps reasoning only when asked', () {
    const message =
        AIChatMessage(content: 'answer', reasoningContent: 'think');
    final stripped =
        sanitizeMessagesForPrompt([message]).single as AIChatMessage;
    expect(stripped.reasoningContent, isEmpty);
    final kept = sanitizeMessagesForPrompt([message], keepReasoning: true)
        .single as AIChatMessage;
    expect(kept.reasoningContent, 'think');
  });

  test('requests carrying tools echo recorded reasoning_content', () async {
    AiReasoningEcho.instance.clear();
    AiReasoningEcho.instance.remember([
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
    ]);
    final inner = _RecordingClient();
    final body = await _send(inner, {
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
    AiReasoningEcho.instance.clear();
    AiReasoningEcho.instance.remember([
      const AIChatMessage(content: 'answer', reasoningContent: 'think hard'),
    ]);
    final inner = _RecordingClient();
    final body = await _send(inner, {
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
    AiReasoningEcho.instance.clear();
    AiReasoningEcho.instance.remember([
      const AIChatMessage(content: 'answer', reasoningContent: 'think hard'),
    ]);
    final inner = _RecordingClient();
    final body = await _send(inner, {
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
                  name: 't', description: 'd', inputJsonSchema: <String, dynamic>{}),
            ]),
        isNot(a));
    expect(
        AiTokenEstimator.requestPrefixFingerprint(
            messages: [ChatMessage.humanText('other')]),
        isNot(a));
  });
}
