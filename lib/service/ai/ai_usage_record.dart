import 'package:modu_reader/models/ai_provider.dart';
import 'package:modu_reader/service/ai/ai_pricing.dart';
import 'package:modu_reader/service/ai/ai_provider_usage.dart';
import 'package:modu_reader/service/ai/ai_usage_collector.dart';
import 'package:uuid/uuid.dart';

/// Estimated cost of one call. Prices are per one million tokens.
///
/// Legacy formula kept for records made before per-request pricing existed.
/// Providers such as Gemini can report reasoning/thinking tokens in the total
/// without including them in the candidate output count, so any output tokens
/// beyond `prompt + completion` are billed at the output price.
double? computeAiCallCost({
  required int promptTokens,
  required int completionTokens,
  required int totalTokens,
  AiModelPricing? pricing,
}) {
  if (pricing == null) return null;
  final input = (pricing.inputPerMillion ?? 0).clamp(0.0, double.infinity);
  final output = (pricing.outputPerMillion ?? 0).clamp(0.0, double.infinity);
  if (input <= 0 && output <= 0) return null;
  final extraOutput = totalTokens - promptTokens - completionTokens;
  final billableOutput =
      completionTokens + (extraOutput > 0 ? extraOutput : 0);
  return promptTokens / 1000000 * input +
      billableOutput / 1000000 * output;
}

/// One model request inside an AI call: the SDK token totals, the normalised
/// token breakdown and the cost breakdown from the pricing rule that applied.
class AiRequestUsage {
  const AiRequestUsage({
    required this.tokens,
    required this.promptTokens,
    required this.completionTokens,
    required this.totalTokens,
    required this.promptEstimated,
    required this.completionEstimated,
    this.cost,
    this.sentAt,
  });

  final AiTokenBreakdown tokens;

  /// SDK-reported totals (kept for display and compatibility).
  final int promptTokens;
  final int completionTokens;
  final int totalTokens;
  final bool promptEstimated;
  final bool completionEstimated;
  final AiRequestCost? cost;

  /// Local time the request was sent, in milliseconds since epoch.
  final int? sentAt;

  bool get estimated => promptEstimated || completionEstimated;

  factory AiRequestUsage.fromJson(Map<String, dynamic> json) {
    int asInt(Object? value) =>
        value is num ? value.toInt() : int.tryParse('$value') ?? 0;
    AiTokenBreakdown tokens;
    final rawTokens = json['tokens'];
    if (rawTokens is Map) {
      tokens = AiTokenBreakdown.fromJson(Map<String, dynamic>.from(rawTokens));
    } else {
      final prompt = asInt(json['promptTokens']);
      final completion = asInt(json['completionTokens']);
      tokens = AiTokenBreakdown(
        uncachedInputTokens: prompt,
        cacheReadTokens: 0,
        cacheWriteTokens: const {},
        outputTokens: completion,
        reasoningTokens: 0,
        totalTokens: asInt(json['totalTokens']),
      );
    }
    AiRequestCost? cost;
    if (json['cost'] is Map) {
      cost = AiRequestCost.fromJson(Map<String, dynamic>.from(json['cost']));
    }
    return AiRequestUsage(
      tokens: tokens,
      promptTokens: asInt(json['promptTokens']),
      completionTokens: asInt(json['completionTokens']),
      totalTokens: asInt(json['totalTokens']),
      promptEstimated: json['promptEstimated'] == true,
      completionEstimated: json['completionEstimated'] == true,
      cost: cost,
      sentAt: json['sentAt'] == null ? null : asInt(json['sentAt']),
    );
  }

  Map<String, dynamic> toJson() => {
        'tokens': tokens.toJson(),
        'promptTokens': promptTokens,
        'completionTokens': completionTokens,
        'totalTokens': totalTokens,
        'promptEstimated': promptEstimated,
        'completionEstimated': completionEstimated,
        if (cost != null) 'cost': cost!.toJson(),
        if (sentAt != null) 'sentAt': sentAt,
      };
}

