import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:modu_reader/utils/get_path/get_base_path.dart';
import 'package:path/path.dart' as p;

typedef AiEstimateFileProvider = Future<File> Function();

/// One finished call with the provider-reported usage and the heuristic
/// baselines the live estimate would have used.
class AiCalibrationSample {
  const AiCalibrationSample({
    required this.providerId,
    required this.protocol,
    required this.model,
    required this.promptTokens,
    required this.completionTokens,
    required this.reasoningTokens,
    required this.cacheReadTokens,
    required this.baseInputTokens,
    required this.baseReplyTokens,
    required this.baseReasoningTokens,
    required this.previousPromptTokens,
    required this.timestamp,
    required this.promptEstimated,
    required this.completionEstimated,
    this.inputFromTokenizer = false,
    this.prefixFingerprint,
    this.requestCount = 1,
  });

  final String providerId;
  final String protocol;
  final String model;
  final int promptTokens;
  final int completionTokens;
  final int reasoningTokens;
  final int cacheReadTokens;
  final int baseInputTokens;
  final int baseReplyTokens;
  final int baseReasoningTokens;
  final int previousPromptTokens;
  final int timestamp;
  final bool promptEstimated;
  final bool completionEstimated;

  /// Fingerprint of the request prefix (system prompt, tools, first message).
  /// Cache hit rates are only learned when the prefix matches the previous
  /// request.
  final String? prefixFingerprint;

  /// Number of model requests aggregated into this sample (agent tool loops
  /// make several requests per user turn).
  final int requestCount;

  /// Whether [baseInputTokens] came from an exact tokenizer count. Exact
  /// counts need no ratio correction and must never train the input ratio.
  final bool inputFromTokenizer;
}

/// Read-only view of one learned model bucket for display in settings.
class AiEstimateBucketSnapshot {
  const AiEstimateBucketSnapshot({
    required this.providerId,
    required this.protocol,
    required this.model,
    required this.samples,
    this.inputRatio,
    this.outputRatio,
    this.reasoningRatio,
    this.cacheHitRatio,
    this.lastPromptTokens,
    this.lastCacheAt,
  });

  final String providerId;
  final String protocol;
  final String model;
  final int samples;
  final double? inputRatio;
  final double? outputRatio;
  final double? reasoningRatio;
  final double? cacheHitRatio;
  final int? lastPromptTokens;
  final int? lastCacheAt;
}

/// Learned cache state for one prompt prefix (system prompt, tools and first
/// message). Providers keep several cached prefixes alive, so switching back
/// to an older prefix can still reuse its cache.
class _PrefixCacheState {
  _PrefixCacheState();

  int samples = 0;
  int? lastPromptTokens;
  int? lastCacheAt;
  double? cacheHitRatio;
  final Map<String, double> cacheHitByGap = {};
  final Map<String, int> cacheGapSamples = {};

  Map<String, dynamic> toJson() => {
        if (samples > 0) 'samples': samples,
        if (lastPromptTokens != null) 'lastPromptTokens': lastPromptTokens,
        if (lastCacheAt != null) 'lastCacheAt': lastCacheAt,
        if (cacheHitRatio != null) 'cacheHitRatio': cacheHitRatio,
        if (cacheHitByGap.isNotEmpty) 'cacheHitByGap': cacheHitByGap,
        if (cacheGapSamples.isNotEmpty) 'cacheGapSamples': cacheGapSamples,
      };

