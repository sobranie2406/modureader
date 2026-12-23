import 'package:flutter_test/flutter_test.dart';
import 'package:modu_reader/models/ai_provider.dart';
import 'package:modu_reader/service/ai/ai_builtin_pricing.dart';
import 'package:modu_reader/service/ai/ai_pricing.dart';
import 'package:modu_reader/service/ai/ai_provider_usage.dart';
import 'package:modu_reader/service/ai/ai_usage_collector.dart';

AiTokenBreakdown _tokens({
  int uncached = 0,
  int cacheRead = 0,
  Map<String, int> writes = const {},
  int output = 0,
  int reasoning = 0,
}) {
  return AiTokenBreakdown(
    uncachedInputTokens: uncached,
    cacheReadTokens: cacheRead,
    cacheWriteTokens: writes,
    outputTokens: output,
    reasoningTokens: reasoning,
    totalTokens: uncached +
        cacheRead +
        writes.values.fold<int>(0, (sum, value) => sum + value) +
        output +
        reasoning,
  );
}

AiPricingRule _builtin(String id) =>
    aiBuiltinPricingRules.firstWhere((rule) => rule.id == id);

AiPricingRule _pluginRule({
  String id = 'plugin:demo:rules:model',
  String? providerId,
  String? protocol,
  List<String> models = const ['demo-model'],
  AiTokenPricing basePricing = const AiTokenPricing(
    inputPerMillion: 10,
    outputPerMillion: 20,
  ),
  List<AiContextTier> contextTiers = const [],
  List<AiTimeRule> timeRules = const [],
  AiContextTierMode tierMode = AiContextTierMode.wholeRequest,
  int priority = 0,
}) {
  return AiPricingRule(
    id: id,
    name: 'Demo plugin rule',
    source: AiPricingSource.plugin,
    sourceLabel: 'Demo plugin',
    currency: 'USD',
    modelPatterns: models,
    basePricing: basePricing,
    providerId: providerId,
    protocol: protocol,
    contextTiers: contextTiers,
    timeRules: timeRules,
    tierMode: tierMode,
    priority: priority,
  );
}

