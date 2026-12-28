import 'dart:async';
import 'dart:io';

import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/l10n/modu_strings.dart';
import 'package:modu_reader/main.dart';
import 'package:modu_reader/models/ai_provider.dart';
import 'package:modu_reader/providers/ai_providers.dart';
import 'package:modu_reader/service/ai/ai_budget.dart';
import 'package:modu_reader/service/ai/ai_builtin_pricing.dart';
import 'package:modu_reader/service/ai/ai_call_purpose.dart';
import 'package:modu_reader/service/ai/ai_key_rotator.dart';
import 'package:modu_reader/service/ai/ai_pricing.dart';
import 'package:modu_reader/service/ai/ai_pricing_registry.dart';
import 'package:modu_reader/service/ai/ai_provider_usage.dart';
import 'package:modu_reader/service/ai/ai_reasoning_echo.dart';
import 'package:modu_reader/service/ai/ai_usage_collector.dart';
import 'package:modu_reader/service/ai/ai_usage_record.dart';
import 'package:modu_reader/service/ai/ai_usage_store.dart';
import 'package:modu_reader/service/ai/langchain_ai_config.dart';
import 'package:modu_reader/service/ai/langchain_registry.dart';
import 'package:modu_reader/service/ai/langchain_runner.dart';
import 'package:modu_reader/utils/ai_reasoning_parser.dart';
import 'package:modu_reader/utils/log/common.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:langchain_core/chat_models.dart';
import 'package:langchain_core/prompts.dart';

// Global request timestamps list for RPM throttling
final List<DateTime> _aiRequestTimestamps = [];

/// Throttle AI requests if RPM limit is configured (sliding 1-minute window).
Future<void> _throttleIfNeeded(CancelableLangchainRunner runner) async {
  final rpm = Prefs().aiRpm;
  if (rpm <= 0) return;
  final now = DateTime.now();
  final windowStart = now.subtract(const Duration(minutes: 1));
  _aiRequestTimestamps.removeWhere((ts) => ts.isBefore(windowStart));
  if (_aiRequestTimestamps.length >= rpm) {
    final oldest = _aiRequestTimestamps.first;
    final waitUntil = oldest.add(const Duration(minutes: 1));
    final waitDuration = waitUntil.difference(DateTime.now());
    if (waitDuration > Duration.zero) {
      await Future.any(
          [Future<void>.delayed(waitDuration), runner.whenCancelled]);
    }
    final newNow = DateTime.now();
    _aiRequestTimestamps.removeWhere(
        (ts) => ts.isBefore(newNow.subtract(const Duration(minutes: 1))));
  }
  _aiRequestTimestamps.add(DateTime.now());
}

Stream<String> aiGenerateStream(
  List<ChatMessage> messages, {
  String? identifier,
  Map<String, String>? config,
  AiProvider? providerOverride,
  bool regenerate = false,
  bool useAgent = false,
  Set<String>? allowedToolIds,
  WidgetRef? ref,
  CancelableLangchainRunner? requestRunner,
  AiCallPurpose purpose = AiCallPurpose.chat,
  AiUsageStore? usageStore,
  void Function(AiUsageRecord record)? onUsageRecord,
}) {
  if (useAgent) {
    assert(ref != null, 'ref must be provided when useAgent is true');
  }
  assert(config == null || providerOverride == null,
      'config and providerOverride cannot both be supplied');
  LangchainAiRegistry registry = LangchainAiRegistry(ref);
  final runner = requestRunner ?? CancelableLangchainRunner();
  StreamSubscription<String>? subscription;
  var sourceCompleted = false;
  late StreamController<String> controller;
  controller = StreamController<String>(
    onListen: () {
      subscription = _generateStream(
              runner: runner,
              messages: messages,
              identifier: identifier,
              overrideConfig: config,
              providerOverride: providerOverride,
              regenerate: regenerate,
              useAgent: useAgent,
              allowedToolIds: allowedToolIds,
              registry: registry,
              purpose: purpose,
              usageStore: usageStore,
              onUsageRecord: onUsageRecord)
          .listen(controller.add, onError: controller.addError, onDone: () {
        // StreamController invokes onCancel even for a normally closed stream.
        // Do not invalidate pending coalesced text or the final history write.
        sourceCompleted = true;
        unawaited(controller.close());
      });
    },
    onCancel: () async {
      if (!sourceCompleted) await runner.cancel();
      await subscription?.cancel();
    },
  );
  return controller.stream;
}