/// One finished AI call (a whole streamed answer, including every tool-driven
/// model request it made). No prompt or response text is stored here.
class AiUsageRecord {
  const AiUsageRecord({
    required this.id,
    required this.timestamp,
    required this.providerId,
    required this.providerTitle,
    required this.protocol,
    required this.model,
    required this.purpose,
    required this.promptTokens,
    required this.completionTokens,
    required this.totalTokens,
    required this.promptEstimated,
    required this.completionEstimated,
    required this.requestCount,
    required this.durationMs,
    required this.success,
    required this.cancelled,
    this.inputPricePerMillion,
    this.outputPricePerMillion,
    this.currency,
    this.cost,
    this.requests = const [],
    this.uncachedInputTokens = 0,
    this.cacheReadTokens = 0,
    this.cacheWriteTokens = 0,
    this.reasoningTokens = 0,
    this.ruleName,
    this.ruleSource,
    this.ruleSourceLabel,
  });

  /// Legacy factory: one aggregated usage snapshot priced with the legacy
  /// input/output formula. Kept for records without per-request details.
  factory AiUsageRecord.fromSnapshot({
    required DateTime startedAt,
    required DateTime finishedAt,
    required AiUsageSnapshot usage,
    required String providerId,
    required String providerTitle,
    required String protocol,
    required String model,
    required String purpose,
    required bool success,
    required bool cancelled,
    AiModelPricing? pricing,
    String? id,
  }) {
    final currency = pricing?.currency;
    return AiUsageRecord(
      id: id ?? const Uuid().v4(),
      timestamp: startedAt.millisecondsSinceEpoch,
      providerId: providerId,
      providerTitle: providerTitle,
      protocol: protocol,
      model: model,
      purpose: purpose,
      promptTokens: usage.promptTokens,
      completionTokens: usage.completionTokens,
      totalTokens: usage.totalTokens,
      promptEstimated: usage.promptEstimated,
      completionEstimated: usage.completionEstimated,
      requestCount: usage.requestCount,
      durationMs: finishedAt.difference(startedAt).inMilliseconds,
      success: success,
      cancelled: cancelled,
      inputPricePerMillion: pricing?.inputPerMillion,
      outputPricePerMillion: pricing?.outputPerMillion,
      currency: currency,
      cost: computeAiCallCost(
        promptTokens: usage.promptTokens,
        completionTokens: usage.completionTokens,
        totalTokens: usage.totalTokens,
        pricing: pricing,
      ),
    );
  }

  /// Builds a record from individually priced model requests.
  factory AiUsageRecord.fromRequests({
    required DateTime startedAt,
    required DateTime finishedAt,
    required List<AiRequestUsage> requests,
    required String providerId,
    required String providerTitle,
    required String protocol,
    required String model,
    required String purpose,
    required bool success,
    required bool cancelled,
    AiModelPricing? pricing,
    String? id,
  }) {
    var prompt = 0;
    var completion = 0;
    var total = 0;
    var promptEstimated = false;
    var completionEstimated = false;
    var uncached = 0;
    var cacheRead = 0;
    var cacheWrite = 0;
    var reasoning = 0;
    double? totalCost;
    String? currency;
    String? ruleName;
    String? ruleSource;
    String? ruleSourceLabel;
    for (final request in requests) {
      prompt += request.promptTokens;
      completion += request.completionTokens;
      total += request.totalTokens;
      promptEstimated = promptEstimated || request.promptEstimated;
      completionEstimated = completionEstimated || request.completionEstimated;
      uncached += request.tokens.uncachedInputTokens;
      cacheRead += request.tokens.cacheReadTokens;
      cacheWrite += request.tokens.cacheWriteTotal;
      reasoning += request.tokens.reasoningTokens;
      final cost = request.cost;
      if (cost != null) {
        totalCost = (totalCost ?? 0) + cost.total;
        currency ??= cost.currency;
        ruleName ??= cost.ruleName;
        ruleSource ??= cost.ruleSource;
        ruleSourceLabel ??= cost.ruleSourceLabel;
      }
    }
    return AiUsageRecord(
      id: id ?? const Uuid().v4(),
      timestamp: startedAt.millisecondsSinceEpoch,
      providerId: providerId,
      providerTitle: providerTitle,
      protocol: protocol,
      model: model,
      purpose: purpose,
      promptTokens: prompt,
      completionTokens: completion,
      totalTokens: total,
      promptEstimated: promptEstimated,
      completionEstimated: completionEstimated,
      requestCount: requests.length,
      durationMs: finishedAt.difference(startedAt).inMilliseconds,
      success: success,
      cancelled: cancelled,
      inputPricePerMillion: pricing?.inputPerMillion,
      outputPricePerMillion: pricing?.outputPerMillion,
      currency: currency ?? pricing?.currency,
      cost: totalCost,
      requests: List.unmodifiable(requests),
      uncachedInputTokens: uncached,
      cacheReadTokens: cacheRead,
      cacheWriteTokens: cacheWrite,
      reasoningTokens: reasoning,
      ruleName: ruleName,
      ruleSource: ruleSource,
      ruleSourceLabel: ruleSourceLabel,
    );
  }

