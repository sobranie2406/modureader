import 'dart:convert';

import 'package:modu_reader/models/ai_provider.dart';
import 'package:http/http.dart' as http;

/// Fetches the list of available model IDs from an OpenAI-compatible /models endpoint.
/// A LiteLLM proxy ([liteLLM]) is asked for /model/info instead, which says
/// what each of its models is.
///
/// Returns a sorted list of model ID strings on success, or throws an exception
/// with a descriptive message on failure.
Future<List<String>> fetchAiModels({
  required String url,
  required String apiKey,
  AiProtocol protocol = AiProtocol.openai,
  bool liteLLM = false,
  Duration timeout = const Duration(seconds: 10),
  http.Client? client,
}) async {
  final request = buildAiModelsRequest(
    url: url,
    apiKey: apiKey,
    protocol: protocol,
    liteLLM: liteLLM,
  );
  final ownedClient = client == null ? http.Client() : null;
  final activeClient = client ?? ownedClient!;
  late http.Response response;
  try {
    response = await activeClient
        .get(
          request.uri,
          headers: request.headers,
        )
        .timeout(timeout);
  } finally {
    ownedClient?.close();
  }

  if (response.statusCode != 200) {
    throw Exception('HTTP ${response.statusCode}: ${response.body}');
  }

  final data = jsonDecode(response.body);
  if (data is! Map) {
    throw const FormatException('模型列表响应格式无效');
  }
  if (liteLLM && protocol == AiProtocol.openai) return _liteLLMChatModels(data);
  final rawModels = data['data'] ?? data['models'];
  final models = rawModels is List ? rawModels : const <dynamic>[];

  if (models.isEmpty) {
    return [];
  }

  final ids = models
      .where((model) => _isChatModel(request.uri, model))
      .map(_readModelId)
      .whereType<String>()
      .where((id) => id.isNotEmpty)
      .toSet()
      .toList();
  ids.sort();
  return ids;
}

class AiModelsRequest {
  const AiModelsRequest({required this.uri, required this.headers});

  final Uri uri;
  final Map<String, String> headers;
}

/// Builds the provider-specific model catalog request without performing I/O.
/// Keeping this separate makes the settings behavior testable without API keys.
AiModelsRequest buildAiModelsRequest({
  required String url,
  required String apiKey,
  required AiProtocol protocol,
  bool liteLLM = false,
}) {
  final endpoint = Uri.tryParse(url.trim());
  if (endpoint == null ||
      !endpoint.hasScheme ||
      endpoint.host.isEmpty ||
      (endpoint.scheme != 'http' && endpoint.scheme != 'https')) {
    throw const FormatException('AI 服务地址无效');
  }

  return switch (protocol) {
    AiProtocol.openai => AiModelsRequest(
        uri: liteLLM
            ? _liteLLMModelInfoUri(_modelsUri(endpoint, defaultVersion: 'v1'))
            : _modelsUri(endpoint, defaultVersion: 'v1'),
        headers: {
          'Authorization': 'Bearer $apiKey',
          'Accept': 'application/json',
        },
      ),
    AiProtocol.claude => AiModelsRequest(
        uri: _modelsUri(endpoint, defaultVersion: 'v1'),
        headers: {
          'x-api-key': apiKey,
          'anthropic-version': '2023-06-01',
          'Accept': 'application/json',
        },
      ),
    AiProtocol.gemini => AiModelsRequest(
        uri: _geminiModelsUri(endpoint),
        headers: {
          'x-goog-api-key': apiKey,
          'Accept': 'application/json',
        },
      ),
  };
}

Uri _modelsUri(Uri endpoint, {required String defaultVersion}) {
  final segments =
      endpoint.pathSegments.where((part) => part.isNotEmpty).toList();
  final endpointMarkers = {
    'chat',
    'completions',
    'responses',
    'messages',
    'models'
  };
  while (segments.isNotEmpty &&
      endpointMarkers.contains(segments.last.toLowerCase())) {
    segments.removeLast();
  }
  if (segments.isEmpty) segments.add(defaultVersion);
  segments.add('models');
  return endpoint.replace(pathSegments: segments, query: null, fragment: null);
}

