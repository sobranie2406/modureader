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

  test('default catalog only includes active presets', () {
    expect(buildDefaultAiServices().map((s) => s.identifier), [
      'openai',
      'claude',
      'gemini',
      'deepseek',
      'glm',
      'openrouter',
      'litellm'
    ]);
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

    final config = LangchainAiConfig.fromProvider(
      providerId: liteLLM.identifier,
      model: liteLLM.defaultModel,
      apiKey: 'secret',
      url: liteLLM.defaultUrl,
    );
    expect(config.headers, isEmpty);
  });
}