  factory _PrefixCacheState.fromJson(Map<String, dynamic> json) {
    double? asDouble(Object? value) =>
        value is num && value.isFinite ? value.toDouble() : null;
    int? asInt(Object? value) =>
        value is num && value.isFinite ? value.toInt() : null;
    final state = _PrefixCacheState()
      ..samples = asInt(json['samples']) ?? 0
      ..lastPromptTokens = asInt(json['lastPromptTokens'])
      ..lastCacheAt = asInt(json['lastCacheAt'])
      ..cacheHitRatio = asDouble(json['cacheHitRatio']);
    final rawGap = json['cacheHitByGap'];
    if (rawGap is Map) {
      for (final entry in rawGap.entries) {
        final value = asDouble(entry.value);
        if (value != null) state.cacheHitByGap[entry.key.toString()] = value;
      }
    }
    final rawGapSamples = json['cacheGapSamples'];
    if (rawGapSamples is Map) {
      for (final entry in rawGapSamples.entries) {
        final value = asInt(entry.value);
        if (value != null && value > 0) {
          state.cacheGapSamples[entry.key.toString()] = value;
        }
      }
    }
    return state;
  }
}

class _CalibrationBucket {
  _CalibrationBucket();

  int samples = 0;
  bool inputBaselineComplete = false;
  double? inputRatio;
  double? outputRatio;
  double? reasoningRatio;
  double? avgRequestCount;
  double? avgPromptPerRequest;
  double? avgCacheReadRatio;

  /// Per-prefix cache state, keyed by the request prefix fingerprint.
  final Map<String, _PrefixCacheState> cacheByPrefix = {};
  String? latestPrefixKey;

  double? get confidence => samples <= 0 ? 0 : samples / (samples + 5);

  _PrefixCacheState? get latestState =>
      latestPrefixKey == null ? null : cacheByPrefix[latestPrefixKey];

  Map<String, dynamic> toJson() => {
        'samples': samples,
        if (inputBaselineComplete) 'inputBaselineComplete': true,
        if (inputRatio != null) 'inputRatio': inputRatio,
        if (outputRatio != null) 'outputRatio': outputRatio,
        if (reasoningRatio != null) 'reasoningRatio': reasoningRatio,
        if (avgRequestCount != null) 'avgRequestCount': avgRequestCount,
        if (avgPromptPerRequest != null)
          'avgPromptPerRequest': avgPromptPerRequest,
        if (avgCacheReadRatio != null) 'avgCacheReadRatio': avgCacheReadRatio,
        if (latestPrefixKey != null) 'latestPrefixKey': latestPrefixKey,
        if (cacheByPrefix.isNotEmpty)
          'cacheByPrefix': {
            for (final entry in cacheByPrefix.entries)
              entry.key: entry.value.toJson(),
          },
      };

  factory _CalibrationBucket.fromJson(Map<String, dynamic> json) {
    double? asDouble(Object? value) =>
        value is num && value.isFinite ? value.toDouble() : null;
    int? asInt(Object? value) =>
        value is num && value.isFinite ? value.toInt() : null;
    // Ratios learned before the baseline included the system prompt and tool
    // definitions over-correct token counts; drop them on load.
    final complete = json['inputBaselineComplete'] == true;
    final bucket = _CalibrationBucket()
      ..samples = asInt(json['samples']) ?? 0
      ..inputBaselineComplete = complete
      ..inputRatio = complete ? asDouble(json['inputRatio']) : null
      ..outputRatio = asDouble(json['outputRatio'])
      ..reasoningRatio = asDouble(json['reasoningRatio'])
      ..avgRequestCount = asDouble(json['avgRequestCount'])
      ..avgPromptPerRequest = asDouble(json['avgPromptPerRequest'])
      ..avgCacheReadRatio = asDouble(json['avgCacheReadRatio']);
    final rawPrefixes = json['cacheByPrefix'];
    if (rawPrefixes is Map) {
      for (final entry in rawPrefixes.entries) {
        if (entry.value is Map) {
          bucket.cacheByPrefix[entry.key.toString()] =
              _PrefixCacheState.fromJson(
                  Map<String, dynamic>.from(entry.value as Map));
        }
      }
      bucket.latestPrefixKey = json['latestPrefixKey']?.toString();
    } else if (json['lastPromptTokens'] != null) {
      // Migrate the earlier single-prefix format.
      final state = _PrefixCacheState()
        ..lastPromptTokens = asInt(json['lastPromptTokens'])
        ..lastCacheAt = asInt(json['lastCacheAt'])
        ..cacheHitRatio = asDouble(json['cacheHitRatio']);
      final rawGap = json['cacheHitByGap'];
      if (rawGap is Map) {
        for (final entry in rawGap.entries) {
          final value = asDouble(entry.value);
          if (value != null) state.cacheHitByGap[entry.key.toString()] = value;
        }
      }
      final rawGapSamples = json['cacheGapSamples'];
      if (rawGapSamples is Map) {
        for (final entry in rawGapSamples.entries) {
          final value = asInt(entry.value);
          if (value != null && value > 0) {
            state.cacheGapSamples[entry.key.toString()] = value;
          }
        }
      }
      final key = json['lastPrefixFingerprint']?.toString() ?? '';
      bucket.cacheByPrefix[key] = state;
      bucket.latestPrefixKey = key;
    }
    return bucket;
  }
}

