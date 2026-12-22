import 'dart:math' as math;

import 'package:modu_reader/models/ai_provider.dart';
import 'package:modu_reader/service/ai/ai_provider_usage.dart';

enum AiPricingSource { builtin, plugin, custom }

enum AiContextTierMode { wholeRequest, progressive }

/// Prices for one tier, per one million tokens.
class AiTokenPricing {
  const AiTokenPricing({
    this.inputPerMillion = 0,
    this.cacheReadPerMillion,
    this.cacheWritePerMillion,
    this.cacheWriteTtlPerMillion = const {},
    this.outputPerMillion = 0,
    this.reasoningPerMillion,
  });

  final double inputPerMillion;
  final double? cacheReadPerMillion;
  final double? cacheWritePerMillion;
  final Map<String, double> cacheWriteTtlPerMillion;
  final double outputPerMillion;
  final double? reasoningPerMillion;

  bool get hasAnyPrice =>
      inputPerMillion > 0 ||
      outputPerMillion > 0 ||
      (cacheReadPerMillion ?? 0) > 0 ||
      (cacheWritePerMillion ?? 0) > 0 ||
      cacheWriteTtlPerMillion.values.any((value) => value > 0) ||
      (reasoningPerMillion ?? 0) > 0;

  double cacheReadPrice() => cacheReadPerMillion ?? inputPerMillion;

  double cacheWritePrice(String ttl) =>
      cacheWriteTtlPerMillion[ttl] ?? cacheWritePerMillion ?? inputPerMillion;

  double reasoningPrice() => reasoningPerMillion ?? outputPerMillion;

  AiTokenPricing scaled(double factor) {
    return AiTokenPricing(
      inputPerMillion: inputPerMillion * factor,
      cacheReadPerMillion: cacheReadPerMillion == null
          ? null
          : cacheReadPerMillion! * factor,
      cacheWritePerMillion: cacheWritePerMillion == null
          ? null
          : cacheWritePerMillion! * factor,
      cacheWriteTtlPerMillion: Map.unmodifiable({
        for (final entry in cacheWriteTtlPerMillion.entries)
          entry.key: entry.value * factor,
      }),
      outputPerMillion: outputPerMillion * factor,
      reasoningPerMillion: reasoningPerMillion == null
          ? null
          : reasoningPerMillion! * factor,
    );
  }

  factory AiTokenPricing.fromJson(Map<String, dynamic> json) {
    double read(String key) {
      final value = json[key];
      final parsed =
          value is num ? value.toDouble() : double.tryParse('$value');
      if (parsed == null) return 0;
      if (!parsed.isFinite || parsed < 0) {
        throw FormatException('pricing.$key must be a non-negative number');
      }
      return parsed;
    }

    double? readNullable(String key) {
      if (!json.containsKey(key) || json[key] == null) return null;
      final value = json[key];
      final parsed =
          value is num ? value.toDouble() : double.tryParse('$value');
      if (parsed == null || !parsed.isFinite || parsed < 0) {
        throw FormatException('pricing.$key must be a non-negative number');
      }
      return parsed;
    }

    final ttlRaw = json['cacheWriteTtlPerMillion'];
    final ttl = <String, double>{};
    if (ttlRaw is Map) {
      for (final entry in ttlRaw.entries) {
        final value = entry.value;
        final parsed =
            value is num ? value.toDouble() : double.tryParse('$value');
        if (parsed == null || !parsed.isFinite || parsed < 0) {
          throw FormatException(
              'pricing.cacheWriteTtlPerMillion.${entry.key} is invalid');
        }
        ttl[entry.key.toString()] = parsed;
      }
    }
    return AiTokenPricing(
      inputPerMillion: read('inputPerMillion'),
      cacheReadPerMillion: readNullable('cacheReadPerMillion'),
      cacheWritePerMillion: readNullable('cacheWritePerMillion'),
      cacheWriteTtlPerMillion: Map.unmodifiable(ttl),
      outputPerMillion: read('outputPerMillion'),
      reasoningPerMillion: readNullable('reasoningPerMillion'),
    );
  }

