import 'package:modu_reader/widgets/reading_page/popup_output.dart';
import 'package:modu_reader/widgets/settings/popup_output_tile.dart';
import 'package:modu_reader/widgets/reading_page/reader_popup.dart';
import 'package:modu_reader/widgets/reading_page/adjustable_reader_popup.dart';
import 'package:modu_reader/widgets/reading_page/reader_menu_appearance.dart';
import 'package:modu_reader/utils/app_motion.dart';
import 'dart:async';
import 'package:modu_reader/service/ai/answer_presentation.dart';
import 'package:modu_reader/page/settings_page/ai_reading_skills.dart';
import 'package:modu_reader/widgets/ai/ai_chat_scroll_controller.dart';
import 'package:modu_reader/widgets/ai/skill_template_draft_tile.dart';
import 'package:modu_reader/widgets/dictionary/unified_query_settings.dart';
import 'package:modu_reader/models/unified_query.dart';
import 'package:modu_reader/page/settings_page/translate.dart';

import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/enums/hint_key.dart';
import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/models/ai_provider.dart';
import 'package:modu_reader/enums/ai_reasoning_effort.dart';
import 'package:modu_reader/models/popup_output_style.dart';
import 'package:modu_reader/widgets/ai/ai_provider_logo.dart';
import 'package:modu_reader/widgets/ai/ai_budget_progress_bar.dart';
import 'package:modu_reader/widgets/ai/ai_reply_usage_popover.dart';
import 'package:modu_reader/providers/ai_chat.dart';
import 'package:modu_reader/providers/ai_history.dart';
import 'package:modu_reader/providers/ai_providers.dart';
import 'package:modu_reader/service/ai/ai_services.dart';
import 'package:modu_reader/service/ai/ai_estimate_calibrator.dart';
import 'package:modu_reader/service/ai/ai_tokenizer_registry.dart';
import 'package:modu_reader/service/ai/ai_builtin_pricing.dart';
import 'package:modu_reader/service/ai/ai_pricing.dart';
import 'package:modu_reader/service/ai/ai_pricing_registry.dart';
import 'package:modu_reader/service/ai/ai_provider_usage.dart';
import 'package:modu_reader/service/ai/ai_usage_estimator.dart';
import 'package:modu_reader/service/ai/ai_usage_record.dart';
import 'package:modu_reader/service/ai/ai_history.dart';
import 'package:modu_reader/service/ai/skill_message_label.dart';
import 'package:modu_reader/service/ai/dictionary_confirmation.dart';
import 'package:modu_reader/service/ai/reading_skill_execution.dart';
import 'package:modu_reader/service/ai/home_ai_execution.dart';
import 'package:modu_reader/service/ai/langchain_runner.dart';
import 'package:modu_reader/utils/env_var.dart';
import 'package:modu_reader/utils/toast/common.dart';
import 'package:modu_reader/utils/ai_reasoning_parser.dart';
import 'package:modu_reader/widgets/ai/model_picker_dialog.dart';
import 'package:modu_reader/widgets/ai/tool_step_tile.dart';
import 'package:modu_reader/widgets/ai/tool_tiles/apply_book_tags_step_tile.dart';
import 'package:modu_reader/widgets/ai/tool_tiles/mindmap_step_tile.dart';
import 'package:modu_reader/widgets/ai/tool_tiles/organize_bookshelf_step_tile.dart';
import 'package:modu_reader/widgets/common/anx_button.dart';
import 'package:modu_reader/widgets/common/container/filled_container.dart';
import 'package:modu_reader/widgets/delete_confirm.dart';
import 'package:modu_reader/widgets/markdown/styled_markdown.dart';
import 'package:flutter/material.dart';
import 'package:modu_reader/l10n/modu_strings.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:skeletonizer/skeletonizer.dart';
import 'package:langchain_core/chat_models.dart';

import 'package:modu_reader/models/ai_quick_prompt_chip.dart';

class _HomeStarterPrompt {
  const _HomeStarterPrompt(this.id, this.text);

  final String id;
  final String text;
}

class AiChatStream extends ConsumerStatefulWidget {
  const AiChatStream({
    super.key,
    this.initialMessage,
    this.initialSourceText,
    this.initialSourceContext,
    this.initialSelectionRequest = false,
    this.initialWebSearch = false,
    this.initialSkillId,
    this.newConversation = false,
    this.sendImmediate = false,
    this.quickPromptChips = const [],
    this.quickPromptChipsBuilder,
    this.trailing,
    this.scope = AiChatScope.library,
    this.title,
    this.initialDraftOnly,
    this.draftScreen,
    this.embedded = false,
    this.inlineResults = false,
    this.showSkillControls = true,
    this.showAllScopesHistory = false,
    this.serviceIdentifier,
    this.responseFilter,
  });

  final String? initialMessage;
  final String? initialSourceText;
  final String? initialSourceContext;
  final bool initialSelectionRequest, initialWebSearch;
  final String? initialSkillId;
  final bool newConversation;
  final bool sendImmediate;
  final List<AiQuickPromptChip> quickPromptChips;
  final List<AiQuickPromptChip> Function()? quickPromptChipsBuilder;
  final List<Widget>? trailing;
  final AiChatScope scope;
  final String? title;
  final bool? initialDraftOnly;
  final String? draftScreen;
  final bool embedded;
  final bool inlineResults;
  final bool showSkillControls;

  /// Home AI page only: list reading/selection/knowledge conversations next
  /// to the home history. They open without leaving the home page.
  final bool showAllScopesHistory;
  final String? serviceIdentifier;
  final String Function(String)? responseFilter;

  @override
  ConsumerState<AiChatStream> createState() => AiChatStreamState();
}

class AiChatStreamState extends ConsumerState<AiChatStream> {
  late String _historyKey;
  bool get _isKnowledge => _historyKey == 'skill.$aiDictionarySkillId';
  AiChatScope get _scope => _isKnowledge
      ? AiChatScope.knowledge
      : _historyKey.startsWith('screen.')
          ? AiChatScope.selection
          : widget.scope;
  String _keyFor({String? skillId, String? homePromptId}) =>
      aiHistoryKey(widget.scope.storageKey,
          skillId: skillId,
          homePromptId: homePromptId,
          screen: widget.draftScreen);
  String get _draftScreen =>
      widget.draftScreen ?? (_isKnowledge ? 'knowledge' : widget.scope.name);
  bool get _homeHistory =>
      widget.showAllScopesHistory && widget.scope == AiChatScope.library;
  bool get _isDetached =>
      _scope == AiChatScope.library &&
      ref.read(aiChatProvider(AiChatScope.library).notifier).isDetachedHistory;
  bool get _draftOnly =>
      Prefs().aiDraftFor(_draftScreen, legacyDefault: widget.initialDraftOnly);
  final TextEditingController inputController = TextEditingController();
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  Stream<List<ChatMessage>>? _messageStream;
  StreamController<List<ChatMessage>>? _messageController;
  StreamSubscription<List<ChatMessage>>? _messageSubscription;
  final AiChatScrollController _scrollController = AiChatScrollController();
  GlobalKey _replyStartKey = GlobalKey(debugLabel: 'ai-reply-start');
  final FocusNode _inputFocusNode = FocusNode();
  bool _isStreaming = false;
  bool _showSkillPrompts = false;
  bool get _isReaderSkills =>
      !_isKnowledge &&
      _scope != AiChatScope.selection &&
      widget.showSkillControls &&
      (widget.scope == AiChatScope.reader ||
          widget.quickPromptChips.isNotEmpty);
  List<AiQuickPromptChip> get _readingChips =>
      widget.quickPromptChipsBuilder?.call() ?? widget.quickPromptChips;

  void _onSkillPreferencesChanged() {
    if (!mounted) return;
    setState(() {
      if (_isReaderSkills) _showSkillPrompts = Prefs().aiReadingSkillsVisible;
    });
  }

  void _toggleSkillPrompts() {
    if (!_showSkillPrompts) _inputFocusNode.unfocus();
    final value = !_showSkillPrompts;
    if (_isReaderSkills) {
      Prefs().aiReadingSkillsVisible = value;
    } else {
      setState(() => _showSkillPrompts = value);
    }
  }