/// Locally learns per-model token ratios and prompt-cache hit rates from
/// provider-reported usage so live estimates get closer over time.
///
/// Only real reported usage feeds the model; estimated calls never train it.
/// Buckets are keyed by (providerId, protocol, model). Nothing here stores
/// conversation text, keys or endpoints.
class AiEstimateCalibrator {
  AiEstimateCalibrator({AiEstimateFileProvider? fileProvider})
      : _fileProvider = fileProvider ?? _defaultFile,
        _inMemory = false;

  /// Test-only calibrator that never touches disk.
  @visibleForTesting
  AiEstimateCalibrator.inMemory()
      : _fileProvider = null,
        _inMemory = true;

  static final AiEstimateCalibrator instance = AiEstimateCalibrator();

  final AiEstimateFileProvider? _fileProvider;
  final bool _inMemory;
  final Map<String, _CalibrationBucket> _buckets = {};
  bool _loaded = false;
  Future<void> _pending = Future<void>.value();

  static String _key(String providerId, String protocol, String model) =>
      '${providerId.toLowerCase()}|${protocol.toLowerCase()}|${model.toLowerCase()}';

  Future<void> ensureLoaded() {
    if (_inMemory) {
      _loaded = true;
      return Future<void>.value();
    }
    if (_loaded) return _pending;
    return _serialize(_loadLocked);
  }

  Future<T> _serialize<T>(Future<T> Function() action) {
    final operation = _pending.then((_) => action());
    _pending =
        operation.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return operation;
  }

  Future<void> _loadLocked() async {
    if (_loaded) return;
    try {
      final file = await _fileProvider!();
      if (await file.exists()) {
        final decoded = jsonDecode(await file.readAsString());
        if (decoded is Map && decoded['buckets'] is Map) {
          _buckets.clear();
          for (final entry in (decoded['buckets'] as Map).entries) {
            if (entry.value is Map) {
              try {
                _buckets[entry.key.toString()] = _CalibrationBucket.fromJson(
                    Map<String, dynamic>.from(entry.value as Map));
              } catch (_) {
                // Skip only the damaged bucket.
              }
            }
          }
        }
      }
    } catch (error) {
      debugPrint('AiEstimateCalibrator load failed: $error');
    }
    _loaded = true;
  }

  Future<void> _persist() {
    if (_inMemory) return Future<void>.value();
    return _serialize(() async {
      try {
        final file = await _fileProvider!();
        await file.parent.create(recursive: true);
        final temporary = File('${file.path}.tmp');
        await temporary.writeAsString(
            jsonEncode({
              'version': 1,
              'buckets': {
                for (final entry in _buckets.entries)
                  entry.key: entry.value.toJson(),
              },
            }),
            flush: true);
        await temporary.rename(file.path);
      } catch (error) {
        debugPrint('AiEstimateCalibrator save failed: $error');
      }
    });
  }

  double _blend(double? previous, double next, int samples) {
    final clamped = next.clamp(0.2, 5.0).toDouble();
    if (previous == null) return clamped;
    final alpha = (1.0 / (samples + 1)).clamp(0.25, 1.0).toDouble();
    return previous * (1 - alpha) + clamped * alpha;
  }