  Map<String, dynamic> toJson() => {
        'inputPerMillion': inputPerMillion,
        if (cacheReadPerMillion != null)
          'cacheReadPerMillion': cacheReadPerMillion,
        if (cacheWritePerMillion != null)
          'cacheWritePerMillion': cacheWritePerMillion,
        if (cacheWriteTtlPerMillion.isNotEmpty)
          'cacheWriteTtlPerMillion': cacheWriteTtlPerMillion,
        'outputPerMillion': outputPerMillion,
        if (reasoningPerMillion != null)
          'reasoningPerMillion': reasoningPerMillion,
      };
}

class AiContextTier {
  const AiContextTier({required this.thresholdTokens, required this.pricing});

  /// Requests whose total input tokens reach this threshold use this tier.
  final int thresholdTokens;
  final AiTokenPricing pricing;

  factory AiContextTier.fromJson(Map<String, dynamic> json) {
    final threshold = json['thresholdTokens'];
    if (threshold is! num || threshold < 0) {
      throw const FormatException('thresholdTokens must be a non-negative number');
    }
    final pricing = json['pricing'];
    if (pricing is! Map) {
      throw const FormatException('context tier requires pricing');
    }
    return AiContextTier(
      thresholdTokens: threshold.toInt(),
      pricing: AiTokenPricing.fromJson(Map<String, dynamic>.from(pricing)),
    );
  }

  Map<String, dynamic> toJson() => {
        'thresholdTokens': thresholdTokens,
        'pricing': pricing.toJson(),
      };
}

class AiTimeRule {
  const AiTimeRule({
    required this.name,
    this.utcOffsetMinutes = 0,
    this.daysOfWeek,
    required this.startMinute,
    required this.endMinute,
    this.multiplier = 1.0,
    this.pricing,
    this.holidays = const {},
  });

  final String name;

  /// Fixed UTC offset in minutes (e.g. 480 for Beijing time).
  final int utcOffsetMinutes;

  /// ISO weekdays (1 = Monday ... 7 = Sunday); null means every day.
  final Set<int>? daysOfWeek;

  /// Local minute-of-day range `[startMinute, endMinute)`; start > end wraps
  /// midnight.
  final int startMinute;
  final int endMinute;

  /// Scales the selected tier's prices when [pricing] is null.
  final double multiplier;

  /// Complete replacement price table for this time window.
  final AiTokenPricing? pricing;

  /// Local `YYYY-MM-DD` dates excluded from this rule (e.g. public holidays).
  final Set<String> holidays;

  bool matches(DateTime requestTime) {
    final local = requestTime.toUtc().add(Duration(minutes: utcOffsetMinutes));
    if (holidays.contains(_dateKey(local))) return false;
    if (daysOfWeek != null && !daysOfWeek!.contains(local.weekday)) return false;
    final minute = local.hour * 60 + local.minute;
    if (startMinute == endMinute) return false;
    if (startMinute < endMinute) {
      return minute >= startMinute && minute < endMinute;
    }
    return minute >= startMinute || minute < endMinute;
  }

  static String _dateKey(DateTime local) =>
      '${local.year.toString().padLeft(4, '0')}-'
      '${local.month.toString().padLeft(2, '0')}-'
      '${local.day.toString().padLeft(2, '0')}';

