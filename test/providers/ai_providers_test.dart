import 'dart:convert';

import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/providers/ai_providers.dart';
import 'package:modu_reader/service/ai/provider_brand.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('adds new presets disabled when all existing providers are disabled',
      () async {
    SharedPreferences.setMockInitialValues({
      'selectedAiService': '',
      'aiProviders': jsonEncode([
        {
          'id': 'openai',
          'title': 'OpenAI',
          'url': 'https://api.openai.com/v1/chat/completions',
          'protocol': 'openai',
          'enabled': false,
          'isBuiltin': true,
          'model': 'gpt-4o-mini',
        },
      ]),
    });
    await Prefs().initPrefs();
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final providers = container.read(aiProvidersProvider);

    expect(providers.map((provider) => provider.id), contains('claude'));
    expect(providers.where((provider) => provider.enabled), isEmpty);
    expect(Prefs().selectedAiService, isEmpty);
    expect(
      container.read(aiProvidersProvider.notifier).getSelectedProvider(),
      isNull,
    );
  });

  test('reconciles missing built-ins and retired models for existing users',
      () async {
    SharedPreferences.setMockInitialValues({
      'selectedAiService': 'openai',
      'aiTemperature': 0.4,
      'aiMaxTokens': 16384,
      'aiContextTurns': 14,
      'aiProviders': jsonEncode([
        {
          'id': 'openai',
          'title': 'OpenAI',
          'url': 'https://api.openai.com/v1/chat/completions',
          'protocol': 'openai',
          'enabled': false,
          'isBuiltin': true,
          'model': 'gpt-4o-mini',
        },
        {
          'id': 'claude',
          'title': 'Claude',
          'url': 'https://api.anthropic.com/v1/messages',
          'protocol': 'claude',
          'enabled': true,
          'isBuiltin': true,
          'model': 'claude-3-5-sonnet-20240620',
        },
        {
          'id': 'deepseek',
          'title': 'DeepSeek',
          'url': 'https://api.deepseek.com/v1/chat/completions',
          'protocol': 'openai',
          'enabled': true,
          'isBuiltin': true,
          'model': 'deepseek-chat',
        },
        {
          'id': 'openrouter',
          'title': 'OpenRouter',
          'url': 'https://openrouter.ai/api/v1/chat/completions',
          'protocol': 'openai',
          'enabled': true,
          'isBuiltin': true,
          'model': 'gpt-4o-mini',
        },
      ]),
    });
    await Prefs().initPrefs();
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final providers = container.read(aiProvidersProvider);

    expect(providers.map((provider) => provider.id), contains('glm'));
    expect(providers.map((provider) => provider.id), contains('gemini'));
    expect(
      providers.firstWhere((provider) => provider.id == 'claude').model,
      'claude-sonnet-4-6',
    );
    expect(
      providers.firstWhere((provider) => provider.id == 'deepseek').model,
      'deepseek-v4-flash',
    );
    expect(
      providers.firstWhere((provider) => provider.id == 'openrouter').model,
      'openai/gpt-4o-mini',
    );
    expect(
      providers.firstWhere((provider) => provider.id == 'openai').model,
      'gpt-4o-mini',
    );
    expect(Prefs().selectedAiService, 'claude');
    expect(providers.every((provider) => provider.temperature == 0.4), isTrue);
    expect(providers.every((provider) => provider.maxTokens == 16384), isTrue);
    expect(providers.every((provider) => provider.contextTurns == 14), isTrue);
  });

  final retired = {
    'aimlapi': ('AI/ML API', 'api.aimlapi.com', 'openai/gpt-6.2-sol'),
    'trustedrouter': (
      'TrustedRouter',
      'api.trustedrouter.com',
      'deepseek/deepseek-v4-flash'
    ),
    'martllm': ('MartLLM', 'api.martllm.com', 'deepseek/deepseek-v4-flash'),
    'infer': ('Infer', 'infer.flow7.org', 'infer/claude-sonnet-5-6:low-cost'),
  };
  Map<String, dynamic> preset(String id) {
    final (title, host, model) = retired[id]!;
    return {
      'id': id,
      'title': title,
      'isBuiltin': true,
      'protocol': 'openai',
      'logoAsset': 'assets/images/providers/$id.png',
      'url': 'https://$host/v1/chat/completions',
      'model': model,
      'createdAt': '2026-12-30T12:30:00Z',
      'updatedAt': '2026-12-30T12:30:00Z',
    };
  }

  Future<ProviderContainer> load(Map<String, Object> values) async {
    SharedPreferences.setMockInitialValues(values);
    await Prefs().initPrefs();
    final container = ProviderContainer();
    addTearDown(container.dispose);
    return container;
  }

  test(
      'new installs and upgrades omit unused proxies, including older AI/ML defaults',
      () async {
    for (final values in <Map<String, Object>>[
      {},
      {'aiProviders': jsonEncode(retired.keys.map(preset).toList())},
      {
        'aiProviders':
            jsonEncode([preset('aimlapi')..['model'] = 'openai/gpt-4o-mini'])
      },
    ]) {
      final container = await load(values);
      final providers = container.read(aiProvidersProvider);
      expect(providers.any((p) => retired.containsKey(p.id)), isFalse);
      expect(providers.any((p) => p.id == 'litellm'), isTrue);
      expect(Prefs().getAiProviders().any((p) => retired.containsKey(p['id'])),
          isFalse);
    }
  });

  test(
      'preserves chat and translation selections and disabled keys across reload',
      () async {
    final container = await load({
      'selectedAiService': 'martllm',
      'translationAiService': 'infer',
      'classicalTranslationAiService': 'trustedrouter',
      'aiProviders': jsonEncode([
        preset('martllm'),
        preset('infer'),
        preset('trustedrouter'),
        preset('aimlapi')
          ..['enabled'] = false
          ..['apiKeys'] = [
            {'id': 'test', 'key': 'mock-key', 'enabled': false}
          ],
      ]),
    });
    for (var i = 0; i < 2; i++) {
      final providers = container.read(aiProvidersProvider);
      for (final id in retired.keys) {
        final p = providers.singleWhere((p) => p.id == id);
        expect(p.isBuiltin, isFalse);
        expect(p.logoAsset, isNull);
        expect(p.url, preset(id)['url']);
        expect(p.model, preset(id)['model']);
      }
      final disabled = providers.singleWhere((p) => p.id == 'aimlapi');
      expect(disabled.enabled, isFalse);
      expect(disabled.apiKeys.single.enabled, isFalse);
      expect(disabled.apiKeys.single.key, 'mock-key');
      expect(Prefs().selectedAiService, 'martllm');
      container.invalidate(aiProvidersProvider);
    }
    container.read(aiProvidersProvider.notifier).deleteProvider('martllm');
    container.invalidate(aiProvidersProvider);
    expect(container.read(aiProvidersProvider).any((p) => p.id == 'martllm'),
        isFalse);
    expect(Prefs().selectedAiService, isNot('martllm'));
  });

  test(
      'keeps edited endpoints, parameters, pricing rules and existing custom records',
      () async {
    final container = await load({
      'aiProviders': jsonEncode([
        preset('aimlapi')
          ..['isBuiltin'] = false
          ..['title'] = 'My provider'
          ..['logoAsset'] = null,
        preset('martllm')
          ..['url'] = 'https://local.example/v1'
          ..['model'] = 'my-model',
        preset('trustedrouter')..['temperature'] = 0.2,
        preset('infer')..['pricingRuleId'] = 'my-pricing',
      ])
    });
    final providers = {
      for (final p in container.read(aiProvidersProvider)) p.id: p
    };
    expect(providers['aimlapi']!.title, 'My provider');
    expect(providers['martllm']!.url, 'https://local.example/v1');
    expect(providers['martllm']!.model, 'my-model');
    expect(providers['trustedrouter']!.temperature, 0.2);
    expect(providers['infer']!.pricingRuleId, 'my-pricing');
  });

  test('legacy preferences migrate to a removable custom provider only once',
      () async {
    final container = await load({
      'aiConfig_infer': jsonEncode({'api_key': 'mock-key', 'model': 'chosen'})
    });
    final p =
        container.read(aiProvidersProvider).singleWhere((p) => p.id == 'infer');
    expect(p.isBuiltin, isFalse);
    expect(p.currentApiKey, 'mock-key');
    expect(p.model, 'chosen');
    container.read(aiProvidersProvider.notifier).deleteProvider('infer');
    container.invalidate(aiProvidersProvider);
    expect(container.read(aiProvidersProvider).any((p) => p.id == 'infer'),
        isFalse);
  });

  test('adds the LiteLLM preset without changing an existing selection',
      () async {
    SharedPreferences.setMockInitialValues({
      'selectedAiService': 'deepseek',
      'aiProviders': jsonEncode([
        {
          'id': 'deepseek',
          'title': 'DeepSeek',
          'url': 'https://api.deepseek.com/v1/chat/completions',
          'protocol': 'openai',
          'enabled': true,
          'isBuiltin': true,
          'model': 'deepseek-v4-flash',
        },
      ]),
    });
    await Prefs().initPrefs();
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final providers = container.read(aiProvidersProvider);
    final liteLLM =
        providers.firstWhere((provider) => provider.id == 'litellm');

    expect(liteLLM.title, 'LiteLLM');
    expect(liteLLM.url, 'http://localhost:4000/v1/chat/completions');
    expect(liteLLM.protocol.name, 'openai');
    expect(liteLLM.apiKeys, isEmpty);
    expect(resolveProviderBrand(liteLLM), ProviderBrand.litellm);
    expect(providers.first.id, 'deepseek');
    expect(Prefs().selectedAiService, 'deepseek');
  });

  test('disabling the selected provider selects another enabled provider',
      () async {
    SharedPreferences.setMockInitialValues({});
    await Prefs().initPrefs();
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final notifier = container.read(aiProvidersProvider.notifier);

    notifier.setSelectedProvider('openai');
    notifier.toggleProvider('openai', false);

    expect(notifier.getSelectedProvider(), isNotNull);
    expect(notifier.getSelectedProvider()!.id, isNot('openai'));
    expect(notifier.getSelectedProvider()!.enabled, isTrue);
  });
}
