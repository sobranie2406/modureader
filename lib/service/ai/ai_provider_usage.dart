import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:http/http.dart' as http;
import 'package:modu_reader/models/ai_provider.dart';
import 'package:modu_reader/service/ai/ai_usage_collector.dart';

/// Raw token details reported by a provider that the bundled LangChain SDK
/// does not map onto [LanguageModelUsage].
class AiProviderUsageDetails {
  const AiProviderUsageDetails({
    this.cachedInputTokens,
    this.cacheWriteTokens = const {},
    this.cacheWriteTokensTotal,
    this.reasoningTokens,
  });

  /// Input tokens read from a prompt cache (cached input / cache hit).
  final int? cachedInputTokens;

  /// Cache-write tokens grouped by retention label (`5m`, `1h`, `30m`,
  /// `12h`, or `default` when the provider does not break them down).
  final Map<String, int> cacheWriteTokens;

  /// Total cache-write tokens when a TTL breakdown was not reported.
  final int? cacheWriteTokensTotal;

  /// Reasoning/thinking tokens when the provider reports them separately.
  final int? reasoningTokens;

  bool get hasBreakdown =>
      cachedInputTokens != null ||
      cacheWriteTokens.isNotEmpty ||
      cacheWriteTokensTotal != null ||
      reasoningTokens != null;

  int get cacheWriteTotal => cacheWriteTokens.isNotEmpty
      ? cacheWriteTokens.values.fold<int>(0, (sum, value) => sum + value)
      : (cacheWriteTokensTotal ?? 0);
}

/// Normalised per-request token counts used by the pricing engine.
///
/// `outputTokens` never includes `reasoningTokens`; providers that include
/// reasoning in their completion total are split apart here so a rule can
/// price thinking separately without double-charging it.
class AiTokenBreakdown {
  const AiTokenBreakdown({
    required this.uncachedInputTokens,
    required this.cacheReadTokens,
    required this.cacheWriteTokens,
    required this.outputTokens,
    required this.reasoningTokens,
    required this.totalTokens,
  });

  final int uncachedInputTokens;
  final int cacheReadTokens;
  final Map<String, int> cacheWriteTokens;
  final int outputTokens;
  final int reasoningTokens;
  final int totalTokens;

  int get cacheWriteTotal =>
      cacheWriteTokens.values.fold<int>(0, (sum, value) => sum + value);

  int get inputTotal => uncachedInputTokens + cacheReadTokens + cacheWriteTotal;

  int get outputTotal => outputTokens + reasoningTokens;

  bool get hasBreakdown =>
      cacheReadTokens > 0 || cacheWriteTotal > 0 || reasoningTokens > 0;

  Map<String, dynamic> toJson() => {
        'uncachedInputTokens': uncachedInputTokens,
        'cacheReadTokens': cacheReadTokens,
        'cacheWriteTokens': cacheWriteTokens,
        'outputTokens': outputTokens,
        'reasoningTokens': reasoningTokens,
        'totalTokens': totalTokens,
      };

  factory AiTokenBreakdown.fromJson(Map<String, dynamic> json) {
    int asInt(Object? value) =>
        value is num ? value.toInt() : int.tryParse('$value') ?? 0;
    final writes = <String, int>{};
    final rawWrites = json['cacheWriteTokens'];
    if (rawWrites is Map) {
      for (final entry in rawWrites.entries) {
        final value = asInt(entry.value);
        if (value > 0) writes[entry.key.toString()] = value;
      }
    }
    return AiTokenBreakdown(
      uncachedInputTokens: asInt(json['uncachedInputTokens']),
      cacheReadTokens: asInt(json['cacheReadTokens']),
      cacheWriteTokens: Map.unmodifiable(writes),
      outputTokens: asInt(json['outputTokens']),
      reasoningTokens: asInt(json['reasoningTokens']),
      totalTokens: asInt(json['totalTokens']),
    );
  }
}

