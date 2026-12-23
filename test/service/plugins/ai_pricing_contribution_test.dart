import 'package:flutter_test/flutter_test.dart';
import 'package:modu_reader/models/plugin_manifest.dart';
import 'package:modu_reader/models/plugin_permissions.dart';
import 'package:modu_reader/service/ai/ai_pricing.dart';
import 'package:modu_reader/service/ai/ai_pricing_registry.dart';
import 'package:modu_reader/service/plugins/handlers/ai_pricing_handler.dart';
import 'package:modu_reader/service/plugins/plugin_contributions.dart';

import 'plugin_test_utils.dart';

Map<String, Object?> _pricingContribution({
  List<Map<String, Object?>>? rules,
}) {
  return {
    'kind': 'ai:pricing',
    'schema': 1,
    'id': 'rules',
    'name': {'en': 'Example model pricing'},
    'rules': rules ??
        [
          {
            'id': 'demo-model',
            'name': 'Demo model',
            'currency': 'USD',
            'match': {
              'models': ['demo-model'],
            },
            'pricing': {
              'inputPerMillion': 1.0,
              'cacheReadPerMillion': 0.5,
              'cacheWritePerMillion': 1.25,
              'cacheWriteTtlPerMillion': {'5m': 1.25, '1h': 2.0},
              'outputPerMillion': 4.0,
            },
            'timeRules': [
              {
                'name': 'Night',
                'utcOffsetMinutes': 480,
                'startMinute': 1320,
                'endMinute': 360,
                'multiplier': 0.5,
              }
            ],
          }
        ],
  };
}

PluginManifest _manifest({
  List<String> capabilities = const ['ai:pricing'],
  List<Map<String, Object?>>? contributes,
}) {
  return PluginManifest.parse(manifestJson(
    id: 'com.example.pricing',
    capabilities: capabilities,
    contributes: contributes ?? [_pricingContribution()],
  ));
}

void main() {
  test('manifest parses ai:pricing contributions as declarative data', () {
    final manifest = _manifest();
    expect(manifest.contributions.single, isA<AiPricingContribution>());
    final contribution = manifest.contributions.single as AiPricingContribution;
    expect(contribution.rules, hasLength(1));
    expect(contribution.name?.resolve('en'), 'Example model pricing');
    expect(manifest.capabilities, contains('ai:pricing'));
  });

  test('pricing contributions require the ai:pricing capability', () {
    final manifest = _manifest(capabilities: const []);
    final handler = AiPricingContributionHandler(registry: AiPricingRegistry());
    expect(
      () => handler.validate(manifest, manifest.contributions),
      throwsA(isA<PluginInstallError>()
          .having((error) => error.code, 'code', PluginErrorCode.capabilityUnavailable)),
    );
  });

  test('invalid rules are rejected at validation time', () {
    final manifest = _manifest(contributes: [
      _pricingContribution(rules: [
        {
          'id': 'bad',
          'match': {'models': <String>[]},
          'pricing': {'inputPerMillion': 1},
        }
      ]),
    ]);
    final handler = AiPricingContributionHandler(registry: AiPricingRegistry());
    expect(
      () => handler.validate(manifest, manifest.contributions),
      throwsA(isA<PluginInstallError>()
          .having((error) => error.code, 'code', PluginErrorCode.invalidContribution)),
    );
  });

  test('rejects contributions above the per-contribution rule limit', () {
    final rawRules = List.generate(
      33,
      (i) => {
        'id': 'r$i',
        'match': {'models': ['m']},
        'pricing': {'inputPerMillion': 1},
      },
    );
    expect(
      () => _manifest(contributes: [_pricingContribution(rules: rawRules)]),
      throwsA(isA<PluginInstallError>()),
    );
  });

  test('handler registers runtime-only rules and removes them on disable',
      () async {
    final registry = AiPricingRegistry();
    final handler = AiPricingContributionHandler(registry: registry);
    expect(handler.runtimeOnly, isTrue);
    final manifest = _manifest();
    final applied = await handler.apply(manifest, manifest.contributions);
    expect(applied, hasLength(1));
    expect(applied.single.kind, 'ai:pricing');
    expect(registry.pluginRules, hasLength(1));
    final rule = registry.pluginRules.single;
    expect(rule.id, 'plugin:com.example.pricing:rules:demo-model');
    expect(rule.source, AiPricingSource.plugin);
    expect(rule.sourceLabel, 'Example model pricing');
    expect(rule.currency, 'USD');
    expect(rule.basePricing.cacheReadPerMillion, 0.5);
    expect(rule.timeRules.single.multiplier, 0.5);

    await handler.remove(applied);
    expect(registry.pluginRules, isEmpty);
  });

  test('standard contributions registry includes the pricing handler', () {
    final registry = PluginContributions.standard().registry;
    expect(registry.forKind('ai:pricing'), isA<AiPricingContributionHandler>());
    expect(pluginPermissionSpec('ai:pricing')?.isRuntime, isFalse);
    expect(kPluginPermissions.any((spec) => spec.token == 'ai:pricing'), isTrue);
  });
}
