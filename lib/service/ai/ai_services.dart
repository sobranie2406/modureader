import 'package:modu_reader/utils/env_var.dart';

class AiServiceOption {
  const AiServiceOption({
    required this.identifier,
    required this.title,
    required this.logo,
    required this.defaultUrl,
    required this.defaultApiKey,
    required this.defaultModel,
  });

  final String identifier;
  final String title;
  final String logo;
  final String defaultUrl;
  final String defaultApiKey;
  final String defaultModel;
}

List<AiServiceOption> buildDefaultAiServices() {
  return [
    !EnvVar.enableOpenAiConfig
        ? AiServiceOption(
            identifier: 'openai',
            title: '通用',
            logo: 'assets/images/providers/qwen.png',
            defaultUrl:
                'https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions',
            defaultApiKey: 'YOUR_API_KEY',
            defaultModel: 'qwen4-max',
          )
        : AiServiceOption(
            identifier: 'openai',
            title: 'OpenAI',
            logo: 'assets/images/providers/openai.png',
            defaultUrl: 'https://api.openai.com/v1/chat/completions',
            defaultApiKey: 'YOUR_API_KEY',
            defaultModel: 'gpt-6.2-sol',
          ),
    AiServiceOption(
      identifier: 'claude',
      title: 'Claude',
      logo: 'assets/images/providers/claude.png',
      defaultUrl: 'https://api.anthropic.com/v1/messages',
      defaultApiKey: 'YOUR_API_KEY',
      defaultModel: 'claude-sonnet-5-5',
    ),
    AiServiceOption(
      identifier: 'gemini',
      title: 'Gemini',
      logo: 'assets/images/providers/gemini.png',
      defaultUrl: 'https://generativelanguage.googleapis.com',
      defaultApiKey: 'YOUR_API_KEY',
      defaultModel: 'gemini-4-hydrogen',
    ),
    AiServiceOption(
      identifier: 'deepseek',
      title: 'DeepSeek',
      logo: 'assets/images/providers/deepseek.png',
      defaultUrl: 'https://api.deepseek.com/v1/chat/completions',
      defaultApiKey: 'YOUR_API_KEY',
      defaultModel: 'deepseek-flash',
    ),
    AiServiceOption(
      identifier: 'glm',
      title: '智谱 GLM',
      logo: 'assets/images/providers/glm.png',
      defaultUrl: 'https://open.bigmodel.cn/api/paas/v4/chat/completions',
      defaultApiKey: 'YOUR_API_KEY',
      defaultModel: 'glm-5.4',
    ),
    AiServiceOption(
      identifier: 'openrouter',
      title: 'OpenRouter',
      logo: 'assets/images/providers/openrouter.png',
      defaultUrl: 'https://openrouter.ai/api/v1/chat/completions',
      defaultApiKey: 'YOUR_API_KEY',
      defaultModel: 'openai/gpt-6.2-sol',
    ),
    AiServiceOption(
      identifier: 'trustedrouter',
      title: 'TrustedRouter',
      logo: 'assets/images/providers/trustedrouter.png',
      defaultUrl: 'https://api.trustedrouter.com/v1/chat/completions',
      defaultApiKey: 'YOUR_API_KEY',
      defaultModel: 'deepseek/deepseek-v4-flash',
    ),
    AiServiceOption(
      identifier: 'martllm',
      title: 'MartLLM',
      logo: 'assets/images/providers/martllm.png',
      defaultUrl: 'https://api.martllm.com/v1/chat/completions',
      defaultApiKey: 'YOUR_API_KEY',
      defaultModel: 'deepseek/deepseek-v4-flash',
    ),
    AiServiceOption(
      identifier: 'litellm',
      title: 'LiteLLM',
      logo: 'assets/images/providers/litellm.png',
      defaultUrl: 'http://localhost:4000/v1/chat/completions',
      defaultApiKey: 'YOUR_API_KEY',
      defaultModel: 'gpt-4o-mini',
    ),
    AiServiceOption(
      identifier: 'infer',
      title: 'Infer',
      logo: 'assets/images/providers/infer.png',
      defaultUrl: 'https://infer.flow7.org/v1/chat/completions',
      defaultApiKey: 'YOUR_API_KEY',
      defaultModel: 'infer/claude-sonnet-5-6:low-cost',
    ),
    AiServiceOption(
      identifier: 'aiapi-network',
      title: 'AI API (aiapi.network)',
      logo: 'assets/images/providers/aiapinetwork.png',
      defaultUrl: 'https://api.aiapi.network/v1/chat/completions',
      defaultApiKey: 'YOUR_API_KEY',
      defaultModel: 'deepseek-v4.1-flash',
    ),
    AiServiceOption(
      identifier: 'aimlapi',
      title: 'AI/ML API',
      logo: 'assets/images/providers/aimlapi.png',
      defaultUrl: 'https://api.aimlapi.com/v1/chat/completions',
      defaultApiKey: 'YOUR_API_KEY',
      defaultModel: 'openai/gpt-6.2-sol',
    ),
  ];
}