  factory AiTimeRule.fromJson(Map<String, dynamic> json) {
    String readName() {
      final value = json['name'];
      return value is String && value.trim().isNotEmpty ? value.trim() : '时段';
    }

    int readInt(String key, {int? fallback}) {
      final value = json[key];
      if (value == null && fallback != null) return fallback;
      if (value is! num || value.toInt() != value) {
        throw FormatException('timeRules.$key must be an integer');
      }
      return value.toInt();
    }

    final offset = readInt('utcOffsetMinutes', fallback: 0);
    if (offset < -720 || offset > 840) {
      throw const FormatException('utcOffsetMinutes is out of range');
    }
    final start = readInt('startMinute');
    final end = readInt('endMinute');
    if (start < 0 || start > 1440 || end < 0 || end > 1440) {
      throw const FormatException('timeRules minutes are out of range');
    }
    Set<int>? days;
    final rawDays = json['daysOfWeek'];
    if (rawDays != null) {
      if (rawDays is! List || rawDays.isEmpty) {
        throw const FormatException('daysOfWeek must be a non-empty list');
      }
      days = {};
      for (final day in rawDays) {
        if (day is! num || day.toInt() != day || day < 1 || day > 7) {
          throw const FormatException('daysOfWeek values must be 1..7');
        }
        days.add(day.toInt());
      }
    }
    double multiplier = 1.0;
    if (json['multiplier'] != null) {
      final value = json['multiplier'];
      final parsed = value is num ? value.toDouble() : double.tryParse('$value');
      if (parsed == null || !parsed.isFinite || parsed <= 0) {
        throw const FormatException('multiplier must be positive');
      }
      multiplier = parsed;
    }
    AiTokenPricing? pricing;
    if (json['pricing'] != null) {
      if (json['pricing'] is! Map) {
        throw const FormatException('timeRules.pricing must be an object');
      }
      pricing =
          AiTokenPricing.fromJson(Map<String, dynamic>.from(json['pricing']));
    }
    final holidays = <String>{};
    final rawHolidays = json['holidays'];
    if (rawHolidays is List) {
      for (final item in rawHolidays) {
        final text = item?.toString() ?? '';
        if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(text)) {
          throw const FormatException('holidays must use YYYY-MM-DD');
        }
        holidays.add(text);
      }
    }
    return AiTimeRule(
      name: readName(),
      utcOffsetMinutes: offset,
      daysOfWeek: days,
      startMinute: start,
      endMinute: end,
      multiplier: multiplier,
      pricing: pricing,
      holidays: Set.unmodifiable(holidays),
    );
  }

  Map<String, dynamic> toJson() => {
        'name': name,
        'utcOffsetMinutes': utcOffsetMinutes,
        if (daysOfWeek != null) 'daysOfWeek': daysOfWeek!.toList()..sort(),
        'startMinute': startMinute,
        'endMinute': endMinute,
        if (multiplier != 1.0) 'multiplier': multiplier,
        if (pricing != null) 'pricing': pricing!.toJson(),
        if (holidays.isNotEmpty) 'holidays': holidays.toList()..sort(),
      };
}

/// A complete, declarative pricing rule. Rules are pure data: built-in rules,
/// plugin contributions and the provider's custom price all use this shape.
class AiPricingRule {
  const AiPricingRule({
    required this.id,
    required this.name,
    required this.source,
    required this.currency,
    required this.modelPatterns,
    required this.basePricing,
    this.providerId,
    this.protocol,
    this.hosts = const [],
    this.contextTiers = const [],
    this.timeRules = const [],
    this.tierMode = AiContextTierMode.wholeRequest,
    this.priority = 0,
    this.sourceUrl,
    this.checkedAt,
    this.notes,
    this.sourceLabel,
  });

  final String id;
  final String name;
  final AiPricingSource source;
  final String currency;

  /// Exact model names or `*` wildcard patterns (case-insensitive). A model id
  /// with a vendor prefix (e.g. `openai/gpt-4o-mini`) also matches its last
  /// path segment.
  final List<String> modelPatterns;
  final AiTokenPricing basePricing;
  final String? providerId;
  final String? protocol;

  /// Optional endpoint host patterns (exact or `*` wildcards) used to tell
  /// channels apart, e.g. the same model id on DeepSeek's official API and on
  /// Alibaba Cloud Bailian.
  final List<String> hosts;
  final List<AiContextTier> contextTiers;
  final List<AiTimeRule> timeRules;
  final AiContextTierMode tierMode;
  final int priority;
  final String? sourceUrl;
  final String? checkedAt;
  final String? notes;

  /// Human-readable origin, e.g. the plugin name.
  final String? sourceLabel;

  String get sourceCode => source.name;