Stream<String> _generateStream({
  required CancelableLangchainRunner runner,
  required List<ChatMessage> messages,
  String? identifier,
  Map<String, String>? overrideConfig,
  AiProvider? providerOverride,
  required bool regenerate,
  required bool useAgent,
  Set<String>? allowedToolIds,
  required LangchainAiRegistry registry,
  required AiCallPurpose purpose,
  AiUsageStore? usageStore,
  void Function(AiUsageRecord record)? onUsageRecord,
}) async* {
  AnxLog.info('aiGenerateStream called identifier: $identifier');
  // A retry must not replace the selected answer with a diagnostic.
  String failure(String message) {
    if (regenerate) throw StateError(message);
    return message;
  }

  final budgetStore = usageStore ?? AiUsageStore.instance;
  AiBudgetStatus? budget;
  try {
    await budgetStore.ensureLoaded();
    budget = const AiBudgetService().evaluate(store: budgetStore);
  } catch (_) {
    // A budget check must never break AI calls.
  }
  if (budget != null && budget.blocked) {
    final message = _budgetBlockedMessage(budget);
    // Automated consumers must not cache or narrate a warning as an answer.
    if (purpose == AiCallPurpose.chat || purpose == AiCallPurpose.dictionary) {
      yield failure(message);
      return;
    }
    throw StateError(message);
  }
  final sanitizedMessages =
      sanitizeMessagesForPrompt(messages, keepReasoning: useAgent);

  LangchainAiConfig config;

  // Connection tests use the unsaved form values, including the selected
  // protocol. Testing must not silently save or enable the provider.
  if (providerOverride != null) {
    try {
      final apiKey = AiKeyRotator.getNextKey(providerOverride);
      if (apiKey == null) {
        yield failure(_notConfiguredMessage());
        return;
      }
      config = LangchainAiConfig.fromProvider(
        providerId: providerOverride.id,
        model: providerOverride.model,
        apiKey: apiKey,
        url: providerOverride.url,
        reasoningEffort: providerOverride.reasoningEffort,
        temperature: _providerTemperature(providerOverride),
        maxTokens: _providerMaxTokens(providerOverride),
      );
      final pipeline = registry.resolveByProtocol(
        providerOverride.protocol,
        config,
        useAgent: useAgent,
        allowedToolIds: allowedToolIds,
      );
      await _throttleIfNeeded(runner);
      yield* _executeStream(
        failure: failure,
        runner: runner,
        model: pipeline.model,
        pipeline: pipeline,
        sanitizedMessages: _limitConversationHistory(
          sanitizedMessages,
          _providerContextTurns(providerOverride),
        ),
        useAgent: useAgent,
        callContext: _AiCallContext(
          providerId: providerOverride.id,
          providerTitle: providerOverride.title,
          protocol: providerOverride.protocol,
          model: providerOverride.model,
          purpose: purpose,
          pricing: providerOverride.pricing,
          url: providerOverride.url,
          pricingRuleId: providerOverride.pricingRuleId,
        ),
        usageStore: usageStore,
        onUsageRecord: onUsageRecord,
      );
    } catch (error, stack) {
      if (regenerate && error is StateError) rethrow;
      final mapped = _mapError(error);
      AnxLog.severe('AI provider test error: $mapped\n$stack');
      yield failure(mapped);
    }
    return;
  }

  // Try to use new provider system first if ref is available
  if (registry.ref != null && overrideConfig == null) {
    final configuredProviders = registry.ref!.read(aiProvidersProvider);
    if (configuredProviders.isEmpty) {
      // No current provider data exists, so the legacy migration path below
      // remains available for old installations.
    } else {
      try {
        final notifier = registry.ref!.read(aiProvidersProvider.notifier);
        // If a specific provider id was passed, use it; otherwise use the default
        final AiProvider? provider = identifier != null
            ? notifier.getProviderById(identifier)
            : notifier.getSelectedProvider();
        if (provider != null &&
            provider.enabled &&
            AiKeyRotator.hasValidKey(provider)) {
          final apiKey = AiKeyRotator.getNextKey(provider);
          if (apiKey != null) {
            config = LangchainAiConfig.fromProvider(
              providerId: provider.id,
              model: provider.model,
              apiKey: apiKey,
              url: provider.url,
              reasoningEffort: provider.reasoningEffort,
              temperature: _providerTemperature(provider),
              maxTokens: _providerMaxTokens(provider),
            );

            AnxLog.info(
                'aiGenerateStream (new): ${provider.id}, model: ${config.model}, baseUrl: ${config.baseUrl}');

            final pipeline = registry.resolveByProtocol(
                provider.protocol, config,
                useAgent: useAgent, allowedToolIds: allowedToolIds);
            final model = pipeline.model;

            await _throttleIfNeeded(runner);
            var successful = false;
            yield* _executeStream(
              failure: failure,
              runner: runner,
              model: model,
              pipeline: pipeline,
              sanitizedMessages: _limitConversationHistory(
                sanitizedMessages,
                _providerContextTurns(provider),
              ),
              useAgent: useAgent,
              callContext: _AiCallContext(
                providerId: provider.id,
                providerTitle: provider.title,
                protocol: provider.protocol,
                model: provider.model,
                purpose: purpose,
                pricing: provider.pricing,
                url: provider.url,
                pricingRuleId: provider.pricingRuleId,
              ),
              usageStore: usageStore,
              onUsageRecord: onUsageRecord,
              onFinished: (value) => successful = value,
            );

            // Advance key index for round-robin rotation after successful call
            if (successful) {
              registry.ref!
                  .read(aiProvidersProvider.notifier)
                  .advanceKeyIndex(provider.id);
            }
            return;
          }
        }
        yield failure(_notConfiguredMessage());
        return;
      } catch (e) {
        if (regenerate && e is StateError) rethrow;
        AnxLog.warning('Failed to use configured AI provider: $e');
        yield failure(_mapError(e));
        return;
      }
    }
  }

  // Try new provider system without ref (reads directly from Prefs storage)
  if (overrideConfig == null) {
    try {
      final rawProviders = Prefs().getAiProviders();
      if (rawProviders.isNotEmpty) {
        final providers = rawProviders
            .map((json) => AiProvider.fromJson(json as Map<String, dynamic>))
            .toList();

        AiProvider? provider;
        if (identifier != null) {
          try {
            provider = providers.firstWhere((p) => p.id == identifier);
          } catch (_) {
            provider = null;
          }
        } else {
          final selectedId = Prefs().selectedAiService;
          try {
            provider = providers.firstWhere((p) => p.id == selectedId);
          } catch (_) {}
          provider ??= providers.where((p) => p.enabled).firstOrNull;
        }

        if (provider != null &&
            provider.enabled &&
            AiKeyRotator.hasValidKey(provider)) {
          final apiKey = AiKeyRotator.getNextKey(provider);
          if (apiKey != null) {
            config = LangchainAiConfig.fromProvider(
              providerId: provider.id,
              model: provider.model,
              apiKey: apiKey,
              url: provider.url,
              reasoningEffort: provider.reasoningEffort,
              temperature: _providerTemperature(provider),
              maxTokens: _providerMaxTokens(provider),
            );

            AnxLog.info(
                'aiGenerateStream (no-ref new): ${provider.id}, model: ${config.model}, baseUrl: ${config.baseUrl}');

            final pipeline = registry.resolveByProtocol(
                provider.protocol, config,
                useAgent: useAgent, allowedToolIds: allowedToolIds);
            final model = pipeline.model;

            await _throttleIfNeeded(runner);
            var successful = false;
            yield* _executeStream(
              failure: failure,
              runner: runner,
              model: model,
              pipeline: pipeline,
              sanitizedMessages: _limitConversationHistory(
                sanitizedMessages,
                _providerContextTurns(provider),
              ),
              useAgent: useAgent,
              callContext: _AiCallContext(
                providerId: provider.id,
                providerTitle: provider.title,
                protocol: provider.protocol,
                model: provider.model,
                purpose: purpose,
                pricing: provider.pricing,
                url: provider.url,
                pricingRuleId: provider.pricingRuleId,
              ),
              usageStore: usageStore,
              onUsageRecord: onUsageRecord,
              onFinished: (value) => successful = value,
            );

            // Advance key index in persistent storage for round-robin rotation
            if (successful) {
              final updatedProviders = providers.map((p) {
                if (p.id == provider!.id) {
                  return p.copyWith(
                      keyIndex: p.keyIndex + 1, updatedAt: DateTime.now());
                }
                return p;
              }).toList();
              Prefs().saveAiProviders(updatedProviders);
            }
            return;
          }
        }
        yield failure(_notConfiguredMessage());
        return;
      }
    } catch (e) {
      if (regenerate && e is StateError) rethrow;
      AnxLog.warning('Failed to use configured no-ref AI provider: $e');
      yield failure(_mapError(e));
      return;
    }
  }

  // Fall back to legacy system
  final selectedIdentifier = identifier ?? Prefs().selectedAiService;
  final savedConfig = Prefs().getAiConfig(selectedIdentifier);
  if (savedConfig.isEmpty &&
      (overrideConfig == null || overrideConfig.isEmpty)) {
    yield failure(_notConfiguredMessage());
    return;
  }

  config = LangchainAiConfig.fromPrefs(selectedIdentifier, savedConfig);
  if (overrideConfig != null && overrideConfig.isNotEmpty) {
    final override =
        LangchainAiConfig.fromPrefs(selectedIdentifier, overrideConfig);
    config = mergeConfigs(config, override);
  }
  config = config.copyWith(
    temperature: config.temperature ?? Prefs().aiTemperature,
    maxTokens: config.maxTokens ?? Prefs().aiMaxTokens,
    maxOutputTokens: config.maxOutputTokens ?? Prefs().aiMaxTokens,
  );

  AnxLog.info(
      'aiGenerateStream (legacy): $selectedIdentifier, model: ${config.model}, baseUrl: ${config.baseUrl}');

  final pipeline = registry.resolve(
    config,
    useAgent: useAgent,
    allowedToolIds: allowedToolIds,
  );
  final model = pipeline.model;

  await _throttleIfNeeded(runner);
  yield* _executeStream(
    failure: failure,
    runner: runner,
    model: model,
    pipeline: pipeline,
    sanitizedMessages: _limitConversationHistory(
      sanitizedMessages,
      Prefs().aiContextTurns,
    ),
    useAgent: useAgent,
    callContext: _AiCallContext(
      providerId: selectedIdentifier,
      providerTitle: selectedIdentifier,
      protocol: switch (selectedIdentifier) {
        'claude' => AiProtocol.claude,
        'gemini' => AiProtocol.gemini,
        _ => AiProtocol.openai,
      },
      model: config.model,
      purpose: purpose,
      pricing: null,
    ),
    usageStore: usageStore,
    onUsageRecord: onUsageRecord,
  );
}

