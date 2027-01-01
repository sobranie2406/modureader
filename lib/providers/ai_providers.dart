import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/models/ai_provider.dart';
import 'package:modu_reader/enums/ai_reasoning_effort.dart';
import 'package:modu_reader/service/ai/ai_services.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:uuid/uuid.dart';

part 'ai_providers.g.dart';

// Only for identifying old templates and importing pre-provider preferences.
// Never add these endpoints to the catalog on a fresh install.
const _retired = {
  'trustedrouter': (
    'TrustedRouter',
    'api.trustedrouter.com',
    'deepseek/deepseek-v4-flash'
  ),
  'martllm': ('MartLLM', 'api.martllm.com', 'deepseek/deepseek-v4-flash'),
  'infer': ('Infer', 'infer.flow7.org', 'infer/claude-sonnet-5-6:low-cost'),
  'aimlapi': ('AI/ML API', 'api.aimlapi.com', 'openai/gpt-6.2-sol'),
};

@Riverpod(keepAlive: true)
class AiProviders extends _$AiProviders {
  @override
  List<AiProvider> build() {
    final rawProviders = Prefs().getAiProviders();

    // If empty, initialize with built-in providers migrated from old config
    if (rawProviders.isEmpty) {
      return _initializeDefaultProviders();
    }

    // Convert from JSON
    try {
      var providers = rawProviders
          .map((json) => AiProvider.fromJson(json as Map<String, dynamic>))
          .toList();
      var parametersMigrated = false;
      providers = providers.map((provider) {
        final temperature = (provider.temperature ?? Prefs().aiTemperature)
            .clamp(0.0, 1.0)
            .toDouble();
        final maxTokens = (provider.maxTokens ?? Prefs().aiMaxTokens)
            .clamp(1024, 32768)
            .toInt();
        final contextTurns = (provider.contextTurns ?? Prefs().aiContextTurns)
            .clamp(2, 30)
            .toInt();
        if (provider.temperature == temperature &&
            provider.maxTokens == maxTokens &&
            provider.contextTurns == contextTurns) {
          return provider;
        }
        parametersMigrated = true;
        return provider.copyWith(
          temperature: temperature,
          maxTokens: maxTokens,
          contextTurns: contextTurns,
        );
      }).toList();
      if (parametersMigrated) Prefs().saveAiProviders(providers, notify: false);
      return _reconcileBuiltinProviders(providers);
    } catch (e) {
      // If parsing fails, reinitialize
      return _initializeDefaultProviders();
    }
  }

  /// Initialize default providers from old configuration
  List<AiProvider> _initializeDefaultProviders() {
    final defaultServices = buildDefaultAiServices();
    final providers = defaultServices.map(_providerFromOption).toList();

    for (final entry in _retired.entries) {
      if (Prefs().getAiConfig(entry.key).isEmpty) continue;
      final (title, host, model) = entry.value;
      providers.add(_providerFromOption(AiServiceOption(
        identifier: entry.key,
        title: title,
        logo: '',
        defaultUrl: 'https://$host/v1/chat/completions',
        defaultModel: model,
        defaultApiKey: '',
      )).copyWith(isBuiltin: false, logoAsset: null));
    }

    // Save to storage
    // Provider initialization can happen during a widget build. Its initial
    // state already reaches consumers; do not invalidate ancestor widgets.
    Prefs().saveAiProviders(providers, notify: false);
    _ensureValidSelection(providers, notify: false);

    return providers;
  }