void main() {
  const engine = AiPricingEngine();

  group('aiModelMatches', () {
    test('matches exact names, wildcards and vendor-prefixed ids', () {
      expect(aiModelMatches('gpt-6.2-sol', 'GPT-6.2-Sol'), isTrue);
      expect(aiModelMatches('claude-sonnet-5-5*', 'claude-sonnet-5-5-20260101'),
          isTrue);
      expect(aiModelMatches('gpt-6.2-sol', 'openai/gpt-6.2-sol'), isTrue);
      expect(aiModelMatches('gpt-6.2-sol', 'gpt-6.2-sol-transcribe'), isFalse);
      expect(aiModelMatches('gemini-4-neon', 'gemini-4-neon-lite'),
          isFalse);
      expect(aiModelMatches('', 'model'), isFalse);
    });
  });

  group('rule resolution', () {
    test('matches built-in rules by model id and alias', () {
      expect(
        engine
            .resolveRule(
              providerId: 'deepseek',
              protocol: 'openai',
              model: 'deepseek-v4-flash',
              builtinRules: aiBuiltinPricingRules,
            )
            ?.id,
        'builtin:deepseek-flash',
      );
      expect(
        engine
            .resolveRule(
              providerId: 'deepseek',
              protocol: 'openai',
              model: 'deepseek-flash',
              builtinRules: aiBuiltinPricingRules,
            )
            ?.id,
        'builtin:deepseek-flash',
      );
      expect(
        engine
            .resolveRule(
              providerId: 'openrouter',
              protocol: 'openai',
              model: 'openai/gpt-6.2-sol',
              builtinRules: aiBuiltinPricingRules,
            )
            ?.id,
        'builtin:gpt-6.2-sol',
      );
      expect(
        engine.resolveRule(
          providerId: 'custom',
          protocol: 'openai',
          model: 'unknown-model',
          builtinRules: aiBuiltinPricingRules,
        ),
        isNull,
      );
    });

    test('custom price beats plugin and built-in rules', () {
      final rule = engine.resolveRule(
        providerId: 'deepseek',
        protocol: 'openai',
        model: 'deepseek-v4-flash',
        pluginRules: [_pluginRule(models: ['deepseek-v4-flash'])],
        builtinRules: aiBuiltinPricingRules,
        customPricing: const AiModelPricing(
          inputPerMillion: 99,
          outputPerMillion: 199,
          currency: 'USD',
        ),
      );
      expect(rule?.source, AiPricingSource.custom);
      expect(rule?.currency, 'USD');
      expect(rule?.basePricing.inputPerMillion, 99);
      expect(rule?.basePricing.outputPerMillion, 199);
    });

    test('plugin rules beat built-in rules and more specific rules win', () {
      final generic = _pluginRule(id: 'plugin:demo:rules:generic', models: ['*']);
      final specific = _pluginRule(
        id: 'plugin:demo:rules:specific',
        providerId: 'openrouter',
        protocol: 'openai',
        models: ['gpt-6.2-sol'],
      );
      final rule = engine.resolveRule(
        providerId: 'openrouter',
        protocol: 'openai',
        model: 'openai/gpt-6.2-sol',
        pluginRules: [generic, specific],
        builtinRules: aiBuiltinPricingRules,
      );
      expect(rule?.id, 'plugin:demo:rules:specific');
    });

    test('priority breaks ties between equally specific plugin rules', () {
      final low = _pluginRule(id: 'plugin:demo:rules:a', priority: 1);
      final high = _pluginRule(id: 'plugin:demo:rules:b', priority: 5);
      final rule = engine.resolveRule(
        providerId: 'p',
        protocol: 'openai',
        model: 'demo-model',
        pluginRules: [low, high],
        builtinRules: aiBuiltinPricingRules,
      );
      expect(rule?.id, 'plugin:demo:rules:b');
    });

    test('host-scoped Bailian rules win over official DeepSeek rules', () {
      const bailian =
          'https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions';
      expect(
        engine
            .resolveRule(
              providerId: 'openai',
              protocol: 'openai',
              model: 'deepseek-v4-pro',
              baseUrl: bailian,
              builtinRules: aiBuiltinPricingRules,
            )
            ?.id,
        'builtin:bailian-deepseek-v4-pro',
      );
      expect(
        engine
            .resolveRule(
              providerId: 'deepseek',
              protocol: 'openai',
              model: 'deepseek-v4-pro',
              baseUrl: 'https://api.deepseek.com/v1/chat/completions',
              builtinRules: aiBuiltinPricingRules,
            )
            ?.id,
        'builtin:deepseek-v4-pro',
      );
      expect(
        engine
            .resolveRule(
              providerId: 'openai',
              protocol: 'openai',
              model: 'deepseek-v4.1-flash-1214',
              baseUrl: bailian,
              builtinRules: aiBuiltinPricingRules,
            )
            ?.id,
        'builtin:bailian-deepseek-v4.1-flash',
      );
      expect(
        engine.resolveRule(
          providerId: 'custom',
          protocol: 'openai',
          model: 'deepseek-v4.1-flash',
          baseUrl: 'https://example.test/v1',
          builtinRules: aiBuiltinPricingRules,
        ),
        isNull,
      );
    });

    test('preferred rule overrides auto matching but custom price wins', () {
      final manual = engine.resolveRule(
        providerId: 'deepseek',
        protocol: 'openai',
        model: 'deepseek-flash',
        preferredRuleId: 'builtin:gpt-6.2-sol',
        builtinRules: aiBuiltinPricingRules,
      );
      expect(manual?.id, 'builtin:gpt-6.2-sol');
      final fallback = engine.resolveRule(
        providerId: 'deepseek',
        protocol: 'openai',
        model: 'deepseek-flash',
        preferredRuleId: 'builtin:missing-rule',
        builtinRules: aiBuiltinPricingRules,
      );
      expect(fallback?.id, 'builtin:deepseek-flash');
      final custom = engine.resolveRule(
        providerId: 'deepseek',
        protocol: 'openai',
        model: 'deepseek-flash',
        preferredRuleId: 'builtin:gpt-6.2-sol',
        builtinRules: aiBuiltinPricingRules,
        customPricing: const AiModelPricing(
          inputPerMillion: 99,
          outputPerMillion: 199,
          currency: 'USD',
        ),
      );
      expect(custom?.source, AiPricingSource.custom);
    });
  });

  group('pricing', () {
    test('bills input, cache read, cache writes by TTL and output separately',
        () {
      final cost = engine.price(
        tokens: _tokens(
          uncached: 1000000,
          cacheRead: 1000000,
          writes: {'5m': 1000000, '1h': 1000000},
          output: 1000000,
        ),
        requestTime: DateTime.utc(2026, 12, 22, 2),
        rule: _builtin('builtin:claude-sonnet-5-5'),
      )!;
      expect(cost.total, closeTo(2 + 0.10 + 2.50 + 4 + 10, 1e-9));
      expect(cost.currency, 'USD');
      expect(cost.ruleSource, 'builtin');
      expect(
        cost.lines.map((line) => line.category),
        containsAll(['input', 'cacheRead', 'cacheWrite', 'output']),
      );
      expect(
        cost.lines
            .where((line) => line.category == 'cacheWrite')
            .map((line) => line.label),
        containsAll(['5m', '1h']),
      );
    });

    test('DeepSeek peak, lunch off-peak, weekend, holiday and afternoon peak',
        () {
      final rule = _builtin('builtin:deepseek-flash');
      AiRequestCost at(DateTime utc) => engine.price(
            tokens: _tokens(uncached: 1000000, cacheRead: 1000000, output: 1000000),
            requestTime: utc,
            rule: rule,
          )!;

      // Beijing 2026-12-22 10:00 (Tuesday) = UTC 02:00: peak, 2x.
      var cost = at(DateTime.utc(2026, 12, 22, 2));
      expect(cost.total, closeTo(2 + 0.04 + 8, 1e-9));
      expect(cost.timeLabel, isNotNull);
      expect(cost.multiplier, 2.0);

      // Beijing 12:30 = UTC 04:30: lunch off-peak.
      cost = at(DateTime.utc(2026, 12, 22, 4, 30));
      expect(cost.total, closeTo(1 + 0.02 + 4, 1e-9));
      expect(cost.timeLabel, isNull);

      // Beijing Saturday 10:00 = UTC 02:00 on 2026-12-26: off-peak.
      expect(at(DateTime.utc(2026, 12, 26, 2)).total, closeTo(5.02, 1e-9));

      // Beijing 2027-10-01 10:00 (National Day, Friday): off-peak.
      expect(at(DateTime.utc(2027, 10, 1, 2)).total, closeTo(5.02, 1e-9));

      // Beijing Tuesday 15:00 = UTC 07:00: peak afternoon.
      expect(at(DateTime.utc(2026, 12, 22, 7)).total, closeTo(10.04, 1e-9));
    });

    test('Bailian DeepSeek Flash uses the aligned weekday peak window', () {
      final rule = _builtin('builtin:bailian-deepseek-v4.1-flash');
      AiRequestCost at(DateTime utc) => engine.price(
            tokens: _tokens(
                uncached: 1000000, cacheRead: 1000000, output: 1000000),
            requestTime: utc,
            rule: rule,
          )!;
      // Beijing 10:00 on a weekday: Bailian's peak window, 2x.
      var cost = at(DateTime.utc(2026, 12, 22, 2));
      expect(cost.total, closeTo(2 + 0.04 + 8, 1e-9));
      expect(cost.multiplier, 2.0);
      // Beijing 23:00: off-peak.
      cost = at(DateTime.utc(2026, 12, 22, 15));
      expect(cost.total, closeTo(1 + 0.02 + 4, 1e-9));
      expect(cost.timeLabel, isNull);
      // Beijing 13:00 (lunch) is off-peak since 2026-12-18.
      expect(at(DateTime.utc(2026, 12, 22, 5)).total, closeTo(5.02, 1e-9));
      // Weekends and public holidays are off-peak.
      expect(at(DateTime.utc(2026, 12, 26, 2)).total, closeTo(5.02, 1e-9));
      expect(at(DateTime.utc(2027, 10, 1, 2)).total, closeTo(5.02, 1e-9));
      // The afternoon window is still busy.
      expect(at(DateTime.utc(2026, 12, 22, 7)).total, closeTo(10.04, 1e-9));
    });

    test('Bailian DeepSeek V4 Pro bills cache hits at its own rate', () {
      final rule = _builtin('builtin:bailian-deepseek-v4-pro');
      final holiday = engine.price(
        tokens: _tokens(uncached: 1000000, cacheRead: 1000000, output: 1000000),
        requestTime: DateTime.utc(2027, 10, 1, 2),
        rule: rule,
      )!;
      // National Day 2027 (Friday) is off-peak: 4.5 + 0.45 + 13.5.
      expect(holiday.total, closeTo(4.5 + 0.45 + 13.5, 1e-9));
      final peak = engine.price(
        tokens: _tokens(uncached: 1000000, cacheRead: 1000000, output: 1000000),
        requestTime: DateTime.utc(2026, 12, 22, 2),
        rule: rule,
      )!;
      expect(peak.total, closeTo(9 + 0.9 + 27, 1e-9));
    });

    test('GPT-6.3 Astra switches the whole request above 272K input tokens',
        () {
      final rule = _builtin('builtin:gpt-6.3-astra');
      final shortCost = engine.price(
        tokens: _tokens(uncached: 200000, output: 1000000),
        requestTime: DateTime.utc(2026, 12, 22),
        rule: rule,
      )!;
      expect(shortCost.total, closeTo(200000 / 1000000 * 8.0 + 40, 1e-9));
      expect(shortCost.tierLabel, isNull);

      final longCost = engine.price(
        tokens: _tokens(
          uncached: 100001,
          cacheRead: 172000,
          output: 1000000,
        ),
        requestTime: DateTime.utc(2026, 12, 22),
        rule: rule,
      )!;
      // Input total is 272001 -> long tier applies to every input and output
      // token: 100001 * 16 + 172000 * 0.80 + 1M * 60.
      expect(
        longCost.total,
        closeTo(
          100001 / 1000000 * 16.0 + 172000 / 1000000 * 0.80 + 60,
          1e-9,
        ),
      );
      expect(longCost.tierLabel, isNotNull);
    });

    test('Claude Haiku 5.5 switches the whole request above 100K input tokens',
        () {
      final rule = _builtin('builtin:claude-haiku-5-5');
      final shortCost = engine.price(
        tokens: _tokens(uncached: 100000, output: 1000000),
        requestTime: DateTime.utc(2026, 12, 22),
        rule: rule,
      )!;
      expect(shortCost.total, closeTo(100000 / 1000000 * 0.10 + 0.50, 1e-9));
      expect(shortCost.tierLabel, isNull);

      final longCost = engine.price(
        tokens: _tokens(uncached: 100001, output: 1000000),
        requestTime: DateTime.utc(2026, 12, 22),
        rule: rule,
      )!;
      expect(longCost.total, closeTo(100001 / 1000000 * 0.50 + 2.50, 1e-9));
      expect(longCost.tierLabel, isNotNull);
    });

    test('Gemini thinking tokens are billed at output price without double count',
        () {
      final normalized = normalizeAiUsage(
        usage: const AiUsageSnapshot(
          promptTokens: 1000,
          completionTokens: 500,
          totalTokens: 1800,
          promptEstimated: false,
          completionEstimated: false,
          requestCount: 1,
        ),
        details: const AiProviderUsageDetails(
          cachedInputTokens: 400,
          reasoningTokens: 300,
        ),
        protocol: AiProtocol.gemini,
      );
      expect(normalized.uncachedInputTokens, 600);
      expect(normalized.cacheReadTokens, 400);
      expect(normalized.outputTokens, 500);
      expect(normalized.reasoningTokens, 300);
      final cost = engine.price(
        tokens: normalized,
        requestTime: DateTime.utc(2026, 12, 22),
        rule: _builtin('builtin:gemini-4-neon'),
      )!;
      // 600 * 3.00 + 400 * 0.15 + 500 * 15 + 300 * 15, per million.
      expect(
        cost.total,
        closeTo((600 * 3.00 + 400 * 0.15 + 800 * 15.00) / 1000000, 1e-12),
      );
    });

    test('OpenAI-style usage splits reasoning out of completion', () {
      final normalized = normalizeAiUsage(
        usage: const AiUsageSnapshot(
          promptTokens: 1000,
          completionTokens: 500,
          totalTokens: 1500,
          promptEstimated: false,
          completionEstimated: false,
          requestCount: 1,
        ),
        details: const AiProviderUsageDetails(
          cachedInputTokens: 400,
          reasoningTokens: 300,
        ),
        protocol: AiProtocol.openai,
      );
      expect(normalized.uncachedInputTokens, 600);
      expect(normalized.cacheReadTokens, 400);
      expect(normalized.outputTokens, 200);
      expect(normalized.reasoningTokens, 300);
      final cost = engine.price(
        tokens: normalized,
        requestTime: DateTime.utc(2026, 12, 22),
        rule: _builtin('builtin:gpt-6.2-sol'),
      )!;
      // 600*2.00 + 400*0.10 + (200+300)*10.00, per million.
      expect(
        cost.total,
        closeTo((600 * 2.00 + 400 * 0.10 + 500 * 10.00) / 1000000, 1e-12),
      );
    });

    test('Anthropic input_tokens is uncached and total includes cache tokens',
        () {
      final normalized = normalizeAiUsage(
        usage: const AiUsageSnapshot(
          promptTokens: 1000,
          completionTokens: 200,
          totalTokens: 1200,
          promptEstimated: false,
          completionEstimated: false,
          requestCount: 1,
        ),
        details: const AiProviderUsageDetails(
          cachedInputTokens: 300,
          cacheWriteTokens: {'5m': 100, '1h': 50},
          reasoningTokens: 80,
        ),
        protocol: AiProtocol.claude,
      );
      expect(normalized.uncachedInputTokens, 1000);
      expect(normalized.cacheReadTokens, 300);
      expect(normalized.cacheWriteTokens, {'5m': 100, '1h': 50});
      expect(normalized.outputTokens, 120);
      expect(normalized.reasoningTokens, 80);
      expect(normalized.totalTokens, 1000 + 300 + 150 + 200);
    });

    test('custom pricing falls back cache and reasoning to input/output prices',
        () {
      final rule = engine.resolveRule(
        providerId: 'custom',
        protocol: 'openai',
        model: 'demo-model',
        customPricing: const AiModelPricing(
          inputPerMillion: 2,
          outputPerMillion: 8,
          currency: 'CNY',
        ),
      )!;
      final cost = engine.price(
        tokens: _tokens(
          uncached: 1000000,
          cacheRead: 500000,
          writes: {'5m': 250000},
          output: 400000,
          reasoning: 100000,
        ),
        requestTime: DateTime.utc(2026, 12, 22),
        rule: rule,
      )!;
      // Input-class 1.75M * 2 + output-class 0.5M * 8 = 7.5 CNY.
      expect(cost.total, closeTo(1.75 * 2 + 0.5 * 8, 1e-9));
      expect(cost.ruleSource, 'custom');
    });

    test('progressive tier splits input across tiers and outputs at top tier',
        () {
      final rule = _pluginRule(
        tierMode: AiContextTierMode.progressive,
        basePricing: const AiTokenPricing(
          inputPerMillion: 1,
          outputPerMillion: 10,
        ),
        contextTiers: const [
          AiContextTier(
            thresholdTokens: 1000000,
            pricing: AiTokenPricing(
              inputPerMillion: 2,
              outputPerMillion: 20,
            ),
          ),
        ],
      );
      final cost = engine.price(
        tokens: _tokens(uncached: 2000000, output: 1000000),
        requestTime: DateTime.utc(2026, 12, 22),
        rule: rule,
      )!;
      // First 1M input at 1, next 1M input at 2, output at the top tier 20.
      expect(cost.total, closeTo(1 + 2 + 20, 1e-9));
      final inputLines =
          cost.lines.where((line) => line.category == 'input').toList();
      expect(inputLines, hasLength(2));
      expect(inputLines.first.tokens, 1000000);
      expect(inputLines.last.tokens, 1000000);
    });

    test('time rule with its own price table replaces base pricing', () {
      final rule = _pluginRule(
        basePricing: const AiTokenPricing(
          inputPerMillion: 10,
          outputPerMillion: 20,
        ),
        timeRules: const [
          AiTimeRule(
            name: 'Happy hour',
            utcOffsetMinutes: 0,
            daysOfWeek: {1, 2, 3, 4, 5},
            startMinute: 0,
            endMinute: 60,
            pricing: AiTokenPricing(
              inputPerMillion: 1,
              outputPerMillion: 2,
            ),
          ),
        ],
      );
      final inWindow = engine.price(
        tokens: _tokens(uncached: 1000000, output: 1000000),
        requestTime: DateTime.utc(2026, 12, 22, 0, 30),
        rule: rule,
      )!;
      expect(inWindow.total, closeTo(1 + 2, 1e-9));
      expect(inWindow.timeLabel, 'Happy hour');
      final outOfWindow = engine.price(
        tokens: _tokens(uncached: 1000000, output: 1000000),
        requestTime: DateTime.utc(2026, 12, 22, 1, 0),
        rule: rule,
      )!;
      expect(outOfWindow.total, closeTo(10 + 20, 1e-9));
      expect(outOfWindow.timeLabel, isNull);
    });
  });

  group('plugin rule parsing', () {
    test('parses a declarative rule with tiers and time windows', () {
      final rule = AiPricingRule.fromPluginJson(
        {
          'id': 'demo-model',
          'name': 'Demo model',
          'currency': 'usd',
          'match': {
            'providerId': 'openrouter',
            'protocol': 'openai',
            'hosts': ['dashscope.aliyuncs.com', '*.example.test'],
            'models': ['vendor/demo-model'],
          },
          'pricing': {
            'inputPerMillion': 1,
            'cacheReadPerMillion': 0.5,
            'cacheWritePerMillion': 1.25,
            'cacheWriteTtlPerMillion': {'5m': 1.25, '1h': 2},
            'outputPerMillion': 4,
            'reasoningPerMillion': 6,
          },
          'contextTiers': [
            {
              'thresholdTokens': 200000,
              'pricing': {'inputPerMillion': 2, 'outputPerMillion': 6},
            }
          ],
          'timeRules': [
            {
              'name': 'Night',
              'utcOffsetMinutes': 480,
              'daysOfWeek': [1, 2, 3, 4, 5],
              'startMinute': 1320,
              'endMinute': 360,
              'multiplier': 0.5,
              'holidays': ['2027-01-01'],
            }
          ],
          'priority': 3,
          'sourceUrl': 'https://example.test/pricing',
          'checkedAt': '2026-12-22',
        },
        pluginId: 'com.example.pricing',
        pluginName: 'Example Pricing',
        contributionId: 'models',
        index: 0,
      );
      expect(rule.id, 'plugin:com.example.pricing:models:demo-model');
      expect(rule.source, AiPricingSource.plugin);
      expect(rule.sourceLabel, 'Example Pricing');
      expect(rule.currency, 'USD');
      expect(rule.providerId, 'openrouter');
      expect(rule.hosts, ['dashscope.aliyuncs.com', '*.example.test']);
      expect(rule.modelPatterns, ['vendor/demo-model']);
      expect(rule.basePricing.cacheWriteTtlPerMillion['1h'], 2);
      expect(rule.contextTiers.single.thresholdTokens, 200000);
      final night = rule.timeRules.single;
      expect(night.matches(DateTime.utc(2026, 12, 22, 16, 30)), isTrue);
      expect(night.matches(DateTime.utc(2026, 12, 22, 8, 0)), isFalse);
      expect(rule.priority, 3);
    });

    test('rejects invalid plugin rules', () {
      Map<String, dynamic> base() => {
            'id': 'demo',
            'match': {
              'models': ['demo-model'],
            },
            'pricing': {'inputPerMillion': 1, 'outputPerMillion': 2},
          };
      AiPricingRule parse(Map<String, dynamic> json) =>
          AiPricingRule.fromPluginJson(
            json,
            pluginId: 'com.example',
            pluginName: 'Example',
            contributionId: 'rules',
            index: 0,
          );

      expect(() => parse({...base(), 'id': 'bad id'}),
          throwsA(isA<FormatException>()));
      expect(
          () => parse({
                ...base(),
                'match': {'models': <String>[]},
              }),
          throwsA(isA<FormatException>()));
      expect(
          () => parse({
                ...base(),
                'match': {
                  'models': ['demo-model'],
                  'hosts': <String>[],
                },
              }),
          throwsA(isA<FormatException>()));
      expect(
          () => parse({
                ...base(),
                'match': {
                  'models': ['demo-model'],
                  'hosts': [''],
                },
              }),
          throwsA(isA<FormatException>()));
      expect(
          () => parse({
                ...base(),
                'pricing': {'inputPerMillion': -1, 'outputPerMillion': 2},
              }),
          throwsA(isA<FormatException>()));
      expect(
          () => parse({
                ...base(),
                'pricing': {'inputPerMillion': 0, 'outputPerMillion': 0},
              }),
          throwsA(isA<FormatException>()));
      expect(
          () => parse({
                ...base(),
                'timeRules': [
                  {
                    'name': 'Bad',
                    'startMinute': 0,
                    'endMinute': 60,
                    'daysOfWeek': [0],
                  }
                ],
              }),
          throwsA(isA<FormatException>()));
      expect(
          () => parse({
                ...base(),
                'contextTiers': [
                  {'thresholdTokens': 100, 'pricing': {'inputPerMillion': 1}},
                ],
                'tierMode': 'progressive',
              }),
          returnsNormally);
    });
  });
}