List<ChatMessage> _limitConversationHistory(
  List<ChatMessage> messages,
  int turns,
) {
  final systemMessages = messages.whereType<SystemChatMessage>().toList();
  final conversation = messages
      .where((message) => message is! SystemChatMessage)
      .toList(growable: false);
  final keep = turns.clamp(2, 30) * 2;
  final start = conversation.length > keep ? conversation.length - keep : 0;
  return [
    ...systemMessages,
    ...conversation.skip(start),
  ];
}

double _providerTemperature(AiProvider provider) {
  return (provider.temperature ?? Prefs().aiTemperature)
      .clamp(0.0, 1.0)
      .toDouble();
}

int _providerMaxTokens(AiProvider provider) {
  return (provider.maxTokens ?? Prefs().aiMaxTokens).clamp(1024, 32768).toInt();
}

int _providerContextTurns(AiProvider provider) {
  return (provider.contextTurns ?? Prefs().aiContextTurns).clamp(2, 30).toInt();
}

/// Execute the AI stream with the given model and pipeline
Stream<String> _executeStream({
  required String Function(String) failure,
  required CancelableLangchainRunner runner,
  required BaseChatModel model,
  required LangchainPipeline pipeline,
  required List<ChatMessage> sanitizedMessages,
  required bool useAgent,
  required _AiCallContext callContext,
  AiUsageStore? usageStore,
  void Function(AiUsageRecord record)? onUsageRecord,
  void Function(bool successful)? onFinished,
}) async* {
  var successful = false;
  var failed = false;
  var modelOwnedByRunner = false;
  AiUsageSnapshot? usageSnapshot;
  final requestSnapshots = <AiUsageSnapshot>[];
  final startedAt = DateTime.now();
  void collectUsage(AiUsageSnapshot usage) {
    usageSnapshot = usage;
  }

  void collectRequestUsage(AiUsageSnapshot usage) {
    requestSnapshots.add(usage);
  }

  // DeepSeek echoes reasoning content only for requests that carry tools.
  // Other providers use their own formats (thinking blocks, thought
  // signatures) which are not sent through this path.
  final echoReasoning = useAgent &&
      pipeline.tools.isNotEmpty &&
      usesDeepSeekReasoningEcho(callContext.model);
  final promptMessages = echoReasoning
      ? sanitizedMessages
      : sanitizeMessagesForPrompt(sanitizedMessages);
  try {
    if (runner.isCancelled) return;
    late Stream<String> stream;
    if (useAgent && pipeline.tools.isNotEmpty) {
      final inputMessage = _latestUserMessage(promptMessages);
      if (inputMessage == null) {
        yield failure('No user input provided');
        return;
      }

      final tools = pipeline.tools;

      final historyMessages = promptMessages
          .sublist(0, promptMessages.length - 1)
          .toList(growable: false);

      stream = runner.streamAgent(
        model: model,
        tools: tools,
        history: historyMessages,
        input: inputMessage,
        systemMessage: pipeline.systemMessage,
        onUsage: collectUsage,
        onRequestUsage: collectRequestUsage,
      );
    } else {
      // Disabling every tool must not disable AI chat itself. Keep the agent
      // guidance as a normal system message and fall back to direct chat.
      final directMessages = <ChatMessage>[
        if (useAgent && pipeline.systemMessage != null) pipeline.systemMessage!,
        ...promptMessages,
      ];
      final prompt = PromptValue.chat(directMessages);
      stream = runner.stream(
        model: model,
        prompt: prompt,
        onUsage: collectUsage,
        onRequestUsage: collectRequestUsage,
      );
    }

    modelOwnedByRunner = true;
    var buffer = '';
    await for (final chunk in stream) {
      buffer = chunk;
      yield buffer;
    }
    successful = !runner.isCancelled;
  } catch (error, stack) {
    failed = true;
    final mapped = _mapError(error);
    AnxLog.severe('AI error: $mapped\n$stack');
    yield failure(mapped);
  } finally {
    try {
      if (!modelOwnedByRunner) model.close();
    } catch (_) {}
    onFinished?.call(successful);
    final snapshot = usageSnapshot;
    if (snapshot != null && snapshot.requestCount > 0) {
      const engine = AiPricingEngine();
      final tracked =
          pipeline.usageTracker?.requests ?? const <AiTrackedRequest>[];
      final pluginRules = AiPricingRegistry.instance.pluginRules;
      final perRequest = requestSnapshots.isNotEmpty
          ? requestSnapshots
          : <AiUsageSnapshot>[snapshot];
      final requests = <AiRequestUsage>[];
      for (var i = 0; i < perRequest.length; i++) {
        final requestSnapshot = perRequest[i];
        final trackedRequest = i < tracked.length ? tracked[i] : null;
        final breakdown = normalizeAiUsage(
          usage: requestSnapshot,
          details: trackedRequest?.details,
          protocol: callContext.protocol,
        );
        final requestTime = trackedRequest?.sentAt ?? startedAt;
        final rule = engine.resolveRule(
          providerId: callContext.providerId,
          protocol: callContext.protocol.code,
          model: callContext.model,
          baseUrl: callContext.url,
          preferredRuleId: callContext.pricingRuleId,
          pluginRules: pluginRules,
          customPricing: callContext.pricing,
          builtinRules: aiBuiltinPricingRules,
        );
        final cost = rule == null
            ? null
            : engine.price(
                tokens: breakdown,
                requestTime: requestTime,
                rule: rule,
              );
        requests.add(AiRequestUsage(
          tokens: breakdown,
          promptTokens: requestSnapshot.promptTokens,
          completionTokens: requestSnapshot.completionTokens,
          totalTokens: requestSnapshot.totalTokens,
          promptEstimated: requestSnapshot.promptEstimated,
          completionEstimated: requestSnapshot.completionEstimated,
          cost: cost,
          sentAt: requestTime.millisecondsSinceEpoch,
        ));
      }
      final record = AiUsageRecord.fromRequests(
        startedAt: startedAt,
        finishedAt: DateTime.now(),
        requests: requests,
        providerId: callContext.providerId,
        providerTitle: callContext.providerTitle,
        protocol: callContext.protocol.code,
        model: callContext.model,
        purpose: callContext.purpose.code,
        success: successful && !failed && !runner.isCancelled,
        cancelled: runner.isCancelled,
        pricing: callContext.pricing,
      );
      try {
        await (usageStore ?? AiUsageStore.instance).add(record);
      } catch (error) {
        AnxLog.warning('Failed to persist AI usage record: $error');
      }
      try {
        onUsageRecord?.call(record);
      } catch (error) {
        AnxLog.warning('Failed to deliver AI usage record: $error');
      }
      _maybeNotifyBudget(usageStore ?? AiUsageStore.instance);
    }
  }
}

