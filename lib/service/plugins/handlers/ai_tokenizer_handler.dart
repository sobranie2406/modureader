import 'package:modu_reader/models/plugin_manifest.dart';
import 'package:modu_reader/models/plugin_state.dart';
import 'package:modu_reader/service/ai/ai_tokenizer_registry.dart';
import 'package:modu_reader/service/plugins/plugin_contribution_handler.dart';
import 'package:modu_reader/service/plugins/plugin_paths.dart';
import 'package:path/path.dart' as p;

/// Registers declarative model-to-tokenizer mappings contributed by enabled
/// plugins. Vocabulary files are read by the host's tokenizer engine; no plugin
/// code runs during estimation. Disabling, removing or updating a plugin
/// rebuilds the registry through the normal contribution lifecycle.
class AiTokenizerContributionHandler implements PluginContributionHandler {
  AiTokenizerContributionHandler({
    AiTokenizerRegistry? registry,
    PluginPaths? paths,
  })  : _registry = registry ?? AiTokenizerRegistry.instance,
        _paths = paths ?? PluginPaths();

  final AiTokenizerRegistry _registry;
  final PluginPaths _paths;

  @override
  String get kind => kAiTokenizerContributionKind;

  @override
  Set<String> get requiredCapabilities => const {kAiTokenizerCapability};

  @override
  bool get runtimeOnly => true;

  @override
  bool isApplied(AppliedContribution applied) => true;

  static const int _maxNameLength = 80;
  static const int _maxModelsPerTokenizer = 32;

  List<AiTokenizerRule> _parse(
    PluginManifest manifest,
    List<PluginContribution> contributions,
  ) {
    if (!manifest.capabilities.containsAll(requiredCapabilities)) {
      throw PluginInstallError(PluginErrorCode.capabilityUnavailable,
          "Plugin adds AI tokenizers but does not declare '$kAiTokenizerCapability'.");
    }
    final pluginDir = _paths.pluginDir(manifest.id).path;
    final pluginName = manifest.name.resolve(null);
    final rules = <AiTokenizerRule>[];
    final ids = <String>{};
    for (final contribution in contributions) {
      if (contribution is! AiTokenizerContribution) {
        throw PluginInstallError(PluginErrorCode.invalidContribution,
            "Contribution '${contribution.id}' is not a valid tokenizer contribution.");
      }
      final sourceLabel = contribution.name?.resolve(null) ?? pluginName;
      for (var i = 0; i < contribution.tokenizers.length; i++) {
        final raw = contribution.tokenizers[i];
        final entry = 'contributes[${contribution.index}].tokenizers[$i]';
        final rawModels = raw['models'];
        if (rawModels is! List ||
            rawModels.isEmpty ||
            rawModels.length > _maxModelsPerTokenizer) {
          throw PluginInstallError(PluginErrorCode.invalidContribution,
              '$entry.models must contain 1..$_maxModelsPerTokenizer model patterns.');
        }
        final models = <String>[];
        for (final item in rawModels) {
          if (item is! String || item.trim().isEmpty || item.length > 128) {
            throw PluginInstallError(PluginErrorCode.invalidContribution,
                '$entry.models entries must be non-empty strings (max 128 chars).');
          }
          models.add(item.trim());
        }
        final rawVocab = raw['vocab'];
        if (rawVocab is! String ||
            rawVocab.trim().isEmpty ||
            rawVocab.length > 256) {
          throw PluginInstallError(PluginErrorCode.invalidContribution,
              '$entry.vocab must be a non-empty relative path.');
        }
        final normalized =
            p.posix.normalize(rawVocab.trim().replaceAll('\\', '/'));
        if (normalized.startsWith('/') ||
            normalized == '.' ||
            normalized == '..' ||
            normalized.startsWith('../') ||
            normalized.contains('/../') ||
            RegExp(r'^[A-Za-z]:').hasMatch(normalized)) {
          throw PluginInstallError(PluginErrorCode.invalidContribution,
              '$entry.vocab must stay inside the plugin package.');
        }
        final provider = raw['provider'];
        if (provider != null &&
            (provider is! String || provider.trim().length > 80)) {
          throw PluginInstallError(PluginErrorCode.invalidContribution,
              '$entry.provider must be a string (max 80 chars).');
        }
        final encoding = raw['encoding'];
        if (encoding != null &&
            (encoding is! String || encoding.trim().length > 32)) {
          throw PluginInstallError(PluginErrorCode.invalidContribution,
              '$entry.encoding must be a string (max 32 chars).');
        }
        final name = raw['name'];
        if (name != null &&
            (name is! String || name.trim().length > _maxNameLength)) {
          throw PluginInstallError(PluginErrorCode.invalidContribution,
              '$entry.name must be a string (max $_maxNameLength chars).');
        }
        final id = '${manifest.id}/${contribution.id}/$i';
        if (!ids.add(id)) {
          throw PluginInstallError(PluginErrorCode.invalidContribution,
              "duplicate tokenizer id '$id'");
        }
        final displayName = (name is String && name.trim().isNotEmpty)
            ? name.trim()
            : sourceLabel;
        rules.add(AiTokenizerRule(
          id: id,
          name: displayName,
          pluginId: manifest.id,
          models: List.unmodifiable(models),
          vocabPath: p.normalize(p.join(pluginDir, normalized)),
          providerId: provider is String && provider.trim().isNotEmpty
              ? provider.trim()
              : null,
          encoding: encoding is String && encoding.trim().isNotEmpty
              ? encoding.trim()
              : 'tiktoken',
        ));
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
    _registry.registerPluginTokenizers(manifest.id, rules);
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
