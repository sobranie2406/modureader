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

  test('adds the AI/ML API preset without changing an existing selection',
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
    final aimlapi =
        providers.firstWhere((provider) => provider.id == 'aimlapi');

    expect(aimlapi.title, 'AI/ML API');
    expect(aimlapi.url, 'https://api.aimlapi.com/v1/chat/completions');
    expect(aimlapi.protocol.name, 'openai');
    expect(aimlapi.model, 'openai/gpt-6.2-sol');
    expect(aimlapi.apiKeys, isEmpty);
    expect(providers.first.id, 'deepseek');
    expect(Prefs().selectedAiService, 'deepseek');
  });

  test('adds the TrustedRouter preset without changing an existing selection',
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
    final trustedRouter =
        providers.firstWhere((provider) => provider.id == 'trustedrouter');

    expect(trustedRouter.title, 'TrustedRouter');
    expect(
        trustedRouter.url, 'https://api.trustedrouter.com/v1/chat/completions');
    expect(trustedRouter.protocol.name, 'openai');
    expect(trustedRouter.model, 'deepseek/deepseek-v4-flash');
    expect(trustedRouter.apiKeys, isEmpty);
    expect(providers.first.id, 'deepseek');
    expect(Prefs().selectedAiService, 'deepseek');
  });

  test('adds the MartLLM preset without changing an existing selection',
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
    final martllm =
        providers.firstWhere((provider) => provider.id == 'martllm');

    expect(martllm.title, 'MartLLM');
    expect(martllm.url, 'https://api.martllm.com/v1/chat/completions');
    expect(martllm.protocol.name, 'openai');
    expect(martllm.model, 'deepseek/deepseek-v4-flash');
    expect(martllm.apiKeys, isEmpty);
    expect(providers.first.id, 'deepseek');
    expect(Prefs().selectedAiService, 'deepseek');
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

  test('adds the Infer preset without changing an existing selection',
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
    final infer = providers.firstWhere((provider) => provider.id == 'infer');

    expect(infer.title, 'Infer');
    expect(infer.url, 'https://infer.flow7.org/v1/chat/completions');
    expect(infer.protocol.name, 'openai');
    expect(infer.model, 'infer/claude-sonnet-5-6:low-cost');
    expect(infer.apiKeys, isEmpty);
    expect(providers.first.id, 'deepseek');
    expect(Prefs().selectedAiService, 'deepseek');
  });

  test('adds the AI API preset without changing an existing selection',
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
    final aiapi =
        providers.firstWhere((provider) => provider.id == 'aiapi-network');

    expect(aiapi.title, 'AI API (aiapi.network)');
    expect(aiapi.url, 'https://api.aiapi.network/v1/chat/completions');
    expect(aiapi.protocol.name, 'openai');
    expect(aiapi.model, 'deepseek-v4.1-flash');
    expect(aiapi.apiKeys, isEmpty);
    expect(resolveProviderBrand(aiapi), ProviderBrand.aiapinetwork);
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
