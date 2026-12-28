import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:langchain_core/chat_models.dart';
import 'package:modu_reader/models/ai_provider.dart';

/// Whether the model follows DeepSeek's reasoning echo contract: requests
/// carrying `tools` must send back previous `reasoning_content`.
bool usesDeepSeekReasoningEcho(String model) =>
    model.trim().toLowerCase().contains('deepseek');

/// Remembers the reasoning text of assistant messages for the in-flight
/// request.
///
/// DeepSeek requires requests that carry `tools` to send back the complete
/// `reasoning_content` of previous assistant turns, including turns without
/// tool calls. The bundled LangChain OpenAI mapper only serializes content
/// and tool calls, so [ReasoningEchoClient] re-attaches the recorded text.
class AiReasoningEcho {
  AiReasoningEcho._();

  static final AiReasoningEcho instance = AiReasoningEcho._();

  final Map<String, String> _byMessage = {};

  /// Records every assistant reasoning text in [messages].
  void remember(List<ChatMessage> messages) {
    if (_byMessage.length > 512) _byMessage.clear();
    for (final message in messages) {
      if (message is AIChatMessage && message.reasoningContent.isNotEmpty) {
        _byMessage[_key(
                message.content, message.toolCalls.map((call) => call.id))] =
            message.reasoningContent;
      }
    }
  }

  /// Reasoning recorded for an assistant message with [content] and tool call
  /// [toolCallIds], if any.
  String? reasoningFor(String content, Iterable<String> toolCallIds) =>
      _byMessage[_key(content, toolCallIds)];

  static String _key(String content, Iterable<String> toolCallIds) =>
      '$content|${toolCallIds.join(',')}';

  void clear() => _byMessage.clear();
}

/// Re-attaches recorded reasoning to OpenAI-compatible chat completion
/// requests that carry `tools`.
///
/// Requests without tools are forwarded unchanged: DeepSeek does not splice
/// previous reasoning content into that context.
class ReasoningEchoClient extends http.BaseClient {
  ReasoningEchoClient({required this.inner, required this.protocol});

  final http.Client inner;
  final AiProtocol protocol;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (protocol != AiProtocol.openai ||
        request.method != 'POST' ||
        !request.url.path.endsWith('/chat/completions')) {
      return inner.send(request);
    }
    final raw = await request.finalize().toBytes();
    Map<String, dynamic>? body;
    try {
      final decoded = jsonDecode(utf8.decode(raw));
      if (decoded is Map<String, dynamic>) body = decoded;
    } catch (_) {
      body = null;
    }
    if (body == null) {
      return inner.send(_copyRequest(request, raw));
    }
    final model = body['model'];
    if (model is! String || !usesDeepSeekReasoningEcho(model)) {
      return inner.send(_copyRequest(request, raw));
    }
    final tools = body['tools'];
    final messages = body['messages'];
    if (tools is! List || tools.isEmpty || messages is! List) {
      return inner.send(_copyRequest(request, raw));
    }
    for (final entry in messages) {
      if (entry is! Map) continue;
      final message = Map<String, dynamic>.from(entry);
      if (message['role'] != 'assistant') continue;
      final content = message['content'];
      final reasoning = AiReasoningEcho.instance.reasoningFor(
        content is String ? content : '',
        _toolCallIds(message['tool_calls']),
      );
      if (reasoning == null || reasoning.isEmpty) continue;
      message['reasoning_content'] = reasoning;
      entry
        ..clear()
        ..addAll(message);
    }
    return inner.send(_copyRequest(request, utf8.encode(jsonEncode(body))));
  }

  Iterable<String> _toolCallIds(Object? toolCalls) {
    if (toolCalls is! List) return const [];
    return toolCalls
        .whereType<Map>()
        .map((call) => call['id']?.toString() ?? '');
  }

  http.Request _copyRequest(http.BaseRequest request, List<int> bodyBytes) {
    final replacement = http.Request(request.method, request.url)
      ..followRedirects = request.followRedirects
      ..maxRedirects = request.maxRedirects
      ..persistentConnection = request.persistentConnection
      ..headers.addAll(request.headers);
    replacement.headers.remove('content-length');
    replacement.bodyBytes = bodyBytes;
    return replacement;
  }

  @override
  void close() => inner.close();
}