  factory AiUsageRecord.fromJson(Map<String, dynamic> json) {
    double? asDouble(Object? value) =>
        value is num ? value.toDouble() : double.tryParse('$value');
    int asInt(Object? value) =>
        value is num ? value.toInt() : int.tryParse('$value') ?? 0;
    final requests = <AiRequestUsage>[];
    final rawRequests = json['requests'];
    if (rawRequests is List) {
      for (final item in rawRequests) {
        if (item is! Map) continue;
        try {
          requests.add(
              AiRequestUsage.fromJson(Map<String, dynamic>.from(item)));
        } catch (_) {
          // Skip a damaged request entry; keep the rest of the record.
        }
      }
    }
    return AiUsageRecord(
      id: json['id']?.toString() ?? '',
      timestamp: asInt(json['timestamp']),
      providerId: json['providerId']?.toString() ?? '',
      providerTitle: json['providerTitle']?.toString() ?? '',
      protocol: json['protocol']?.toString() ?? '',
      model: json['model']?.toString() ?? '',
      purpose: json['purpose']?.toString() ?? 'chat',
      promptTokens: asInt(json['promptTokens']),
      completionTokens: asInt(json['completionTokens']),
      totalTokens: asInt(json['totalTokens']),
      promptEstimated: json['promptEstimated'] == true,
      completionEstimated: json['completionEstimated'] == true,
      requestCount: asInt(json['requestCount']),
      durationMs: asInt(json['durationMs']),
      success: json['success'] == true,
      cancelled: json['cancelled'] == true,
      inputPricePerMillion: asDouble(json['inputPricePerMillion']),
      outputPricePerMillion: asDouble(json['outputPricePerMillion']),
      currency: json['currency']?.toString(),
      cost: asDouble(json['cost']),
      requests: List.unmodifiable(requests),
      uncachedInputTokens: asInt(json['uncachedInputTokens']),
      cacheReadTokens: asInt(json['cacheReadTokens']),
      cacheWriteTokens: asInt(json['cacheWriteTokens']),
      reasoningTokens: asInt(json['reasoningTokens']),
      ruleName: json['ruleName']?.toString(),
      ruleSource: json['ruleSource']?.toString(),
      ruleSourceLabel: json['ruleSourceLabel']?.toString(),
    );
  }

  final String id;
  final int timestamp;
  final String providerId;
  final String providerTitle;
  final String protocol;
  final String model;
  final String purpose;
  final int promptTokens;
  final int completionTokens;
  final int totalTokens;
  final bool promptEstimated;
  final bool completionEstimated;
  final int requestCount;
  final int durationMs;
  final bool success;
  final bool cancelled;

  /// Price snapshot at the time of the call, per million tokens (legacy
  /// custom-price records).
  final double? inputPricePerMillion;
  final double? outputPricePerMillion;
  final String? currency;

