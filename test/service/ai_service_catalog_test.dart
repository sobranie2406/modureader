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

  test('includes a TrustedRouter preset that names the app only there', () {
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

    for (final service in services) {
      final config = LangchainAiConfig.fromProvider(
        providerId: service.identifier,
        model: service.defaultModel,
        apiKey: 'secret',
        url: service.defaultUrl,
      );
      expect(
        config.headers,
        service == trustedRouter ? {'X-Title': 'Modu Reader'} : isEmpty,
        reason: service.identifier,
      );
    }
    expect(
      aiServiceHeaders('https://api.trustedrouter.com.example.net/v1'),
      isEmpty,
    );
  });
}
