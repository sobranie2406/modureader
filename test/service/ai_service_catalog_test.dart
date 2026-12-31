import 'package:modu_reader/service/ai/ai_services.dart';
import 'package:modu_reader/service/ai/langchain_ai_config.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('uses current default model identifiers', () {
    final services = {
      for (final service in buildDefaultAiServices())
        service.identifier: service,
    };

    expect(services['claude']!.defaultModel, 'claude-sonnet-5-5');
    expect(services['deepseek']!.defaultModel, 'deepseek-flash');
    expect(services['gemini']!.defaultModel, 'gemini-4-hydrogen');
    expect(services['openrouter']!.defaultModel, 'openai/gpt-6.2-sol');
  });

  test('includes a dedicated GLM provider preset', () {
    final glm = buildDefaultAiServices().firstWhere(
      (service) => service.identifier == 'glm',
    );

    expect(glm.title, '智谱 GLM');
    expect(glm.defaultUrl,
        'https://open.bigmodel.cn/api/paas/v4/chat/completions');
    expect(glm.defaultModel, 'glm-5.4');
  });

  test('includes an AI/ML API preset on the exact API host', () {
    final services = buildDefaultAiServices();
    final aimlapi = services.firstWhere(
      (service) => service.identifier == 'aimlapi',
    );

    expect(aimlapi.title, 'AI/ML API');
    expect(aimlapi.logo, 'assets/images/providers/aimlapi.png');
    expect(aimlapi.defaultUrl, 'https://api.aimlapi.com/v1/chat/completions');
    expect(Uri.parse(aimlapi.defaultUrl).host, 'api.aimlapi.com');
    expect(aimlapi.defaultApiKey, 'YOUR_API_KEY');
    expect(aimlapi.defaultModel, 'openai/gpt-6.2-sol');
    // Appended after existing presets: the first entry, which is the
    // fallback selection, stays unchanged.
    expect(services.first.identifier, 'openai');
    expect(services.last.identifier, 'aimlapi');
  });

  test('includes a TrustedRouter preset without attribution headers', () {
    final services = buildDefaultAiServices();
    final trustedRouter = services.firstWhere(
      (service) => service.identifier == 'trustedrouter',
    );

    expect(trustedRouter.title, 'TrustedRouter');
    expect(trustedRouter.logo, 'assets/images/providers/trustedrouter.png');
    expect(trustedRouter.defaultUrl,
        'https://api.trustedrouter.com/v1/chat/completions');
    expect(trustedRouter.defaultApiKey, 'YOUR_API_KEY');
    expect(trustedRouter.defaultModel, 'deepseek/deepseek-v4-flash');
    expect(services.first.identifier, 'openai');

    final config = LangchainAiConfig.fromProvider(
      providerId: trustedRouter.identifier,
      model: trustedRouter.defaultModel,
      apiKey: 'secret',
      url: trustedRouter.defaultUrl,
    );
    expect(config.headers, isEmpty);
  });

  test('includes a MartLLM preset on the exact API host', () {
    final services = buildDefaultAiServices();
    final martllm = services.firstWhere(
      (service) => service.identifier == 'martllm',
    );

    expect(martllm.title, 'MartLLM');
    expect(martllm.logo, 'assets/images/providers/martllm.png');
    expect(martllm.defaultUrl, 'https://api.martllm.com/v1/chat/completions');
    expect(Uri.parse(martllm.defaultUrl).host, 'api.martllm.com');
    expect(martllm.defaultApiKey, 'YOUR_API_KEY');
    expect(martllm.defaultModel, 'deepseek/deepseek-v4-flash');
    expect(services.first.identifier, 'openai');
    expect(services.last.identifier, 'aimlapi');

    final config = LangchainAiConfig.fromProvider(
      providerId: martllm.identifier,
      model: martllm.defaultModel,
      apiKey: 'secret',
      url: martllm.defaultUrl,
    );
    expect(config.headers, isEmpty);
  });

  test('includes a LiteLLM preset for a proxy on this machine', () {
    final services = buildDefaultAiServices();
    final liteLLM = services.firstWhere(
      (service) => service.identifier == 'litellm',
    );

    expect(liteLLM.title, 'LiteLLM');
    expect(liteLLM.logo, 'assets/images/providers/litellm.png');
    expect(liteLLM.defaultUrl, 'http://localhost:4000/v1/chat/completions');
    expect(liteLLM.defaultApiKey, 'YOUR_API_KEY');
    expect(liteLLM.defaultModel, isNotEmpty);
    expect(services.first.identifier, 'openai');
    expect(services.last.identifier, 'aimlapi');

    final config = LangchainAiConfig.fromProvider(
      providerId: liteLLM.identifier,
      model: liteLLM.defaultModel,
      apiKey: 'secret',
      url: liteLLM.defaultUrl,
    );
    expect(config.headers, isEmpty);
  });

  test('includes an Infer preset on the exact API host', () {
    final services = buildDefaultAiServices();
    final infer = services.firstWhere(
      (service) => service.identifier == 'infer',
    );

    expect(infer.title, 'Infer');
    expect(infer.logo, 'assets/images/providers/infer.png');
    expect(infer.defaultUrl, 'https://infer.flow7.org/v1/chat/completions');
    expect(Uri.parse(infer.defaultUrl).host, 'infer.flow7.org');
    expect(infer.defaultApiKey, 'YOUR_API_KEY');
    expect(infer.defaultModel, 'infer/claude-sonnet-5-6:low-cost');
    expect(services.first.identifier, 'openai');
    expect(services.last.identifier, 'aimlapi');

    final config = LangchainAiConfig.fromProvider(
      providerId: infer.identifier,
      model: infer.defaultModel,
      apiKey: 'secret',
      url: infer.defaultUrl,
    );
    expect(config.headers, isEmpty);
  });

  test('includes an AI API (aiapi.network) preset on the exact API host', () {
    final services = buildDefaultAiServices();
    final aiapi = services.firstWhere(
      (service) => service.identifier == 'aiapi-network',
    );

    expect(aiapi.title, 'AI API (aiapi.network)');
    expect(aiapi.logo, 'assets/images/providers/aiapinetwork.png');
    expect(aiapi.defaultUrl, 'https://api.aiapi.network/v1/chat/completions');
    expect(Uri.parse(aiapi.defaultUrl).host, 'api.aiapi.network');
    expect(aiapi.defaultApiKey, 'YOUR_API_KEY');
    expect(aiapi.defaultModel, 'deepseek-v4.1-flash');
    expect(services.first.identifier, 'openai');
    expect(services.last.identifier, 'aimlapi');

    final config = LangchainAiConfig.fromProvider(
      providerId: aiapi.identifier,
      model: aiapi.defaultModel,
      apiKey: 'secret',
      url: aiapi.defaultUrl,
    );
    expect(config.baseUrl, 'https://api.aiapi.network/v1');
    expect(config.headers, isEmpty);
  });
}
