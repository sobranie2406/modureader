import 'dart:convert';

import 'package:modu_reader/models/ai_provider.dart';
import 'package:modu_reader/service/ai/langchain_ai_config.dart';
import 'package:modu_reader/service/ai/ai_model_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  group('AI model catalog requests', () {
    test('uses the temperature required by current Kimi models', () {
      expect(normalizeAiTemperatureForModel('kimi-k2.5', 0.7), 1.0);
      expect(normalizeAiTemperatureForModel('kimi-k2.6', 0.7), 1.0);
      expect(normalizeAiTemperatureForModel('kimi-k3', 0.7), 1.0);
      expect(normalizeAiTemperatureForModel('gpt-4o-mini', 0.7), 0.7);
    });

    test('derives OpenAI-compatible models URL from a chat endpoint', () {
      final request = buildAiModelsRequest(
        url: 'https://openrouter.ai/api/v1/chat/completions',
        apiKey: 'secret',
        protocol: AiProtocol.openai,
      );

      expect(request.uri.toString(), 'https://openrouter.ai/api/v1/models');
      expect(request.headers['Authorization'], 'Bearer secret');
    });

    test('uses Anthropic model endpoint and required headers', () {
      final request = buildAiModelsRequest(
        url: 'https://api.anthropic.com/v1/messages',
        apiKey: 'secret',
        protocol: AiProtocol.claude,
      );

      expect(request.uri.toString(), 'https://api.anthropic.com/v1/models');
      expect(request.headers['x-api-key'], 'secret');
      expect(request.headers['anthropic-version'], '2023-06-01');
      expect(request.headers, isNot(contains('Authorization')));
    });

    test('uses Gemini v1beta model endpoint and Google API key header', () {
      final request = buildAiModelsRequest(
        url: 'https://generativelanguage.googleapis.com',
        apiKey: 'secret',
        protocol: AiProtocol.gemini,
      );

      expect(
        request.uri.toString(),
        'https://generativelanguage.googleapis.com/v1beta/models',
      );
      expect(request.headers['x-goog-api-key'], 'secret');
    });

    test('parses OpenAI and Gemini response shapes', () async {
      final responses = <String>[
        jsonEncode({
          'data': [
            {'id': 'model-b'},
            {'id': 'model-a'},
          ],
        }),
        jsonEncode({
          'models': [
            {'name': 'models/gemini-2.5-flash'},
          ],
        }),
      ];
      final client = MockClient(
        (_) async => http.Response(responses.removeAt(0), 200),
      );

      expect(
        await fetchAiModels(
          url: 'https://api.openai.com/v1/chat/completions',
          apiKey: 'secret',
          protocol: AiProtocol.openai,
          client: client,
        ),
        ['model-a', 'model-b'],
      );
      expect(
        await fetchAiModels(
          url: 'https://generativelanguage.googleapis.com',
          apiKey: 'secret',
          protocol: AiProtocol.gemini,
          client: client,
        ),
        ['gemini-2.5-flash'],
      );
    });

    test('keeps only chat-completions models from AI/ML API', () async {
      final catalog = jsonEncode({
        'object': 'list',
        'data': [
          {'id': 'openai/gpt-4o-mini', 'type': 'openai/chat-completions'},
          {'id': 'openai/gpt-4o-mini', 'type': 'anthropic/messages'},
          {'id': 'flux/schnell', 'type': 'openai/image-generations'},
          {'id': 'google/veo-3', 'type': 'internal/video-generations/submit'},
          {'id': 'deepseek/deepseek-chat', 'type': 'openai/chat-completions'},
        ],
      });
      final requested = <Uri>[];
      final client = MockClient((request) async {
        requested.add(request.url);
        expect(request.headers['Authorization'], 'Bearer secret');
        return http.Response(catalog, 200);
      });

      expect(
        await fetchAiModels(
          url: 'https://api.aimlapi.com/v1/chat/completions',
          apiKey: 'secret',
          client: client,
        ),
        ['deepseek/deepseek-chat', 'openai/gpt-4o-mini'],
      );
      expect(requested.single.toString(), 'https://api.aimlapi.com/v1/models');

      // Look-alike hosts keep the full list.
      for (final url in [
        'https://api.aimlapi.com.example.net/v1/chat/completions',
        'https://proxy.example/api.aimlapi.com/v1/chat/completions',
      ]) {
        expect(
          await fetchAiModels(url: url, apiKey: 'secret', client: client),
          [
            'deepseek/deepseek-chat',
            'flux/schnell',
            'google/veo-3',
            'openai/gpt-4o-mini',
          ],
          reason: url,
        );
      }
    });

    test('skips explicitly unavailable models only on MartLLM', () async {
      final catalog = jsonEncode({
        'data': [
          {'id': 'offline', 'available': false},
          {'id': 'online', 'available': true},
          {'id': 'unknown'},
          'legacy',
        ],
      });
      final client = MockClient((_) async => http.Response(catalog, 200));
      Future<List<String>> models(String host) => fetchAiModels(
            url: 'https://$host/v1/chat/completions',
            apiKey: '',
            client: client,
          );

      expect(await models('api.martllm.com'), ['legacy', 'online', 'unknown']);
      expect(await models('api.martllm.com.example.net'),
          ['legacy', 'offline', 'online', 'unknown']);
    });

    test('lists a LiteLLM proxy\'s chat models from /model/info', () async {
      final info = jsonEncode({
        'data': [
          {
            'model_name': 'claude-sonnet',
            'model_info': {'mode': 'chat'},
          },
          {
            'model_name': 'claude-sonnet',
            'model_info': {'mode': 'chat'},
          },
          {
            'model_name': 'gpt-mini',
            'model_info': {'mode': 'responses'},
          },
          {
            'model_name': 'my-finetune',
            'model_info': {'mode': null},
          },
          {'model_name': 'no-info'},
          {
            'model_name': 'text-embedding',
            'model_info': {'mode': 'embedding'},
          },
          {
            'model_name': 'image-gen',
            'model_info': {'mode': 'image_generation'},
          },
          {
            'model_name': 'whisper',
            'model_info': {'mode': 'audio_transcription'},
          },
          {
            'model_name': 'openai/*',
            'model_info': {'mode': 'chat'},
          },
        ],
      });
      final requested = <http.Request>[];
      final client = MockClient((request) async {
        requested.add(request);
        return http.Response(info, 200);
      });

      expect(
        await fetchAiModels(
          url: 'http://localhost:4000/v1/chat/completions',
          apiKey: 'sk-proxy',
          liteLLM: true,
          client: client,
        ),
        ['claude-sonnet', 'gpt-mini', 'my-finetune', 'no-info'],
      );
      expect(requested.single.url.toString(),
          'http://localhost:4000/v1/model/info');
      expect(requested.single.headers['Authorization'], 'Bearer sk-proxy');
      expect(requested.single.headers.keys.map((key) => key.toLowerCase()),
          unorderedEquals(['authorization', 'accept']));

      final plain = buildAiModelsRequest(
        url: 'http://localhost:4000/v1/chat/completions',
        apiKey: 'sk-proxy',
        protocol: AiProtocol.openai,
      );
      expect(plain.uri.toString(), 'http://localhost:4000/v1/models');
    });

    test('finds LiteLLM /model/info under a path prefix', () {
      final request = buildAiModelsRequest(
        url: 'https://gateway.example.com/litellm/v1/chat/completions',
        apiKey: 'sk-proxy',
        protocol: AiProtocol.openai,
        liteLLM: true,
      );
      expect(request.uri.toString(),
          'https://gateway.example.com/litellm/v1/model/info');
    });

    test('leaves Infer video models out of the list', () async {
      final catalog = jsonEncode({
        'object': 'list',
        'data': [
          {
            'id': 'infer/claude-sonnet-5-6:low-cost',
            'object': 'model',
            'owned_by': 'infer',
            'relay': {'kind': 'exact'},
          },
          {
            'id': 'infer/gpt-6.3-astra:official',
            'object': 'model',
            'owned_by': 'infer',
            'relay': {'kind': 'exact'},
          },
          {
            'id': 'infer/MiniMax-H3:stable',
            'object': 'model',
            'owned_by': 'infer',
            'relay': {'kind': 'video_generation'},
          },
          {'id': 'infer/no-relay:low-cost', 'object': 'model'},
        ],
      });
      final requested = <http.Request>[];
      final client = MockClient((request) async {
        requested.add(request);
        return http.Response(catalog, 200);
      });

      expect(
        await fetchAiModels(
          url: 'https://infer.flow7.org/v1/chat/completions',
          apiKey: 'secret',
          client: client,
        ),
        [
          'infer/claude-sonnet-5-6:low-cost',
          'infer/gpt-6.3-astra:official',
          'infer/no-relay:low-cost',
        ],
      );
      expect(
          requested.single.url.toString(), 'https://infer.flow7.org/v1/models');
      expect(requested.single.headers['Authorization'], 'Bearer secret');
      expect(requested.single.headers.keys.map((key) => key.toLowerCase()),
          unorderedEquals(['authorization', 'accept']));

      // Look-alike hosts keep the full list.
      for (final url in [
        'https://infer.flow7.org.example.net/v1/chat/completions',
        'https://proxy.example/infer.flow7.org/v1/chat/completions',
      ]) {
        expect(
          await fetchAiModels(url: url, apiKey: 'secret', client: client),
          contains('infer/MiniMax-H3:stable'),
          reason: url,
        );
      }
    });

    test('keeps only text models from AI API (aiapi.network)', () async {
      final catalog = jsonEncode({
        'object': 'list',
        'data': [
          {'id': 'text-b', 'object': 'model', 'type': 'text'},
          {'id': 'text-a', 'object': 'model', 'type': 'text'},
          {'id': 'picture', 'object': 'model', 'type': 'image'},
          {'id': 'clip', 'object': 'model', 'type': 'video'},
          {'id': 'voice', 'object': 'model', 'type': 'audio'},
          {'id': 'vectors', 'object': 'model', 'type': 'embeddings'},
          {'id': 'untyped', 'object': 'model'},
        ],
      });
      final requested = <http.Request>[];
      final client = MockClient((request) async {
        requested.add(request);
        return http.Response(catalog, 200);
      });

      expect(
        await fetchAiModels(
          url: 'https://api.aiapi.network/v1/chat/completions',
          apiKey: 'secret',
          client: client,
        ),
        ['text-a', 'text-b', 'untyped'],
      );
      expect(requested.single.url.toString(),
          'https://api.aiapi.network/v1/models');
      expect(requested.single.headers['Authorization'], 'Bearer secret');
      expect(requested.single.headers.keys.map((key) => key.toLowerCase()),
          unorderedEquals(['authorization', 'accept']));

      // Look-alike hosts keep the full list.
      for (final url in [
        'https://api.aiapi.network.example.net/v1/chat/completions',
        'https://proxy.example/api.aiapi.network/v1/chat/completions',
      ]) {
        expect(
          await fetchAiModels(url: url, apiKey: 'secret', client: client),
          contains('picture'),
          reason: url,
        );
      }
    });

    test('keeps only models that write text from TrustedRouter', () async {
      final catalog = jsonEncode({
        'data': [
          {
            'id': 'openai/gpt-6.2-sol',
            'architecture': {'modality': 'image+text->text'},
          },
          {
            'id': 'deepseek/deepseek-v4-flash',
            'architecture': {'modality': 'text->text'},
          },
          {
            'id': 'openai/text-embedding-3-small',
            'architecture': {'modality': 'text->embedding'},
          },
          {
            'id': 'openai/whisper-1',
            'architecture': {'modality': 'audio->transcription'},
          },
          {
            'id': 'vendor/image-caption',
            'architecture': {'modality': 'image->text'},
          },
          {'id': 'vendor/no-modality'},
        ],
      });
      final requested = <http.Request>[];
      final client = MockClient((request) async {
        requested.add(request);
        return http.Response(catalog, 200);
      });

      expect(
        await fetchAiModels(
          url: 'https://api.trustedrouter.com/v1/chat/completions',
          apiKey: 'secret',
          client: client,
        ),
        [
          'deepseek/deepseek-v4-flash',
          'openai/gpt-6.2-sol',
          'vendor/no-modality',
        ],
      );
      expect(requested.single.url.toString(),
          'https://api.trustedrouter.com/v1/models');
      expect(requested.single.headers, isNot(contains('X-Title')));

      final other = buildAiModelsRequest(
        url: 'https://openrouter.ai/api/v1/chat/completions',
        apiKey: 'secret',
        protocol: AiProtocol.openai,
      );
      expect(other.headers, isNot(contains('X-Title')));
    });

    test('rejects invalid provider URLs before making a request', () {
      expect(
        () => buildAiModelsRequest(
          url: 'api.example.com/v1',
          apiKey: 'secret',
          protocol: AiProtocol.openai,
        ),
        throwsFormatException,
      );
    });
  });
}