/// Combines SDK token totals with provider-specific details.
///
/// Contract per protocol:
/// - OpenAI-compatible: `prompt_tokens` includes cached and cache-write tokens;
///   `completion_tokens` includes reasoning tokens.
/// - Anthropic: `input_tokens` is uncached input only; total input is
///   `input_tokens + cache_read_input_tokens + cache_creation_input_tokens`;
///   `output_tokens` includes thinking tokens.
/// - Gemini: `promptTokenCount` includes cached content; `candidatesTokenCount`
///   excludes `thoughtsTokenCount`.
AiTokenBreakdown normalizeAiUsage({
  required AiUsageSnapshot usage,
  AiProviderUsageDetails? details,
  required AiProtocol protocol,
}) {
  final rawPrompt = usage.promptTokens;
  final rawCompletion = usage.completionTokens;
  final rawTotal = usage.totalTokens;

  if (details == null || !details.hasBreakdown) {
    return AiTokenBreakdown(
      uncachedInputTokens: rawPrompt,
      cacheReadTokens: 0,
      cacheWriteTokens: const {},
      outputTokens: rawCompletion,
      reasoningTokens: 0,
      totalTokens: rawTotal > 0 ? rawTotal : rawPrompt + rawCompletion,
    );
  }

  final cached = details.cachedInputTokens ?? 0;
  final writes = <String, int>{};
  for (final entry in details.cacheWriteTokens.entries) {
    if (entry.value > 0) writes[entry.key] = entry.value;
  }
  if (writes.isEmpty && (details.cacheWriteTokensTotal ?? 0) > 0) {
    writes['default'] = details.cacheWriteTokensTotal!;
  }
  final writeTotal =
      writes.values.fold<int>(0, (sum, value) => sum + value);

  switch (protocol) {
    case AiProtocol.openai:
      final reasoning = math.max(0, details.reasoningTokens ?? 0);
      final visibleOutput = math.max(0, rawCompletion - reasoning);
      final uncached = math.max(0, rawPrompt - cached - writeTotal);
      return AiTokenBreakdown(
        uncachedInputTokens: uncached,
        cacheReadTokens: cached,
        cacheWriteTokens: Map.unmodifiable(writes),
        outputTokens: visibleOutput,
        reasoningTokens: reasoning,
        totalTokens: rawTotal > 0 ? rawTotal : rawPrompt + rawCompletion,
      );
    case AiProtocol.claude:
      final reasoning = math.max(0, details.reasoningTokens ?? 0);
      final visibleOutput = math.max(0, rawCompletion - reasoning);
      return AiTokenBreakdown(
        uncachedInputTokens: rawPrompt,
        cacheReadTokens: cached,
        cacheWriteTokens: Map.unmodifiable(writes),
        outputTokens: visibleOutput,
        reasoningTokens: reasoning,
        totalTokens: rawPrompt + cached + writeTotal + rawCompletion,
      );
    case AiProtocol.gemini:
      final uncached = math.max(0, rawPrompt - cached);
      final reasoning = math.max(0, details.reasoningTokens ?? 0);
      return AiTokenBreakdown(
        uncachedInputTokens: uncached,
        cacheReadTokens: cached,
        cacheWriteTokens: Map.unmodifiable(writes),
        outputTokens: rawCompletion,
        reasoningTokens: reasoning,
        totalTokens: math.max(rawTotal, rawPrompt + rawCompletion + reasoning),
      );
  }
}

class AiTrackedRequest {
  AiTrackedRequest({required this.sentAt});

  /// Time the request was handed to the HTTP client. Provider billing uses
  /// the time the request reaches the server; this is the closest local
  /// approximation.
  final DateTime sentAt;
  AiProviderUsageDetails? details;
  bool completed = false;
}

/// Collects provider usage details in request order. One entry is added per
/// HTTP generation request, so entries line up with the runner's per-request
/// token snapshots even when an earlier request failed.
class AiUsageTracker {
  final List<AiTrackedRequest> requests = [];

  int beginRequest([DateTime? sentAt]) {
    requests.add(AiTrackedRequest(sentAt: sentAt ?? DateTime.now()));
    return requests.length - 1;
  }

  void completeRequest(int index, AiProviderUsageDetails? details) {
    if (index < 0 || index >= requests.length) return;
    requests[index]
      ..details = details
      ..completed = true;
  }
}

/// Parses usage details out of raw OpenAI/Anthropic/Gemini responses.
///
/// It accepts SSE (`data:` lines) as well as plain JSON bodies and JSON arrays,
/// because compatible proxies do not all stream the same way.
class AiUsageResponseParser {
  AiUsageResponseParser(this.protocol);

