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

class _CalibrationBucket {
  _CalibrationBucket();

  int samples = 0;
  bool inputBaselineComplete = false;
  double? inputRatio;
  double? outputRatio;
  double? reasoningRatio;
  double? cacheHitRatio;
  int? lastPromptTokens;
  int? lastCacheAt;

  double? get confidence => samples <= 0 ? 0 : samples / (samples + 5);

  Map<String, dynamic> toJson() => {
        'samples': samples,
        if (inputBaselineComplete) 'inputBaselineComplete': true,
        if (inputRatio != null) 'inputRatio': inputRatio,
        if (outputRatio != null) 'outputRatio': outputRatio,
        if (reasoningRatio != null) 'reasoningRatio': reasoningRatio,
        if (cacheHitRatio != null) 'cacheHitRatio': cacheHitRatio,
        if (lastPromptTokens != null) 'lastPromptTokens': lastPromptTokens,
        if (lastCacheAt != null) 'lastCacheAt': lastCacheAt,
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
      ..cacheHitRatio = asDouble(json['cacheHitRatio'])
      ..lastPromptTokens = asInt(json['lastPromptTokens'])
      ..lastCacheAt = asInt(json['lastCacheAt']);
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

  /// Records one finished call. Estimated calls are ignored so the model never
  /// learns from its own guesses.
  Future<void> learn(AiCalibrationSample sample) async {
    if (sample.promptEstimated && sample.completionEstimated) return;
    if (sample.promptTokens <= 0 && sample.completionTokens <= 0) return;
    await ensureLoaded();
    final key = _key(sample.providerId, sample.protocol, sample.model);
    final bucket = _buckets.putIfAbsent(key, _CalibrationBucket.new);
    var learned = false;
    if (!sample.completionEstimated) {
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
      if (!sample.inputFromTokenizer &&
          sample.baseInputTokens > 0 &&
          sample.promptTokens > 0) {
        bucket.inputRatio = _blend(bucket.inputRatio,
            sample.promptTokens / sample.baseInputTokens, bucket.samples);
        bucket.inputBaselineComplete = true;
        learned = true;
      }
      if (sample.previousPromptTokens > 0) {
        final ratio = sample.cacheReadTokens / sample.previousPromptTokens;
        bucket.cacheHitRatio =
            _blend(bucket.cacheHitRatio, ratio, bucket.samples);
        learned = true;
      }
      bucket.lastPromptTokens = sample.promptTokens;
      bucket.lastCacheAt = sample.timestamp;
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
      _buckets[_key(providerId, protocol, model)]?.lastPromptTokens;

  /// Estimated prefix tokens reused from the prompt cache. Before any hit has
  /// been observed it keeps the old heuristic (the previous request's input
  /// can be reused); afterwards it uses the learned hit rate with a decay for
  /// expired caches. The first request of a chat has no prefix.
  int cacheHitTokens({
    required String providerId,
    required String protocol,
    required String model,
    required int currentInputTokens,
    DateTime? now,
  }) {
    if (currentInputTokens <= 0) return 0;
    final bucket = _buckets[_key(providerId, protocol, model)];
    if (bucket == null) return 0;
    final last = bucket.lastPromptTokens;
    if (last == null || last <= 0) return 0;
    final ratio = bucket.cacheHitRatio;
    if (ratio == null) {
      return last < currentInputTokens ? last : currentInputTokens;
    }
    var decay = 1.0;
    final at = bucket.lastCacheAt;
    if (at != null && now != null) {
      const fresh = 10 * 60 * 1000;
      const full = 50 * 60 * 1000;
      final elapsed = now.millisecondsSinceEpoch - at;
      if (elapsed > fresh) {
        final extra = (elapsed - fresh) / full;
        decay = (1 - 0.7 * extra).clamp(0.3, 1.0).toDouble();
      }
    }
    final hit = (last * ratio * decay).round();
    return hit < currentInputTokens ? (hit < 0 ? 0 : hit) : currentInputTokens;
  }

  /// Snapshot of every learned model bucket (for the settings page).
  List<AiEstimateBucketSnapshot> get snapshots {
    final result = <AiEstimateBucketSnapshot>[];
    for (final entry in _buckets.entries) {
      final parts = entry.key.split('|');
      if (parts.length < 3) continue;
      final bucket = entry.value;
      result.add(AiEstimateBucketSnapshot(
        providerId: parts[0],
        protocol: parts[1],
        model: parts.sublist(2).join('|'),
        samples: bucket.samples,
        inputRatio: bucket.inputRatio,
        outputRatio: bucket.outputRatio,
        reasoningRatio: bucket.reasoningRatio,
        cacheHitRatio: bucket.cacheHitRatio,
        lastPromptTokens: bucket.lastPromptTokens,
        lastCacheAt: bucket.lastCacheAt,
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