  /// Estimated cost, or null when no price was configured or matched.
  final double? cost;

  /// Per-request breakdowns. Empty for records written before per-request
  /// pricing existed.
  final List<AiRequestUsage> requests;

  /// Normalised token totals across requests.
  final int uncachedInputTokens;
  final int cacheReadTokens;
  final int cacheWriteTokens;
  final int reasoningTokens;

  /// The pricing rule that applied (first priced request).
  final String? ruleName;
  final String? ruleSource;
  final String? ruleSourceLabel;

  DateTime get dateTime =>
      DateTime.fromMillisecondsSinceEpoch(timestamp, isUtc: false);

  bool get estimated => promptEstimated || completionEstimated;

  bool get hasPricing =>
      inputPricePerMillion != null ||
      outputPricePerMillion != null ||
      cost != null ||
      requests.any((request) => request.cost != null);

  bool get hasRequestBreakdown =>
      requests.any((request) => request.tokens.hasBreakdown);

  Map<String, dynamic> toJson() => {
        'id': id,
        'timestamp': timestamp,
        'providerId': providerId,
        'providerTitle': providerTitle,
        'protocol': protocol,
        'model': model,
        'purpose': purpose,
        'promptTokens': promptTokens,
        'completionTokens': completionTokens,
        'totalTokens': totalTokens,
        'promptEstimated': promptEstimated,
        'completionEstimated': completionEstimated,
        'requestCount': requestCount,
        'durationMs': durationMs,
        'success': success,
        'cancelled': cancelled,
        if (inputPricePerMillion != null)
          'inputPricePerMillion': inputPricePerMillion,
        if (outputPricePerMillion != null)
          'outputPricePerMillion': outputPricePerMillion,
        if (currency != null) 'currency': currency,
        if (cost != null) 'cost': cost,
        if (requests.isNotEmpty)
          'requests':
              requests.map((request) => request.toJson()).toList(growable: false),
        if (uncachedInputTokens > 0) 'uncachedInputTokens': uncachedInputTokens,
        if (cacheReadTokens > 0) 'cacheReadTokens': cacheReadTokens,
        if (cacheWriteTokens > 0) 'cacheWriteTokens': cacheWriteTokens,
        if (reasoningTokens > 0) 'reasoningTokens': reasoningTokens,
        if (ruleName != null) 'ruleName': ruleName,
        if (ruleSource != null) 'ruleSource': ruleSource,
        if (ruleSourceLabel != null) 'ruleSourceLabel': ruleSourceLabel,
      };
}

/// Local-time month key used for monthly totals and budgets (`YYYY-MM`).
String aiMonthKey(DateTime time) =>
    '${time.year.toString().padLeft(4, '0')}-${time.month.toString().padLeft(2, '0')}';

/// Running totals over a set of usage records. Used both for a selected time
/// range and for the lifetime totals kept after old details are pruned.
class AiUsageSummary {
  const AiUsageSummary({
    this.calls = 0,
    this.modelRequests = 0,
    this.promptTokens = 0,
    this.completionTokens = 0,
    this.totalTokens = 0,
    this.estimatedCalls = 0,
    this.failedCalls = 0,
    this.costByCurrency = const {},
    this.cacheReadTokens = 0,
    this.cacheWriteTokens = 0,
    this.reasoningTokens = 0,
    this.unpricedCalls = 0,
  });

  factory AiUsageSummary.fromRecords(Iterable<AiUsageRecord> records) {
    var summary = const AiUsageSummary();
    for (final record in records) {
      summary = summary.addRecord(record);
    }
    return summary;
  }