  bool matchesRequest({
    required String providerId,
    required String protocol,
    required String model,
    String? baseUrl,
  }) {
    if (this.providerId != null &&
        this.providerId!.trim().toLowerCase() !=
            providerId.trim().toLowerCase()) {
      return false;
    }
    if (this.protocol != null &&
        this.protocol!.trim().toLowerCase() != protocol.trim().toLowerCase()) {
      return false;
    }
    if (hosts.isNotEmpty) {
      final host = _hostOf(baseUrl);
      if (host == null ||
          !hosts.any((pattern) => aiModelMatches(pattern, host))) {
        return false;
      }
    }
    return modelPatterns.any((pattern) => aiModelMatches(pattern, model));
  }

  int specificityFor(String model, {String? baseUrl}) {
    var score = 0;
    if (providerId != null) score += 4;
    if (protocol != null) score += 2;
    if (hosts.isNotEmpty) {
      final host = _hostOf(baseUrl);
      if (host != null &&
          hosts.any((pattern) => aiModelMatches(pattern, host))) {
        score += 3;
      }
    }
    var bestModelScore = 0;
    for (final pattern in modelPatterns) {
      if (!aiModelMatches(pattern, model)) continue;
      final candidate = pattern.contains('*') ? 1 : 2;
      if (candidate > bestModelScore) bestModelScore = candidate;
    }
    return score + bestModelScore;
  }

  /// Parses a plugin-provided rule. Built-in rules are constructed in Dart.
  factory AiPricingRule.fromPluginJson(
    Map<String, dynamic> json, {
    required String pluginId,
    required String pluginName,
    required String contributionId,
    required int index,
  }) {
    String? readValue(Object? value, {int maxLength = 256}) {
      if (value == null) return null;
      final text = value.toString().trim();
      if (text.isEmpty) return null;
      if (text.length > maxLength) {
        throw FormatException('value exceeds $maxLength characters');
      }
      return text;
    }

    String? readString(String key, {int maxLength = 256}) =>
        readValue(json[key], maxLength: maxLength);

    final ruleId = readString('id', maxLength: 64) ?? 'rule-${index + 1}';
    if (!RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9_.-]{0,63}$').hasMatch(ruleId)) {
      throw const FormatException('rule id is invalid');
    }
    final name = readString('name', maxLength: 80) ?? ruleId;
    final currency = (readString('currency', maxLength: 8) ?? 'USD').toUpperCase();
    if (!RegExp(r'^[A-Z]{3,8}$').hasMatch(currency)) {
      throw const FormatException('currency is invalid');
    }
    final match = json['match'];
    if (match is! Map) {
      throw const FormatException('match is required');
    }
    final rawModels = match['models'];
    if (rawModels is! List || rawModels.isEmpty || rawModels.length > 32) {
      throw const FormatException('match.models must contain 1..32 patterns');
    }
    final models = <String>[];
    for (final item in rawModels) {
      final text = item?.toString().trim() ?? '';
      if (text.isEmpty || text.length > 128) {
        throw const FormatException('match.models contains an invalid pattern');
      }
      models.add(text);
    }
    final rawHosts = match['hosts'];
    final hosts = <String>[];
    if (rawHosts != null) {
      if (rawHosts is! List || rawHosts.isEmpty || rawHosts.length > 16) {
        throw const FormatException('match.hosts must contain 1..16 patterns');
      }
      for (final item in rawHosts) {
        final text = item?.toString().trim() ?? '';
        if (text.isEmpty || text.length > 128) {
          throw const FormatException('match.hosts contains an invalid pattern');
        }
        hosts.add(text);
      }
    }
    final pricingRaw = json['pricing'];
    if (pricingRaw is! Map) {
      throw const FormatException('pricing is required');
    }
    final basePricing =
        AiTokenPricing.fromJson(Map<String, dynamic>.from(pricingRaw));
    if (!basePricing.hasAnyPrice) {
      throw const FormatException('pricing must contain a positive price');
    }
    final tiers = <AiContextTier>[];
    final rawTiers = json['contextTiers'];
    if (rawTiers is List) {
      if (rawTiers.length > 8) {
        throw const FormatException('contextTiers supports at most 8 tiers');
      }
      for (final item in rawTiers) {
        if (item is! Map) {
          throw const FormatException('contextTiers entries must be objects');
        }
        tiers.add(AiContextTier.fromJson(Map<String, dynamic>.from(item)));
      }
      tiers.sort((a, b) => a.thresholdTokens.compareTo(b.thresholdTokens));
    }
    final timeRules = <AiTimeRule>[];
    final rawTimes = json['timeRules'];
    if (rawTimes is List) {
      if (rawTimes.length > 16) {
        throw const FormatException('timeRules supports at most 16 entries');
      }
      for (final item in rawTimes) {
        if (item is! Map) {
          throw const FormatException('timeRules entries must be objects');
        }
        timeRules.add(AiTimeRule.fromJson(Map<String, dynamic>.from(item)));
      }
    }
    final rawPriority = json['priority'];
    final priority = rawPriority == null
        ? 0
        : rawPriority is num
            ? rawPriority.toInt()
            : int.tryParse('$rawPriority') ?? 0;
    final tierMode = switch (readString('tierMode')) {
      'progressive' => AiContextTierMode.progressive,
      _ => AiContextTierMode.wholeRequest,
    };
    return AiPricingRule(
      id: 'plugin:$pluginId:$contributionId:$ruleId',
      name: name,
      source: AiPricingSource.plugin,
      sourceLabel: pluginName,
      currency: currency,
      modelPatterns: List.unmodifiable(models),
      basePricing: basePricing,
      providerId: readValue(match['providerId'], maxLength: 128),
      protocol: readValue(match['protocol'], maxLength: 32),
      hosts: List.unmodifiable(hosts),
      contextTiers: List.unmodifiable(tiers),
      timeRules: List.unmodifiable(timeRules),
      tierMode: tierMode,
      priority: priority,
      sourceUrl: readString('sourceUrl', maxLength: 512),
      checkedAt: readString('checkedAt', maxLength: 32),
      notes: readString('notes', maxLength: 500),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'currency': currency,
        'modelPatterns': modelPatterns,
        if (providerId != null) 'providerId': providerId,
        if (protocol != null) 'protocol': protocol,
        if (hosts.isNotEmpty) 'hosts': hosts,
        'pricing': basePricing.toJson(),
        if (contextTiers.isNotEmpty)
          'contextTiers': contextTiers.map((tier) => tier.toJson()).toList(),
        if (timeRules.isNotEmpty)
          'timeRules': timeRules.map((rule) => rule.toJson()).toList(),
        if (tierMode != AiContextTierMode.wholeRequest)
          'tierMode': tierMode.name,
        if (priority != 0) 'priority': priority,
        if (sourceUrl != null) 'sourceUrl': sourceUrl,
        if (checkedAt != null) 'checkedAt': checkedAt,
        if (notes != null) 'notes': notes,
      };
}