  List<AiProvider> _reconcileBuiltinProviders(List<AiProvider> stored) {
    final providers = <AiProvider>[];
    final prefs = Prefs();
    final selected = {
      prefs.selectedAiService,
      prefs.prefs.getString('translationAiService'),
      prefs.prefs.getString('classicalTranslationAiService'),
    };
    var changed = false;
    for (final provider in stored) {
      final template = _retired[provider.id];
      if (template == null || !provider.isBuiltin) {
        providers.add(provider);
        continue;
      }
      changed = true;
      final (title, host, model) = template;
      final oldLogo = 'assets/images/providers/${provider.id}.png';
      final custom = provider.copyWith(
        isBuiltin: false,
        logoAsset: provider.logoAsset == oldLogo ? null : provider.logoAsset,
      );
      // Compare the entire record so that even disabled keys, custom prices
      // or future non-default fields protect an existing configuration.
      final untouched = AiProvider(
        id: provider.id,
        title: title,
        url: 'https://$host/v1/chat/completions',
        protocol: AiProtocol.openai,
        enabled: provider.enabled,
        model:
            provider.id == 'aimlapi' && provider.model == 'openai/gpt-4o-mini'
                ? provider.model
                : model,
        temperature: prefs.aiTemperature,
        maxTokens: prefs.aiMaxTokens,
        contextTurns: prefs.aiContextTurns,
        createdAt: provider.createdAt,
        updatedAt: provider.createdAt,
      );
      if (selected.contains(provider.id) || custom != untouched) {
        providers.add(custom);
      }
    }
    // Preserve the user's all-disabled setting when new presets are added.
    final enableNewProviders = providers.any((provider) => provider.enabled);

    for (final option in buildDefaultAiServices()) {
      final index =
          providers.indexWhere((provider) => provider.id == option.identifier);
      if (index < 0) {
        providers.add(
            _providerFromOption(option).copyWith(enabled: enableNewProviders));
        changed = true;
        continue;
      }

      final provider = providers[index];
      final migratedModel = _migrateBuiltinModel(provider.id, provider.model);
      final updated = provider.copyWith(
        title: provider.title.trim().isEmpty ? option.title : provider.title,
        logoAsset: provider.logoAsset ?? option.logo,
        url: provider.url.trim().isEmpty ? option.defaultUrl : provider.url,
        protocol: _protocolForIdentifier(option.identifier),
        isBuiltin: true,
        model: migratedModel.isEmpty ? option.defaultModel : migratedModel,
      );
      if (updated != provider) {
        providers[index] = updated;
        changed = true;
      }
    }

    if (changed) Prefs().saveAiProviders(providers, notify: false);
    _ensureValidSelection(providers, notify: false);
    return providers;
  }

  AiProvider _providerFromOption(AiServiceOption option) {
    final oldConfig = Prefs().getAiConfig(option.identifier);
    final url = oldConfig['url'] ?? option.defaultUrl;
    final model = _migrateBuiltinModel(
      option.identifier,
      oldConfig['model'] ?? option.defaultModel,
    );
    final apiKey = oldConfig['api_key'] ?? option.defaultApiKey;
    final now = DateTime.now();

    return AiProvider(
      id: option.identifier,
      title: option.title,
      logoAsset: option.logo,
      url: url,
      protocol: _protocolForIdentifier(option.identifier),
      enabled: true,
      isBuiltin: true,
      apiKeys: apiKey.isNotEmpty && apiKey != 'YOUR_API_KEY'
          ? [
              AiApiKey(
                id: const Uuid().v4(),
                key: apiKey,
                enabled: true,
                createdAt: now,
              )
            ]
          : [],
      model: model,
      temperature: Prefs().aiTemperature,
      maxTokens: Prefs().aiMaxTokens,
      contextTurns: Prefs().aiContextTurns,
      keyIndex: 0,
      createdAt: now,
      updatedAt: now,
    );
  }

  AiProtocol _protocolForIdentifier(String identifier) {
    return switch (identifier) {
      'claude' => AiProtocol.claude,
      'gemini' => AiProtocol.gemini,
      _ => AiProtocol.openai,
    };
  }

  String _migrateBuiltinModel(String identifier, String model) {
    return switch ((identifier, model.trim())) {
      ('claude', 'claude-3-5-sonnet-20240620') => 'claude-sonnet-4-6',
      ('deepseek', 'deepseek-chat') => 'deepseek-v4-flash',
      ('openrouter', 'gpt-4o-mini') => 'openai/gpt-4o-mini',
      (_, final value) => value,
    };
  }

  void _ensureValidSelection(List<AiProvider> providers, {bool notify = true}) {
    final selectedId = Prefs().selectedAiService;
    final isValid = providers.any(
      (provider) => provider.id == selectedId && provider.enabled,
    );
    if (isValid) return;
    final enabled = providers.where((provider) => provider.enabled).toList();
    final replacement = enabled.isEmpty ? '' : enabled.first.id;
    if (replacement != selectedId) {
      Prefs().saveSelectedAiService(replacement, notify: notify);
    }
  }

  /// Get the currently selected provider
  AiProvider? getSelectedProvider() {
    final selectedId = Prefs().selectedAiService;
    try {
      return state.firstWhere((p) => p.id == selectedId && p.enabled);
    } catch (_) {
      // If not found, return first enabled provider
      final enabled = state.where((p) => p.enabled).toList();
      return enabled.isNotEmpty ? enabled.first : null;
    }
  }

  /// Get a provider by its id, returns null if not found
  AiProvider? getProviderById(String id) {
    try {
      return state.firstWhere((p) => p.id == id);
    } catch (_) {
      return null;
    }
  }

  /// Set the selected provider
  void setSelectedProvider(String providerId) {
    if (!state
        .any((provider) => provider.id == providerId && provider.enabled)) {
      return;
    }
    Prefs().selectedAiService = providerId;
    ref.notifyListeners();
  }

  /// Add a new custom provider
  void addProvider(AiProvider provider) {
    final now = DateTime.now();
    final newProvider = provider.copyWith(
      id: const Uuid().v4(),
      createdAt: now,
      updatedAt: now,
    );

    state = [...state, newProvider];
    Prefs().saveAiProviders(state);
  }