  /// Blends a hit rate inside [0, 1]; a real zero must stay zero.
  double _blendHitRate(double? previous, double next, int samples) {
    final clamped = next.clamp(0.0, 1.0).toDouble();
    if (previous == null) return clamped;
    final alpha = (1.0 / (samples + 1)).clamp(0.25, 1.0).toDouble();
    return previous * (1 - alpha) + clamped * alpha;
  }

  /// Blends a positive metric (request count, prompt size) inside [min, max].
  double _blendMetric(double? previous, double next, int samples,
      {required double min, required double max}) {
    final clamped = next.clamp(min, max).toDouble();
    if (previous == null) return clamped;
    final alpha = (1.0 / (samples + 1)).clamp(0.25, 1.0).toDouble();
    return previous * (1 - alpha) + clamped * alpha;
  }

  /// Gap buckets (minutes) for the learned cache hit rate: under 5 minutes,
  /// 5-15, 15-60, 1-3 hours, and 3 hours or more.
  static const List<int> _cacheGapMinutes = [5, 15, 60, 180];

  /// Index of the elapsed-time bucket for [elapsedMs].
  static int cacheGapBucketIndex(int elapsedMs) {
    final minutes = elapsedMs / 60000;
    for (var i = 0; i < _cacheGapMinutes.length; i++) {
      if (minutes < _cacheGapMinutes[i]) return i;
    }
    return _cacheGapMinutes.length;
  }

  /// Records one finished call. Estimated calls are ignored so the model never
  /// learns from its own guesses.
  Future<void> learn(AiCalibrationSample sample) async {
    if (sample.promptEstimated && sample.completionEstimated) return;
    if (sample.promptTokens <= 0 && sample.completionTokens <= 0) return;
    await ensureLoaded();
    final key = _key(sample.providerId, sample.protocol, sample.model);
    final bucket = _buckets.putIfAbsent(key, _CalibrationBucket.new);
    final requests = sample.requestCount < 1 ? 1 : sample.requestCount;
    final multiRequest = requests > 1;
    var learned = false;
    if (!sample.completionEstimated && !multiRequest) {
      if (sample.baseReplyTokens > 0 && sample.completionTokens > 0) {
        final replyTokens = sample.completionTokens - sample.reasoningTokens;
        if (replyTokens > 0) {
          bucket.outputRatio = _blend(bucket.outputRatio,
              replyTokens / sample.baseReplyTokens, bucket.samples);
          learned = true;
        }
      }
      if (sample.baseReasoningTokens > 0 && sample.reasoningTokens > 0) {
        bucket.reasoningRatio = _blend(
            bucket.reasoningRatio,
            sample.reasoningTokens / sample.baseReasoningTokens,
            bucket.samples);
        learned = true;
      }
    }
    if (!sample.promptEstimated) {
      final prefixKey = sample.prefixFingerprint ?? '';
      final state =
          bucket.cacheByPrefix.putIfAbsent(prefixKey, _PrefixCacheState.new);
      if (multiRequest) {
        bucket.avgRequestCount = _blendMetric(
            bucket.avgRequestCount, requests.toDouble(), bucket.samples,
            min: 1, max: 64);
        if (sample.promptTokens > 0) {
          bucket.avgPromptPerRequest = _blendMetric(
              bucket.avgPromptPerRequest, sample.promptTokens / requests,
              bucket.samples, min: 1, max: 1000000);
          bucket.avgCacheReadRatio = _blendHitRate(bucket.avgCacheReadRatio,
              sample.cacheReadTokens / sample.promptTokens, bucket.samples);
        }
      }
      if (!multiRequest &&
          !sample.inputFromTokenizer &&
          sample.baseInputTokens > 0 &&
          sample.promptTokens > 0) {
        bucket.inputRatio = _blend(bucket.inputRatio,
            sample.promptTokens / sample.baseInputTokens, bucket.samples);
        bucket.inputBaselineComplete = true;
        learned = true;
      }
      final previousPrompt = state.lastPromptTokens ??
          (sample.previousPromptTokens > 0 ? sample.previousPromptTokens : null);
      if (!multiRequest && previousPrompt != null && previousPrompt > 0) {
        final ratio = sample.cacheReadTokens / previousPrompt;
        state.cacheHitRatio =
            _blendHitRate(state.cacheHitRatio, ratio, state.samples);
        final at = state.lastCacheAt;
        final elapsed = at == null ? null : sample.timestamp - at;
        if (elapsed != null && elapsed >= 0) {
          final gapKey = '${cacheGapBucketIndex(elapsed)}';
          final gapSamples = state.cacheGapSamples[gapKey] ?? 0;
          state.cacheHitByGap[gapKey] = _blendHitRate(
              state.cacheHitByGap[gapKey], ratio, gapSamples);
          state.cacheGapSamples[gapKey] = gapSamples + 1;
        }
        learned = true;
      }
      state.lastPromptTokens = multiRequest
          ? (sample.promptTokens / requests).round()
          : sample.promptTokens;
      state.lastCacheAt = sample.timestamp;
      state.samples += 1;
      bucket.latestPrefixKey = prefixKey;
      // Keep the most recent prefix states only.
      if (bucket.cacheByPrefix.length > 8) {
        final entries = bucket.cacheByPrefix.entries.toList()
          ..sort((a, b) => (b.value.lastCacheAt ?? 0)
              .compareTo(a.value.lastCacheAt ?? 0));
        for (final entry in entries.skip(8)) {
          if (entry.key == prefixKey) continue;
          bucket.cacheByPrefix.remove(entry.key);
        }
      }
      learned = true;
    }
    if (!learned) return;
    bucket.samples += 1;
    await _persist();
  }

