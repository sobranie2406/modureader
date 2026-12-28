import 'package:modu_reader/service/private_library.dart';
import 'package:modu_reader/models/book.dart';
import 'dart:async';
import 'dart:convert';

import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/models/toc_item.dart';
import 'package:modu_reader/providers/ai_history.dart';
import 'package:modu_reader/providers/ai_providers.dart';
import 'package:modu_reader/providers/book_toc.dart';
import 'package:modu_reader/providers/chapter_content_bridge.dart';
import 'package:modu_reader/providers/current_reading.dart';
import 'package:modu_reader/service/ai/ai_history.dart';
import 'package:modu_reader/service/ai/ai_call_purpose.dart';
import 'package:modu_reader/service/ai/ai_estimate_calibrator.dart';
import 'package:modu_reader/service/ai/answer_presentation.dart';
import 'package:modu_reader/service/ai/ai_tokenizer_registry.dart';
import 'package:modu_reader/service/ai/ai_usage_estimator.dart';
import 'package:modu_reader/service/ai/ai_usage_record.dart';
import 'package:modu_reader/service/ai/home_ai_execution.dart';
import 'package:modu_reader/service/ai/dictionary_lookup.dart';
import 'package:modu_reader/service/ai/dictionary_confirmation.dart';
import 'package:modu_reader/service/ai/dictionary_web_search.dart';
import 'package:modu_reader/service/ai/index.dart';
import 'package:modu_reader/service/ai/coalesced_stream.dart';
import 'package:modu_reader/service/ai/langchain_runner.dart';
import 'package:modu_reader/service/ai/langchain_registry.dart';
import 'package:modu_reader/service/ai/ai_reasoning_echo.dart';
import 'package:modu_reader/service/ai/reading_skill_execution.dart';
import 'package:modu_reader/service/ai/reading_request_snapshot.dart';
import 'package:modu_reader/service/ai/skill_message_label.dart';
import 'package:modu_reader/service/ai/tools/repository/chapter_content_repository.dart';
import 'package:modu_reader/service/knowledge/knowledge_engine.dart';
import 'package:modu_reader/service/knowledge/book_knowledge_index_service.dart';
import 'package:modu_reader/service/knowledge/book_knowledge_retriever.dart';
import 'package:modu_reader/utils/ai_reasoning_parser.dart';
import 'package:modu_reader/utils/log/common.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:langchain_core/chat_models.dart';
import 'package:langchain_core/tools.dart';

part 'ai_chat.g.dart';

enum AiChatScope {
  library,
  knowledge,
  selection,
  reader;

  String get storageKey => name;
}

@Riverpod(keepAlive: true)
class AiChat extends _$AiChat {
  Book? _privateSourceBook;
  bool _privateConversation = false;
  bool _restoredHistory = false;
  String? _currentSessionId;
  ReadingRequestSnapshot? _lastReadingRequest;
  String? _historyKey;
  late final AiChatScope _scope;
  final Map<int, List<AiReplyVersion>> _replyVersions = {};
  final Map<int, int> _selectedReplyVersion = {};
  final Map<int, String> _usageRecordIds = {};
  int? _regeneratingIndex;
  int? _liveInputTokens;
  int _liveCachedInputTokens = 0;

  /// A reader/selection/knowledge history entry opened from the home AI page.
  /// Follow-ups continue here without opening the book or exposing reader
  /// tools; the entry keeps its original scope and history key on disk.
  AiChatHistoryEntry? _detachedEntry;

  @override
  FutureOr<List<ChatMessage>> build(AiChatScope scope) async {
    _scope = scope;
    _currentSessionId = null;
    _replyVersions.clear();
    _selectedReplyVersion.clear();
    _usageRecordIds.clear();
    _regeneratingIndex = null;
    _liveInputTokens = null;
    _liveCachedInputTokens = 0;
    void privacyChanged() {
      final source = _privateSourceBook;
      if (!_privateConversation &&
          ((source != null && PrivateLibrary.instance.isPrivate(source)) ||
              (_scope == AiChatScope.library &&
                  PrivateLibrary.instance.enabled &&
                  PrivateLibrary.instance.hasPrivateBooks))) {
        _privateConversation = true;
        final id = _currentSessionId;
        if (id != null) {
          unawaited(
              PrivateLibrary.instance.protectHistory(id).catchError((_) {}));
        }
      }
      if ((source != null && !PrivateLibrary.instance.canRead(source)) ||
          (_currentSessionId != null &&
              !PrivateLibrary.instance.canReadHistory(_currentSessionId!)) ||
          (_privateConversation && !PrivateLibrary.instance.unlocked) ||
          (_restoredHistory &&
              PrivateLibrary.instance.hasPrivateBooks &&
              PrivateLibrary.instance.enabled &&
              !PrivateLibrary.instance.unlocked)) {
        clear();
      }
    }

    PrivateLibrary.instance.addListener(privacyChanged);
    ref.onDispose(() => PrivateLibrary.instance.removeListener(privacyChanged));
    return List<ChatMessage>.empty();
  }

  Future<void> sendMessage(String message) async {
    state = AsyncData([
      ...state.whenOrNull(data: (data) => data) ?? [],
      ChatMessage.humanText(message),
    ]);
  }

  void restore(List<ChatMessage> history, {String? sessionId}) {
    if (sessionId != null) {
      _currentSessionId = sessionId;
    }
    _replyVersions.clear();
    _selectedReplyVersion.clear();
    _usageRecordIds.clear();
    _regeneratingIndex = null;
    _liveInputTokens = null;
    _liveCachedInputTokens = 0;
    state = AsyncData(history);
  }