  final AiProtocol protocol;
  final List<int> _pendingBytes = [];
  final List<String> _plainLines = [];

  int? _cachedInput;
  final Map<String, int> _cacheWrites = {};
  int? _cacheWriteTotal;
  int? _reasoning;

  static int? _asInt(Object? value) {
    if (value is num && value.isFinite) return value.toInt();
    if (value is String) return int.tryParse(value.trim());
    return null;
  }

  void addBytes(List<int> bytes) {
    final previousLength = _pendingBytes.length;
    _pendingBytes.addAll(bytes);
    var lineStart = 0;
    for (var i = previousLength; i < _pendingBytes.length; i++) {
      if (_pendingBytes[i] != 0x0A) continue;
      final line = utf8
          .decode(_pendingBytes.sublist(lineStart, i), allowMalformed: true)
          .trimRight();
      _handleLine(line);
      lineStart = i + 1;
    }
    if (lineStart > 0) _pendingBytes.removeRange(0, lineStart);
  }

  void _handleLine(String line) {
    final trimmed = line.trim();
    if (trimmed.isEmpty) return;
    if (trimmed.startsWith('data:')) {
      final payload = trimmed.substring(5).trim();
      if (payload.isEmpty || payload == '[DONE]') return;
      _consumePayload(payload);
      return;
    }
    if (trimmed.startsWith('event:') ||
        trimmed.startsWith('id:') ||
        trimmed.startsWith('retry:') ||
        trimmed.startsWith(':')) {
      return;
    }
    _plainLines.add(trimmed);
  }

  void _consumePayload(String payload) {
    Object? decoded;
    try {
      decoded = jsonDecode(payload);
    } catch (_) {
      return;
    }
    if (decoded is Map) {
      _consumeJson(Map<String, dynamic>.from(decoded));
    } else if (decoded is List) {
      for (final item in decoded) {
        if (item is Map) _consumeJson(Map<String, dynamic>.from(item));
      }
    }
  }

  void _consumeJson(Map<String, dynamic> json) {
    switch (protocol) {
      case AiProtocol.openai:
        _consumeOpenAi(json);
      case AiProtocol.claude:
        _consumeAnthropic(json);
      case AiProtocol.gemini:
        _consumeGemini(json);
    }
  }

  void _consumeOpenAi(Map<String, dynamic> json) {
    // The Responses API reports usage inside the completed event payload.
    final rawUsage = json['usage'] ?? _mapOf(json['response'])?['usage'];
    if (rawUsage is! Map) return;
    final usage = Map<String, dynamic>.from(rawUsage);
    final promptDetails = _mapOf(usage['prompt_tokens_details'] ??
        usage['input_tokens_details']);
    final completionDetails = _mapOf(usage['completion_tokens_details'] ??
        usage['output_tokens_details']);

    final cached = _asInt(promptDetails?['cached_tokens']) ??
        _asInt(usage['prompt_cache_hit_tokens']) ??
        _asInt(usage['cached_tokens']);
    if (cached != null) _cachedInput = cached;

    final writeDetails = _mapOf(promptDetails?['cache_write_tokens_details'] ??
        usage['cache_write_tokens_details']);
    final cacheWrite = _asInt(promptDetails?['cache_write_tokens']) ??
        _asInt(usage['cache_write_tokens']);
    if (writeDetails != null) {
      final ttl30m = _asInt(writeDetails['ttl_30m_tokens']);
      final ttl12h = _asInt(writeDetails['ttl_12h_tokens']);
      if (ttl30m != null || ttl12h != null) {
        _cacheWrites.clear();
        if ((ttl30m ?? 0) > 0) _cacheWrites['30m'] = ttl30m!;
        if ((ttl12h ?? 0) > 0) _cacheWrites['12h'] = ttl12h!;
        _cacheWriteTotal = (ttl30m ?? 0) + (ttl12h ?? 0);
      }
    }
    if (_cacheWrites.isEmpty && cacheWrite != null) {
      _cacheWriteTotal = cacheWrite;
      if (cacheWrite > 0) _cacheWrites['default'] = cacheWrite;
    }

    final reasoning = _asInt(completionDetails?['reasoning_tokens']) ??
        _asInt(usage['reasoning_tokens']);
    if (reasoning != null) _reasoning = reasoning;
  }