  int _apply(
      String key, int baseTokens, double? Function(_CalibrationBucket) pick) {
    if (baseTokens <= 0) return 0;
    final bucket = _buckets[key];
    if (bucket == null || bucket.samples <= 0) return baseTokens;
    final ratio = pick(bucket);
    if (ratio == null) return baseTokens;
    final confidence = bucket.confidence ?? 0;
    final mixed = 1 - confidence + confidence * ratio.clamp(0.2, 5.0);
    final result = (baseTokens * mixed).round();
    return result < 1 ? 1 : result;
  }

  /// Calibrated output tokens for the heuristic count of some text.
  int estimateOutputTokens({
    required String providerId,
    required String protocol,
    required String model,
    required int baseTokens,
    bool reasoning = false,
  }) =>
      _apply(_key(providerId, protocol, model), baseTokens,
          (bucket) => reasoning ? bucket.reasoningRatio : bucket.outputRatio);

  /// Calibrated input tokens for the heuristic count of a request.
  int estimateInputTokens({
    required String providerId,
    required String protocol,
    required String model,
    required int baseTokens,
  }) =>
      _apply(_key(providerId, protocol, model), baseTokens,
          (bucket) => bucket.inputRatio);

  /// Input tokens for a request. An exact tokenizer count is used as-is;
  /// only heuristic baselines are corrected by the learned input ratio.
  int estimateRequestInputTokens({
    required String providerId,
    required String protocol,
    required String model,
    required int baseTokens,
    int? exactTokens,
  }) =>
      exactTokens ??
      estimateInputTokens(
        providerId: providerId,
        protocol: protocol,
        model: model,
        baseTokens: baseTokens,
      );

  int? lastPromptTokens({
    required String providerId,
    required String protocol,
    required String model,
  }) =>
      _buckets[_key(providerId, protocol, model)]?.latestState?.lastPromptTokens;