/// Matches an exact model name or a `*` wildcard pattern (case-insensitive).
/// Model ids with a vendor prefix (`vendor/model`) also match by their last
/// segment.
bool aiModelMatches(String pattern, String model) {
  final p = pattern.trim().toLowerCase();
  final m = model.trim().toLowerCase();
  if (p.isEmpty || m.isEmpty) return false;
  bool wildcard(String pat, String value) {
    if (!pat.contains('*')) return pat == value;
    final regex = RegExp(
        '^${pat.split('*').map(RegExp.escape).join('.*')}\$');
    return regex.hasMatch(value);
  }

  if (wildcard(p, m)) return true;
  final lastSegment = m.contains('/') ? m.substring(m.lastIndexOf('/') + 1) : m;
  return lastSegment != m && wildcard(p, lastSegment);
}

class AiCostLine {
  const AiCostLine({
    required this.category,
    required this.label,
    required this.tokens,
    required this.unitPricePerMillion,
    required this.cost,
  });

  /// One of `input`, `cacheRead`, `cacheWrite`, `output`, `reasoning`.
  final String category;

  /// `input`/`output`/`reasoning`, or the TTL label for cache writes.
  final String label;
  final int tokens;
  final double unitPricePerMillion;
  final double cost;

  factory AiCostLine.fromJson(Map<String, dynamic> json) {
    double asDouble(Object? value) =>
        value is num ? value.toDouble() : double.tryParse('$value') ?? 0;
    int asInt(Object? value) =>
        value is num ? value.toInt() : int.tryParse('$value') ?? 0;
    return AiCostLine(
      category: json['category']?.toString() ?? '',
      label: json['label']?.toString() ?? '',
      tokens: asInt(json['tokens']),
      unitPricePerMillion: asDouble(json['unitPricePerMillion']),
      cost: asDouble(json['cost']),
    );
  }

