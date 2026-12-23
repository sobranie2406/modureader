import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:modu_reader/models/ai_provider.dart';
import 'package:modu_reader/service/ai/ai_provider_usage.dart';
import 'package:modu_reader/service/ai/ai_usage_collector.dart';

AiUsageResponseParser _parser(AiProtocol protocol, List<String> parts) {
  final parser = AiUsageResponseParser(protocol);
  for (final part in parts) {
    parser.addBytes(utf8.encode(part));
  }
  return parser;
}

void main() {
  group('AiUsageResponseParser', () {
    test('malformed counts do not interrupt the response stream', () {
      final parser = _parser(AiProtocol.openai, [
        'data: {"usage":{"cached_tokens":1e999}}\n',
        'data: {"usage":{"cached_tokens":3}}\n',
      ]);
      expect(parser.finish()?.cachedInputTokens, 3);
    });

    test('parses OpenAI SSE usage split across chunks', () {
      final sse = 'data: ${jsonEncode({
            'id': 'x',
            'object': 'chat.completion.chunk',
            'choices': [
              {
                'index': 0,
                'delta': {'content': 'hi'},
                'finish_reason': null,
              }
            ],
          })}\n\n'
          'data: ${jsonEncode({
            'id': 'x',
            'object': 'chat.completion.chunk',
            'choices': [],
            'usage': {
              'prompt_tokens': 1000,
              'completion_tokens': 500,
              'total_tokens': 1500,
              'prompt_tokens_details': {
                'cached_tokens': 400,
                'cache_write_tokens': 100,
                'cache_write_tokens_details': {
                  'ttl_30m_tokens': 60,
                  'ttl_12h_tokens': 40,
                },
              },
              'completion_tokens_details': {'reasoning_tokens': 300},
            },
          })}\n\ndata: [DONE]\n\n';
      // Split inside the usage line to exercise buffering.
      final middle = sse.length ~/ 2;
      final parser = _parser(
        AiProtocol.openai,
        [sse.substring(0, middle), sse.substring(middle)],
      );
      final details = parser.finish()!;
      expect(details.cachedInputTokens, 400);
      expect(details.cacheWriteTokens, {'30m': 60, '12h': 40});
      expect(details.cacheWriteTokensTotal, 100);
      expect(details.reasoningTokens, 300);
    });

    test('parses DeepSeek cache hit and miss fields', () {
      final sse = 'data: ${jsonEncode({
            'choices': [
              {'index': 0, 'delta': {}, 'finish_reason': 'stop'}
            ],
            'usage': {
              'prompt_tokens': 1000,
              'completion_tokens': 500,
              'total_tokens': 1500,
              'prompt_cache_hit_tokens': 600,
              'prompt_cache_miss_tokens': 400,
              'prompt_tokens_details': {'cached_tokens': 600},
              'completion_tokens_details': {'reasoning_tokens': 200},
            },
          })}\n\ndata: [DONE]\n\n';
      final details = _parser(AiProtocol.openai, [sse]).finish()!;
      expect(details.cachedInputTokens, 600);
      expect(details.reasoningTokens, 200);
      expect(details.cacheWriteTokens, isEmpty);

      final normalized = normalizeAiUsage(
        usage: const AiUsageSnapshot(
          promptTokens: 1000,
          completionTokens: 500,
          totalTokens: 1500,
          promptEstimated: false,
          completionEstimated: false,
          requestCount: 1,
        ),
        details: details,
        protocol: AiProtocol.openai,
      );
      expect(normalized.uncachedInputTokens, 400);
      expect(normalized.cacheReadTokens, 600);
      expect(normalized.outputTokens, 300);
      expect(normalized.reasoningTokens, 200);
    });

    test('parses Anthropic message_start and message_delta events', () {
      final sse = 'event: message_start\n'
          'data: ${jsonEncode({
            'type': 'message_start',
            'message': {
              'id': 'msg',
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
          })}\n\n'
          'event: content_block_delta\n'
          'data: ${jsonEncode({
            'type': 'content_block_delta',
            'index': 0,
            'delta': {'type': 'text_delta', 'text': 'hi'},
          })}\n\n'
          'event: message_delta\n'
          'data: ${jsonEncode({
            'type': 'message_delta',
            'delta': {'stop_reason': 'end_turn'},
            'usage': {'output_tokens': 200},
          })}\n\n';
      final details = _parser(AiProtocol.claude, [sse]).finish()!;
      expect(details.cachedInputTokens, 300);
      expect(details.cacheWriteTokens, {'5m': 100, '1h': 50});
      expect(details.cacheWriteTokensTotal, 150);
      expect(details.reasoningTokens, isNull);
    });

    test('keeps the latest cumulative Gemini usageMetadata', () {
      final sse = 'data: ${jsonEncode({
            'candidates': [],
            'usageMetadata': {
              'promptTokenCount': 1000,
              'cachedContentTokenCount': 400,
              'candidatesTokenCount': 100,
              'thoughtsTokenCount': 50,
              'totalTokenCount': 1150,
            },
          })}\n\n'
          'data: ${jsonEncode({
            'candidates': [],
            'usageMetadata': {
              'promptTokenCount': 1000,
              'candidatesTokenCount': 500,
              'thoughtsTokenCount': 300,
              'totalTokenCount': 1800,
            },
          })}\n\n';
      final details = _parser(AiProtocol.gemini, [sse]).finish()!;
      expect(details.cachedInputTokens, 400);
      expect(details.reasoningTokens, 300);
    });

    test('parses plain JSON bodies and JSON arrays', () {
      final body = jsonEncode({
        'id': 'x',
        'choices': [
          {
            'index': 0,
            'message': {'content': 'hi'},
            'finish_reason': 'stop'
          }
        ],
        'usage': {
          'prompt_tokens': 1000,
          'completion_tokens': 500,
          'total_tokens': 1500,
          'prompt_tokens_details': {'cached_tokens': 400},
          'completion_tokens_details': {'reasoning_tokens': 200},
        },
      });
      final details = _parser(AiProtocol.openai, [body]).finish()!;
      expect(details.cachedInputTokens, 400);
      expect(details.reasoningTokens, 200);

      final array = jsonEncode([
        {
          'usageMetadata': {
            'promptTokenCount': 10,
            'cachedContentTokenCount': 4,
            'candidatesTokenCount': 5,
            'thoughtsTokenCount': 2,
            'totalTokenCount': 17,
          },
        }
      ]);
      final gemini = _parser(AiProtocol.gemini, [array]).finish()!;
      expect(gemini.cachedInputTokens, 4);
      expect(gemini.reasoningTokens, 2);
    });

    test('returns null when no breakdown fields are present', () {
      final parser = _parser(AiProtocol.openai, [
        'data: {"choices":[{"index":0,"delta":{"content":"hi"}}]}\n\ndata: [DONE]\n\n',
      ]);
      expect(parser.finish(), isNull);
    });
  });

  group('normalizeAiUsage', () {
    const usage = AiUsageSnapshot(
      promptTokens: 1000,
      completionTokens: 500,
      totalTokens: 1500,
      promptEstimated: false,
      completionEstimated: false,
      requestCount: 1,
    );

    test('falls back to plain prompt and completion totals without details',
        () {
      final normalized = normalizeAiUsage(
        usage: usage,
        details: null,
        protocol: AiProtocol.openai,
      );
      expect(normalized.uncachedInputTokens, 1000);
      expect(normalized.cacheReadTokens, 0);
      expect(normalized.cacheWriteTokens, isEmpty);
      expect(normalized.outputTokens, 500);
      expect(normalized.reasoningTokens, 0);
      expect(normalized.totalTokens, 1500);
    });

    test('uses the generic cache-write total when no TTL breakdown exists', () {
      final normalized = normalizeAiUsage(
        usage: usage,
        details: const AiProviderUsageDetails(
          cachedInputTokens: 100,
          cacheWriteTokensTotal: 50,
        ),
        protocol: AiProtocol.openai,
      );
      expect(normalized.cacheWriteTokens, {'default': 50});
      expect(normalized.uncachedInputTokens, 850);
    });
  });

  group('UsageCaptureClient', () {
    test('forwards the response untouched and records details per request',
        () async {
      const body = 'data: {"choices":[],"usage":{"prompt_tokens":10,'
          '"completion_tokens":5,"total_tokens":15,'
          '"prompt_tokens_details":{"cached_tokens":4},'
          '"completion_tokens_details":{"reasoning_tokens":2}}}\n\ndata: [DONE]\n\n';
      final tracker = AiUsageTracker();
      final client = UsageCaptureClient(
        inner: MockClient.streaming((_, __) async => http.StreamedResponse(
              Stream.value(utf8.encode(body)),
              200,
              headers: {'content-type': 'text/event-stream'},
            )),
        protocol: AiProtocol.openai,
        tracker: tracker,
      );
      final response = await client.send(http.Request(
          'POST', Uri.parse('https://example.test/v1/chat/completions')));
      final received = await response.stream.bytesToString();
      expect(received, body);
      expect(tracker.requests, hasLength(1));
      expect(tracker.requests.single.completed, isTrue);
      final details = tracker.requests.single.details!;
      expect(details.cachedInputTokens, 4);
      expect(details.reasoningTokens, 2);
      client.close();
    });

    test('keeps an incomplete placeholder when sending fails', () async {
      final tracker = AiUsageTracker();
      final client = UsageCaptureClient(
        inner: MockClient((_) async => throw Exception('network down')),
        protocol: AiProtocol.openai,
        tracker: tracker,
      );
      await expectLater(
        client.send(http.Request('POST', Uri.parse('https://example.test/v1'))),
        throwsA(isA<Exception>()),
      );
      expect(tracker.requests, hasLength(1));
      expect(tracker.requests.single.completed, isFalse);
      expect(tracker.requests.single.details, isNull);
      client.close();
    });
  });
}
