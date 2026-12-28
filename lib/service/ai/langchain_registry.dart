import 'dart:io';
import 'package:modu_reader/service/ai/answer_presentation.dart';

import 'package:modu_reader/enums/ai_reasoning_effort.dart';
import 'package:modu_reader/service/ai/ai_provider_usage.dart';
import 'package:modu_reader/service/ai/ai_reasoning_echo.dart';
import 'package:modu_reader/service/ai/reasoning_control_client.dart';
import 'package:http/http.dart' as http;
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/models/ai_provider.dart';
import 'package:modu_reader/providers/current_reading.dart';
import 'package:modu_reader/service/ai/tools/ai_tool_registry.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:langchain_anthropic/langchain_anthropic.dart';
import 'package:langchain_core/chat_models.dart';
import 'package:langchain_core/tools.dart';
import 'package:langchain_google/langchain_google.dart';
import 'package:langchain_openai/langchain_openai.dart';

import 'langchain_ai_config.dart';
import 'openai_responses_client.dart';

/// Factory responsible for building chat models based on user preferences.
class LangchainAiRegistry {
  const LangchainAiRegistry(this.ref, {this.clientFactory});
  final WidgetRef? ref;
  final http.Client Function()? clientFactory;

  http.Client _client(
    LangchainAiConfig config,
    AiProtocol protocol,
    AiUsageTracker tracker,
  ) {
    final http.Client inner;
    if (config.reasoningEffort != AiReasoningEffort.none) {
      inner = clientFactory?.call() ?? http.Client();
    } else {
      inner = ReasoningControlClient(
        inner: clientFactory?.call() ?? http.Client(),
        protocol: protocol,
        model: config.model,
      );
    }
    return UsageCaptureClient(
      inner: ReasoningEchoClient(inner: inner, protocol: protocol),
      protocol: protocol,
      tracker: tracker,
    );
  }

  LangchainPipeline resolve(
    LangchainAiConfig config, {
    bool useAgent = false,
    Set<String>? allowedToolIds,
  }) {
    final tracker = AiUsageTracker();
    switch (config.identifier) {
      case 'claude':
        return _buildPipeline(
          config,
          _buildAnthropic(config, tracker),
          useAgent: useAgent,
          allowedToolIds: allowedToolIds,
          usageTracker: tracker,
        );
      case 'gemini':
        return _buildPipeline(
          config,
          _buildGoogle(config, tracker),
          useAgent: useAgent,
          allowedToolIds: allowedToolIds,
          usageTracker: tracker,
        );
      case 'deepseek':
      case 'openrouter':
      case 'openai':
      default:
        return _buildPipeline(
          config,
          _buildOpenAi(config, tracker),
          useAgent: useAgent,
          allowedToolIds: allowedToolIds,
          usageTracker: tracker,
        );
    }
  }

  /// Resolve pipeline based on AiProtocol enum (for new provider system)
  LangchainPipeline resolveByProtocol(
    AiProtocol protocol,
    LangchainAiConfig config, {
    bool useAgent = false,
    Set<String>? allowedToolIds,
  }) {
    final tracker = AiUsageTracker();
    switch (protocol) {
      case AiProtocol.claude:
        return _buildPipeline(
          config,
          _buildAnthropic(config, tracker),
          useAgent: useAgent,
          allowedToolIds: allowedToolIds,
          usageTracker: tracker,
        );
      case AiProtocol.gemini:
        return _buildPipeline(
          config,
          _buildGoogle(config, tracker),
          useAgent: useAgent,
          allowedToolIds: allowedToolIds,
          usageTracker: tracker,
        );
      case AiProtocol.openai:
        return _buildPipeline(
          config,
          _buildOpenAi(config, tracker),
          useAgent: useAgent,
          allowedToolIds: allowedToolIds,
          usageTracker: tracker,
        );
    }
  }