  factory AiUsageSummary.fromJson(Map<String, dynamic> json) {
    int asInt(Object? value) =>
        value is num ? value.toInt() : int.tryParse('$value') ?? 0;
    final costs = <String, double>{};
    final rawCosts = json['costByCurrency'];
    if (rawCosts is Map) {
      for (final entry in rawCosts.entries) {
        final value = entry.value;
        final parsed =
            value is num ? value.toDouble() : double.tryParse('$value');
        if (parsed != null && parsed > 0) {
          costs[entry.key.toString()] = parsed;
        }
      }
    }
    return AiUsageSummary(
      calls: asInt(json['calls']),
      modelRequests: asInt(json['modelRequests']),
      promptTokens: asInt(json['promptTokens']),
      completionTokens: asInt(json['completionTokens']),
      totalTokens: asInt(json['totalTokens']),
      estimatedCalls: asInt(json['estimatedCalls']),
      failedCalls: asInt(json['failedCalls']),
      costByCurrency: Map.unmodifiable(costs),
      cacheReadTokens: asInt(json['cacheReadTokens']),
      cacheWriteTokens: asInt(json['cacheWriteTokens']),
      reasoningTokens: asInt(json['reasoningTokens']),
      unpricedCalls: asInt(json['unpricedCalls']),
    );
  }

  final int calls;
  final int modelRequests;
  final int promptTokens;
  final int completionTokens;
  final int totalTokens;
  final int estimatedCalls;
  final int failedCalls;
  final Map<String, double> costByCurrency;
  final int cacheReadTokens;
  final int cacheWriteTokens;
  final int reasoningTokens;
  final int unpricedCalls;

  AiUsageSummary addRecord(AiUsageRecord record) {
    final costs = Map<String, double>.from(costByCurrency);
    final recordCost = record.cost;
    if (recordCost != null && recordCost > 0) {
      final currency = record.currency ?? 'CNY';
      costs[currency] = (costs[currency] ?? 0) + recordCost;
    }
    return AiUsageSummary(
      calls: calls + 1,
      modelRequests: modelRequests + record.requestCount,
      promptTokens: promptTokens + record.promptTokens,
      completionTokens: completionTokens + record.completionTokens,
      totalTokens: totalTokens + record.totalTokens,
      estimatedCalls: estimatedCalls + (record.estimated ? 1 : 0),
      failedCalls: failedCalls + (record.success ? 0 : 1),
      costByCurrency: Map.unmodifiable(costs),
      cacheReadTokens: cacheReadTokens + record.cacheReadTokens,
      cacheWriteTokens: cacheWriteTokens + record.cacheWriteTokens,
      reasoningTokens: reasoningTokens + record.reasoningTokens,
      unpricedCalls: unpricedCalls + (record.cost == null ? 1 : 0),
    );
  }

  Map<String, dynamic> toJson() => {
        'calls': calls,
        'modelRequests': modelRequests,
        'promptTokens': promptTokens,
        'completionTokens': completionTokens,
        'totalTokens': totalTokens,
        'estimatedCalls': estimatedCalls,
        'failedCalls': failedCalls,
        'costByCurrency': costByCurrency,
        if (cacheReadTokens > 0) 'cacheReadTokens': cacheReadTokens,
        if (cacheWriteTokens > 0) 'cacheWriteTokens': cacheWriteTokens,
        if (reasoningTokens > 0) 'reasoningTokens': reasoningTokens,
        if (unpricedCalls > 0) 'unpricedCalls': unpricedCalls,
      };
}

String aiCurrencySymbol(String currency) {
  return switch (currency.toUpperCase()) {
    'CNY' => '¥',
    'USD' => '\$',
    'EUR' => '€',
    _ => '$currency ',
  };
}

/// Formats an estimated cost with enough precision for very small calls.
String formatAiCost(double cost, String currency) {
  final symbol = aiCurrencySymbol(currency);
  final absolute = cost.abs();
  final digits = absolute == 0
      ? 2
      : absolute < 0.01
          ? 6
          : absolute < 1
              ? 4
              : 2;
  var text = cost.toStringAsFixed(digits);
  if (text.contains('.')) {
    text = text.replaceFirst(RegExp(r'0+$'), '');
    final dot = text.indexOf('.');
    if (dot >= 0 && text.length - dot - 1 < 2) {
      text = text.padRight(dot + 3, '0');
    }
  }
  return '$symbol$text';
}