  /// Estimated prefix tokens reused from the prompt cache.
  ///
  /// When the gap since the previous request has its own learned bucket, that
  /// observed hit rate is used directly (it already reflects how fast this
  /// model's cache expires). Otherwise the overall learned rate with a generic
  /// decay is used, and before any hit has been observed the previous
  /// request's input is reused as before.
  int cacheHitTokens({
    required String providerId,
    required String protocol,
    required String model,
    required int currentInputTokens,
    DateTime? now,
    String? prefixFingerprint,
  }) {
    if (currentInputTokens <= 0) return 0;
    final bucket = _buckets[_key(providerId, protocol, model)];
    if (bucket == null) return 0;
    // Each prompt prefix keeps its own state; an unknown prefix has no
    // reusable cache estimate yet.
    final state = prefixFingerprint != null
        ? bucket.cacheByPrefix[prefixFingerprint]
        : bucket.latestState;
    if (state == null) return 0;
    final last = state.lastPromptTokens;
    if (last == null || last <= 0) return 0;
    final at = state.lastCacheAt;
    final elapsed = at != null && now != null
        ? now.millisecondsSinceEpoch - at
        : null;
    double? ratio;
    var decay = 1.0;
    if (elapsed != null && elapsed >= 0) {
      final gapKey = '${cacheGapBucketIndex(elapsed)}';
      final gapRatio = state.cacheHitByGap[gapKey];
      if ((state.cacheGapSamples[gapKey] ?? 0) > 0 && gapRatio != null) {
        ratio = gapRatio;
      } else {
        ratio = state.cacheHitRatio;
        decay = _cacheDecay(elapsed);
      }
    } else {
      ratio = state.cacheHitRatio;
    }
    if (ratio == null) {
      // The same prefix with no hit-rate sample yet reuses the previous
      // request's prompt as before (its prefix is already on disk).
      return last < currentInputTokens ? last : currentInputTokens;
    }
    final hit = (last * ratio * decay).round();
    return hit < currentInputTokens ? (hit < 0 ? 0 : hit) : currentInputTokens;
  }

  /// Generic fallback decay used until a gap bucket has real samples.
  static double _cacheDecay(int elapsedMs) {
    const fresh = 10 * 60 * 1000;
    const full = 50 * 60 * 1000;
    if (elapsedMs <= fresh) return 1.0;
    final extra = (elapsedMs - fresh) / full;
    return (1 - 0.7 * extra).clamp(0.3, 1.0).toDouble();
  }


  /// Snapshot of every learned model bucket (for the settings page).
  List<AiEstimateBucketSnapshot> get snapshots {
    final result = <AiEstimateBucketSnapshot>[];
    for (final entry in _buckets.entries) {
      final parts = entry.key.split('|');
      if (parts.length < 3) continue;
      final bucket = entry.value;
      final state = bucket.latestState;
      result.add(AiEstimateBucketSnapshot(
        providerId: parts[0],
        protocol: parts[1],
        model: parts.sublist(2).join('|'),
        samples: bucket.samples,
        inputRatio: bucket.inputRatio,
        outputRatio: bucket.outputRatio,
        reasoningRatio: bucket.reasoningRatio,
        cacheHitRatio: state?.cacheHitRatio,
        lastPromptTokens: state?.lastPromptTokens,
        lastCacheAt: state?.lastCacheAt,
      ));
    }
    result.sort((a, b) => b.samples.compareTo(a.samples));
    return List.unmodifiable(result);
  }

  /// Forgets everything learned so far and persists the empty state.
  Future<void> clear() async {
    await ensureLoaded();
    _buckets.clear();
    await _persist();
  }

  @visibleForTesting
  int get bucketCount => _buckets.length;

  @visibleForTesting
  void resetForTest() {
    _buckets.clear();
    _loaded = _inMemory;
  }

  static Future<File> _defaultFile() async {
    final root =
        documentPath.isEmpty ? await getAnxDocumentsPath() : documentPath;
    final directory = Directory(p.join(root, 'ai'));
    await directory.create(recursive: true);
    return File(p.join(directory.path, 'ai_estimate_calibration.json'));
  }
}
