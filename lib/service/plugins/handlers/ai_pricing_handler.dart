import 'package:modu_reader/models/plugin_manifest.dart';
import 'package:modu_reader/models/plugin_state.dart';
import 'package:modu_reader/service/ai/ai_pricing.dart';
import 'package:modu_reader/service/ai/ai_pricing_registry.dart';
import 'package:modu_reader/service/plugins/plugin_contribution_handler.dart';

/// Registers declarative AI pricing rules contributed by enabled plugins.
///
/// Rules are plain data interpreted by the host's pricing engine; no plugin
/// code runs and nothing is persisted. Disabling, removing or updating a
/// plugin rebuilds the registry through the normal contribution lifecycle.
class AiPricingContributionHandler implements PluginContributionHandler {
  AiPricingContributionHandler({AiPricingRegistry? registry})
      : _registry = registry ?? AiPricingRegistry.instance;

  final AiPricingRegistry _registry;

  @override
  String get kind => kAiPricingContributionKind;

  @override
  Set<String> get requiredCapabilities => const {kAiPricingCapability};

  /// Rules live in an in-memory registry and are rebuilt on every start.
  @override
  bool get runtimeOnly => true;

  /// Runtime-only rules are rebuilt from enabled manifests on every start, so
  /// there is nothing persistent to probe.
  @override
  bool isApplied(AppliedContribution applied) => true;

  List<AiPricingRule> _parse(
    PluginManifest manifest,
    List<PluginContribution> contributions,
  ) {
    if (!manifest.capabilities.containsAll(requiredCapabilities)) {
      throw PluginInstallError(
          PluginErrorCode.capabilityUnavailable,
          "Plugin adds AI pricing rules but does not declare '$kAiPricingCapability'.");
    }
    final rules = <AiPricingRule>[];
    final ids = <String>{};
    final pluginName = manifest.name.resolve(null);
    for (final contribution in contributions) {
      if (contribution is! AiPricingContribution) {
        throw PluginInstallError(PluginErrorCode.invalidContribution,
            "Contribution '${contribution.id}' is not a valid pricing contribution.");
      }
      final sourceLabel = contribution.name?.resolve(null) ?? pluginName;
      for (var i = 0; i < contribution.rules.length; i++) {
        try {
          final rule = AiPricingRule.fromPluginJson(
            contribution.rules[i],
            pluginId: manifest.id,
            pluginName: sourceLabel,
            contributionId: contribution.id,
            index: i,
          );
          if (!ids.add(rule.id)) {
            throw const FormatException('duplicate rule id');
          }
          rules.add(rule);
        } on FormatException catch (error) {
          throw PluginInstallError(PluginErrorCode.invalidContribution,
              "contributes[${contribution.index}].rules[$i]: ${error.message}");
        }
      }
    }
    return rules;
  }

  @override
  void validate(
      PluginManifest manifest, List<PluginContribution> contributions) {
    _parse(manifest, contributions);
  }

  @override
  Future<List<AppliedContribution>> apply(
      PluginManifest manifest, List<PluginContribution> contributions) async {
    final rules = _parse(manifest, contributions);
    _registry.registerPluginRules(manifest.id, rules);
    return [
      for (final contribution in contributions)
        AppliedContribution(
          kind: kind,
          id: '${manifest.id}/${contribution.id}',
          contentSha256: '',
        ),
    ];
  }

  @override
  Future<void> remove(List<AppliedContribution> applied) async {
    final pluginIds = <String>{};
    for (final entry in applied) {
      if (entry.kind != kind) continue;
      final slash = entry.id.indexOf('/');
      if (slash > 0) pluginIds.add(entry.id.substring(0, slash));
    }
    for (final pluginId in pluginIds) {
      _registry.unregisterPlugin(pluginId);
    }
  }
}