class _AiCallContext {
  const _AiCallContext({
    required this.providerId,
    required this.providerTitle,
    required this.protocol,
    required this.model,
    required this.purpose,
    this.pricing,
    this.url = '',
    this.pricingRuleId,
  });

  final String providerId;
  final String providerTitle;
  final AiProtocol protocol;
  final String model;
  final AiCallPurpose purpose;
  final AiModelPricing? pricing;
  final String url;
  final String? pricingRuleId;
}

String _notConfiguredMessage() {
  final context = navigatorKey.currentContext;
  return context == null
      ? 'AI service not configured'
      : L10n.of(context).aiServiceNotConfigured;
}

String _budgetBlockedMessage(AiBudgetStatus budget) {
  final spent = formatAiCost(budget.spent, budget.currency);
  final limit = formatAiCost(budget.amount, budget.currency);
  final context = navigatorKey.currentContext;
  if (context != null) {
    return ModuStrings.format(
      context,
      '本月 AI 费用已达上限（{spent} / {limit}），AI 调用已暂停。',
      'Monthly AI budget reached ({spent} / {limit}); AI calls are paused.',
      values: {'spent': spent, 'limit': limit},
    );
  }
  return 'Monthly AI budget reached ($spent / $limit); AI calls are paused.';
}

void _maybeNotifyBudget(AiUsageStore store) {
  try {
    final budget = const AiBudgetService().evaluate(store: store);
    if (!budget.reachedWarn || budget.blocked) return;
    if (Prefs().aiBudgetWarnedMonth == budget.monthKey) return;
    final context = navigatorKey.currentContext;
    if (context == null) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    Prefs().aiBudgetWarnedMonth = budget.monthKey;
    final percent = (budget.ratio * 100).clamp(0, 999).round();
    messenger.showSnackBar(SnackBar(
      content: Text(ModuStrings.format(
        context,
        '本月 AI 费用已用 {percent}%（{spent} / {limit}）。',
        'Monthly AI spending reached {percent}% ({spent} / {limit}).',
        values: {
          'percent': percent,
          'spent': formatAiCost(budget.spent, budget.currency),
          'limit': formatAiCost(budget.amount, budget.currency),
        },
      )),
    ));
  } catch (_) {
    // Budget reminders are best-effort and must not affect AI calls.
  }
}