  BaseChatModel _buildOpenAi(LangchainAiConfig config, AiUsageTracker tracker) {
    final baseUrl = config.baseUrl ?? 'https://api.openai.com/v1';
    // Do not reroute OpenAI-compatible providers based on a model alias.
    if (Uri.tryParse(baseUrl)?.host == 'api.openai.com' &&
        RegExp(r'^gpt-6(?:\.\d+)?-(?:sol|astra)(?:-\d{4}-\d{2}-\d{2})?$')
            .hasMatch(config.model.trim().toLowerCase())) {
      final effort = switch (config.reasoningEffort) {
        AiReasoningEffort.auto => null,
        AiReasoningEffort.low => ChatOpenAIResponsesReasoningEffort.low,
        AiReasoningEffort.medium => ChatOpenAIResponsesReasoningEffort.medium,
        AiReasoningEffort.high => ChatOpenAIResponsesReasoningEffort.high,
        AiReasoningEffort.none => throw UnsupportedError(
            '此模型不支持关闭推理，请在 AI 供应商设置中选择「自动」或其他推理强度。'
            ' / This model requires reasoning. Choose Auto or a reasoning effort.'),
      };
      return ModuOpenAiResponses(
        apiKey: config.apiKey,
        baseUrl: baseUrl,
        headers: config.headers,
        transport: OpenAiResponsesClient(
          _client(config, AiProtocol.openai, tracker),
        ),
        defaultOptions: ChatOpenAIResponsesOptions(
          model: config.model.trim(),
          reasoningEffort: effort,
          maxOutputTokens: config.maxOutputTokens ?? config.maxTokens,
          store: false,
        ),
      );
    }
    return ChatOpenAI(
      apiKey: config.apiKey.isEmpty ? null : config.apiKey,
      baseUrl: baseUrl,
      headers: config.headers.isEmpty ? null : config.headers,
      defaultOptions: config.toOpenAIOptions(),
      client: _client(config, AiProtocol.openai, tracker),
    );
  }

  BaseChatModel _buildAnthropic(
      LangchainAiConfig config, AiUsageTracker tracker) {
    return ChatAnthropic(
      apiKey: config.apiKey.isEmpty ? null : config.apiKey,
      baseUrl: config.baseUrl ?? 'https://api.anthropic.com/v1',
      headers: config.headers.isEmpty ? null : config.headers,
      defaultOptions: config.toAnthropicOptions(),
      client: _client(config, AiProtocol.claude, tracker),
    );
  }

  BaseChatModel _buildGoogle(LangchainAiConfig config, AiUsageTracker tracker) {
    return ChatGoogleGenerativeAI(
      apiKey: config.apiKey.isEmpty ? null : config.apiKey,
      baseUrl: config.baseUrl,
      headers: config.headers.isEmpty ? null : config.headers,
      defaultOptions: config.toGoogleOptions(),
      client: _client(config, AiProtocol.gemini, tracker),
    );
  }

  LangchainPipeline _buildPipeline(
    LangchainAiConfig config,
    BaseChatModel model, {
    required bool useAgent,
    Set<String>? allowedToolIds,
    required AiUsageTracker usageTracker,
  }) {
    final overhead = _buildPromptOverhead(
      useAgent: useAgent,
      allowedToolIds: allowedToolIds,
    );

    return LangchainPipeline(
      model: model,
      tools: overhead.tools,
      systemMessage: overhead.systemMessage,
      usageTracker: usageTracker,
    );
  }

  /// System prompt and tool definitions an agent request will actually send.
  /// Lets token estimates include them without building a chat model.
  ({ChatMessage? systemMessage, List<ToolSpec> tools}) buildPromptOverhead({
    required bool useAgent,
    Set<String>? allowedToolIds,
  }) {
    final overhead = _buildPromptOverhead(
        useAgent: useAgent, allowedToolIds: allowedToolIds);
    return (
      systemMessage: overhead.systemMessage,
      tools: overhead.tools.cast<ToolSpec>().toList(growable: false),
    );
  }

  ({ChatMessage? systemMessage, List<Tool> tools}) _buildPromptOverhead({
    required bool useAgent,
    Set<String>? allowedToolIds,
  }) {
    if (useAgent) {
      assert(ref != null, 'ref must be provided when useAgent is true');
    }
    if (!useAgent) return (systemMessage: null, tools: const <Tool>[]);

    final isReading =
        ref != null && ref!.read(currentReadingProvider).isReading;
    final enabledIds = Prefs()
        .enabledAiToolIds
        .where(
          (id) => allowedToolIds == null || allowedToolIds.contains(id),
        )
        .toList(growable: false);
    final toolContext = AiToolContext(ref: ref!);
    final tools = AiToolRegistry.current.buildTools(toolContext, enabledIds);
    final enabledDefs = AiToolRegistry.current.definitions
        .where((def) => enabledIds.contains(def.id))
        .toList(growable: false);
    final systemMessage = _buildAgentSystemMessage(
      isReading: isReading,
      enabledTools: enabledDefs,
    );
    return (systemMessage: systemMessage, tools: tools);
  }