  Map<String, dynamic> toJson() => {
        'category': category,
        'label': label,
        'tokens': tokens,
        'unitPricePerMillion': unitPricePerMillion,
        'cost': cost,
      };
}

/// Cost breakdown for one model request.
class AiRequestCost {
  const AiRequestCost({
    required this.lines,
    required this.total,
    required this.currency,
    required this.ruleId,
    required this.ruleName,
    required this.ruleSource,
    this.ruleSourceLabel,
    this.tierLabel,
    this.timeLabel,
    this.multiplier,
  });

  final List<AiCostLine> lines;
  final double total;
  final String currency;
  final String ruleId;
  final String ruleName;
  final String ruleSource;
  final String? ruleSourceLabel;
  final String? tierLabel;
  final String? timeLabel;
  final double? multiplier;

  factory AiRequestCost.fromJson(Map<String, dynamic> json) {
    double asDouble(Object? value) =>
        value is num ? value.toDouble() : double.tryParse('$value') ?? 0;
    final lines = <AiCostLine>[];
    final rawLines = json['lines'];
    if (rawLines is List) {
      for (final item in rawLines) {
        if (item is Map) {
          lines.add(AiCostLine.fromJson(Map<String, dynamic>.from(item)));
        }
      }
    }
    return AiRequestCost(
      lines: List.unmodifiable(lines),
      total: asDouble(json['total']),
      currency: json['currency']?.toString() ?? 'CNY',
      ruleId: json['ruleId']?.toString() ?? '',
      ruleName: json['ruleName']?.toString() ?? '',
      ruleSource: json['ruleSource']?.toString() ?? 'builtin',
      ruleSourceLabel: json['ruleSourceLabel']?.toString(),
      tierLabel: json['tierLabel']?.toString(),
      timeLabel: json['timeLabel']?.toString(),
      multiplier: json['multiplier'] == null
          ? null
          : asDouble(json['multiplier']),
    );
  }

  Map<String, dynamic> toJson() => {
        'lines': lines.map((line) => line.toJson()).toList(growable: false),
        'total': total,
        'currency': currency,
        'ruleId': ruleId,
        'ruleName': ruleName,
        'ruleSource': ruleSource,
        if (ruleSourceLabel != null) 'ruleSourceLabel': ruleSourceLabel,
        if (tierLabel != null) 'tierLabel': tierLabel,
        if (timeLabel != null) 'timeLabel': timeLabel,
        if (multiplier != null) 'multiplier': multiplier,
      };
}

class AiPricingEngine {
  const AiPricingEngine();

  AiPricingRule? resolveRule({
    required String providerId,
    required String protocol,
    required String model,
    String? baseUrl,
    String? preferredRuleId,
    List<AiPricingRule> pluginRules = const [],
    AiModelPricing? customPricing,
    List<AiPricingRule> builtinRules = const [],
  }) {
    if (customPricing != null && customPricing.isConfigured) {
      return AiPricingRule(
        id: 'custom:$providerId:$model',
        name: 'custom',
        source: AiPricingSource.custom,
        currency: customPricing.currency.toUpperCase(),
        modelPatterns: [model],
        providerId: providerId,
        basePricing: AiTokenPricing(
          inputPerMillion: customPricing.inputPerMillion ?? 0,
          outputPerMillion: customPricing.outputPerMillion ?? 0,
        ),
      );
    }
    if (preferredRuleId != null && preferredRuleId.trim().isNotEmpty) {
      final wanted = preferredRuleId.trim();
      for (final rule in [...pluginRules, ...builtinRules]) {
        if (rule.id == wanted) return rule;
      }
    }
    AiPricingRule? bestFrom(List<AiPricingRule> rules) {
      final candidates = rules
          .where((rule) => rule.matchesRequest(
                providerId: providerId,
                protocol: protocol,
                model: model,
                baseUrl: baseUrl,
              ))
          .toList();
      if (candidates.isEmpty) return null;
      candidates.sort((a, b) {
        final scoreA = a.specificityFor(model, baseUrl: baseUrl);
        final scoreB = b.specificityFor(model, baseUrl: baseUrl);
        if (scoreA != scoreB) return scoreB.compareTo(scoreA);
        if (a.priority != b.priority) return b.priority.compareTo(a.priority);
        return a.id.compareTo(b.id);
      });
      return candidates.first;
    }

    return bestFrom(pluginRules) ?? bestFrom(builtinRules);
  }

