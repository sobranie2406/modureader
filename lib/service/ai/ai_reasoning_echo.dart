import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:http/http.dart' as http;
import 'package:langchain_core/chat_models.dart';

bool usesDeepSeekReasoningEcho(String model) =>
    model.trim().toLowerCase().split('/').last.startsWith('deepseek-');

/// LangChain drops reasoning_content during Chat Completions serialization.
/// Scope the original turns to this subscription, including its async HTTP work.
class ReasoningEchoClient extends http.BaseClient {
  ReasoningEchoClient(this.inner);
  final http.Client inner;
  static final _turns = Object();

  static T withMessages<T>(List<ChatMessage> messages, T Function() send) {
    final turns = messages.whereType<AIChatMessage>().toList(growable: false);
    if (!turns.any((turn) => turn.reasoningContent.isNotEmpty)) return send();
    return runZoned(send, zoneValues: {_turns: turns});
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final turns = Zone.current[_turns] as List<AIChatMessage>?;
    if (turns == null ||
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
    // Repeated answers and empty tool-call messages must keep their own turn.
    final assistants = messages
        .whereType<Map>()
        .where((m) => m['role'] == 'assistant')
        .toList();
    if (assistants.length != turns.length) {
      return inner.send(_copyRequest(request, raw));
    }
    for (var i = 0; i < turns.length; i++) {
      final turn = turns[i];
      final entry = assistants[i];
      if ((entry['content'] ?? '') != turn.content ||
          !listEquals(_toolCallIds(entry['tool_calls']).toList(),
              turn.toolCalls.map((call) => call.id).toList())) {
        return inner.send(_copyRequest(request, raw));
      }
      if (turn.reasoningContent.isNotEmpty) {
        entry['reasoning_content'] = turn.reasoningContent;
      }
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