  Stream<List<ChatMessage>> sendMessageStream(
    String message,
    WidgetRef widgetRef,
    bool isRegenerate, {
    String? skillId,
    String? sourceText,
    String? sourceContext,
    bool selectionRequest = false,
    bool webSearch = false,
    String? homePromptId,
    String? historyKey,
    String? serviceIdentifier,
    String Function(String)? responseFilter,
    CancelableLangchainRunner? requestRunner,
  }) async* {
    final accessBook = widgetRef.read(currentReadingProvider).book;
    final detached = _scope == AiChatScope.library ? _detachedEntry : null;
    if (detached == null) {
      // Library tools can include private sources without one current book.
      _privateConversation = _privateConversation ||
          (_scope == AiChatScope.library
              ? PrivateLibrary.instance.enabled &&
                  PrivateLibrary.instance.hasPrivateBooks
              : accessBook != null &&
                  PrivateLibrary.instance.isPrivate(accessBook));
    }
    _privateSourceBook = _scope != AiChatScope.library ? accessBook : null;
    _restoredHistory = false;
    void checkAccess() {
      if (detached != null) {
        if (!PrivateLibrary.instance.canReadHistory(detached.id,
            unscoped: detached.readingRequest?.bookId == null)) {
          throw StateError('Book unavailable');
        }
        return;
      }
      if (_scope != AiChatScope.library &&
          accessBook != null &&
          !PrivateLibrary.instance.canRead(accessBook)) {
        throw StateError('Book unavailable');
      }
    }

    checkAccess();
    final sessionId = _ensureSessionId();
    final providers = widgetRef.read(aiProvidersProvider.notifier);
    final selectedProvider = serviceIdentifier == null
        ? providers.getSelectedProvider()
        : providers.getProviderById(serviceIdentifier);
    final serviceId =
        serviceIdentifier ?? selectedProvider?.id ?? Prefs().selectedAiService;
    final config = Prefs().getAiConfig(serviceId);
    final model = selectedProvider?.model.trim().isNotEmpty == true
        ? selectedProvider!.model.trim()
        : (config['model'])?.trim() ?? '';
    final historyNotifier = widgetRef.read(aiHistoryProvider.notifier);
    final initialHistoryState = widgetRef
        .read(aiHistoryProvider)
        .maybeWhen(data: (value) => value, orElse: () => const []);
    AiChatHistoryEntry? entry;
    for (final item in initialHistoryState) {
      if (item.id == sessionId) {
        entry = item;
        break;
      }
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    homePromptId ??= entry?.homePromptId;

    if (_scope != AiChatScope.library &&
        !isRegenerate &&
        skillId == null &&
        isDictionaryWebConfirmation(message)) {
      final original = dictionarySelectionFromRequest(
          _lastReadingRequest ?? entry?.readingRequest);
      if (original == null) {
        throw StateError('无法找到这段对话原先查询的词语，请重新选词使用 AI 知识后，再点击联网搜索按钮。');
      }
      skillId = aiDictionaryWebSkillId;
      sourceText = original;
      sourceContext = (_lastReadingRequest ?? entry?.readingRequest)
          ?.request
          .selectionContext;
      webSearch = true;
    }

    final originalMessages = state.value ?? const <ChatMessage>[];
    final previousMessages = List<ChatMessage>.from(originalMessages);
    int? regenerateIndex;
    if (isRegenerate) {
      final lastHuman =
          previousMessages.lastIndexWhere((m) => m is HumanChatMessage);
      if (lastHuman >= 0) {
        regenerateIndex = lastHuman + 1;
        previousMessages.removeRange(lastHuman, previousMessages.length);
      }
    }
    final baseEntry = detached ?? entry;
    final replyVersions = <int, List<AiReplyVersion>>{
      for (final versionEntry
          in (baseEntry?.replyVersions ?? _replyVersions).entries)
        versionEntry.key: List<AiReplyVersion>.from(versionEntry.value),
    };
    final selectedReplyVersion = <int, int>{
      ...(baseEntry?.selectedReplyVersion ?? _selectedReplyVersion),
    };
    final usageRecordIds = <int, String>{
      ...(baseEntry?.usageRecordIds ?? _usageRecordIds)
    };
    if (regenerateIndex != null) {
      final currentMessages = state.value ?? const <ChatMessage>[];
      final previousReply = regenerateIndex < currentMessages.length
          ? currentMessages[regenerateIndex]
          : null;
      final existing = replyVersions[regenerateIndex];
      if (existing == null || existing.isEmpty) {
        if (previousReply is AIChatMessage &&
            previousReply.contentAsString.isNotEmpty) {
          replyVersions[regenerateIndex] = [
            AiReplyVersion(
              content: previousReply.contentAsString,
              usageRecordId: usageRecordIds[regenerateIndex],
              model: baseEntry?.model ?? model,
              serviceId: baseEntry?.serviceId ?? serviceId,
              createdAt: baseEntry?.updatedAt ?? now,
              completed: baseEntry?.completed ?? true,
            ),
          ];
          selectedReplyVersion[regenerateIndex] = 0;
        }
      } else {
        final selected = selectedReplyVersion[regenerateIndex] ?? 0;
        selectedReplyVersion[regenerateIndex] =
            selected.clamp(0, existing.length - 1);
      }
    }
    final messages = <ChatMessage>[
      ...previousMessages,
      ChatMessage.humanText(message),
    ];
    final skillLabels = <int, String>{
      for (final label
          in (entry?.skillLabels ?? detached?.skillLabels ?? <int, String>{})
              .entries)
        if (label.key < previousMessages.length) label.key: label.value,
    };
    final skillLabel =
        (isRegenerate ? entry?.skillLabels[previousMessages.length] : null) ??
            skillMessageLabel(message, skillId: skillId);
    if (skillLabel != null) skillLabels[previousMessages.length] = skillLabel;

    final saved = _lastReadingRequest ?? entry?.readingRequest;
    final key = _historyKey ??
        entry?.effectiveHistoryKey ??
        historyKey ??
        aiHistoryKey(_scope.storageKey,
            skillId: skillId, homePromptId: homePromptId);
    final knowledge =
        _scope == AiChatScope.knowledge || key == 'skill.$aiDictionarySkillId';
    final legacyKnowledge = knowledge &&
        saved != null &&
        saved.skillId != aiDictionarySkillId &&
        saved.skillId != aiDictionaryWebSkillId;
    ReadingSkillRequest? replay;
    if (isRegenerate && _scope != AiChatScope.library) {
      if (saved == null) {
        throw StateError('这条旧对话没有保存原文范围，无法安全重试。请重新选择阅读技能发起请求。');
      }
      final reading = widgetRef.read(currentReadingProvider);
      replay = legacyKnowledge
          ? ReadingSkillRequest(messages: messages, useAgent: false)
          : (_scope == AiChatScope.knowledge || _scope == AiChatScope.selection)
              ? saved.request
              : saved.replay(
                  currentBookId: reading.book?.id,
                  currentChapterHref: reading.chapterHref);
    }
    final followUp = !isRegenerate && skillId == null && saved != null;
    // Never let a free-form follow-up silently fall back to the book agent.
    final continuation = followUp && saved.skillId != null && !legacyKnowledge
        ? ReadingSkillRequest(
            messages: [
                ...saved.request.messages.whereType<SystemChatMessage>(),
                if (knowledge && saved.request.selectionText != null)
                  ChatMessage.humanText(
                      '待解释词语：${jsonEncode(saved.request.selectionText)}')
                else if (messages.isNotEmpty)
                  messages.first,
                ...messages.skip(1),
              ],
            useAgent: knowledge ? false : saved.request.useAgent,
            allowedToolIds: knowledge ? const {} : saved.request.allowedToolIds,
            selectionText: saved.request.selectionText,
            selectionContext: saved.request.selectionContext)
        : null;
    if (followUp &&
        !knowledge &&
        saved.skillId == null &&
        detached == null &&
        saved.bookId != widgetRef.read(currentReadingProvider).book?.id) {
      throw StateError('请回到这段对话对应的书籍后继续提问，或新建对话。');
    }
    final skillPolicy = readingSkillPolicyFor(skillId);
    var skillRequest = replay ??
        continuation ??
        (skillPolicy == null
            ? null
            : await _buildReadingSkillRequest(
                widgetRef,
                policy: skillPolicy,
                prompt: message,
                selectedText: sourceText,
                selectedContext: sourceContext,
                selectionRequest: selectionRequest,
                webSearch: webSearch,
              ));
    if (knowledge || _scope == AiChatScope.selection) {
      // Enforce at the tool boundary, including restored legacy snapshots.
      skillRequest = ReadingSkillRequest(
          messages: skillRequest?.messages ?? messages,
          useAgent: false,
          allowedToolIds: const {},
          selectionText: skillRequest?.selectionText,
          selectionContext: skillRequest?.selectionContext,
          webSearch: skillRequest?.webSearch ?? false);
    }
    final homeRequest = skillRequest == null &&
            _scope == AiChatScope.library &&
            detached == null
        ? buildHomeAiRequest(
            conversation: messages,
            promptId: homePromptId,
          )
        : null;
    final List<ChatMessage> requestMessages;
    if (detached != null) {
      // Plain continuation of a stored reading chat: only the visible
      // conversation is sent, with no live reader state, reader tools, or
      // home tools. Skill prompts were replayed above but are not re-executed.
      requestMessages = messages;
    } else if (skillRequest != null) {
      requestMessages = skillRequest.messages;
    } else if (homeRequest != null) {
      requestMessages = homeRequest.messages;
    } else {
      final knowledgeContext = await _loadKnowledgeContext(widgetRef, message,
          isCancelled: () =>
              requestRunner?.isCancelled == true ||
              _currentSessionId != sessionId);
      requestMessages = knowledgeContext == null
          ? messages
          : [ChatMessage.system(knowledgeContext), ...messages];
    }
    final protocolCode = selectedProvider?.protocol.code ?? '';
    final estimateSource =
        Prefs().isInitialized ? Prefs().aiEstimateSource : 'builtin';
    final usePluginTokenizer = estimateSource != 'builtin';
    final forcedRuleId = estimateSource == 'builtin' || estimateSource == 'auto'
        ? null
        : estimateSource;
    await AiEstimateCalibrator.instance.ensureLoaded();
    final tokenizerRule = usePluginTokenizer
        ? AiTokenizerRegistry.instance.resolveRule(
            providerId: serviceId,
            model: model,
            forcedRuleId: forcedRuleId,
          )
        : null;
    if (tokenizerRule != null) {
      await AiTokenizerRegistry.instance.warmUp(tokenizerRule);
    }
    // The runner adds the agent system prompt and tool definitions to the
    // request separately from [requestMessages]; include them in the baseline.
    ChatMessage? estimateSystemMessage;
    List<ToolSpec> estimateTools = const <ToolSpec>[];
    final estimateUseAgent = detached == null &&
        (skillRequest?.useAgent ?? homeRequest?.useAgent ?? true);
    if (estimateUseAgent) {
      try {
        final overhead = LangchainAiRegistry(widgetRef).buildPromptOverhead(
          useAgent: true,
          allowedToolIds:
              skillRequest?.allowedToolIds ?? homeRequest?.allowedToolIds,
        );
        estimateSystemMessage = overhead.systemMessage;
        estimateTools = overhead.tools;
      } catch (error) {
        AnxLog.warning('AI estimate prompt overhead failed: $error');
      }
    }
    // DeepSeek echoes reasoning content only for requests carrying tools.
    final includeReasoning = estimateTools.isNotEmpty &&
        protocolCode == 'openai' &&
        usesDeepSeekReasoningEcho(model);
    final promptMessagesForEstimate = sanitizeMessagesForPrompt(
      limitConversationHistory(requestMessages,
          selectedProvider?.contextTurns ?? Prefs().aiContextTurns),
      keepReasoning: includeReasoning,
    );
    final prefixFingerprint = AiTokenEstimator.requestPrefixFingerprint(
      messages: promptMessagesForEstimate,
      systemMessage: estimateSystemMessage,
      tools: estimateTools,
    );
    final exactInputTokens = usePluginTokenizer
        ? AiTokenizerRegistry.instance.countMessages(
            promptMessagesForEstimate,
            providerId: serviceId,
            model: model,
            forcedRuleId: forcedRuleId,
            systemMessage: estimateSystemMessage,
            tools: estimateTools,
            includeReasoning: includeReasoning,
          )
        : null;
    final rawInputTokens = exactInputTokens ??
        AiTokenEstimator.estimateMessages(
          promptMessagesForEstimate,
          systemMessage: estimateSystemMessage,
          tools: estimateTools,
          includeReasoning: includeReasoning,
        );
    // Exact tokenizer counts are already the real prompt size; applying a
    // ratio learned from heuristic baselines would multiply them again.
    final estimatedInput =
        AiEstimateCalibrator.instance.estimateRequestInputTokens(
      providerId: serviceId,
      protocol: protocolCode,
      model: model,
      baseTokens: rawInputTokens,
      exactTokens: exactInputTokens,
    );
    // Estimate the first request only. Tool-loop iteration counts vary too
    // much to predict from cross-call averages without huge overestimates.
    _liveInputTokens = estimatedInput;
    _liveCachedInputTokens = AiEstimateCalibrator.instance.cacheHitTokens(
      providerId: serviceId,
      protocol: protocolCode,
      model: model,
      currentInputTokens: estimatedInput,
      now: DateTime.fromMillisecondsSinceEpoch(now),
      prefixFingerprint: prefixFingerprint,
    );
    AnxLog.info('[AI estimate] input source='
        '${!usePluginTokenizer ? 'builtin(disabled)' : exactInputTokens != null ? forcedRuleId == null ? 'tokenizer(auto)' : 'tokenizer(forced)' : tokenizerRule != null ? 'heuristic(rule not loaded)' : 'heuristic(no matching rule)'} '
        'rule=${tokenizerRule?.id ?? 'none'} provider=$serviceId protocol=$protocolCode model=$model '
        'raw=$rawInputTokens calibrated=$estimatedInput cached=$_liveCachedInputTokens '
        'system=${estimateSystemMessage != null} tools=${estimateTools.length}');

    checkAccess();
    if (requestRunner?.isCancelled == true || _currentSessionId != sessionId) {
      return;
    }
    final reading = widgetRef.read(currentReadingProvider);
    final originalRequest = _lastReadingRequest ?? entry?.readingRequest;
    final ReadingRequestSnapshot? readingRequest;
    if (detached != null) {
      // Keep the original book/chapter identity. A skill follow-up refreshes
      // the stored prompt with the continued conversation; a plain chat keeps
      // its original snapshot untouched.
      readingRequest = originalRequest != null &&
              continuation != null &&
              skillRequest != null
          ? ReadingRequestSnapshot(
              skillId: originalRequest.skillId,
              bookId: originalRequest.bookId,
              chapterHref: originalRequest.chapterHref,
              request: skillRequest,
            )
          : originalRequest;
    } else {
      readingRequest = _scope != AiChatScope.library
          ? (isRegenerate
              ? originalRequest
              : ReadingRequestSnapshot(
                  skillId: skillPolicy?.id ?? (followUp ? saved.skillId : null),
                  bookId: knowledge ? null : reading.book?.id,
                  chapterHref: knowledge ? null : reading.chapterHref,
                  request: skillRequest ??
                      ReadingSkillRequest(
                          messages: requestMessages, useAgent: true),
                ))
          : null;
    }

    List<ChatMessage> updatedMessages = [
      ...messages,
      ChatMessage.ai(''),
    ];

    final AiChatHistoryEntry draftEntry;
    if (detached != null) {
      // Never rewrite the scope or history key of a reading conversation:
      // the reader page must still find it under its original scope.
      draftEntry = detached.copyWith(
        messages: List<ChatMessage>.from(updatedMessages),
        updatedAt: now,
        completed: false,
        serviceId: serviceId,
        model: model,
        readingRequest: readingRequest,
        skillLabels: skillLabels,
        replyVersions: replyVersions,
        selectedReplyVersion: selectedReplyVersion,
        usageRecordIds: usageRecordIds,
      );
    } else {
      draftEntry = (entry ??
              AiChatHistoryEntry(
                id: sessionId,
                scope: _scope.storageKey,
                serviceId: serviceId,
                model: model,
                createdAt: entry?.createdAt ?? now,
                updatedAt: now,
                messages: List<ChatMessage>.from(updatedMessages),
                completed: false,
                homePromptId: homePromptId,
              ))
          .copyWith(
        messages: List<ChatMessage>.from(updatedMessages),
        updatedAt: now,
        completed: false,
        scope: _scope.storageKey,
        serviceId: serviceId,
        model: model,
        homePromptId: homePromptId,
        readingRequest: readingRequest,
        skillLabels: skillLabels,
        historyKey: key,
        replyVersions: replyVersions,
        selectedReplyVersion: selectedReplyVersion,
        usageRecordIds: usageRecordIds,
      );
    }

    // Leave the last complete answer on disk until regeneration succeeds.
    // Closing the view or quitting mid-request must not save an empty draft.
    final replacingReply =
        regenerateIndex != null && regenerateIndex < originalMessages.length;
    if (!replacingReply && !_privateConversation) {
      await historyNotifier.upsert(draftEntry);
    }
    checkAccess();
    if (requestRunner?.isCancelled == true || _currentSessionId != sessionId) {
      return;
    }
    _replyVersions
      ..clear()
      ..addAll({
        for (final versionEntry in replyVersions.entries)
          versionEntry.key: List<AiReplyVersion>.from(versionEntry.value),
      });
    _selectedReplyVersion
      ..clear()
      ..addAll(selectedReplyVersion);
    _usageRecordIds
      ..clear()
      ..addAll(usageRecordIds);
    _regeneratingIndex = regenerateIndex;
    if (detached != null && !replacingReply) _detachedEntry = draftEntry;
    _lastReadingRequest = readingRequest;
    _historyKey = key;
    state = AsyncData(updatedMessages);

    yield updatedMessages;
    checkAccess();
    if (requestRunner?.isCancelled == true || _currentSessionId != sessionId) {
      return;
    }

    String assistantResponse = "";
    var latestMessages = updatedMessages;
    AiUsageRecord? capturedUsage;
    void captureUsage(AiUsageRecord record) {
      capturedUsage = record;
    }

    try {
      // The provider closes its runner on completion. Keep that separate from
      // user cancellation so the final dictionary answer can still be saved.
      Stream<String> dictionaryGenerate(List<ChatMessage> input) async* {
        final child = CancelableLangchainRunner();
        final finished = Completer<void>();
        if (requestRunner != null) {
          unawaited(Future.any([requestRunner.whenCancelled, finished.future])
              .then((_) async {
            if (requestRunner.isCancelled) await child.cancel();
          }));
        }
        try {
          if (requestRunner?.isCancelled == true) return;
          yield* aiGenerateStream(
            input,
            identifier: serviceId,
            providerOverride: selectedProvider,
            regenerate: isRegenerate,
            useAgent: skillRequest?.useAgent ?? false,
            allowedToolIds: skillRequest?.allowedToolIds,
            ref: widgetRef,
            requestRunner: child,
            purpose: AiCallPurpose.dictionary,
            onUsageRecord: captureUsage,
          );
        } finally {
          finished.complete();
          await child.cancel();
        }
      }

      final dictionaryInitial = requestMessages.last is HumanChatMessage &&
          requestMessages.last.contentAsString.startsWith('待解释词语：');
      final responseStream = detached != null
          ? aiGenerateStream(
              requestMessages,
              identifier: serviceId,
              regenerate: isRegenerate,
              useAgent: false,
              allowedToolIds: const {},
              ref: widgetRef,
              requestRunner: requestRunner,
              onUsageRecord: captureUsage,
            )
          : skillRequest?.webSearch == true
              ? dictionaryWebLookup(
                  messages: requestMessages,
                  selectedText: skillRequest?.selectionText,
                  generate: dictionaryGenerate,
                  search: (term) => DictionaryWebSearch()
                      .search(term, cancelled: requestRunner?.whenCancelled),
                  isCancelled: () => requestRunner?.isCancelled == true,
                )
              : readingRequest?.skillId == aiDictionarySkillId &&
                      dictionaryInitial
                  ? dictionaryLookup(
                      messages: requestMessages,
                      generate: dictionaryGenerate,
                      isCancelled: () => requestRunner?.isCancelled == true,
                    )
                  : aiGenerateStream(
                      requestMessages,
                      identifier: serviceId,
                      regenerate: isRegenerate,
                      useAgent: skillRequest?.useAgent ??
                          homeRequest?.useAgent ??
                          true,
                      allowedToolIds: skillRequest?.allowedToolIds ??
                          homeRequest?.allowedToolIds,
                      ref: widgetRef,
                      requestRunner: requestRunner,
                      purpose: AiCallPurpose.chat,
                      onUsageRecord: captureUsage,
                    );
      await for (final chunk in coalesceSnapshots(responseStream)) {
        // A fresh selection may start while an old provider is still closing.
        // Its late output must not replace the new conversation or its history.
        if (requestRunner?.isCancelled == true ||
            _currentSessionId != sessionId) {
          return;
        }
        assistantResponse = responseFilter?.call(chunk) ?? chunk;

        final updatedMessagesWithResponse =
            List<ChatMessage>.from(updatedMessages);
        updatedMessagesWithResponse[updatedMessagesWithResponse.length - 1] =
            assistantMessageFromDisplayContent(assistantResponse);

        latestMessages = updatedMessagesWithResponse;
        state = AsyncData(updatedMessagesWithResponse);
        yield updatedMessagesWithResponse;
      }
      if (requestRunner?.isCancelled == true ||
          _currentSessionId != sessionId) {
        return;
      }
      if (replacingReply && assistantResponse.trim().isEmpty) {
        throw StateError('Empty AI response');
      }
      final completedAt = DateTime.now().millisecondsSinceEpoch;
      if (regenerateIndex != null) {
        final versions = List<AiReplyVersion>.from(
            _replyVersions[regenerateIndex] ?? const <AiReplyVersion>[]);
        versions.add(AiReplyVersion(
          content: latestMessages[regenerateIndex].contentAsString,
          usageRecordId: capturedUsage?.id,
          model: model,
          serviceId: serviceId,
          createdAt: completedAt,
          completed: true,
        ));
        replyVersions[regenerateIndex] = versions;
        selectedReplyVersion[regenerateIndex] = versions.length - 1;
      }
      if (capturedUsage == null) {
        usageRecordIds.remove(latestMessages.length - 1);
      } else {
        usageRecordIds[latestMessages.length - 1] = capturedUsage!.id;
      }
      final completedEntry = draftEntry.copyWith(
        messages: List<ChatMessage>.from(latestMessages),
        updatedAt: completedAt,
        completed: true,
        model: model,
        replyVersions: replyVersions,
        selectedReplyVersion: selectedReplyVersion,
        usageRecordIds: usageRecordIds,
      );
      if (!_privateConversation) await historyNotifier.upsert(completedEntry);
      if (_currentSessionId != sessionId) return;
      _replyVersions
        ..clear()
        ..addAll({
          for (final versionEntry in replyVersions.entries)
            versionEntry.key: List<AiReplyVersion>.from(versionEntry.value),
        });
      _selectedReplyVersion
        ..clear()
        ..addAll(selectedReplyVersion);
      _usageRecordIds
        ..clear()
        ..addAll(usageRecordIds);
      _regeneratingIndex = null;
      if (detached != null) _detachedEntry = completedEntry;
      final usage = capturedUsage;
      if (usage != null) {
        await _learnCalibration(
          usage: usage,
          content: latestMessages[latestMessages.length - 1].contentAsString,
          providerId: serviceId,
          protocol: protocolCode,
          model: model,
          rawInputTokens: rawInputTokens,
          exactInput: exactInputTokens != null,
          prefixFingerprint: prefixFingerprint,
        );
      }
    } catch (_) {
      if (_currentSessionId != sessionId) return;
      _regeneratingIndex = null;
      if (replacingReply) {
        state = AsyncData(originalMessages);
        rethrow;
      }
      final failedEntry = draftEntry.copyWith(
        messages: List<ChatMessage>.from(latestMessages),
        updatedAt: DateTime.now().millisecondsSinceEpoch,
        completed: false,
        model: model,
        replyVersions: replyVersions,
        selectedReplyVersion: selectedReplyVersion,
        usageRecordIds: usageRecordIds,
      );
      if (!_privateConversation) await historyNotifier.upsert(failedEntry);
      if (detached != null) _detachedEntry = failedEntry;
      rethrow;
    }
  }

  Future<ReadingSkillRequest> _buildReadingSkillRequest(
    WidgetRef ref, {
    required ReadingSkillExecutionPolicy policy,
    required String prompt,
    String? selectedText,
    String? selectedContext,
    bool selectionRequest = false,
    bool webSearch = false,
  }) async {
    final reading = ref.read(currentReadingProvider);
    final normalizedSelection = selectedText?.trim();
    late final _ReadingSkillSource source;

    if (selectionRequest) {
      if (normalizedSelection == null || normalizedSelection.isEmpty) {
        throw StateError('请先在阅读界面选择需要处理的文字。');
      }
      source = _ReadingSkillSource(
          description: '用户选中文字', content: normalizedSelection);
    } else {
      switch (policy.scope) {
        case ReadingSkillSourceScope.dictionarySelection:
          if (normalizedSelection == null || normalizedSelection.isEmpty) {
            throw StateError('请先选择需要查询的词语，再使用“AI 知识”。');
          }
          source = _ReadingSkillSource(
            description: '待解释的选中词语（不使用本书知识库）',
            content: normalizedSelection,
          );
          break;
        case ReadingSkillSourceScope.currentChapter:
          source = _ReadingSkillSource(
            description: '当前章节正文',
            content: await _requireCurrentChapter(ref),
          );
          break;
        case ReadingSkillSourceScope.selectionOrCurrentChapter:
          if (normalizedSelection != null && normalizedSelection.isNotEmpty) {
            source = _ReadingSkillSource(
              description: '用户在当前章节中选中的原文',
              content: normalizedSelection,
            );
          } else {
            source = _ReadingSkillSource(
              description: '当前章节正文（用户未选择具体文本）',
              content: await _requireCurrentChapter(ref),
            );
          }
          break;
        case ReadingSkillSourceScope.selectionRequired:
          if (normalizedSelection == null || normalizedSelection.isEmpty) {
            throw StateError(policy.id == selectionToolbarSkillId
                ? '请先在阅读界面选择需要处理的文字。'
                : '请先在阅读界面选择需要翻译的原文，再使用“智能翻译”。');
          }
          source = _ReadingSkillSource(
            description: '用户在当前章节中选中的原文',
            content: normalizedSelection,
          );
          break;
        case ReadingSkillSourceScope.throughCurrentPosition:
          source = _ReadingSkillSource(
            description: '从全书开头到当前阅读位置的进度内原文',
            content: await _buildBookCoverage(
              ref,
              throughCurrentPosition: true,
            ),
          );
          break;
        case ReadingSkillSourceScope.wholeBook:
          source = _ReadingSkillSource(
            description: '按目录覆盖全书的章节代表性原文',
            content: await _buildBookCoverage(
              ref,
              throughCurrentPosition: false,
            ),
          );
          break;
      }
    }

    final allowedTools = policy.allowedToolIds;
    final agentAvailable = allowedTools == null ||
        allowedTools.any(Prefs().enabledAiToolIds.contains);
    final request = buildReadingSkillRequest(
      policy: policy,
      prompt: prompt,
      sourceContent: source.content,
      sourceDescription: source.description,
      bookTitle: reading.book?.title,
      chapterTitle: reading.chapterTitle,
      chapterHref: reading.chapterHref,
      responseLanguage: Prefs().effectiveLocale.toLanguageTag(),
      agentAvailable: agentAvailable,
      selectionContext: selectedContext,
      selectionRequest: selectionRequest,
      webSearch: webSearch,
    );
    AnxLog.info(
      'AI reading skill ${policy.id}: scope=${policy.scope.name}, '
      'sourceCharacters=${source.content.length}, '
      'agent=${request.useAgent}, tools=${request.allowedToolIds ?? const {}}',
    );
    return request;
  }

  Future<String> _requireCurrentChapter(WidgetRef ref) async {
    final content = await const ChapterContentRepository().fetchCurrent(ref);
    if (content.trim().isEmpty) {
      throw StateError('当前章节正文为空，请等待阅读页面加载完成后重试。');
    }
    return content;
  }

  Future<String> _buildBookCoverage(
    WidgetRef ref, {
    required bool throughCurrentPosition,
  }) async {
    final reading = ref.read(currentReadingProvider);
    final book = reading.book;
    if (!reading.isReading || book == null) {
      throw StateError('当前没有正在阅读的书籍。');
    }

    var chapters = _flattenUniqueChapters(ref.read(bookTocProvider));
    if (chapters.isEmpty) {
      throw StateError('书籍目录尚未加载，无法确定需要处理的章节范围。');
    }

    if (throughCurrentPosition) {
      final currentIndex = _currentChapterIndex(chapters, reading.chapterHref,
          reading.percentage ?? book.readingPercentage);
      if (currentIndex < 0) {
        throw StateError('无法在目录中定位当前章节，为避免剧透已停止人物追踪。');
      }
      chapters = chapters.take(currentIndex + 1).toList(growable: false);
    }

    KnowledgeIndexSnapshot? snapshot;
    if (book.id > 0) {
      try {
        snapshot = await BookKnowledgeIndexService().loadSnapshot(book);
      } catch (_) {
        AnxLog.warning('Reading skill index unavailable; using reader source');
      }
    }

    final indexedByChapter = <String, List<KnowledgeChunk>>{};
    for (final chunk in snapshot?.chunks ?? const <KnowledgeChunk>[]) {
      indexedByChapter.putIfAbsent(chunk.chapterId, () => []).add(chunk);
    }

    final handlers = ref.read(chapterContentBridgeProvider);
    final repository = const ChapterContentRepository();
    const totalCharacterBudget = 48000;
    var remainingBudget = totalCharacterBudget;
    final output = StringBuffer();
    output.writeln('目录范围：');
    for (var index = 0; index < chapters.length; index++) {
      output.writeln('${index + 1}. ${chapters[index].label}');
    }
    output.writeln('\n章节原文：');

    for (var index = 0; index < chapters.length; index++) {
      final chapter = chapters[index];
      final remainingChapters = chapters.length - index;
      final chapterBudget =
          (remainingBudget ~/ remainingChapters).clamp(300, 8000);
      String content;

      final isCurrentChapter = throughCurrentPosition &&
          index == chapters.length - 1 &&
          _sameHref(chapter.href, reading.chapterHref);
      if (isCurrentChapter) {
        if (handlers == null) {
          throw StateError('阅读器尚未就绪，无法确定已读范围，请稍后重试。');
        }
        content = await handlers.fetchPreviousContent(
          maxCharacters: chapterBudget * 3,
        );
      } else {
        final indexed = indexedByChapter[chapter.id];
        if (indexed != null && indexed.isNotEmpty) {
          content = indexed.map((chunk) => chunk.text).join('\n');
        } else {
          content = await repository.fetchByHref(
            ref,
            href: chapter.href,
          );
        }
      }

      final excerpt = _balancedExcerpt(content, chapterBudget);
      if (excerpt.isEmpty) continue;
      output
        ..writeln('\n<chapter>')
        ..writeln('章节名：${chapter.label}')
        ..writeln('章节位置：${chapter.href}')
        ..writeln(excerpt)
        ..writeln('</chapter>');
      remainingBudget -= excerpt.length;
      if (remainingBudget <= 0) break;
    }

    final result = output.toString().trim();
    if (!result.contains('<chapter>')) {
      throw StateError('未能提取指定范围内的书籍正文。');
    }
    return result;
  }

  List<TocItem> _flattenUniqueChapters(List<TocItem> roots) {
    final chapters = <TocItem>[];
    final seenHrefs = <String>{};

    void visit(TocItem item) {
      final href = _normalizedHref(item.href);
      if (href.isNotEmpty && seenHrefs.add(href)) chapters.add(item);
      for (final child in item.subitems) {
        visit(child);
      }
    }

    for (final root in roots) {
      visit(root);
    }
    return chapters;
  }

  int _currentChapterIndex(
    List<TocItem> chapters,
    String? currentHref,
    double currentPercentage,
  ) {
    final exact = chapters.indexWhere(
      (chapter) => _sameHref(chapter.href, currentHref),
    );
    if (exact >= 0) return exact;

    var candidate = -1;
    for (var index = 0; index < chapters.length; index++) {
      if (chapters[index].startPercentage <= currentPercentage) {
        candidate = index;
      } else {
        break;
      }
    }
    return candidate;
  }

  bool _sameHref(String left, String? right) =>
      _normalizedHref(left) == _normalizedHref(right ?? '');

  String _normalizedHref(String href) => href.trim().split('#').first;

  String _balancedExcerpt(String content, int limit) {
    final normalized = content.trim();
    if (normalized.isEmpty || limit <= 0) return '';
    if (normalized.length <= limit) return normalized;

    const marker = '\n…〔本章中间内容已按模型上下文预算压缩〕…\n';
    final available = limit - marker.length * 2;
    if (available < 90) return normalized.substring(0, limit);
    final part = available ~/ 3;
    final middleStart = (normalized.length - part) ~/ 2;
    return '${normalized.substring(0, part)}$marker'
        '${normalized.substring(middleStart, middleStart + part)}$marker'
        '${normalized.substring(normalized.length - part)}';
  }

  Future<String?> _loadKnowledgeContext(WidgetRef ref, String query,
      {bool Function()? isCancelled}) async {
    final reading = ref.read(currentReadingProvider);
    final book = reading.book;
    if (_scope != AiChatScope.reader ||
        !reading.isReading ||
        book == null ||
        book.id <= 0 ||
        query.trim().isEmpty) {
      return null;
    }

    return knowledgeContextFor(await BookKnowledgeRetriever().search(
        book, query,
        timeBudget: const Duration(seconds: 8), isCancelled: isCancelled));
  }

  void clear() {
    state = AsyncData(List<ChatMessage>.empty());
    _currentSessionId = null;
    _lastReadingRequest = null;
    _historyKey = null;
    _detachedEntry = null;
    _privateConversation = false;
    _privateSourceBook = null;
    _restoredHistory = false;
    _replyVersions.clear();
    _selectedReplyVersion.clear();
    _usageRecordIds.clear();
    _regeneratingIndex = null;
    _liveInputTokens = null;
    _liveCachedInputTokens = 0;
  }

  void loadHistoryEntry(AiChatHistoryEntry entry) {
    _detachedEntry = null;
    _privateConversation = false;
    _privateSourceBook = null;
    _restoredHistory = true;
    _currentSessionId = entry.id;
    _lastReadingRequest = entry.readingRequest;
    _historyKey = entry.effectiveHistoryKey;
    _replyVersions
      ..clear()
      ..addAll({
        for (final versionEntry in entry.replyVersions.entries)
          versionEntry.key: List<AiReplyVersion>.from(versionEntry.value),
      });
    _selectedReplyVersion
      ..clear()
      ..addAll(entry.selectedReplyVersion);
    _usageRecordIds
      ..clear()
      ..addAll(entry.usageRecordIds);
    _regeneratingIndex = null;
    _liveInputTokens = null;
    _liveCachedInputTokens = 0;
    state = AsyncData(List<ChatMessage>.from(entry.messages));
  }

  /// Open a reading/selection/knowledge conversation on the home AI page for
  /// read-only viewing and optional plain follow-ups without opening a book.
  void loadDetachedHistoryEntry(AiChatHistoryEntry entry) {
    loadHistoryEntry(entry);
    _detachedEntry = entry;
  }

  String? get currentSessionId => _currentSessionId;
  String? get currentHistoryKey => _historyKey;
  bool get isDetachedHistory => _detachedEntry != null;
  String? get currentDictionarySelection =>
      dictionarySelectionFromRequest(_lastReadingRequest);

  /// Saved regenerated replies for the assistant message at [index].
  List<AiReplyVersion> replyVersionsAt(int index) =>
      List.unmodifiable(_replyVersions[index] ?? const <AiReplyVersion>[]);

  /// Selected version inside [replyVersionsAt] for the message at [index].
  int selectedReplyVersionAt(int index) => _selectedReplyVersion[index] ?? 0;

  /// Local usage record id for the assistant message at [index], if any.
  String? usageRecordIdAt(int index) => _usageRecordIds[index];

  /// True while a regenerated reply is still streaming.
  bool get isRegenerating => _regeneratingIndex != null;

  /// Estimated input tokens of the request currently streaming (system
  /// prompt, conversation context and the new message). Null before a request.
  int? get liveInputTokens => _liveInputTokens;

  /// Prefix tokens the current request can reuse from the prompt cache,
  /// estimated from observed hit rates (learned per model).
  int get liveCachedInputTokens => _liveCachedInputTokens;

  String _timelineReplyText(List<ParsedReasoningEntry> timeline) {
    final buffer = StringBuffer();
    for (final entry in visibleAnswerTimeline(timeline)) {
      if (entry.type == ParsedReasoningEntryType.reply && entry.text != null) {
        buffer.write(entry.text);
      }
    }
    return buffer.toString();
  }

  Future<void> _learnCalibration({
    required AiUsageRecord usage,
    required String content,
    required String providerId,
    required String protocol,
    required String model,
    required int rawInputTokens,
    required bool exactInput,
    required String prefixFingerprint,
  }) async {
    try {
      final parsed = parseReasoningContent(content);
      // Live estimates cover the first prompt. Tool-loop totals include later
      // requests, while the displayed answer combines all their outputs.
      final first = usage.requests.firstOrNull;
      await AiEstimateCalibrator.instance.learn(AiCalibrationSample(
        providerId: providerId,
        protocol: protocol,
        model: model,
        promptTokens: first?.promptTokens ?? usage.promptTokens,
        completionTokens: usage.completionTokens,
        reasoningTokens: usage.reasoningTokens,
        cacheReadTokens: first?.tokens.cacheReadTokens ?? usage.cacheReadTokens,
        baseInputTokens: rawInputTokens,
        baseReplyTokens: AiTokenEstimator.estimateText(
            _timelineReplyText(parsed.answerTimeline)),
        baseReasoningTokens: AiTokenEstimator.estimateText(
            _timelineReplyText(parsed.reasoningTimeline)),
        previousPromptTokens: 0,
        timestamp: first?.sentAt ?? usage.timestamp,
        promptEstimated: first?.promptEstimated ?? usage.promptEstimated,
        completionEstimated:
            usage.requestCount > 1 || usage.completionEstimated,
        inputFromTokenizer: exactInput,
        prefixFingerprint: prefixFingerprint,
        requestCount: first == null ? usage.requestCount : 1,
      ));
    } catch (error) {
      AnxLog.warning('AI estimate calibration update failed: $error');
    }
  }

  /// Shows another saved version of the reply at [index]. Only the visible
  /// answer changes; later turns and the saved history are kept in sync.
  Future<void> selectReplyVersion(int index, int versionIndex) async {
    final versions = _replyVersions[index];
    final messages = state.asData?.value;
    if (versions == null ||
        messages == null ||
        index < 0 ||
        index >= messages.length ||
        versionIndex < 0 ||
        versionIndex >= versions.length) {
      return;
    }
    final updated = List<ChatMessage>.from(messages);
    updated[index] =
        assistantMessageFromDisplayContent(versions[versionIndex].content);
    _selectedReplyVersion[index] = versionIndex;
    final recordId = versions[versionIndex].usageRecordId;
    if (recordId != null && recordId.isNotEmpty) {
      _usageRecordIds[index] = recordId;
    } else {
      _usageRecordIds.remove(index);
    }
    state = AsyncData(updated);
    await _persistVersionState(
        completed: index == messages.length - 1
            ? versions[versionIndex].completed
            : null);
  }

  /// A cancelled regeneration never becomes a version: put the previously
  /// selected reply back and keep the saved conversation consistent.
  Future<void> restoreAfterCancelledRegenerate() async {
    final index = _regeneratingIndex;
    _regeneratingIndex = null;
    if (index == null) return;
    final versions = _replyVersions[index];
    final messages = state.asData?.value;
    if (versions == null ||
        versions.isEmpty ||
        messages == null ||
        index < 0 ||
        index >= messages.length) {
      return;
    }
    final selected =
        (_selectedReplyVersion[index] ?? 0).clamp(0, versions.length - 1);
    _selectedReplyVersion[index] = selected;
    final recordId = versions[selected].usageRecordId;
    if (recordId != null && recordId.isNotEmpty) {
      _usageRecordIds[index] = recordId;
    } else {
      _usageRecordIds.remove(index);
    }
    final updated = List<ChatMessage>.from(messages);
    updated[index] =
        assistantMessageFromDisplayContent(versions[selected].content);
    state = AsyncData(updated);
    // The selected answer is already on disk. No draft was written.
  }

  Future<void> _persistVersionState({bool? completed}) async {
    final sessionId = _currentSessionId;
    if (sessionId == null || _privateConversation) return;
    final messages = state.asData?.value;
    if (messages == null) return;
    var entry = _detachedEntry;
    if (entry == null) {
      final entries = ref.read(aiHistoryProvider).asData?.value ??
          const <AiChatHistoryEntry>[];
      for (final item in entries) {
        if (item.id == sessionId) {
          entry = item;
          break;
        }
      }
    }
    if (entry == null) return;
    final updated = entry.copyWith(
      messages: List<ChatMessage>.from(messages),
      updatedAt: DateTime.now().millisecondsSinceEpoch,
      completed: completed ?? entry.completed,
      replyVersions: {
        for (final versionEntry in _replyVersions.entries)
          versionEntry.key: List<AiReplyVersion>.from(versionEntry.value),
      },
      selectedReplyVersion: Map<int, int>.from(_selectedReplyVersion),
      usageRecordIds: Map<int, String>.from(_usageRecordIds),
    );
    if (_detachedEntry != null) _detachedEntry = updated;
    await ref.read(aiHistoryProvider.notifier).upsert(updated);
  }

  String _ensureSessionId() {
    return _currentSessionId ??= _generateSessionId();
  }

  String _generateSessionId() {
    return DateTime.now().microsecondsSinceEpoch.toString();
  }
}

class _ReadingSkillSource {
  const _ReadingSkillSource({
    required this.description,
    required this.content,
  });

  final String description;
  final String content;
}