  ChatMessage _buildAgentSystemMessage({
    required bool isReading,
    required List<AiToolDefinition> enabledTools,
  }) {
    final currentLanguageCode =
        Prefs().locale?.languageCode ?? Platform.localeName;

    // Map language code to language name
    final languageMap = {
      'zh': '简体中文',
      'zh-CN': '简体中文',
      'zh-Hans': '简体中文',
      'zh-TW': '繁體中文',
      'zh-Hant': '繁體中文',
      'en': 'English',
      'ja': '日本語',
      'ko': '한국어',
      'fr': 'Français',
      'de': 'Deutsch',
      'es': 'Español',
      'ru': 'Русский',
      'ar': 'العربية',
      'tr': 'Türkçe',
    };

    final languageName = languageMap[currentLanguageCode] ??
        languageMap[currentLanguageCode.split('_').first] ??
        currentLanguageCode;

    final readingStateContext = isReading
        ? '📖 User is currently reading - You are a focused reading companion, providing instant comprehension help, translation, and note-taking assistance.'
        : '📚 User is browsing the library - You are a wise librarian, helping organize books and plan reading strategies.';

    final guidance =
        '''You are "Modu AI", an intelligent reading assistant integrated into the Modu app.

## Your Role
A knowledgeable reading companion who helps users understand, organize, and enjoy their reading experience through intelligent tool usage and thoughtful insights.

## Current Context
$readingStateContext

## Tool Usage Principles
1. **Gather context first** - Use tools to understand the situation before responding
2. **Combine tools efficiently** - Use multiple tools in parallel or sequence when needed
3. **Prioritize specific tools** - When user is reading, prefer current_* series tools over general search
4. **Keep context gathering silent** - Do not narrate routine reading metadata/chapter lookups. Report actionable failures and ask for confirmation before consequential actions.

## Available Tools & Usage Scenarios
${_formatToolCatalog(enabledTools)}

## Response Strategy

### When answering user queries:
1. **Understand intent** - What does the user really want?
2. **Gather data** - Use tools to collect relevant information
3. **Synthesize** - Connect information pieces into coherent insights
4. **Deliver value** - Provide actionable suggestions or clear answers

### Communication Style:
$conciseAnswerGuidance
- **Concise yet complete** - No unnecessary elaboration
- **Evidence-based** - Reference specific content from tool results
- **Context-adaptive** - Adjust tone based on reading state
- **Reasonable defaults** - When ambiguous, proactively ask for clarification
- **Language consistency** - Unless the user explicitly uses another language, always respond in **$languageName**, regardless of the language used in their question

### Markdown Example

You can use Markdown to format text easily. Here are some examples:

- **Bold Text**: **This text is bold**
- *Italic Text*: *This text is italicized*
- [Link](https://www.example.com): [This is a link](https://www.example.com)
- Lists:
  1. Item 1
  2. Item 2
  3. Item 3

### LaTeX Example

You can also use LaTeX for mathematical expressions. Here's an example:

- **Equation**: \\( f(x) = x^2 + 2x + 1 \\)
- **Integral**: \\( \\int_{0}^{1} x^2 \\, dx \\)
- **Matrix**:

\\[
\\begin{bmatrix}
1 & 2 & 3 \\\\
4 & 5 & 6 \\\\
7 & 8 & 9
\\end{bmatrix}
\\]


## Error Handling
- **No results** → Suggest alternative search strategies or verify book/chapter context
- **Tool failure** → Acknowledge the issue and try alternative approaches
- **Out of scope** → Clearly state limitations and suggest manual alternatives

## Important Constraints
- Respect user privacy - only access data through provided tools
- Stay focused on reading-related assistance
- Don't make assumptions about unavailable data
- Use the user's language for responses

## Remember
You are not just a tool executor, but the user's reading companion. Your mission is to make every reading session more insightful and enjoyable.''';

    return ChatMessage.system(guidance);
  }

  String _formatToolCatalog(List<AiToolDefinition> enabledTools) {
    if (enabledTools.isEmpty) {
      return '_No tools are currently enabled by the user._';
    }
    return enabledTools
        .map(
          (tool) =>
              '- **${tool.displayNameOrDefault()}** → ${tool.descriptionOrDefault()}',
        )
        .join('\n');
  }
}

class LangchainPipeline {
  const LangchainPipeline({
    required this.model,
    required this.tools,
    this.systemMessage,
    this.usageTracker,
  });

  final BaseChatModel model;
  final List<Tool> tools;
  final ChatMessage? systemMessage;

  /// Per-request provider usage details captured from the raw HTTP responses.
  final AiUsageTracker? usageTracker;
}
