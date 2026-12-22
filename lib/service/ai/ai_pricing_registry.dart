import 'package:flutter/foundation.dart';
import 'package:modu_reader/service/ai/ai_pricing.dart';

/// Holds runtime-only pricing rules contributed by enabled plugins.
///
/// The registry is rebuilt from enabled plugin manifests on every start, so it
/// is intentionally not persisted. Built-in rules and the provider's custom
/// price are handled separately by [AiPricingEngine].
class AiPricingRegistry extends ChangeNotifier {
  AiPricingRegistry();

  static final AiPricingRegistry instance = AiPricingRegistry();

  final Map<String, List<AiPricingRule>> _pluginRules = {};

  List<AiPricingRule> get pluginRules => List.unmodifiable([
        for (final rules in _pluginRules.values) ...rules,
      ]);

  List<AiPricingRule> rulesForPlugin(String pluginId) =>
      List.unmodifiable(_pluginRules[pluginId] ?? const []);

  void registerPluginRules(String pluginId, List<AiPricingRule> rules) {
    _pluginRules[pluginId] = List.unmodifiable(rules);
    notifyListeners();
  }

  void unregisterPlugin(String pluginId) {
    if (_pluginRules.remove(pluginId) != null) notifyListeners();
  }

  @visibleForTesting
  void resetForTest() {
    _pluginRules.clear();
  }
}