  void _consumeAnthropic(Map<String, dynamic> json) {
    Map<String, dynamic>? usage;
    if (json['type'] == 'message_start') {
      usage = _mapOf(_mapOf(json['message'])?['usage']);
    } else if (json['usage'] is Map) {
      usage = _mapOf(json['usage']);
    }
    if (usage == null) return;

    final cacheRead = _asInt(usage['cache_read_input_tokens']);
    if (cacheRead != null) _cachedInput = cacheRead;

    final cacheCreation = _asInt(usage['cache_creation_input_tokens']);
    if (cacheCreation != null) _cacheWriteTotal = cacheCreation;

    final breakdown = _mapOf(usage['cache_creation']);
    if (breakdown != null) {
      final five = _asInt(breakdown['ephemeral_5m_input_tokens']);
      final one = _asInt(breakdown['ephemeral_1h_input_tokens']);
      if (five != null || one != null) {
        _cacheWrites.clear();
        if ((five ?? 0) > 0) _cacheWrites['5m'] = five!;
        if ((one ?? 0) > 0) _cacheWrites['1h'] = one!;
        _cacheWriteTotal = (five ?? 0) + (one ?? 0);
      }
    }
  }

  void _consumeGemini(Map<String, dynamic> json) {
    final meta = _mapOf(json['usageMetadata']);
    if (meta == null) return;
    final cached = _asInt(meta['cachedContentTokenCount']);
    if (cached != null) _cachedInput = cached;
    final thoughts = _asInt(meta['thoughtsTokenCount']);
    if (thoughts != null) _reasoning = thoughts;
  }

  static Map<String, dynamic>? _mapOf(Object? value) {
    if (value is! Map) return null;
    return Map<String, dynamic>.from(value);
  }

  /// Flushes buffered data and returns the details, or null when the provider
  /// did not report any breakdown field.
  AiProviderUsageDetails? finish() {
    if (_pendingBytes.isNotEmpty) {
      final line = utf8
          .decode(_pendingBytes, allowMalformed: true)
          .trim();
      _pendingBytes.clear();
      _handleLine(line);
    }
    if (_plainLines.isNotEmpty) {
      _consumePayload(_plainLines.join('\n'));
      _plainLines.clear();
    }
    if (_cachedInput == null &&
        _cacheWrites.isEmpty &&
        _cacheWriteTotal == null &&
        _reasoning == null) {
      return null;
    }
    return AiProviderUsageDetails(
      cachedInputTokens: _cachedInput,
      cacheWriteTokens: Map.unmodifiable(_cacheWrites),
      cacheWriteTokensTotal: _cacheWriteTotal,
      reasoningTokens: _reasoning,
    );
  }
}

/// HTTP client wrapper that forwards responses untouched while parsing their
/// usage details into [AiUsageTracker].
class UsageCaptureClient extends http.BaseClient {
  UsageCaptureClient({
    required this.inner,
    required this.protocol,
    required this.tracker,
  });

  final http.Client inner;
  final AiProtocol protocol;
  final AiUsageTracker tracker;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final index = tracker.beginRequest(DateTime.now());
    final response = await inner.send(request);
    final parser = AiUsageResponseParser(protocol);
    var completed = false;
    void complete() {
      if (completed) return;
      completed = true;
      tracker.completeRequest(index, parser.finish());
    }

    final stream = _captureStream(response.stream, parser, complete);
    return http.StreamedResponse(
      stream,
      response.statusCode,
      contentLength: response.contentLength,
      request: response.request,
      headers: response.headers,
      isRedirect: response.isRedirect,
      persistentConnection: response.persistentConnection,
      reasonPhrase: response.reasonPhrase,
    );
  }

  static Stream<List<int>> _captureStream(
    Stream<List<int>> source,
    AiUsageResponseParser parser,
    void Function() complete,
  ) async* {
    try {
      await for (final chunk in source) {
        parser.addBytes(chunk);
        yield chunk;
      }
    } finally {
      complete();
    }
  }

  @override
  void close() => inner.close();
}