  /// Update an existing provider
  void updateProvider(AiProvider provider) {
    final now = DateTime.now();
    final updatedProvider = provider.copyWith(updatedAt: now);

    state = [
      for (final p in state)
        if (p.id == provider.id) updatedProvider else p
    ];
    Prefs().saveAiProviders(state);
  }

  /// Delete a provider (only custom providers can be deleted)
  void deleteProvider(String providerId) {
    final provider = getProviderById(providerId);
    if (provider == null) return;

    if (provider.isBuiltin ||
        buildDefaultAiServices().any((p) => p.identifier == providerId)) {
      throw Exception('Cannot delete built-in provider');
    }

    state = state.where((p) => p.id != providerId).toList();
    Prefs().saveAiProviders(state);

    _ensureValidSelection(state);
    if (Prefs().prefs.getString('translationAiService') == providerId) {
      Prefs().translationAiService = '';
    }
  }

  /// Restore the shipped template, never the old/migrated saved configuration.
  /// Reset credentials, rotation and enabled state along with the template.
  AiProvider restoreBuiltinDefaults(String providerId) {
    final provider = getProviderById(providerId);
    final option = buildDefaultAiServices()
        .where((p) => p.identifier == providerId)
        .firstOrNull;
    if (provider == null || option == null || !provider.isBuiltin) {
      throw ArgumentError('Only built-in providers have a default template');
    }
    final restored = provider.copyWith(
      title: option.title,
      logoAsset: option.logo,
      url: option.defaultUrl,
      protocol: _protocolForIdentifier(option.identifier),
      model: option.defaultModel,
      temperature: 0.7,
      maxTokens: 8192,
      contextTurns: 8,
      apiKeys: const [],
      keyIndex: 0,
      enabled: true,
      reasoningEffort: AiReasoningEffort.auto,
      pricing: null,
      pricingRuleId: null,
      updatedAt: DateTime.now(),
    );
    // Remove legacy credentials too, so migration cannot resurrect old keys.
    Prefs().deleteAiConfig(providerId);
    updateProvider(restored);
    return getProviderById(providerId)!;
  }

  /// Toggle provider enabled state
  void toggleProvider(String providerId, bool enabled) {
    state = [
      for (final p in state)
        if (p.id == providerId) p.copyWith(enabled: enabled) else p
    ];
    Prefs().saveAiProviders(state);
    _ensureValidSelection(state);
  }

  /// Advance the key index for round-robin (called after successful API call)
  void advanceKeyIndex(String providerId) {
    state = [
      for (final p in state)
        if (p.id == providerId)
          p.copyWith(keyIndex: p.keyIndex + 1, updatedAt: DateTime.now())
        else
          p
    ];
    Prefs().saveAiProviders(state);
  }

  /// Add API key to a provider
  void addApiKey(String providerId, String key, {String? label}) {
    final provider = state.firstWhere((p) => p.id == providerId);
    final newKey = AiApiKey(
      id: const Uuid().v4(),
      key: key,
      enabled: true,
      label: label,
      createdAt: DateTime.now(),
    );

    final updatedProvider = provider.copyWith(
      apiKeys: [...provider.apiKeys, newKey],
      updatedAt: DateTime.now(),
    );

    updateProvider(updatedProvider);
  }

  /// Update an API key
  void updateApiKey(String providerId, String keyId,
      {String? key, String? label, bool? enabled}) {
    final provider = state.firstWhere((p) => p.id == providerId);

    final updatedKeys = provider.apiKeys.map((k) {
      if (k.id == keyId) {
        return AiApiKey(
          id: k.id,
          key: key ?? k.key,
          enabled: enabled ?? k.enabled,
          label: label ?? k.label,
          createdAt: k.createdAt,
        );
      }
      return k;
    }).toList();

    final updatedProvider = provider.copyWith(
      apiKeys: updatedKeys,
      updatedAt: DateTime.now(),
    );

    updateProvider(updatedProvider);
  }

  /// Delete an API key
  void deleteApiKey(String providerId, String keyId) {
    final provider = state.firstWhere((p) => p.id == providerId);

    final updatedProvider = provider.copyWith(
      apiKeys: provider.apiKeys.where((k) => k.id != keyId).toList(),
      updatedAt: DateTime.now(),
    );

    updateProvider(updatedProvider);
  }

  /// Refresh providers (reload from storage)
  void refresh() {
    final providers = Prefs().getAiProviders();
    if (providers.isEmpty) {
      state = _initializeDefaultProviders();
      return;
    }
    state = _reconcileBuiltinProviders(
      providers
          .map((json) => AiProvider.fromJson(json as Map<String, dynamic>))
          .toList(),
    );
  }
}
