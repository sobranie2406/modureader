import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:langchain_openai/langchain_openai.dart';

class ModuOpenAiResponses extends ChatOpenAIResponses {
  ModuOpenAiResponses({
    required super.apiKey,
    required super.baseUrl,
    required super.headers,
    required OpenAiResponsesClient transport,
    required super.defaultOptions,
  })  : _transport = transport,
        super(client: transport);

  final OpenAiResponsesClient _transport;

  @override
  void close() {
    // The SDK leaves caller-supplied clients open.
    super.close();
    _transport.close();
  }
}

/// One client per agent run. LangChain serializes tool results, but loses the
/// reasoning items required between a Responses function call and its result.
class OpenAiResponsesClient extends http.BaseClient {
  OpenAiResponsesClient(this._inner);

  final http.Client _inner;
  List<dynamic> _prefix = const [];
  Set<String> _pending = const {};

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (request is! http.Request ||
        request.method != 'POST' ||
        !request.url.path.endsWith('/responses')) {
      return _inner.send(request);
    }
    final body =
        jsonDecode(utf8.decode(request.bodyBytes)) as Map<String, dynamic>;
    // The reader's tools have optional arguments (e.g. book_id, from and to).
    for (final tool in body['tools'] as List? ?? const []) {
      if (tool['type'] == 'function') tool['strict'] = false;
    }
    final input = body['input'] as List;
    if (_pending.isNotEmpty) {
      final results = input.reversed
          .takeWhile((item) => item['type'] == 'function_call_output')
          .toList();
      if (results.length != _pending.length ||
          !results
              .map((item) => item['call_id'])
              .toSet()
              .containsAll(_pending)) {
        throw StateError(
            'Responses tool results do not match the pending calls');
      }
      body['input'] = [..._prefix, ...results.reversed];
    }
    request.bodyBytes = utf8.encode(jsonEncode(body));
    final response = await _inner.send(request);
    if (response.statusCode != 200 || body['stream'] != true) return response;
    return http.StreamedResponse(
      _events(response.stream, body['input'] as List),
      response.statusCode,
      headers: response.headers,
      request: response.request,
      reasonPhrase: response.reasonPhrase,
    );
  }

  Stream<List<int>> _events(http.ByteStream stream, List input) async* {
    var sentText = false;
    await for (final line
        in stream.transform(utf8.decoder).transform(const LineSplitter())) {
      if (!line.startsWith('data:')) continue;
      final data = line.substring(5).trim();
      if (data.isEmpty || data == '[DONE]') continue;
      final event = jsonDecode(data) as Map<String, dynamic>;
      switch (event['type']) {
        case 'response.output_text.delta':
          sentText = true;
        case 'response.refusal.delta':
          event['type'] = 'response.output_text.delta';
          sentText = true;
        case 'response.completed':
          final response = event['response'] as Map<String, dynamic>;
          final output = response['output'] as List;
          final calls =
              output.where((item) => item['type'] == 'function_call').toList();
          _pending = {for (final call in calls) call['call_id'] as String};
          _prefix = calls.isEmpty ? const [] : [...input, ...output];
          // The pinned SDK emits both deltas and the full completed output.
          // Stream text immediately, but dispatch only completed function calls.
          if (sentText) response['output'] = calls;
          yield utf8.encode('data: ${jsonEncode(event)}\n\n');
          return;
        case 'error':
        case 'response.failed':
        case 'response.incomplete':
          final detail = event['message'] ??
              event['response']?['error']?['message'] ??
              event['response']?['incomplete_details']?['reason'] ??
              'Generation failed';
          throw StateError("OpenAI ${event['type']}: $detail");
        default:
          continue;
      }
      yield utf8.encode('data: ${jsonEncode(event)}\n\n');
    }
    throw const FormatException(
        'OpenAI response stream ended before completion');
  }

  @override
  void close() {
    _prefix = const [];
    _pending = const {};
    _inner.close();
  }
}