  AiRequestCost? price({
    required AiTokenBreakdown tokens,
    required DateTime requestTime,
    required AiPricingRule rule,
  }) {
    if (!rule.basePricing.hasAnyPrice &&
        rule.contextTiers.every((tier) => !tier.pricing.hasAnyPrice)) {
      return null;
    }
    if (rule.tierMode == AiContextTierMode.progressive &&
        rule.contextTiers.isNotEmpty) {
      return _priceProgressive(tokens, requestTime, rule);
    }
    final selection = _selectWholeRequestTier(tokens, rule);
    var pricing = selection.pricing;
    String? timeLabel;
    double? multiplier;
    for (final timeRule in rule.timeRules) {
      if (!timeRule.matches(requestTime)) continue;
      timeLabel = timeRule.name;
      if (timeRule.pricing != null) {
        pricing = timeRule.pricing!;
      } else if (timeRule.multiplier != 1.0) {
        multiplier = timeRule.multiplier;
        pricing = pricing.scaled(timeRule.multiplier);
      }
      break;
    }
    final lines = _linesFor(tokens, pricing);
    return AiRequestCost(
      lines: List.unmodifiable(lines),
      total: lines.fold<double>(0, (sum, line) => sum + line.cost),
      currency: rule.currency,
      ruleId: rule.id,
      ruleName: rule.name,
      ruleSource: rule.sourceCode,
      ruleSourceLabel: rule.sourceLabel,
      tierLabel: selection.label,
      timeLabel: timeLabel,
      multiplier: multiplier,
    );
  }

  ({AiTokenPricing pricing, String? label}) _selectWholeRequestTier(
    AiTokenBreakdown tokens,
    AiPricingRule rule,
  ) {
    var pricing = rule.basePricing;
    String? label;
    final tiers = [...rule.contextTiers]
      ..sort((a, b) => a.thresholdTokens.compareTo(b.thresholdTokens));
    for (final tier in tiers) {
      if (tokens.inputTotal >= tier.thresholdTokens) {
        pricing = tier.pricing;
        label = '> ${tier.thresholdTokens}';
      }
    }
    return (pricing: pricing, label: label);
  }