  Future<void> _manageReadingSkills() async {
    _inputFocusNode.unfocus();
    if (_draftScreen == 'lookup.translation') {
      await Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => Scaffold(
              appBar: AppBar(
                  title: Text(
                      ModuStrings.text(context, 'AI 翻译', 'AI Translation'))),
              body: Column(children: [
                SkillTemplateDraftTile(screen: _draftScreen),
                const Expanded(child: TranslateSetting())
              ]))));
      if (mounted) setState(() {});
      return;
    }
    if (_isKnowledge ||
        _draftScreen == 'lookup.classical' ||
        _draftScreen.contains('classical-chinese')) {
      await Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => UnifiedQuerySettings(
              section: _isKnowledge
                  ? QuerySection.knowledge
                  : QuerySection.classical,
              draftScreen: _draftScreen)));
      if (mounted) setState(() {});
      return;
    }
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (context) => Scaffold(
        appBar: AppBar(
            title: Text(ModuStrings.text(context, 'AI 设置', 'AI settings'))),
        body: _isReaderSkills
            ? AiReadingSkillsSettings(
                draftScreen: _draftScreen,
                draftDefault: widget.initialDraftOnly)
            : ListView(children: [
                SkillTemplateDraftTile(
                    screen: _draftScreen,
                    legacyDefault: widget.initialDraftOnly)
              ]),
      ),
    ));
    if (mounted) setState(() {});
  }

  bool get _compactPopup =>
      context.findAncestorWidgetOfExactType<ReaderPopup>() != null ||
      context.findAncestorWidgetOfExactType<AdjustableReaderPopup>() != null;

  bool get _usesPopupOutput => widget.embedded || _compactPopup;

  double _fontSize = 14.0;
  String? _readerSourceText;
  String? _lastSubmittedSkillId;
  String? _lastSubmittedSourceText;
  String? _lastSubmittedSourceContext;
  bool _lastSelectionRequest = false, _lastWebSearch = false;
  String? _pendingSelectionSkill;
  String? _pendingSelectionContext;
  bool _pendingSelectionRequest = false, _pendingWebSearch = false;
  bool _hasPendingTemplate = false;
  String? _pendingSourceText, _pendingHomePromptId;
  String? _lastSubmittedHomePromptId;
  CancelableLangchainRunner? _requestRunner;

  List<Map<String, String>> _getQuickPrompts(BuildContext context) {
    return [
      {
        'label': L10n.of(context).aiQuickPromptExplain,
        'prompt': L10n.of(context).aiQuickPromptExplainText,
      },
      {
        'label': L10n.of(context).aiQuickPromptOpinion,
        'prompt': L10n.of(context).aiQuickPromptOpinionText,
      },
      {
        'label': L10n.of(context).aiQuickPromptSummary,
        'prompt': L10n.of(context).aiQuickPromptSummaryText,
      },
      {
        'label': L10n.of(context).aiQuickPromptAnalyze,
        'prompt': L10n.of(context).aiQuickPromptAnalyzeText,
      },
      {
        'label': L10n.of(context).aiQuickPromptSuggest,
        'prompt': L10n.of(context).aiQuickPromptSuggestText,
      },
    ];
  }

  List<_HomeStarterPrompt> _getStarterPrompts(BuildContext context) {
    final l10n = L10n.of(context);
    return [
      _HomeStarterPrompt(homePromptRecentBooks, l10n.quickPrompt1),
      _HomeStarterPrompt(homePromptLatestSession, l10n.quickPrompt2),
      _HomeStarterPrompt(homePromptHighestProgress, l10n.quickPrompt3),
      _HomeStarterPrompt(homePromptYesterdayNotes, l10n.quickPrompt4),
      _HomeStarterPrompt(homePromptUnreadBooks, l10n.quickPrompt5),
      _HomeStarterPrompt(homePromptRecommendRecent, l10n.quickPrompt6),
      _HomeStarterPrompt(homePromptTodayHighlights, l10n.quickPrompt7),
      _HomeStarterPrompt(homePromptWeeklyReadingTime, l10n.quickPrompt8),
      _HomeStarterPrompt(homePromptNoteQuote, l10n.quickPrompt9),
      _HomeStarterPrompt(homePromptReadNext, l10n.quickPrompt10),
      _HomeStarterPrompt(homePromptOrganizeByGenre, l10n.quickPrompt11),
      _HomeStarterPrompt(homePromptOrganizeByProgress, l10n.quickPrompt12),
    ];
  }

  @override
  void initState() {
    super.initState();
    _historyKey = _keyFor(skillId: widget.initialSkillId);
    _fontSize = Prefs().aiChatFontSizeFor(_draftScreen,
        fallback: widget.inlineResults ? 15 : null);
    _showSkillPrompts = _isReaderSkills && Prefs().aiReadingSkillsVisible;
    Prefs().addListener(_onSkillPreferencesChanged);
    inputController.text = widget.initialMessage ?? '';
    _readerSourceText =
        _normalizeSourceText(widget.initialSourceText ?? widget.initialMessage);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (widget.newConversation) _resetConversation();
      if (!widget.newConversation &&
          widget.initialSkillId == null &&
          !_isDetached) {
        final currentKey =
            ref.read(aiChatProvider(_scope).notifier).currentHistoryKey;
        if (currentKey != null) setState(() => _historyKey = currentKey);
      }
      _pendingSelectionSkill = widget.initialSkillId;
      _pendingSelectionContext = widget.initialSourceContext;
      _pendingSelectionRequest = widget.initialSelectionRequest;
      _pendingWebSearch = widget.initialWebSearch;
      _hasPendingTemplate =
          widget.initialSelectionRequest || widget.initialSkillId != null;
      _pendingSourceText = _readerSourceText;
      final draftOnly = _draftOnly;
      if (widget.sendImmediate && !(_hasPendingTemplate && draftOnly)) {
        _sendMessage(
            skillId: widget.initialSkillId, sourceText: _readerSourceText);
      } else if (_hasPendingTemplate && draftOnly && !widget.embedded) {
        _focusDraft();
      }
    });
    _scrollToBottom();
  }

  @override
  void didUpdateWidget(covariant AiChatStream oldWidget) {
    super.didUpdateWidget(oldWidget);
    final changedScreen = oldWidget.draftScreen != widget.draftScreen ||
        oldWidget.scope != widget.scope;
    if (changedScreen) {
      _cancelStreaming();
      _historyKey = _keyFor(skillId: widget.initialSkillId);
      _resetConversation();
      _fontSize = Prefs().aiChatFontSizeFor(_draftScreen,
          fallback: widget.inlineResults ? 15 : null);
    }
    if (changedScreen ||
        oldWidget.initialMessage != widget.initialMessage ||
        oldWidget.initialSourceText != widget.initialSourceText) {
      _readerSourceText = _normalizeSourceText(
          widget.initialSourceText ?? widget.initialMessage);
      _pendingSelectionSkill = widget.initialSkillId;
      _pendingSelectionContext = widget.initialSourceContext;
      _pendingSelectionRequest = widget.initialSelectionRequest;
      _pendingWebSearch = widget.initialWebSearch;
      _hasPendingTemplate =
          widget.initialSelectionRequest || widget.initialSkillId != null;
      _pendingSourceText = _readerSourceText;
      _pendingHomePromptId = null;
      inputController.text = widget.initialMessage ?? '';
    }
  }

  String? _normalizeSourceText(String? value) {
    final normalized = value?.trim();
    return normalized == null || normalized.isEmpty ? null : normalized;
  }

  void setReaderSourceText(String? value) {
    final normalized = _normalizeSourceText(value);
    _readerSourceText = normalized;
    _clearSelectionOptions();
    if (normalized != null) {
      inputController.text = normalized;
    }
  }

  void _resetConversation() {
    _cancelStreaming();
    _scrollController.stopFollowing();
    _messageSubscription?.cancel();
    _messageSubscription = null;
    _messageController?.close();
    _messageController = null;
    ref.read(aiChatProvider(_scope).notifier).clear();
    setState(() {
      _messageStream = null;
      _lastSubmittedSkillId = null;
      _lastSubmittedSourceText = null;
      _lastSubmittedSourceContext = null;
      _lastSelectionRequest = _lastWebSearch = false;
      _pendingSelectionSkill = _pendingSelectionContext = null;
      _pendingSelectionRequest = _pendingWebSearch = false;
      _hasPendingTemplate = false;
      _pendingSourceText = _pendingHomePromptId = null;
      _lastSubmittedHomePromptId = null;
      _showSkillPrompts = _isReaderSkills && Prefs().aiReadingSkillsVisible;
    });
  }

  void _clearSelectionOptions() {
    _lastSubmittedSourceContext = null;
    _lastSelectionRequest = _lastWebSearch = false;
    _clearPendingTemplate();
  }

  void _clearPendingTemplate() {
    _pendingSelectionSkill = _pendingSelectionContext = null;
    _pendingSelectionRequest = _pendingWebSearch = false;
    _hasPendingTemplate = false;
    _pendingSourceText = _pendingHomePromptId = null;
  }

  void _focusDraft() {
    inputController.selection =
        TextSelection.collapsed(offset: inputController.text.length);
    _inputFocusNode.requestFocus();
  }

  void _useSkillTemplate(String prompt,
      {String? skillId, String? sourceText, String? homePromptId}) {
    if (_isStreaming) return;
    _clearPendingTemplate();
    _hasPendingTemplate = true;
    _pendingSelectionSkill = skillId;
    _pendingSourceText = _normalizeSourceText(sourceText);
    _pendingHomePromptId = homePromptId;
    inputController.value = TextEditingValue(
        text: prompt,
        selection: TextSelection.collapsed(offset: prompt.length));
    if (_draftOnly) {
      _focusDraft();
    } else {
      _sendMessage();
    }
  }

  /// Also works when the existing split panel keeps this State alive.
  void beginSelectionQuestion(
      {required String message,
      required String sourceText,
      String? sourceContext,
      bool selectionRequest = false,
      bool webSearch = false,
      String? skillId,
      bool sendImmediate = true}) {
    _cancelStreaming();
    _historyKey = _keyFor(skillId: skillId);
    _resetConversation();
    _readerSourceText = _normalizeSourceText(sourceText);
    _pendingSelectionSkill = skillId;
    _pendingSelectionContext = sourceContext;
    _pendingSelectionRequest = selectionRequest;
    _pendingWebSearch = webSearch;
    _hasPendingTemplate = selectionRequest || skillId != null;
    _pendingSourceText = _readerSourceText;
    inputController.text = message;
    if (sendImmediate && !(_hasPendingTemplate && _draftOnly)) {
      _sendMessage(skillId: skillId, sourceText: _readerSourceText);
    } else if (_hasPendingTemplate && _draftOnly) {
      _focusDraft();
    }
  }

  @override
  void dispose() {
    Prefs().removeListener(_onSkillPreferencesChanged);
    _requestRunner?.cancel();
    inputController.dispose();
    _messageSubscription?.cancel();
    _messageController?.close();
    _scrollController.dispose();
    _inputFocusNode.dispose();
    super.dispose();
  }

  AiProvider? _currentProvider(List<AiProvider> enabledProviders) {
    final selectedId = widget.serviceIdentifier == null
        ? Prefs().selectedAiService
        : Prefs().translationAiService;
    try {
      return enabledProviders.firstWhere((p) => p.id == selectedId);
    } catch (_) {
      return enabledProviders.isNotEmpty ? enabledProviders.first : null;
    }
  }

  String _modelLabel(AiProvider provider) {
    final model = provider.model;
    if (model.trim().isNotEmpty) return model;
    // Fallback: look up default model from built-in templates
    final defaults = buildDefaultAiServices();
    for (final d in defaults) {
      if (d.identifier == provider.id) return d.defaultModel;
    }
    return '';
  }

  void _onProviderSelected(String providerId) {
    if (_isStreaming) return;
    if (widget.serviceIdentifier != null) {
      setState(() => Prefs().translationAiService = providerId);
      return;
    }
    ref.read(aiProvidersProvider.notifier).setSelectedProvider(providerId);
  }

  String _effortLabel(BuildContext context, AiReasoningEffort effort) {
    return switch (effort) {
      AiReasoningEffort.auto => ModuStrings.text(context, '自动', 'Auto'),
      AiReasoningEffort.none => ModuStrings.text(context, '关闭', 'Off'),
      AiReasoningEffort.low => ModuStrings.text(context, '低', 'Low'),
      AiReasoningEffort.medium => ModuStrings.text(context, '中', 'Medium'),
      AiReasoningEffort.high => ModuStrings.text(context, '高', 'High'),
    };
  }

  Widget _buildEffortButton(AiProvider provider) {
    final theme = Theme.of(context);
    final level = _effortLabel(context, provider.reasoningEffort);
    final isAuto = provider.reasoningEffort == AiReasoningEffort.auto;
    return Builder(
      builder: (buttonContext) => IconButton(
        key: const ValueKey('ai-model-effort-menu'),
        tooltip: ModuStrings.format(
          context,
          '思考强度：{level}',
          'Reasoning effort: {level}',
          values: {'level': level},
        ),
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
        visualDensity: VisualDensity.compact,
        iconSize: 16,
        onPressed: _isStreaming
            ? null
            : () => _showEffortMenu(buttonContext, provider),
        icon: Icon(
          isAuto ? Icons.psychology_alt_outlined : Icons.psychology_alt,
          size: 16,
          color: isAuto
              ? theme.colorScheme.onSurfaceVariant
              : theme.colorScheme.primary,
        ),
      ),
    );
  }

  Future<void> _showEffortMenu(
      BuildContext buttonContext, AiProvider provider) async {
    final renderBox = buttonContext.findRenderObject() as RenderBox?;
    if (renderBox == null) return;
    final offset = renderBox.localToGlobal(Offset.zero);
    final size = renderBox.size;
    final selected = await showMenu<AiReasoningEffort>(
      context: buttonContext,
      popUpAnimationStyle: AppMotion.style,
      position: RelativeRect.fromLTRB(
        offset.dx,
        offset.dy + size.height,
        offset.dx + size.width,
        offset.dy + size.height + 1,
      ),
      items: [
        for (final effort in AiReasoningEffort.values)
          PopupMenuItem<AiReasoningEffort>(
            value: effort,
            child: Row(
              children: [
                Expanded(child: Text(_effortLabel(buttonContext, effort))),
                if (effort == provider.reasoningEffort)
                  const Icon(Icons.check, size: 16),
              ],
            ),
          ),
      ],
    );
    if (selected == null || selected == provider.reasoningEffort) return;
    ref
        .read(aiProvidersProvider.notifier)
        .updateProvider(provider.copyWith(reasoningEffort: selected));
  }

  AiProvider? _providerById(List<AiProvider> providers, String id) {
    for (final p in providers) {
      if (p.id == id) return p;
    }
    return null;
  }

  void _scrollToBottom({bool force = true}) {
    _scrollController.followAfterLayout(force: force);
  }

  Map<String, String> _historyChoices(List<AiChatHistoryEntry> entries) {
    final choices = <String, String>{
      widget.scope.storageKey: widget.title ?? L10n.of(context).aiChat,
      for (final chip in _readingChips)
        if (chip.skillId != aiDictionarySkillId)
          _keyFor(skillId: chip.skillId): chip.label,
      if (widget.scope == AiChatScope.library)
        for (final prompt in _getStarterPrompts(context))
          _keyFor(homePromptId: prompt.id): prompt.text,
    };
    for (final entry in entries) {
      if (entry.scope == widget.scope.storageKey &&
          entry.effectiveHistoryKey != 'skill.$aiDictionarySkillId') {
        choices.putIfAbsent(entry.effectiveHistoryKey,
            () => entry.skillLabels.values.firstOrNull ?? _deriveTitle(entry));
      }
    }
    choices.putIfAbsent(
        _historyKey, () => widget.title ?? L10n.of(context).aiChat);
    return choices;
  }

  List<Widget> _menuActions(BuildContext context) => [
        IconButton(
            key: const ValueKey('manage-reading-skills'),
            tooltip: ModuStrings.text(context, '设置', 'Settings'),
            icon: const Icon(Icons.tune),
            onPressed: _manageReadingSkills),
        IconButton(
            key: const ValueKey('ai-new-conversation'),
            tooltip: ModuStrings.text(context, '新建对话', 'New conversation'),
            icon: const Icon(Icons.edit_document),
            onPressed: _isStreaming ? null : _clearMessage),
        IconButton(
            key: const ValueKey('ai-chat-history'),
            icon: const Icon(Icons.history),
            tooltip: L10n.of(context).history,
            onPressed: () {
              // Re-read the on-disk history whenever the picker opens: another
              // reader window/instance may have saved a conversation meanwhile.
              unawaited(ref.read(aiHistoryProvider.notifier).reload());
              if (widget.inlineResults) {
                showModalBottomSheet<void>(
                    context: context,
                    isScrollControlled: true,
                    builder: (_) => Consumer(
                        builder: (context, historyRef, _) => SizedBox(
                            height: MediaQuery.sizeOf(context).height * .7,
                            child: _buildHistoryDrawer(context,
                                historyRef: historyRef))));
              } else {
                _scaffoldKey.currentState?.openDrawer();
              }
            }),
        Builder(
            builder: (context) => IconButton(
                key: const ValueKey('ai-chat-options'),
                icon: const Icon(Icons.more_vert),
                onPressed: () => _showFontSizeMenu(context))),
      ];

  Widget _buildHistoryDrawer(BuildContext context, {WidgetRef? historyRef}) {
    final historyState = (historyRef ?? ref).watch(aiHistoryProvider);
    final detached = _isDetached;
    return SafeArea(
      child: Column(
        children: [
          ListTile(
            title: Text(L10n.of(context).conversationHistory),
            trailing: DeleteConfirm(
              delete: () => _confirmClearHistory(context),
              deleteIcon: Icon(Icons.delete_sweep),
            ),
          ),
          if (_homeHistory && detached)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const ValueKey('ai-history-back-home'),
                  icon: const Icon(Icons.arrow_back, size: 16),
                  label: Text(ModuStrings.text(
                      context, '返回主界面历史', 'Back to home history')),
                  onPressed: () {
                    _cancelStreaming();
                    ref.read(aiChatProvider(_scope).notifier).clear();
                    setState(() {
                      _historyKey = _keyFor(skillId: widget.initialSkillId);
                      _messageStream = null;
                      _lastSubmittedHomePromptId = null;
                      _lastSubmittedSkillId = null;
                      _lastSubmittedSourceText = null;
                    });
                  },
                ),
              ),
            ),
          if ((_isReaderSkills || _scope == AiChatScope.library) &&
              !_homeHistory &&
              widget.showSkillControls)
            Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: DropdownButton<String>(
                    key: const ValueKey('ai-history-skill'),
                    isExpanded: true,
                    value: _historyKey,
                    items:
                        _historyChoices(historyState.asData?.value ?? const [])
                            .entries
                            .map((entry) => DropdownMenuItem(
                                value: entry.key,
                                child: Text(entry.value,
                                    overflow: TextOverflow.ellipsis)))
                            .toList(),
                    onChanged: (value) {
                      if (value != null && value != _historyKey) {
                        _resetConversation();
                        setState(() => _historyKey = value);
                      }
                    })),
          Expanded(
            child: historyState.when(
              data: (items) {
                final List<AiChatHistoryEntry> scopedItems;
                if (_homeHistory) {
                  // The home page lists every saved conversation. Reading,
                  // selection and knowledge entries keep their own scope/key
                  // on disk; they are shown first with a clear badge because
                  // their first prompt often matches a home prompt verbatim.
                  final all = items
                      .where((entry) => entry.messages.isNotEmpty)
                      .toList(growable: false);
                  final reading =
                      all.where(_isReadingHistoryEntry).toList(growable: false);
                  final home = all
                      .where((entry) => !_isReadingHistoryEntry(entry))
                      .toList(growable: false);
                  scopedItems = [
                    ...reading,
                    ...home.where(
                        (entry) => entry.effectiveHistoryKey == _historyKey),
                    ...home.where(
                        (entry) => entry.effectiveHistoryKey != _historyKey),
                  ];
                } else {
                  scopedItems = items
                      .where(
                          (entry) => entry.effectiveHistoryKey == _historyKey)
                      .toList(growable: false);
                }
                if (scopedItems.isEmpty && !(_homeHistory && detached)) {
                  return Center(
                    child: Text(L10n.of(context).noConversationTip),
                  );
                }
                return ListView.separated(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  itemCount: scopedItems.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 6),
                  itemBuilder: (context, index) {
                    final entry = scopedItems[index];
                    return _buildHistoryTile(context, entry);
                  },
                );
              },
              loading: () => const Center(
                  child:
                      EinkStaticIndicator(child: CircularProgressIndicator())),
              error: (error, stack) => Center(
                child: Text(L10n.of(context).failedToLoadHistoryTip),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Reading/selection/knowledge conversations are stored under their own
  /// scope but listed in the home AI history next to home conversations.
  bool _isReadingHistoryEntry(AiChatHistoryEntry entry) =>
      entry.scope != AiChatScope.library.storageKey ||
      entry.effectiveHistoryKey == 'skill.$aiDictionarySkillId';

  Widget _buildHistoryTile(BuildContext context, AiChatHistoryEntry entry) {
    final allProviders = ref.watch(aiProvidersProvider);
    final provider = _providerById(allProviders, entry.serviceId);
    final statusColor =
        entry.completed ? Colors.green : Theme.of(context).colorScheme.tertiary;
    final title = _deriveTitle(entry);
    final readingEntry = _homeHistory && _isReadingHistoryEntry(entry);
    final subtitle = readingEntry
        ? _readingHistorySubtitle(provider, entry)
        : _buildHistorySubtitle(provider, entry);

    return FilledContainer(
      margin: EdgeInsets.symmetric(horizontal: 8),
      padding: EdgeInsets.all(8),
      radius: 15,
      child: GestureDetector(
        onTap: () => _handleHistoryTap(context, entry),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (readingEntry)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    entry.effectiveHistoryKey == 'skill.$aiDictionarySkillId'
                        ? ModuStrings.text(context, 'AI 知识', 'AI Knowledge')
                        : ModuStrings.text(context, '阅读对话', 'Reading chat'),
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color:
                            Theme.of(context).colorScheme.onPrimaryContainer),
                  ),
                ),
              ),
            Text(
              title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelMedium,
                      ),
                      Text(
                        _formatTimestamp(entry.updatedAt),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelSmall,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.circle, size: 10, color: statusColor),
                    DeleteConfirm(
                        delete: () => _confirmDeleteHistory(context, entry)),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  String _buildHistorySubtitle(AiProvider? provider, AiChatHistoryEntry entry) {
    final serviceLabel = provider?.title ?? entry.serviceId;
    if (entry.model.isEmpty) {
      return serviceLabel;
    }
    return '$serviceLabel · ${entry.model}';
  }

  /// Source line for a reading/selection/knowledge conversation shown on the
  /// home page. Falls back to the service/model when it has no book.
  String _readingHistorySubtitle(
      AiProvider? provider, AiChatHistoryEntry entry) {
    final key = entry.effectiveHistoryKey;
    final bookId = entry.readingRequest?.bookId;
    final String? source;
    if (key == 'skill.$aiDictionarySkillId') {
      source = ModuStrings.text(context, 'AI 知识', 'AI Knowledge');
    } else if (entry.scope == AiChatScope.reader.storageKey ||
        entry.scope == AiChatScope.selection.storageKey) {
      source = bookId != null
          ? ModuStrings.text(
              context, '阅读对话 · 书籍 #$bookId', 'Reading chat · Book #$bookId')
          : ModuStrings.text(context, '阅读对话', 'Reading chat');
    } else {
      source = null;
    }
    if (source == null) return _buildHistorySubtitle(provider, entry);
    final model = _buildHistorySubtitle(provider, entry);
    return '$source · $model';
  }

  Widget? _providerLogo(AiProvider? provider) {
    return provider == null
        ? null
        : AiProviderLogo(provider: provider, size: 20);
  }

  String _deriveTitle(AiChatHistoryEntry entry) {
    for (final message in entry.messages) {
      if (message is HumanChatMessage) {
        final content = message.contentAsString.trim();
        if (content.isNotEmpty) {
          final firstLine = content.split('\n').first.trim();
          return firstLine;
        }
      }
    }
    if (entry.messages.isNotEmpty) {
      return 'Conversation';
    }
    return 'Empty conversation';
  }

  String _formatTimestamp(int timestamp) {
    final dateTime = DateTime.fromMillisecondsSinceEpoch(timestamp).toLocal();
    String twoDigits(int value) => value.toString().padLeft(2, '0');
    final date =
        '${dateTime.year}-${twoDigits(dateTime.month)}-${twoDigits(dateTime.day)}';
    final time = '${twoDigits(dateTime.hour)}:${twoDigits(dateTime.minute)}';
    return '$date $time';
  }

  Future<void> _handleHistoryTap(
    BuildContext context,
    AiChatHistoryEntry entry,
  ) async {
    if (_isStreaming) {
      _cancelStreaming();
    }
    _messageSubscription?.cancel();
    _messageSubscription = null;
    final controller = _messageController;
    if (controller != null && !controller.isClosed) {
      await controller.close();
    }
    if (!mounted || !context.mounted) return;
    _messageController = null;

    final notifier = ref.read(aiChatProvider(_scope).notifier);
    final openAsDetached = _homeHistory && _isReadingHistoryEntry(entry);
    if (openAsDetached) {
      // Reading conversations stay in their own scope on disk. They are
      // continued in the library chat as plain text without reader tools.
      notifier.loadDetachedHistoryEntry(entry);
      _historyKey = _keyFor(skillId: widget.initialSkillId);
    } else {
      notifier.loadHistoryEntry(entry);
      _historyKey = entry.effectiveHistoryKey;
    }
    _clearSelectionOptions();

    setState(() {
      _readerSourceText = null;
      _lastSubmittedSkillId = null;
      _lastSubmittedSourceText = null;
      _lastSubmittedHomePromptId = entry.homePromptId;
      _messageStream = null;
      _showSkillPrompts = _isReaderSkills && Prefs().aiReadingSkillsVisible;
      // reset state when switching service
    });

    Navigator.of(context).pop();
    _scrollToBottom();
  }

  Future<void> _confirmDeleteHistory(
    BuildContext context,
    AiChatHistoryEntry entry,
  ) async {
    final deletingCurrent =
        ref.read(aiChatProvider(_scope).notifier).currentSessionId ==
                entry.id &&
            (entry.scope == _scope.storageKey ||
                entry.effectiveHistoryKey == _historyKey ||
                _isDetached);
    if (deletingCurrent) {
      _cancelStreaming();
      ref.read(aiChatProvider(_scope).notifier).clear();
    }
    await ref.read(aiHistoryProvider.notifier).remove(entry.id);

    if (!mounted) return;
    if (deletingCurrent) {
      _clearSelectionOptions();
      ref.read(aiChatProvider(_scope).notifier).clear();
      setState(() {
        _lastSubmittedSkillId = null;
        _lastSubmittedSourceText = null;
        _lastSubmittedHomePromptId = null;
        _messageStream = null;
        // reset state when conversation changes
      });
    }
  }

  Future<void> _confirmClearHistory(BuildContext context) async {
    _cancelStreaming();
    if (_homeHistory && _isDetached) {
      // Clearing from a detached reading chat clears only that entry's own
      // original history key, never the home conversations.
      final key = ref.read(aiChatProvider(_scope).notifier).currentHistoryKey;
      ref.read(aiChatProvider(_scope).notifier).clear();
      _clearSelectionOptions();
      if (key != null) {
        await ref.read(aiHistoryProvider.notifier).clearHistoryKey(key);
      }
      if (!mounted) return;
      setState(() {
        _historyKey = _keyFor(skillId: widget.initialSkillId);
        _lastSubmittedSkillId = null;
        _lastSubmittedSourceText = null;
        _lastSubmittedHomePromptId = null;
        _messageStream = null;
        _showSkillPrompts = false;
      });
      return;
    }
    ref.read(aiChatProvider(_scope).notifier).clear();
    _clearSelectionOptions();
    await ref.read(aiHistoryProvider.notifier).clearHistoryKey(_historyKey);
    if (!mounted) return;
    ref.read(aiChatProvider(_scope).notifier).clear();
    setState(() {
      _lastSubmittedSkillId = null;
      _lastSubmittedSourceText = null;
      _lastSubmittedHomePromptId = null;
      _messageStream = null;
      _showSkillPrompts = _isReaderSkills && Prefs().aiReadingSkillsVisible;
    });
  }

  void _sendMessage({
    String? messageOverride,
    bool isRegenerate = false,
    String? skillId,
    String? sourceText,
    String? sourceContext,
    bool selectionRequest = false,
    bool webSearch = false,
    String? homePromptId,
  }) {
    if (_isStreaming) {
      return;
    }

    final message = (messageOverride ?? inputController.text).trim();
    if (message.isEmpty) return;
    // A typed dictionary follow-up belongs to its saved answer, not to an
    // unsubmitted template or to a later selection in the reader.
    final confirmingDictionarySearch =
        skillId == null && isDictionaryWebConfirmation(message);
    if (!isRegenerate &&
        confirmingDictionarySearch &&
        messageOverride == null) {
      _clearPendingTemplate();
    }
    if (!isRegenerate &&
        !confirmingDictionarySearch &&
        _hasPendingTemplate &&
        (skillId == null || skillId == _pendingSelectionSkill)) {
      skillId ??= _pendingSelectionSkill ??
          (_pendingSelectionRequest ? selectionToolbarSkillId : null);
      sourceText ??= _pendingSourceText;
      sourceContext ??= _pendingSelectionContext;
      selectionRequest = selectionRequest || _pendingSelectionRequest;
      webSearch = webSearch || _pendingWebSearch;
      homePromptId ??= _pendingHomePromptId;
      _clearPendingTemplate();
    } else if (!isRegenerate && !confirmingDictionarySearch) {
      // A reader-skill chip is a separate task, not the pending toolbar command.
      _clearPendingTemplate();
    }
    // Resolve pending home templates before deciding whether this is a
    // plain follow-up to the reading chat.
    if (_homeHistory && _isDetached) {
      if (isRegenerate ||
          (skillId == null && !selectionRequest && homePromptId == null)) {
        skillId = null;
        selectionRequest = false;
        webSearch = false;
        homePromptId = null;
        _historyKey = _keyFor(skillId: widget.initialSkillId);
      } else if (homePromptId == null) {
        ref.read(aiChatProvider(_scope).notifier).clear();
      }
    }
    // Only an explicitly invoked skill/selection starts an independent task.
    // Text entered in this conversation (also after restoring history) is a
    // follow-up: retain its session and previous user/assistant messages.
    if (!isRegenerate &&
        !confirmingDictionarySearch &&
        (skillId != null || selectionRequest || homePromptId != null)) {
      _historyKey = _keyFor(skillId: skillId, homePromptId: homePromptId);
    }
    if (_scope != AiChatScope.library &&
        !isRegenerate &&
        !confirmingDictionarySearch &&
        (skillId != null || selectionRequest)) {
      ref.read(aiChatProvider(_scope).notifier).clear();
    }
    if (!isRegenerate && homePromptId != null) {
      ref.read(aiChatProvider(_scope).notifier).clear();
    }
    // A follow-up action must not overwrite an unsent question or template.
    if (messageOverride == null) inputController.clear();
    _lastSubmittedSkillId = skillId;
    _lastSubmittedSourceText = _normalizeSourceText(sourceText);
    _lastSubmittedSourceContext = sourceContext;
    _lastSelectionRequest = selectionRequest;
    _lastWebSearch = webSearch;
    _lastSubmittedHomePromptId = homePromptId;

    _messageSubscription?.cancel();
    _messageController?.close();

    _requestRunner?.cancel();
    final requestRunner = _requestRunner = CancelableLangchainRunner();
    final controller = StreamController<List<ChatMessage>>();
    var requestFailed = false;
    final stream = ref.read(aiChatProvider(_scope).notifier).sendMessageStream(
          message,
          ref,
          isRegenerate,
          skillId: skillId,
          sourceText: _lastSubmittedSourceText,
          sourceContext: _lastSubmittedSourceContext,
          selectionRequest: _lastSelectionRequest,
          webSearch: _lastWebSearch,
          homePromptId: homePromptId,
          historyKey: _historyKey,
          serviceIdentifier: widget.serviceIdentifier == null
              ? null
              : Prefs().translationAiService,
          responseFilter: widget.responseFilter,
          requestRunner: requestRunner,
        );

    setState(() {
      _messageController = controller;
      _messageStream = controller.stream;
      _isStreaming = true;
      _replyStartKey = GlobalKey(debugLabel: 'ai-reply-start');
      _showSkillPrompts = _isReaderSkills && Prefs().aiReadingSkillsVisible;
    });
    _scrollToBottom();

    _messageSubscription = stream.listen(
      (event) {
        if (controller.isClosed || !identical(_requestRunner, requestRunner)) {
          return;
        }
        controller.add(event);
        _scrollToBottom(force: false);
      },
      onError: (error, stack) {
        if (controller.isClosed || !identical(_requestRunner, requestRunner)) {
          return;
        }
        requestFailed = true;
        if (isRegenerate && mounted) {
          setState(() => _messageStream = null);
          AnxToast.show(error.toString().replaceFirst('Bad state: ', ''));
        } else {
          controller.addError(error, stack);
        }
        if (!controller.isClosed) {
          controller.close();
        }
        if (mounted) {
          setState(() {
            _isStreaming = false;
            if (!isRegenerate && inputController.text.isEmpty) {
              inputController.text = message;
            }
          });
        }
      },
      onDone: () {
        if (!controller.isClosed) {
          controller.close();
        }
        if (!identical(_requestRunner, requestRunner)) return;
        if (mounted) {
          setState(() {
            _isStreaming = false;
          });
          if (!requestFailed) {
            _scrollController.returnToReplyStartAfterLayout(_replyStartKey);
          }
        }
      },
      cancelOnError: false,
    );
  }

  void _useQuickPrompt(String prompt) {
    setState(() => _showSkillPrompts = false);
    final subject = inputController.text.trim();
    if (subject.isEmpty) {
      inputController
        ..text = '$prompt '
        ..selection = TextSelection.collapsed(offset: prompt.length + 1);
      _inputFocusNode.requestFocus();
      return;
    }
    _useSkillTemplate('$prompt $subject');
  }

  void _clearMessage() {
    if (_isStreaming) {
      return;
    }
    _clearSelectionOptions();
    _messageSubscription?.cancel();
    _messageSubscription = null;
    _messageController?.close();
    _messageController = null;
    setState(() {
      ref.read(aiChatProvider(_scope).notifier).clear();
      _showSkillPrompts = _isReaderSkills && Prefs().aiReadingSkillsVisible;
      _readerSourceText = null;
      _lastSubmittedSkillId = null;
      _lastSubmittedSourceText = null;
      _lastSubmittedHomePromptId = null;
      _messageStream = null;
    });
  }

  void _regenerateLastMessage() {
    if (_isStreaming) {
      return;
    }
    final messages = ref.read(aiChatProvider(_scope)).value;
    if (messages == null || messages.isEmpty) {
      return;
    }

    for (int i = messages.length - 1; i >= 0; i--) {
      final message = messages[i];
      if (message is HumanChatMessage) {
        final draft = _hasPendingTemplate ? inputController.value : null;
        setState(() {
          inputController.text = message.contentAsString;
          _sendMessage(
            isRegenerate: true,
            skillId: _lastSubmittedSkillId,
            sourceText: _lastSubmittedSourceText,
            sourceContext: _lastSubmittedSourceContext,
            selectionRequest: _lastSelectionRequest,
            webSearch: _lastWebSearch,
            homePromptId: _lastSubmittedHomePromptId,
          );
          if (draft != null) inputController.value = draft;
        });
        break;
      }
    }
  }

  void _copyMessageContent(String content) {
    final parsed = parseReasoningContent(content);
    final clipboardText = parsed.copyableAnswer;
    if (clipboardText.isEmpty) return;
    Clipboard.setData(ClipboardData(text: clipboardText));
    AnxToast.show(L10n.of(context).notesPageCopied);
  }

  void _selectReplyVersion(int index, int version) {
    if (_isStreaming) return;
    final notifier = ref.read(aiChatProvider(_scope).notifier);
    unawaited(notifier.selectReplyVersion(index, version));
    if (_messageStream != null) {
      setState(() => _messageStream = null);
    }
  }

  Widget _buildReplyVersionSwitcher(
      int index, List<AiReplyVersion> versions, int selected) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final canSwitch = !_isStreaming && versions.length > 1;
    final current = selected.clamp(0, versions.length - 1);
    return Row(
      key: ValueKey('ai-reply-version-switcher-$index'),
      mainAxisSize: MainAxisSize.min,
      children: [
        _VersionArrowButton(
          key: ValueKey('ai-reply-version-prev-$index'),
          icon: Icons.chevron_left,
          tooltip: ModuStrings.text(context, '上一版本', 'Previous version'),
          onPressed: canSwitch && current > 0
              ? () => _selectReplyVersion(index, current - 1)
              : null,
        ),
        Text(
          '${current + 1} / ${versions.length}',
          key: ValueKey('ai-reply-version-label-$index'),
          style: theme.textTheme.bodySmall?.copyWith(color: muted),
        ),
        _VersionArrowButton(
          key: ValueKey('ai-reply-version-next-$index'),
          icon: Icons.chevron_right,
          tooltip: ModuStrings.text(context, '下一版本', 'Next version'),
          onPressed: canSwitch && current < versions.length - 1
              ? () => _selectReplyVersion(index, current + 1)
              : null,
        ),
      ],
    );
  }

  void _cancelStreaming() {
    if (!_isStreaming) return;
    _scrollController.stopFollowing();
    _requestRunner?.cancel();
    _requestRunner = null;
    _messageSubscription?.cancel();
    _messageSubscription = null;
    _messageController?.close();
    _messageController = null;
    final notifier = ref.read(aiChatProvider(_scope).notifier);
    final restoringRegeneration = notifier.isRegenerating;
    unawaited(notifier.restoreAfterCancelledRegenerate());
    setState(() {
      _isStreaming = false;
      // A cancelled regeneration returns to the previously selected reply.
      // Otherwise retain the closed stream's last snapshot and its viewport.
      if (restoringRegeneration) _messageStream = null;
    });
  }

  void _showFontSizeMenu(BuildContext context) {
    final renderBox = context.findRenderObject() as RenderBox?;
    final offset = renderBox?.localToGlobal(Offset.zero) ?? Offset.zero;
    final size = renderBox?.size ?? Size.zero;

    showMenu(
      popUpAnimationStyle: AppMotion.style,
      context: context,
      position: RelativeRect.fromLTRB(
        offset.dx,
        offset.dy + size.height,
        offset.dx + size.width,
        offset.dy + size.height + 1,
      ),
      items: [
        if (_compactPopup && widget.showSkillControls && !widget.inlineResults)
          PopupMenuItem(
            enabled: false,
            child: SkillTemplateDraftTile(
                compact: true,
                screen: _draftScreen,
                legacyDefault: widget.initialDraftOnly),
          ),
        if (_usesPopupOutput)
          PopupMenuItem(
            onTap: () => showPopupOutputSettings(context),
            child: Text(ModuStrings.text(
                context, '弹窗输出字体与字号', 'Popup result font and size')),
          )
        else
          PopupMenuItem(
            enabled: false,
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: StatefulBuilder(
              builder: (context, setMenuState) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      L10n.of(context).aiChatFontSize,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    Row(
                      children: [
                        Text(
                          '${_fontSize.round()}',
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                        Expanded(
                          child: Slider(
                            value: _fontSize,
                            min: 10.0,
                            max: 24.0,
                            divisions: 14,
                            onChanged: (value) {
                              setMenuState(() {});
                              setState(() {
                                _fontSize = value;
                              });
                              Prefs().setAiChatFontSizeFor(_draftScreen, value);
                            },
                          ),
                        ),
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
      ],
    );
  }

  ChatMessage? _getLastAssistantMessage() {
    // The message stream/list already drives rendering. Watching here would
    // also rebuild the entire Scaffold for each partial response.
    final messages = ref.read(aiChatProvider(_scope)).asData?.value;
    if (messages == null || messages.isEmpty) {
      return null;
    }

    for (int i = messages.length - 1; i >= 0; i--) {
      if (messages[i] is AIChatMessage) {
        return messages[i];
      }
    }
    return null;
  }

  Widget _buildSkillPicker(BuildContext context) {
    Widget option({
      required Key key,
      required String label,
      required VoidCallback onPressed,
      IconData icon = Icons.auto_awesome_outlined,
    }) =>
        TextButton.icon(
          key: key,
          style: TextButton.styleFrom(
            alignment: Alignment.centerLeft,
            minimumSize: const Size(0, 44),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          ),
          icon: Icon(icon, size: 18),
          label: Text(label),
          onPressed: _isStreaming ? null : onPressed,
        );

    final hasReaderSkills = _isReaderSkills;
    final chips = _readingChips;
    return Material(
      key: const ValueKey('ai-skill-picker'),
      color: ReaderMenuAppearance.translucent(context)
          ? Colors.transparent
          : Theme.of(context).colorScheme.surface,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: SingleChildScrollView(
        key: ValueKey(
            hasReaderSkills ? 'reader-skill-chips' : 'home-quick-prompts'),
        primary: false,
        padding: const EdgeInsets.all(8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (hasReaderSkills)
              for (final (index, chip) in chips.indexed)
                option(
                  key: ValueKey('reader-skill-$index'),
                  label: chip.label,
                  icon: chip.icon,
                  onPressed: () {
                    _useSkillTemplate(chip.prompt,
                        skillId: chip.skillId, sourceText: _readerSourceText);
                  },
                )
            else ...[
              for (final (index, prompt) in _getQuickPrompts(context).indexed)
                option(
                  key: ValueKey('ai-quick-prompt-$index'),
                  label: prompt['label']!,
                  onPressed: () => _useQuickPrompt(prompt['prompt']!),
                ),
              const Divider(),
              for (final prompt in _getStarterPrompts(context))
                option(
                  key: ValueKey('home-prompt-${prompt.id}'),
                  label: prompt.text,
                  onPressed: () {
                    _useSkillTemplate(prompt.text, homePromptId: prompt.id);
                  },
                ),
            ],
            if (hasReaderSkills && chips.isEmpty)
              Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(ModuStrings.value(
                      Localizations.localeOf(context),
                      'reading_skills_none',
                      'No reading skills enabled. Enable them in Manage.'))),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final allProviders = ref.watch(aiProvidersProvider);
    final enabledProviders = allProviders.where((p) => p.enabled).toList();
    final currentProvider = _currentProvider(enabledProviders);
    final selectedId = currentProvider?.id;

    var aiService = PopupMenuButton<String>(
      popUpAnimationStyle: AppMotion.style,
      enabled: !_isStreaming,
      onSelected: _onProviderSelected,
      itemBuilder: (context) {
        return enabledProviders.map((provider) {
          final isSelected = provider.id == selectedId;
          final label = _modelLabel(provider);
          final logo = _providerLogo(provider);
          return PopupMenuItem<String>(
            value: provider.id,
            child: Row(
              children: [
                if (logo != null) logo else const SizedBox(width: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    label.isNotEmpty
                        ? '${provider.title} · $label'
                        : provider.title,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (isSelected) const Icon(Icons.check, size: 16),
              ],
            ),
          );
        }).toList(growable: false);
      },
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_providerLogo(currentProvider) != null)
            _providerLogo(currentProvider)!,
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              currentProvider != null
                  ? () {
                      final label = _modelLabel(currentProvider);
                      return label.isNotEmpty
                          ? '${currentProvider.title} · $label'
                          : currentProvider.title;
                    }()
                  : '',
              style: Theme.of(context).textTheme.bodySmall,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 4),
          const Icon(Icons.expand_more, size: 16),
        ],
      ),
    );
    // Protect the painted border, not only the controls inside it. Fullscreen
    // readers can report zero safe insets, so retain a small outer gap too.
    Widget inputBox({required bool compact}) => SafeArea(
          top: false,
          minimum: const EdgeInsets.fromLTRB(8, 0, 8, 8),
          child: FilledContainer(
            padding: const EdgeInsets.all(4),
            radius: 15,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!compact &&
                    !_compactPopup &&
                    !widget.inlineResults &&
                    widget.showSkillControls)
                  SkillTemplateDraftTile(
                      compact: true,
                      screen: _draftScreen,
                      legacyDefault: widget.initialDraftOnly),
                TextField(
                  key: const ValueKey('ai-message-input'),
                  controller: inputController,
                  style: widget.inlineResults
                      ? const TextStyle(fontSize: 15, height: 1.5)
                      : null,
                  focusNode: _inputFocusNode,
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: widget.inlineResults
                        ? ModuStrings.text(context, '继续提问…', 'Ask a follow-up…')
                        : L10n.of(context).aiHintInputPlaceholder,
                    border: InputBorder.none,
                    suffixIcon: compact
                        ? Row(mainAxisSize: MainAxisSize.min, children: [
                            IconButton(
                              tooltip: ModuStrings.text(
                                  context, '收起键盘', 'Hide keyboard'),
                              icon: const Icon(Icons.keyboard_hide, size: 18),
                              onPressed: _inputFocusNode.unfocus,
                            ),
                            IconButton(
                              key: const ValueKey('ai-send-message'),
                              icon: Icon(_isStreaming ? Icons.stop : Icons.send,
                                  size: 18),
                              onPressed: _isStreaming
                                  ? _cancelStreaming
                                  : _sendMessage,
                            ),
                          ])
                        : null,
                  ),
                  maxLines: compact ? 1 : (_compactPopup ? 3 : 5),
                  minLines: 1,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _sendMessage(),
                ),
                if (!compact && !_compactPopup) const SizedBox(height: 4),
                if (!compact)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Row(
                          children: [
                            Flexible(child: aiService),
                            if (currentProvider != null)
                              _buildEffortButton(currentProvider),
                            if (currentProvider != null)
                              IconButton(
                                key: const ValueKey('ai-model-picker-button'),
                                icon: const Icon(Icons.tune, size: 16),
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(),
                                visualDensity: VisualDensity.compact,
                                onPressed: () async {
                                  final selected = await showModelPickerDialog(
                                    context: context,
                                    provider: currentProvider,
                                    currentModel: currentProvider.model,
                                    currentEffort:
                                        currentProvider.reasoningEffort,
                                  );
                                  if (selected == null) return;
                                  final model = selected.model.isEmpty
                                      ? currentProvider.model
                                      : selected.model;
                                  if (model != currentProvider.model ||
                                      selected.reasoningEffort !=
                                          currentProvider.reasoningEffort) {
                                    ref
                                        .read(aiProvidersProvider.notifier)
                                        .updateProvider(
                                          currentProvider.copyWith(
                                            model: model,
                                            reasoningEffort:
                                                selected.reasoningEffort,
                                          ),
                                        );
                                  }
                                },
                              ),
                          ],
                        ),
                      ),
                      if (!widget.inlineResults &&
                          widget.showSkillControls &&
                          (_isReaderSkills || _scope == AiChatScope.library))
                        IconButton(
                          key: const ValueKey('ai-skill-prompts-toggle'),
                          tooltip: _showSkillPrompts
                              ? ModuStrings.text(
                                  context, '收起技能标签', 'Hide skill shortcuts')
                              : ModuStrings.text(
                                  context, '展开技能标签', 'Show skill shortcuts'),
                          isSelected: _showSkillPrompts,
                          icon:
                              const Icon(Icons.auto_awesome_outlined, size: 18),
                          selectedIcon:
                              const Icon(Icons.auto_awesome, size: 18),
                          onPressed: () {
                            _toggleSkillPrompts();
                          },
                        ),
                      IconButton(
                        key: const ValueKey('ai-send-message'),
                        icon: Icon(_isStreaming ? Icons.stop : Icons.send,
                            size: 18),
                        onPressed:
                            _isStreaming ? _cancelStreaming : _sendMessage,
                      ),
                    ],
                  ),
              ],
            ),
          ),
        );

    if (widget.inlineResults) {
      if (EnvVar.isAppStore &&
          Prefs().shouldShowHint(HintKey.aiDataSharingConsent)) {
        return _buildDataSharingConsent(context);
      }
      Widget error(Object error) => Padding(
          padding: const EdgeInsets.all(16),
          child: Text(error.toString().replaceFirst('Bad state: ', ''),
              key: const ValueKey('ai-request-error'),
              style: TextStyle(color: Theme.of(context).colorScheme.error)));
      Widget loading() => const Padding(
          padding: EdgeInsets.all(16),
          child: EinkStaticIndicator(child: LinearProgressIndicator()));
      return Column(mainAxisSize: MainAxisSize.min, children: [
        Align(
            alignment: Alignment.centerRight,
            child: Wrap(children: _menuActions(context))),
        if (_messageStream != null)
          StreamBuilder<List<ChatMessage>>(
              stream: _messageStream,
              builder: (context, snapshot) {
                if (snapshot.hasError) return error(snapshot.error!);
                if (!snapshot.hasData) {
                  return snapshot.connectionState == ConnectionState.done
                      ? const SizedBox.shrink()
                      : loading();
                }
                return _buildMessageList(snapshot.data!);
              })
        else
          ref.watch(aiChatProvider(_scope)).when(
              data: _buildMessageList,
              loading: loading,
              error: (e, _) => error(e)),
        inputBox(compact: false),
      ]);
    }

    return Scaffold(
      key: _scaffoldKey,
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        toolbarHeight: _compactPopup ? 44 : null,
        titleSpacing: _compactPopup ? 8 : null,
        title: Text(widget.title ??
            (_isKnowledge
                ? ModuStrings.text(context, 'AI 知识', 'AI Knowledge')
                : L10n.of(context).aiChat)),
        automaticallyImplyLeading: false,
        actions: [
          ..._menuActions(context),
          if (widget.trailing != null) ...widget.trailing!,
        ],
      ),
      drawer: Drawer(
        child: _buildHistoryDrawer(context),
      ),
      body: EnvVar.isAppStore &&
              Prefs().shouldShowHint(HintKey.aiDataSharingConsent)
          ? _buildDataSharingConsent(context)
          : LayoutBuilder(builder: (context, viewport) {
              // Landscape keyboards and split panes can leave less room than
              // the full composer. Keep the editor and send action reachable;
              // the draft/skill/model controls return when the keyboard closes.
              final compact = viewport.maxHeight < 240;
              return Column(
                children: [
                  if (!compact) const AiBudgetProgressBar(),
                  Expanded(
                    child: LayoutBuilder(
                        builder: (context, constraints) => Column(
                              children: [
                                Expanded(
                                    child:
                                        Stack(fit: StackFit.expand, children: [
                                  _messageStream != null
                                      ? StreamBuilder<List<ChatMessage>>(
                                          stream: _messageStream,
                                          builder: (context, snapshot) {
                                            if (snapshot.hasError) {
                                              return SingleChildScrollView(
                                                padding:
                                                    const EdgeInsets.all(24),
                                                child: Text(
                                                    snapshot.error
                                                        .toString()
                                                        .replaceFirst(
                                                            'Bad state: ', ''),
                                                    key: const ValueKey(
                                                        'ai-request-error'),
                                                    style: TextStyle(
                                                        color: Theme.of(context)
                                                            .colorScheme
                                                            .error)),
                                              );
                                            }
                                            if (!snapshot.hasData) {
                                              if (snapshot.connectionState ==
                                                  ConnectionState.done) {
                                                return const SizedBox.expand();
                                              }
                                              return EinkStaticIndicator(
                                                  child: Skeletonizer.zone(
                                                      child: Bone.multiText()));
                                            }

                                            final messages = snapshot.data!;
                                            if (messages.isEmpty) {
                                              return const SizedBox.expand();
                                            }

                                            return _buildMessageList(messages);
                                          },
                                        )
                                      : ref.watch(aiChatProvider(_scope)).when(
                                            data: (messages) {
                                              if (messages.isEmpty) {
                                                return const SizedBox.expand();
                                              }

                                              return _buildMessageList(
                                                  messages);
                                            },
                                            loading: () => EinkStaticIndicator(
                                                child: Skeletonizer.zone(
                                                    child: Bone.multiText())),
                                            error: (error, stack) => Center(
                                                child: Text('error: $error')),
                                          ),
                                  if (!compact &&
                                      widget.showSkillControls &&
                                      !_isReaderSkills)
                                    Positioned.fill(
                                      child: IgnorePointer(
                                        ignoring: !_showSkillPrompts,
                                        child: Align(
                                          alignment: Alignment.topCenter,
                                          child: AnimatedSwitcher(
                                            duration: AppMotion.duration(
                                                const Duration(
                                                    milliseconds: 220)),
                                            reverseDuration: AppMotion.duration(
                                                const Duration(
                                                    milliseconds: 180)),
                                            switchInCurve: Curves.easeOutCubic,
                                            switchOutCurve: Curves.easeInCubic,
                                            layoutBuilder: (currentChild,
                                                    previousChildren) =>
                                                Stack(
                                              alignment: Alignment.topCenter,
                                              children: [
                                                ...previousChildren,
                                                if (currentChild != null)
                                                  currentChild,
                                              ],
                                            ),
                                            transitionBuilder:
                                                (child, animation) =>
                                                    FadeTransition(
                                              opacity: animation,
                                              child: SizeTransition(
                                                sizeFactor: animation,
                                                alignment: Alignment.topCenter,
                                                child: child,
                                              ),
                                            ),
                                            child: _showSkillPrompts
                                                ? KeyedSubtree(
                                                    key: const ValueKey(
                                                        'ai-skill-picker-open'),
                                                    child: SizedBox(
                                                      width: double.infinity,
                                                      child: _buildSkillPicker(
                                                          context),
                                                    ),
                                                  )
                                                : const SizedBox.shrink(
                                                    key: ValueKey(
                                                        'ai-skill-picker-closed')),
                                          ),
                                        ),
                                      ),
                                    ),
                                ])),
                                if (!compact &&
                                    widget.showSkillControls &&
                                    _isReaderSkills)
                                  AnimatedSwitcher(
                                    duration: AppMotion.duration(
                                        const Duration(milliseconds: 240)),
                                    reverseDuration: AppMotion.duration(
                                        const Duration(milliseconds: 200)),
                                    switchInCurve: Curves.easeOutCubic,
                                    switchOutCurve: Curves.easeInCubic,
                                    layoutBuilder:
                                        (currentChild, previousChildren) =>
                                            Stack(
                                      alignment: Alignment.bottomCenter,
                                      children: [
                                        ...previousChildren,
                                        if (currentChild != null) currentChild,
                                      ],
                                    ),
                                    transitionBuilder: (child, animation) =>
                                        SizeTransition(
                                      sizeFactor: animation,
                                      alignment: Alignment.bottomCenter,
                                      child: FadeTransition(
                                        opacity: animation,
                                        child: child,
                                      ),
                                    ),
                                    child: _showSkillPrompts
                                        ? SizedBox(
                                            key: const ValueKey(
                                                'ai-skill-picker-open'),
                                            height:
                                                (constraints.maxHeight * 0.4)
                                                    .clamp(0.0, 280.0),
                                            child: _buildSkillPicker(context),
                                          )
                                        : const SizedBox.shrink(
                                            key: ValueKey(
                                                'ai-skill-picker-closed')),
                                  ),
                              ],
                            )),
                  ),
                  inputBox(compact: compact),
                ],
              );
            }),
    );
  }

  Widget _buildDataSharingConsent(BuildContext context) {
    final theme = Theme.of(context);
    final maxWidth = MediaQuery.sizeOf(context).width * 0.9;
    final constrainedWidth = maxWidth > 500 ? 500.0 : maxWidth;

    return Container(
      color: ReaderMenuAppearance.translucent(context)
          ? Colors.transparent
          : theme.colorScheme.surface,
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: constrainedWidth),
            child: FilledContainer(
              padding: const EdgeInsets.all(24),
              radius: 20,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.privacy_tip_outlined,
                    size: 56,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(height: 20),
                  Text(
                    L10n.of(context).aiDataSharingTitle,
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    L10n.of(context).aiDataSharingContent,
                    style: theme.textTheme.bodyMedium,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 24),
                  AnxButton(
                    onPressed: () {
                      Prefs().setShowHint(HintKey.aiDataSharingConsent, false);
                      setState(() {});
                    },
                    child: Text(L10n.of(context).aiDataSharingAgree),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMessageList(List<ChatMessage> messages) {
    if (messages.isEmpty) return const SizedBox.shrink();
    final latestReplyIndex =
        messages.lastIndexWhere((message) => message is AIChatMessage);
    final sessionId =
        ref.read(aiChatProvider(_scope).notifier).currentSessionId;
    final history = ref.watch(aiHistoryProvider).asData?.value ??
        const <AiChatHistoryEntry>[];
    final labels = <int, String>{};
    for (final entry in history) {
      if (entry.id == sessionId) {
        labels.addAll(entry.skillLabels);
        break;
      }
    }
    final chatNotifier = ref.read(aiChatProvider(_scope).notifier);
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: _scrollController.handleMetricsNotification,
      child: NotificationListener<ScrollNotification>(
        onNotification: _scrollController.handleNotification,
        child: ListView.builder(
          controller: widget.inlineResults ? null : _scrollController,
          primary: false,
          shrinkWrap: widget.inlineResults,
          physics: widget.inlineResults
              ? const NeverScrollableScrollPhysics()
              : null,
          itemCount: messages.length,
          itemBuilder: (context, index) {
            final message = messages[index];
            final isStreaming = _isStreaming && index == messages.length - 1;
            return _buildMessageItem(message, index, isStreaming,
                skillLabel: labels[index],
                usageRecordId: chatNotifier.usageRecordIdAt(index),
                replyVersions: chatNotifier.replyVersionsAt(index),
                selectedReplyVersion:
                    chatNotifier.selectedReplyVersionAt(index),
                replyStartKey:
                    index == latestReplyIndex ? _replyStartKey : null);
          },
        ),
      ),
    );
  }

  Widget _buildMessageItem(
    ChatMessage message,
    int index,
    bool isStreaming, {
    String? skillLabel,
    String? usageRecordId,
    List<AiReplyVersion> replyVersions = const [],
    int selectedReplyVersion = 0,
    GlobalKey? replyStartKey,
  }) {
    final isUser = message is HumanChatMessage;
    final content = chatMessageDisplayContent(message);
    if (isUser) {
      skillLabel ??= skillMessageLabel(content);
      for (final chip in _readingChips) {
        if (skillLabel == null && chip.prompt.trim() == content.trim()) {
          skillLabel = chip.label;
          break;
        }
      }
      if (skillLabel != null) {
        return Align(
          alignment: Alignment.centerRight,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Chip(
              key: ValueKey('ai-message-skill-$index'),
              avatar: const Icon(Icons.auto_awesome_outlined, size: 16),
              label: Text(skillLabel),
            ),
          ),
        );
      }
    }
    final parsed = parseReasoningContent(content);
    final isLongMessage = content.length > 300;
    final lastAssistantMessage = _getLastAssistantMessage();
    final canSearchOnline = !isUser &&
        _scope != AiChatScope.library &&
        identical(message, lastAssistantMessage) &&
        content.trim().isNotEmpty &&
        ref.read(aiChatProvider(_scope).notifier).currentDictionarySelection !=
            null;

    return Padding(
      padding: EdgeInsets.only(
        bottom: 8.0,
        left: isUser ? 8.0 : 0,
        right: isUser ? 0 : 8.0,
      ),
      child: Row(
        mainAxisAlignment:
            isUser ? MainAxisAlignment.end : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(width: 8),
          Flexible(
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: isUser
                    ? Theme.of(context).colorScheme.surfaceContainer
                    : Theme.of(context).colorScheme.surface,
                borderRadius: BorderRadius.only(
                  topLeft: isUser ? const Radius.circular(12) : Radius.zero,
                  topRight: isUser ? Radius.zero : const Radius.circular(12),
                  bottomLeft: isUser ? Radius.zero : const Radius.circular(12),
                  bottomRight: isUser ? const Radius.circular(12) : Radius.zero,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  isUser
                      ? _buildCollapsibleText(content, isLongMessage)
                      : _cappedReplyText(_buildAssistantTimeline(
                          parsed, isStreaming,
                          replyStartKey: replyStartKey)),
                  if (canSearchOnline && !_isStreaming)
                    Padding(
                      key: const ValueKey('dictionary-web-confirmation-hint'),
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(ModuStrings.text(
                          context,
                          '如需联网补查，请点击下方的联网搜索按钮。',
                          'To check online, click the “Search online” button below.')),
                    ),
                  if (!isUser)
                    Wrap(
                      alignment: WrapAlignment.end,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (canSearchOnline)
                          TextButton(
                            key: const ValueKey('dictionary-web-follow-up'),
                            onPressed: _isStreaming
                                ? null
                                : () => _sendMessage(
                                      messageOverride: ModuStrings.value(
                                        Localizations.localeOf(context),
                                        'ui_dictionary_web_confirm_command',
                                        '确认联网搜索',
                                      ),
                                    ),
                            child: Text(ModuStrings.value(
                              Localizations.localeOf(context),
                              'selection_ai_web_search',
                              '联网搜索',
                            )),
                          ),
                        if (identical(message, lastAssistantMessage))
                          TextButton(
                            key: const ValueKey('ai-regenerate-message'),
                            onPressed: _regenerateLastMessage,
                            child: Text(L10n.of(context).aiRegenerate),
                          ),
                        if (replyVersions.length > 1)
                          _buildReplyVersionSwitcher(
                              index, replyVersions, selectedReplyVersion),
                        TextButton(
                          key: const ValueKey('ai-copy-message'),
                          onPressed:
                              isStreaming || parsed.copyableAnswer.isEmpty
                                  ? null
                                  : () => _copyMessageContent(content),
                          child: Text(L10n.of(context).commonCopy),
                        ),
                        AiReplyUsageButton(
                          recordId: usageRecordId,
                          enabled: !isStreaming,
                        ),
                      ],
                    ),
                  if (identical(message, lastAssistantMessage))
                    SizedBox(
                      height: 28,
                      child: isStreaming
                          ? Align(
                              alignment: Alignment.centerRight,
                              child: _buildLiveUsageHint(context, parsed),
                            )
                          : null,
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
        ],
      ),
    );
  }

  /// AI replies follow their own size setting. On systems with very large font
  /// scaling, cap the rendered size of reply content at the scaled size of the
  /// app's body text (with a 1.5x ceiling) so reply paragraphs do not dwarf
  /// other app text.
  Widget _cappedReplyText(Widget child) {
    final media = MediaQuery.of(context);
    final systemScale = media.textScaler.scale(1.0);
    if (systemScale <= 1.0) return child;
    final baseSize = _usesPopupOutput
        ? (PopupOutputStyle.read().size ?? _fontSize)
        : _fontSize;
    if (baseSize <= 0) return child;
    final cappedSystemScale = systemScale > 1.5 ? 1.5 : systemScale;
    final target = 14.0 * cappedSystemScale;
    final effective = (target / baseSize).clamp(1.0, systemScale).toDouble();
    if (effective >= systemScale - 0.001) return child;
    return MediaQuery(
      data: media.copyWith(textScaler: TextScaler.linear(effective)),
      child: child,
    );
  }

  String _timelineReplyText(List<ParsedReasoningEntry> timeline) {
    final buffer = StringBuffer();
    for (final entry in visibleAnswerTimeline(timeline)) {
      if (entry.type == ParsedReasoningEntryType.reply && entry.text != null) {
        buffer.write(entry.text);
      }
    }
    return buffer.toString();
  }

  int _countLiveTokens(String text, AiProvider? provider,
      {required bool reasoning}) {
    if (text.isEmpty) return 0;
    if (provider == null) return AiTokenEstimator.estimateText(text);
    final source = Prefs().isInitialized ? Prefs().aiEstimateSource : 'builtin';
    if (source != 'builtin') {
      final forcedRuleId = source == 'auto' ? null : source;
      final exact = AiTokenizerRegistry.instance.countTokens(
        text,
        providerId: provider.id,
        model: provider.model,
        forcedRuleId: forcedRuleId,
      );
      if (exact != null) return exact;
    }
    return AiEstimateCalibrator.instance.estimateOutputTokens(
      providerId: provider.id,
      protocol: provider.protocol.code,
      model: provider.model,
      baseTokens: AiTokenEstimator.estimateText(text),
      reasoning: reasoning,
    );
  }

  Widget _buildLiveUsageHint(BuildContext context, ParsedReasoning parsed) {
    final providers = ref
        .read(aiProvidersProvider)
        .where((provider) => provider.enabled)
        .toList(growable: false);
    final liveProvider = _currentProvider(providers);
    final thinkTokens = _countLiveTokens(
        _timelineReplyText(parsed.reasoningTimeline), liveProvider,
        reasoning: true);
    final replyTokens = _countLiveTokens(
        _timelineReplyText(parsed.answerTimeline), liveProvider,
        reasoning: false);
    final replying = replyTokens > 0;
    final phase = replying
        ? ModuStrings.text(context, '正在回复...', 'Replying...')
        : ModuStrings.text(context, '正在思考...', 'Thinking...');
    String estimate;
    final mode = Prefs().isInitialized ? Prefs().aiLiveEstimateMode : 'tokens';
    if (mode == 'cost') {
      final liveCost = _estimateLiveCost(
        thinkTokens: thinkTokens,
        replyTokens: replyTokens,
      );
      estimate = liveCost == null
          ? ModuStrings.text(context, '~未定价', '~unpriced')
          : '~${formatAiCost(liveCost.cost, liveCost.currency)}';
    } else {
      estimate = '~${replying ? replyTokens : thinkTokens} token';
    }
    return Text(
      '$phase $estimate',
      key: const ValueKey('ai-live-usage-estimate'),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textAlign: TextAlign.right,
      style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
    );
  }

  ({double cost, String currency})? _estimateLiveCost({
    required int thinkTokens,
    required int replyTokens,
  }) {
    final providers = ref
        .read(aiProvidersProvider)
        .where((provider) => provider.enabled)
        .toList(growable: false);
    final provider = _currentProvider(providers);
    if (provider == null) return null;
    final engine = const AiPricingEngine();
    final rule = engine.resolveRule(
      providerId: provider.id,
      protocol: provider.protocol.code,
      model: provider.model,
      baseUrl: provider.url,
      preferredRuleId: provider.pricingRuleId,
      pluginRules: AiPricingRegistry.instance.pluginRules,
      customPricing: provider.pricing,
      builtinRules: aiBuiltinPricingRules,
    );
    if (rule == null) return null;
    final notifier = ref.read(aiChatProvider(_scope).notifier);
    final input = notifier.liveInputTokens ?? 0;
    final cached = notifier.liveCachedInputTokens;
    final uncached = input - cached < 0 ? 0 : input - cached;
    final tokens = AiTokenBreakdown(
      uncachedInputTokens: uncached,
      cacheReadTokens: cached,
      cacheWriteTokens: const {},
      outputTokens: replyTokens,
      reasoningTokens: thinkTokens,
      totalTokens: input + replyTokens + thinkTokens,
    );
    final cost = engine.price(
      tokens: tokens,
      requestTime: DateTime.now(),
      rule: rule,
    );
    if (cost == null) return null;
    return (cost: cost.total, currency: cost.currency);
  }

  Widget _buildAssistantTimeline(ParsedReasoning parsed, bool isStreaming,
      {GlobalKey? replyStartKey}) {
    if (parsed.timeline.isEmpty) {
      return isStreaming
          ? EinkStaticIndicator(
              child: Skeletonizer.zone(child: Bone.multiText()))
          : const SizedBox.shrink();
    }

    final reasoningWidgets = _buildTimelineWidgets(
      parsed.reasoningTimeline,
      reasoning: true,
    );
    final answerWidgets = _buildTimelineWidgets(
      parsed.answerTimeline,
      replyStartKey: replyStartKey,
    );
    final hasReply = visibleAnswerTimeline(parsed.answerTimeline).any((entry) =>
        entry.type == ParsedReasoningEntryType.reply &&
        (entry.text?.trim().isNotEmpty ?? false));
    final widgets = <Widget>[];

    if (reasoningWidgets.isNotEmpty) {
      widgets.add(_buildThinkingPanel(reasoningWidgets));
    }
    if (answerWidgets.isNotEmpty) {
      if (widgets.isNotEmpty) {
        widgets.add(const SizedBox(height: 8));
      }
      widgets.addAll(answerWidgets);
    } else if (widgets.isEmpty && isStreaming) {
      widgets.add(EinkStaticIndicator(
          child: Skeletonizer.zone(child: Bone.multiText())));
    }

    return Column(
      // Tool-only replies (such as a generated mind map) use their own start.
      key: hasReply ? null : replyStartKey,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: widgets,
    );
  }

  List<Widget> _buildTimelineWidgets(
    List<ParsedReasoningEntry> timeline, {
    bool reasoning = false,
    GlobalKey? replyStartKey,
  }) {
    timeline = visibleAnswerTimeline(timeline);
    final widgets = <Widget>[];
    var firstReply = true;
    for (var i = 0; i < timeline.length; i++) {
      final entry = timeline[i];
      switch (entry.type) {
        case ParsedReasoningEntryType.reply:
          if (entry.text != null && entry.text!.trim().isNotEmpty) {
            final key = firstReply ? replyStartKey : null;
            Widget reply(TextStyle style) {
              final size = style.fontSize ?? _fontSize;
              return StyledMarkdown(
                key: key,
                data: entry.text!,
                fontFamily: style.fontFamily,
                fontSize: reasoning ? (size - 1).clamp(10.0, 24.0) : size,
              );
            }

            widgets.add(_usesPopupOutput
                ? PopupOutput(builder: reply)
                : reply(const TextStyle()));
            firstReply = false;
          }
          break;
        case ParsedReasoningEntryType.tool:
          if (entry.toolStep != null) {
            widgets.add(_buildToolTile(entry.toolStep!));
          }
          break;
      }

      if (i != timeline.length - 1) {
        widgets.add(const SizedBox(height: 8));
      }
    }
    return widgets;
  }

  Widget _buildThinkingPanel(List<Widget> children) {
    final theme = Theme.of(context);
    final accentColor = theme.colorScheme.secondary.withValues(alpha: 0.82);
    final subtleColor = theme.colorScheme.secondary.withValues(alpha: 0.68);
    return Theme(
      data: theme.copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        initiallyExpanded: false,
        dense: true,
        visualDensity: VisualDensity.compact,
        tilePadding: EdgeInsets.zero,
        childrenPadding: const EdgeInsets.fromLTRB(28, 2, 0, 8),
        shape: const Border(),
        collapsedShape: const Border(),
        iconColor: subtleColor,
        collapsedIconColor: subtleColor,
        leading: Icon(
          Icons.psychology_alt_outlined,
          size: 15,
          color: accentColor,
        ),
        title: Text(
          L10n.of(context).aiThinkingHint,
          style: theme.textTheme.bodySmall?.copyWith(
            color: accentColor,
            fontSize: 12,
          ),
        ),
        children: [
          Container(
            margin: const EdgeInsets.only(left: 7),
            padding: const EdgeInsets.only(left: 12),
            decoration: BoxDecoration(
              border: Border(
                left: BorderSide(
                  color: subtleColor.withValues(alpha: 0.55),
                  width: 1,
                ),
              ),
            ),
            child: Opacity(
              opacity: 0.9,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: children,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildToolTile(ParsedToolStep step) {
    if (step.name == 'bookshelf_organize') {
      return OrganizeBookshelfStepTile(step: step);
    }
    if (step.name == 'mindmap_draw') {
      return MindmapStepTile(step: step);
    }
    if (step.name == 'apply_book_tags') {
      return ApplyBookTagsStepTile(step: step);
    }
    return ToolStepTile(step: step);
  }

  Widget _buildCollapsibleText(String text, bool isLongMessage) {
    if (!isLongMessage) {
      return SelectableText(
        text,
        style: TextStyle(fontSize: _fontSize),
        selectionControls: MaterialTextSelectionControls(),
      );
    }

    return _CollapsibleText(text: text, fontSize: _fontSize);
  }
}

class _VersionArrowButton extends StatelessWidget {
  const _VersionArrowButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      icon: Icon(icon, size: 18),
      tooltip: tooltip,
      onPressed: onPressed,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
      visualDensity: VisualDensity.compact,
      iconSize: 18,
    );
  }
}

class _CollapsibleText extends StatefulWidget {
  const _CollapsibleText({required this.text, this.fontSize = 14.0});

  final String text;
  final double fontSize;

  @override
  State<_CollapsibleText> createState() => _CollapsibleTextState();
}

class _CollapsibleTextState extends State<_CollapsibleText> {
  bool _isExpanded = false;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_isExpanded)
          SelectableText(
            widget.text,
            style: TextStyle(fontSize: widget.fontSize),
            selectionControls: MaterialTextSelectionControls(),
          )
        else
          Stack(
            children: [
              SelectableText(
                widget.text.substring(0, 300),
                style: TextStyle(fontSize: widget.fontSize),
                selectionControls: MaterialTextSelectionControls(),
              ),
              Positioned(
                bottom: 0,
                left: 0,
                right: 0,
                child: Container(
                  height: 40,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Theme.of(context)
                            .colorScheme
                            .surfaceContainer
                            .withValues(alpha: 0),
                        Theme.of(context).colorScheme.surfaceContainer,
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        TextButton(
          onPressed: () {
            setState(() {
              _isExpanded = !_isExpanded;
            });
          },
          child: Text(_isExpanded
              ? L10n.of(context).aiHintCollapse
              : L10n.of(context).aiHintExpand),
        ),
      ],
    );
  }
}