String _mapError(Object error) {
  final base = 'Error: ';

  if (error is TimeoutException) {
    return '${base}Request timed out';
  }

  if (error is SocketException) {
    return '${base}Network error: ${error.message}';
  }

  final message = error.toString().toLowerCase();

  if (message.contains('401') ||
      message.contains('unauthorized') ||
      message.contains('invalid api key')) {
    return '${base}Authentication failed. Please verify API key.';
  }

  if (message.contains('429') || message.contains('rate limit')) {
    return '${base}Rate limit reached. Try again later.';
  }

  if (message.contains('timeout')) {
    return '${base}Request timed out';
  }

  if (message.contains('network') ||
      message.contains('socket') ||
      message.contains('failed host lookup')) {
    return '${base}Network error: ${error.toString()}';
  }

  return '$base${error.toString()}';
}

/// Strips historical reasoning content before a prompt is sent. Token
/// estimates reuse this so they count exactly what the provider receives.
List<ChatMessage> sanitizeMessagesForPrompt(
  List<ChatMessage> messages, {
  bool keepReasoning = false,
}) {
  return messages.map((message) {
    if (message is AIChatMessage) {
      // Requests carrying tools must echo previous reasoning content.
      if (keepReasoning) return message;
      if (message.reasoningContent.isNotEmpty) {
        return AIChatMessage(
          content: message.content,
          toolCalls: message.toolCalls,
        );
      }
      final plainText = reasoningContentToPlainText(message.content);
      if (plainText == message.content) {
        return message;
      }
      return AIChatMessage(
        content: plainText,
        toolCalls: message.toolCalls,
      );
    }
    return message;
  }).toList(growable: false);
}

String? _latestUserMessage(List<ChatMessage> messages) {
  for (var i = messages.length - 1; i >= 0; i--) {
    final message = messages[i];
    if (message is HumanChatMessage) {
      return message.contentAsString;
    }
  }
  return null;
}