  AiRequestCost? _priceProgressive(
    AiTokenBreakdown tokens,
    DateTime requestTime,
    AiPricingRule rule,
  ) {
    final sortedTiers = [...rule.contextTiers]
      ..sort((a, b) => a.thresholdTokens.compareTo(b.thresholdTokens));
    final tiers = <({int threshold, AiTokenPricing pricing})>[
      (threshold: 0, pricing: rule.basePricing),
      for (final tier in sortedTiers)
        (threshold: tier.thresholdTokens, pricing: tier.pricing),
    ];
    var multiplier = 1.0;
    String? timeLabel;
    AiTokenPricing? timePricing;
    for (final timeRule in rule.timeRules) {
      if (!timeRule.matches(requestTime)) continue;
      timeLabel = timeRule.name;
      if (timeRule.pricing != null) {
        timePricing = timeRule.pricing;
      } else {
        multiplier = timeRule.multiplier;
      }
      break;
    }

    AiTokenPricing applyTime(AiTokenPricing pricing) =>
        timePricing ?? pricing.scaled(multiplier);

    final lines = <AiCostLine>[];
    final inputTotal = tokens.inputTotal;
    final selected =
        _selectWholeRequestTier(tokens, rule).pricing;
    final outputPricing = applyTime(selected);
    void add(String category, String label, int count, double unit) {
      if (count <= 0 || unit <= 0) return;
      lines.add(AiCostLine(
        category: category,
        label: label,
        tokens: count,
        unitPricePerMillion: unit,
        cost: count / 1000000 * unit,
      ));
    }

    final segments = <({int start, int end, AiTokenPricing pricing})>[];
    if (inputTotal > 0) {
      for (var i = 0; i < tiers.length; i++) {
        final start = tiers[i].threshold;
        if (start >= inputTotal) break;
        final next =
            i + 1 < tiers.length ? tiers[i + 1].threshold : inputTotal;
        final end = math.min(next, inputTotal);
        if (end > start) {
          segments.add((
            start: start,
            end: end,
            pricing: applyTime(tiers[i].pricing),
          ));
        }
      }
      void allocate(String category, String label, int count, double Function(AiTokenPricing) unitOf) {
        if (count <= 0) return;
        var assigned = 0;
        for (var i = 0; i < segments.length; i++) {
          final segment = segments[i];
          final isLast = i == segments.length - 1;
          final length = segment.end - segment.start;
          final part = isLast
              ? count - assigned
              : (count * length / inputTotal).round();
          final tokensInSegment = math.max(0, math.min(part, count - assigned));
          assigned += tokensInSegment;
          add(category, label, tokensInSegment, unitOf(segment.pricing));
        }
        if (assigned < count && segments.isNotEmpty) {
          add(category, label, count - assigned,
              unitOf(segments.last.pricing));
        }
      }

      allocate('input', 'input', tokens.uncachedInputTokens,
          (pricing) => pricing.inputPerMillion);
      allocate('cacheRead', 'cacheRead', tokens.cacheReadTokens,
          (pricing) => pricing.cacheReadPrice());
      for (final entry in tokens.cacheWriteTokens.entries) {
        allocate('cacheWrite', entry.key, entry.value,
            (pricing) => pricing.cacheWritePrice(entry.key));
      }
    }
    add('output', 'output', tokens.outputTokens,
        outputPricing.outputPerMillion);
    add('reasoning', 'reasoning', tokens.reasoningTokens,
        outputPricing.reasoningPrice());

    return AiRequestCost(
      lines: List.unmodifiable(lines),
      total: lines.fold<double>(0, (sum, line) => sum + line.cost),
      currency: rule.currency,
      ruleId: rule.id,
      ruleName: rule.name,
      ruleSource: rule.sourceCode,
      ruleSourceLabel: rule.sourceLabel,
      tierLabel: inputTotal > 0
          ? '≤ ${segments.isEmpty ? inputTotal : segments.last.end}'
          : null,
      timeLabel: timeLabel,
      multiplier: timePricing == null && multiplier != 1.0 ? multiplier : null,
    );
  }

  List<AiCostLine> _linesFor(AiTokenBreakdown tokens, AiTokenPricing pricing) {
    final lines = <AiCostLine>[];
    void add(String category, String label, int count, double unit) {
      if (count <= 0) return;
      lines.add(AiCostLine(
        category: category,
        label: label,
        tokens: count,
        unitPricePerMillion: unit,
        cost: count / 1000000 * unit,
      ));
    }

    add('input', 'input', tokens.uncachedInputTokens, pricing.inputPerMillion);
    add('cacheRead', 'cacheRead', tokens.cacheReadTokens,
        pricing.cacheReadPrice());
    for (final entry in tokens.cacheWriteTokens.entries) {
      add('cacheWrite', entry.key, entry.value,
          pricing.cacheWritePrice(entry.key));
    }
    add('output', 'output', tokens.outputTokens, pricing.outputPerMillion);
    add('reasoning', 'reasoning', tokens.reasoningTokens,
        pricing.reasoningPrice());
    return lines;
  }
}

String? _hostOf(String? baseUrl) {
  final text = baseUrl?.trim() ?? '';
  if (text.isEmpty) return null;
  final uri = Uri.tryParse(text.contains('://') ? text : 'https://$text');
  final host = uri?.host;
  if (host == null || host.isEmpty) return null;
  return host.toLowerCase();
}
