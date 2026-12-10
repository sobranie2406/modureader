import 'package:modu_reader/service/ai/ai_services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('uses current default model identifiers', () {
    final services = {
      for (final service in buildDefaultAiServices())
        service.identifier: service,
    };

    expect(services['claude']!.defaultModel, 'claude-sonnet-4-6');
    expect(services['deepseek']!.defaultModel, 'deepseek-v4-flash');
    expect(services['openrouter']!.defaultModel, 'openai/gpt-4o-mini');
  });

  test('includes a dedicated GLM provider preset', () {
    final glm = buildDefaultAiServices().firstWhere(
      (service) => service.identifier == 'glm',
    );

    expect(glm.title, '智谱 GLM');
    expect(glm.defaultUrl,
        'https://open.bigmodel.cn/api/paas/v4/chat/completions');
    expect(glm.defaultModel, 'glm-5.2');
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
    expect(aimlapi.defaultModel, 'openai/gpt-4o-mini');
    // Appended after existing presets: the first entry, which is the
    // fallback selection, stays unchanged.
    expect(services.first.identifier, 'openai');
    expect(services.last.identifier, 'aimlapi');
  });
}