/// LiteLLM serves /model/info next to /models (`/v1/model/info`).
Uri _liteLLMModelInfoUri(Uri modelsUri) {
  final segments = [...modelsUri.pathSegments]..removeLast();
  return modelsUri.replace(pathSegments: [...segments, 'model', 'info']);
}

/// LiteLLM modes that answer a chat request. A model LiteLLM has no metadata
/// for (such as a private fine-tune) reports no mode and is kept.
const _liteLLMChatModes = {'chat', 'responses'};

/// A LiteLLM proxy's /model/info lists each deployment with its mode, so
/// embedding, image, speech and rerank routes are left out of the chat model
/// list. Wildcard routes such as `openai/*` are not a model to pick, and a name
/// with several deployments behind it is listed once.
List<String> _liteLLMChatModels(Map data) {
  final entries = data['data'];
  if (entries is! List) {
    throw const FormatException(
        'LiteLLM /model/info response has no data list');
  }
  final ids = <String>{};
  for (final entry in entries) {
    if (entry is! Map) continue;
    final name = entry['model_name'];
    if (name is! String || name.isEmpty || name.contains('*')) continue;
    final info = entry['model_info'];
    final mode = info is Map ? info['mode'] : null;
    if (mode is String && !_liteLLMChatModes.contains(mode)) continue;
    ids.add(name);
  }
  return ids.toList()..sort();
}

Uri _geminiModelsUri(Uri endpoint) {
  final segments =
      endpoint.pathSegments.where((part) => part.isNotEmpty).toList();
  final versionIndex = segments.indexWhere(
    (part) => RegExp(r'^v\d+(?:beta\d*)?$').hasMatch(part.toLowerCase()),
  );
  final version = versionIndex >= 0 ? segments[versionIndex] : 'v1beta';
  return endpoint.replace(
    pathSegments: [version, 'models'],
    query: null,
    fragment: null,
  );
}

/// AI/ML API lists image, video, speech and embedding models on the same
/// /models endpoint; only `openai/chat-completions` entries work with chat.
/// TrustedRouter does the same and gives each model a modality such as
/// `text+image->text`; keep models that accept and return text.
/// MartLLM includes unavailable models in its catalog.
/// Infer lists its video models on the same endpoint and marks each one with a
/// `relay.kind` ending in `_generation`; keep the rest.
/// AI API (aiapi.network) also lists image, video, audio and embedding models
/// and gives each entry a `type`; keep `text` and entries without one.
/// Other services keep their full list.
bool _isChatModel(Uri modelsUri, dynamic model) {
  final host = modelsUri.host.toLowerCase();
  if (host == 'infer.flow7.org') {
    final relay = model is Map ? model['relay'] : null;
    final kind = relay is Map ? relay['kind'] : null;
    return kind is! String || !kind.endsWith('_generation');
  }
  if (host == 'api.aiapi.network') {
    final type = model is Map ? model['type'] : null;
    return type is! String || type == 'text';
  }
  if (host == 'api.martllm.com' && model is Map) {
    return model['available'] != false;
  }
  if (host == 'api.trustedrouter.com') {
    final architecture = model is Map ? model['architecture'] : null;
    final modality = architecture is Map ? architecture['modality'] : null;
    if (modality is! String) return true;
    final sides = modality.toLowerCase().split('->');
    return sides.length == 2 &&
        sides.every(
            (side) => side.split('+').any((part) => part.trim() == 'text'));
  }
  if (host != 'api.aimlapi.com') return true;
  if (model is! Map || model['type'] == null) return true;
  return model['type'] == 'openai/chat-completions';
}

String? _readModelId(dynamic model) {
  if (model is String) return model;
  if (model is! Map) return null;
  final raw = model['id'] ?? model['name'];
  if (raw == null) return null;
  final id = raw.toString();
  return id.startsWith('models/') ? id.substring('models/'.length) : id;
}
