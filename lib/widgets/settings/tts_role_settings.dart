import 'dart:async';

import 'package:modu_reader/widgets/settings/setting_help_title.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/l10n/modu_strings.dart';
import 'package:modu_reader/models/ai_provider.dart';
import 'package:modu_reader/models/tts_role_config.dart';
import 'package:modu_reader/providers/tts_providers.dart';
import 'package:modu_reader/service/tts/models/tts_voice.dart';
import 'package:modu_reader/service/tts/system_voice_identity.dart';
import 'package:modu_reader/service/tts/tts_handler.dart';
import 'package:modu_reader/utils/app_motion.dart';
import 'package:modu_reader/widgets/settings/settings_section.dart';
import 'package:modu_reader/widgets/settings/settings_tile.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Narration/dialogue voices, plus an optional per-book override.
///
/// Splitting a passage into two voices can increase the number of synthesis
/// requests for dialogue-heavy books, so the switch is off by default. The
/// same section serves online and system engines: for the system engine the
/// voices come from the installed system voices and are switched per run.
class TtsRoleSettingsSection extends ConsumerStatefulWidget {
  const TtsRoleSettingsSection({super.key, this.bookId});

  /// Book whose overrides are edited. Null falls back to the book that is
  /// currently being narrated (null too when opened from the settings list).
  final int? bookId;

  @override
  ConsumerState<TtsRoleSettingsSection> createState() =>
      _TtsRoleSettingsSectionState();
}

class _TtsRoleSettingsSectionState
    extends ConsumerState<TtsRoleSettingsSection> {
  List<TtsVoice>? _voices;
  String? _voicesService;
  bool _loadingVoices = false;

  /// Service for which the section already tried to load voice names on its
  /// own. Prevents a failing voice provider from being retried on every
  /// rebuild; opening a picker still retries on demand.
  String? _autoLoadService;
  late final TextEditingController _maxCharsController =
      TextEditingController(text: '${_config.aiPreprocessMaxChars}');

  TtsRoleConfig get _config => Prefs().ttsRoleConfig;

  /// Commit the typed character limit, clamping to the supported range and
  /// falling back to the current value for empty/invalid input.
  Future<void> _commitMaxChars() async {
    final parsed = int.tryParse(_maxCharsController.text.trim());
    final value = parsed == null
        ? _config.aiPreprocessMaxChars
        : TtsRoleConfig.clampAiPreprocessMaxChars(parsed);
    if (value != _config.aiPreprocessMaxChars) {
      await _save(_config.copyWith(aiPreprocessMaxChars: value));
    }
    if (mounted) _maxCharsController.text = '$value';
  }

  @override
  void dispose() {
    _maxCharsController.dispose();
    super.dispose();
  }

  int? get _bookId => widget.bookId ?? TtsHandler().playingBookId;

  Future<List<TtsVoice>?> _loadVoices() async {
    final service = Prefs().ttsService;
    if (_voices != null && _voicesService == service) return _voices;
    if (_loadingVoices) return null;
    setState(() => _loadingVoices = true);
    try {
      final voices = await ref.read(ttsVoicesProvider.future);
      if (!mounted) return null;
      if (Prefs().ttsService != service) {
        setState(() => _loadingVoices = false);
        return null;
      }
      setState(() {
        _voicesService = service;
        _voices = voices;
        _loadingVoices = false;
      });
      return voices;
    } catch (_) {
      if (mounted) setState(() => _loadingVoices = false);
      return null;
    }
  }

  String _voiceName(String shortName) {
    if (shortName.isEmpty) return '';
    for (final voice in _voices ?? const <TtsVoice>[]) {
      if (voice.shortName == shortName && voice.name.isNotEmpty) {
        return voice.name;
      }
    }
    // The voice list is loaded on demand; before that happens (or when it
    // cannot be loaded) a saved system voice would otherwise show its encoded
    // ID, e.g. `system:["Microsoft Yaoyao","zh-cn"]`.
    return systemVoiceDisplayName(shortName) ?? shortName;
  }

  /// Starts loading the provider's voice list when a saved role voice is on
  /// screen, so tiles show friendly names without opening a picker first.
  void _autoLoadVoiceNames(bool enabled, TtsRoleConfig config) {
    if (!enabled) return;
    var hasSavedVoice =
        config.narrationVoice.isNotEmpty || config.dialogueVoice.isNotEmpty;
    if (!hasSavedVoice) {
      final bookId = _bookId;
      hasSavedVoice =
          bookId != null && !Prefs().ttsRoleBookOverride(bookId).isEmpty;
    }
    if (!hasSavedVoice) return;
    final service = Prefs().ttsService;
    if (_loadingVoices ||
        _autoLoadService == service ||
        (_voices != null && _voicesService == service)) {
      return;
    }
    _autoLoadService = service;
    // Deferred out of build: _loadVoices updates state.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || Prefs().ttsService != service) return;
      unawaited(_loadVoices());
    });
  }

  Future<void> _save(TtsRoleConfig config) async {
    await Prefs().saveTtsRoleConfig(config);
    if (mounted) setState(() {});
  }

  /// Providers usable for AI preprocessing: enabled, with a valid key and a
  /// model. Mirrors the translation AI picker so the two settings stay in sync.
  List<AiProvider> get _preprocessAiProviders {
    final providers = <AiProvider>[];
    for (final raw in Prefs().getAiProviders()) {
      try {
        final provider = AiProvider.fromJson(raw as Map<String, dynamic>);
        if (provider.enabled &&
            provider.hasValidKey &&
            provider.model.trim().isNotEmpty) {
          providers.add(provider);
        }
      } catch (_) {
        // Ignore malformed legacy entries; AI settings can repair them.
      }
    }
    return providers;
  }

  /// Display label for the selected preprocessing provider, falling back to a
  /// hint when none is chosen or the chosen provider no longer exists.
  String _preprocessProviderLabel(TtsRoleConfig config) {
    final providers = _preprocessAiProviders;
    if (providers.isEmpty) {
      return ModuStrings.text(context, '无可用供应商，请先在 AI 设置中配置',
          'No provider available; configure one in AI settings first');
    }
    for (final provider in providers) {
      if (provider.id == config.aiPreprocessProviderId) {
        return '${provider.title} · ${provider.model}';
      }
    }
    return ModuStrings.text(context, '未选择（点击指定）', 'Not set (tap to choose)');
  }

  Future<void> _showPreprocessProviderPicker(TtsRoleConfig config) async {
    final providers = _preprocessAiProviders;
    if (providers.isEmpty) return;
    final selected = await showModalBottomSheet<String>(
      sheetAnimationStyle: AppMotion.style,
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  ModuStrings.text(context, '选择预处理 AI 供应商',
                      'Select preprocessing AI provider'),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
            ),
            Flexible(
              child: RadioGroup<String>(
                groupValue: config.aiPreprocessProviderId,
                onChanged: (value) => Navigator.pop(sheetContext, value),
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final provider in providers)
                      RadioListTile<String>(
                        value: provider.id,
                        title: Text(provider.title),
                        subtitle: Text(provider.model),
                      ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(sheetContext, ''),
                      child: Text(
                          ModuStrings.text(context, '使用默认', 'Use default')),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    if (selected != null && mounted) {
      final enabled = selected.isNotEmpty;
      await _save(config.copyWith(
        aiPreprocessProviderEnabled: enabled,
        aiPreprocessProviderId: selected,
      ));
    }
  }

  Future<void> _saveBook(TtsRoleBookOverride override) async {
    await Prefs().saveTtsRoleBookOverride(_bookId, override);
    if (mounted) setState(() {});
  }

  /// Per-role speed multiplier, relative to the reader's global speed.
  Future<void> _pickRate({
    required String title,
    required double current,
    required TtsRoleConfig Function(double rate) apply,
  }) async {
    var value = current;
    final result = await showDialog<double>(
      context: context,
      animationStyle: AppMotion.style,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          scrollable: true,
          title: Text(title),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('×${value.toStringAsFixed(2)}',
                  style: Theme.of(dialogContext).textTheme.headlineSmall),
              Slider(
                value: value,
                min: TtsRoleConfig.minRate,
                max: TtsRoleConfig.maxRate,
                divisions: 30,
                label: '×${value.toStringAsFixed(2)}',
                onChanged: (next) => setDialogState(() => value = next),
              ),
              SettingHelp(
                  title: Text(
                      ModuStrings.text(context, "速度校准", "Rate calibration")),
                  description: Text(ModuStrings.text(
                      dialogContext,
                      "调整倍率，使旁白和对话速度一致。",
                      "Adjust the rate to match narration and dialogue."))),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(1.0),
              child: Text(ModuStrings.text(dialogContext, '重置', 'Reset')),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(ModuStrings.text(dialogContext, '取消', 'Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(value),
              child: Text(ModuStrings.text(dialogContext, '确定', 'OK')),
            ),
          ],
        ),
      ),
    );
    if (result == null) return;
    await _save(apply(result));
  }

  Future<String?> _pickVoice({
    required String title,
    required String current,
    bool allowInherit = false,
    String inheritLabel = '',
  }) async {
    final voices = await _loadVoices();
    if (!mounted) return null;
    if (voices == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(ModuStrings.text(context, '无法获取音色列表，请检查朗读服务配置后重试。',
            'Could not load voices. Check the narration service settings and retry.')),
      ));
      return null;
    }
    final selected = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) {
        return SafeArea(
          child: FractionallySizedBox(
            heightFactor: 0.7,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(title,
                      style: Theme.of(sheetContext).textTheme.titleMedium),
                ),
                Expanded(
                  child: ListView(
                    children: [
                      if (allowInherit)
                        ListTile(
                          leading: const Icon(Icons.subdirectory_arrow_right),
                          title: Text(inheritLabel),
                          selected: current.isEmpty,
                          onTap: () => Navigator.pop(sheetContext, ''),
                        ),
                      for (final voice in voices)
                        ListTile(
                          title: Text(voice.name.isEmpty
                              ? voice.shortName
                              : voice.name),
                          subtitle: Text(voice.locale),
                          selected: voice.shortName == current,
                          onTap: () =>
                              Navigator.pop(sheetContext, voice.shortName),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
    return selected;
  }

  Future<void> _pickNarration() async {
    final picked = await _pickVoice(
      title: ModuStrings.text(context, '旁白音色', 'Narration voice'),
      current: _config.narrationVoice,
      allowInherit: true,
      inheritLabel: ModuStrings.text(
          context, '跟随当前朗读音色', 'Follow the current narration voice'),
    );
    if (picked == null) return;
    await _save(_config.copyWith(narrationVoice: picked));
  }

  Future<void> _pickDialogue() async {
    final picked = await _pickVoice(
      title: ModuStrings.text(context, '对话音色', 'Dialogue voice'),
      current: _config.dialogueVoice,
      allowInherit: true,
      inheritLabel:
          ModuStrings.text(context, '跟随旁白', 'Follow the narration voice'),
    );
    if (picked == null) return;
    await _save(_config.copyWith(dialogueVoice: picked));
  }

  Future<void> _pickBookVoice({required bool dialogue}) async {
    final bookId = _bookId;
    if (bookId == null) return;
    final override = Prefs().ttsRoleBookOverride(bookId);
    final effective = override.resolve(_config);
    final picked = await _pickVoice(
      title: dialogue
          ? ModuStrings.text(context, '本书对话音色', 'Dialogue voice for this book')
          : ModuStrings.text(
              context, '本书旁白音色', 'Narration voice for this book'),
      current: dialogue ? effective.dialogueVoice : effective.narrationVoice,
      allowInherit: true,
      inheritLabel:
          ModuStrings.text(context, '跟随全局设置', 'Follow the global setting'),
    );
    if (picked == null) return;
    await _saveBook(TtsRoleBookOverride(
      enabled: true,
      narrationVoice:
          dialogue ? override.narrationVoice : (picked.isEmpty ? null : picked),
      dialogueVoice:
          dialogue ? (picked.isEmpty ? null : picked) : override.dialogueVoice,
    ));
  }

  AbstractSettingsTile _voiceTile({
    required Key key,
    required String title,
    required String value,
    required String emptyLabel,
    required VoidCallback onTap,
    bool enabled = true,
  }) {
    return SettingsTile.navigation(
      key: key,
      title: Text(title),
      value: Text(
        value.isEmpty ? emptyLabel : value,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      enabled: enabled,
      onPressed: enabled ? (_) => onTap() : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    // The parent settings page may rebuild without this section being replaced
    // (the tile is not a const child any more), and the narration service can
    // also change elsewhere. Listening to Prefs keeps the enabled state of the
    // switch in sync with the selected engine.
    return ListenableBuilder(
      listenable: Prefs(),
      builder: (context, _) => _buildBody(context),
    );
  }

  Widget _buildBody(BuildContext context) {
    final config = _config;
    final enabled = config.enabled;
    _autoLoadVoiceNames(enabled, config);
    final dialogueValue = config.dialogueVoice.isEmpty
        ? ModuStrings.text(context, '跟随旁白', 'Follow narration')
        : _voiceName(config.dialogueVoice);

    // A settings page already provides the scrolling ListView; a nested
    // ListView here would get unbounded height and fail to lay out.
    return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          SettingsSection(
            title: Text(
                ModuStrings.text(context, '多角色朗读', 'Multi-speaker narration')),
            tiles: [
              SettingsTile.switchTile(
                key: const ValueKey('tts-role-enabled'),
                leading: const Icon(Icons.record_voice_over_outlined),
                title: Text(ModuStrings.text(
                    context, '旁白与对话分音色', 'Separate narration and dialogue')),
                description: Text(ModuStrings.text(context,
                    "引号内使用对话音色，其余使用旁白音色。",
                    "Use the dialogue voice inside quotation marks and the narrator voice elsewhere.")),
                initialValue: enabled,
                onToggle: (value) async {
                  await _save(config.copyWith(enabled: value));
                },
              ),
              if (enabled)
                _voiceTile(
                  key: const ValueKey('tts-role-narration'),
                  title: ModuStrings.text(context, '旁白音色', 'Narration voice'),
                  value: _voiceName(config.narrationVoice),
                  emptyLabel:
                      ModuStrings.text(context, '跟随当前音色', 'Current voice'),
                  onTap: _pickNarration,
                ),
              if (enabled)
                _voiceTile(
                  key: const ValueKey('tts-role-dialogue'),
                  title: ModuStrings.text(context, '对话音色', 'Dialogue voice'),
                  value: config.dialogueVoice.isEmpty ? '' : dialogueValue,
                  emptyLabel:
                      ModuStrings.text(context, '跟随旁白', 'Follow narration'),
                  onTap: _pickDialogue,
                ),
              if (enabled)
                SettingsTile.navigation(
                  key: const ValueKey('tts-role-narration-rate'),
                  leading: const Icon(Icons.speed),
                  title: Text(
                      ModuStrings.text(context, '旁白语速', 'Narration speed')),
                  value: Text('×${config.narrationRate.toStringAsFixed(2)}'),
                  description: Text(ModuStrings.text(
                      context,
                      "调整旁白和对话的倍率，使听感速度一致。",
                      "Adjust narrator and dialogue rates to match their pace.")),
                  onPressed: (_) => _pickRate(
                    title: ModuStrings.text(context, '旁白语速', 'Narration speed'),
                    current: config.narrationRate,
                    apply: (rate) => config.copyWith(narrationRate: rate),
                  ),
                ),
              if (enabled)
                SettingsTile.navigation(
                  key: const ValueKey('tts-role-dialogue-rate'),
                  leading: const Icon(Icons.speed),
                  title:
                      Text(ModuStrings.text(context, '对话语速', 'Dialogue speed')),
                  value: Text('×${config.dialogueRate.toStringAsFixed(2)}'),
                  description: Text(ModuStrings.text(context, "调整对话音色的朗读速度。",
                      "Adjust the dialogue voice’s rate.")),
                  onPressed: (_) => _pickRate(
                    title: ModuStrings.text(context, '对话语速', 'Dialogue speed'),
                    current: config.dialogueRate,
                    apply: (rate) => config.copyWith(dialogueRate: rate),
                  ),
                ),
              if (enabled)
                SettingsTile.switchTile(
                  key: const ValueKey('tts-role-ai-preprocess'),
                  leading: const Icon(Icons.auto_awesome_outlined),
                  title: Text(ModuStrings.text(
                      context, '预处理文章数据', 'Preprocess text with AI')),
                  description: Text(ModuStrings.text(
                    context,
                    "将待朗读的段落发送给「AI 设置」中的默认供应商，标注对话和旁白。需要配置 API Key，开始朗读可能稍慢，失败时自动使用引号识别。",
                    "Send upcoming passages to the default provider in AI settings to label dialogue and narration. Requires an API key. Playback may start more slowly, and quote detection is used if preprocessing fails.",
                  )),
                  initialValue: config.aiPreprocess,
                  onToggle: (value) async {
                    await _save(config.copyWith(
                      aiPreprocess: value,
                      // Turning preprocessing off also disables the dedicated
                      // provider so re-enabling starts from the safe default.
                      aiPreprocessProviderEnabled:
                          value ? config.aiPreprocessProviderEnabled : false,
                    ));
                  },
                ),
              if (enabled && config.aiPreprocess)
                SettingsTile.switchTile(
                  key:
                      const ValueKey('tts-role-ai-preprocess-provider-enabled'),
                  leading: const Icon(Icons.cloud_outlined),
                  title: Text(ModuStrings.text(
                      context, '指定 AI 服务', 'Use a dedicated AI service')),
                  description: Text(ModuStrings.text(
                    context,
                    '开启后为预处理单独指定供应商（在「AI 设置 → 供应商配置中心」中配置），与日常对话 AI 分开；不可用时自动回退默认服务。',
                    'When on, preprocessing uses a dedicated provider configured in AI settings → provider center, separate from the chat AI; falls back to the default service when unavailable.',
                  )),
                  initialValue: config.aiPreprocessProviderEnabled,
                  onToggle: (value) async {
                    await _save(config.copyWith(
                      aiPreprocessProviderEnabled: value,
                      // Auto-pick the first usable provider when enabling with
                      // no selection yet, so the switch has an immediate effect.
                      aiPreprocessProviderId:
                          value && config.aiPreprocessProviderId.isEmpty
                              ? (_preprocessAiProviders.isNotEmpty
                                  ? _preprocessAiProviders.first.id
                                  : '')
                              : config.aiPreprocessProviderId,
                    ));
                  },
                ),
              if (enabled &&
                  config.aiPreprocess &&
                  config.aiPreprocessProviderEnabled)
                SettingsTile.navigation(
                  key: const ValueKey('tts-role-ai-preprocess-provider'),
                  leading: const Icon(Icons.api_outlined),
                  title: Text(ModuStrings.text(
                      context, '预处理 AI 供应商', 'Preprocessing AI provider')),
                  value: Text(_preprocessProviderLabel(config)),
                  onPressed: (_) => _showPreprocessProviderPicker(config),
                ),
              if (enabled && config.aiPreprocess)
                CustomSettingsTile(
                  child: Padding(
                    padding: const EdgeInsetsDirectional.only(
                        start: 20, end: 20, top: 4, bottom: 12),
                    child: TextField(
                      key: const ValueKey('tts-role-ai-preprocess-max-chars'),
                      controller: _maxCharsController,
                      keyboardType: TextInputType.number,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                      ],
                      decoration: InputDecoration(
                        labelText: ModuStrings.text(context, '单次预处理最大字符数',
                            'Max characters per preprocess'),
                        helperText: ModuStrings.text(
                          context,
                          '默认 6000，范围 500–100000。越小加载越快、消耗越少。',
                          'Default 6000, range 500–100000. Smaller loads faster and costs less.',
                        ),
                        helperMaxLines: 2,
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                      onSubmitted: (_) => _commitMaxChars(),
                      onTapOutside: (_) => _commitMaxChars(),
                    ),
                  ),
                ),
            ],
          ),
          if (enabled && _bookId != null) _buildBookSection(),
        ]);
  }

  AbstractSettingsSection _buildBookSection() {
    final bookId = _bookId!;
    final override = Prefs().ttsRoleBookOverride(bookId);
    final effective = override.resolve(_config);
    final custom = !override.isEmpty;
    return SettingsSection(
      title: Text(ModuStrings.text(context, '本书音色', 'Voices for this book')),
      tiles: [
        SettingsTile.switchTile(
          key: const ValueKey('tts-role-book-enabled'),
          leading: const Icon(Icons.auto_stories_outlined),
          title: Text(ModuStrings.text(
              context, '这本书使用独立音色', 'Use custom voices for this book')),
          description: Text(ModuStrings.text(
              context, "为当前书籍单独设置音色。", "Set voices for this book.")),
          initialValue: custom,
          onToggle: (value) async {
            if (!value) {
              await _saveBook(const TtsRoleBookOverride());
              return;
            }
            await _saveBook(TtsRoleBookOverride(
              enabled: true,
              narrationVoice: effective.narrationVoice,
              dialogueVoice: effective.dialogueVoice,
            ));
          },
        ),
        if (custom)
          _voiceTile(
            key: const ValueKey('tts-role-book-narration'),
            title: ModuStrings.text(context, '本书旁白', 'Narration here'),
            value: _voiceName(effective.narrationVoice),
            emptyLabel: ModuStrings.text(context, '跟随全局', 'Global'),
            onTap: () => _pickBookVoice(dialogue: false),
          ),
        if (custom)
          _voiceTile(
            key: const ValueKey('tts-role-book-dialogue'),
            title: ModuStrings.text(context, '本书对话', 'Dialogue here'),
            value: effective.dialogueVoice.isEmpty
                ? ''
                : _voiceName(effective.dialogueVoice),
            emptyLabel: ModuStrings.text(context, '跟随旁白', 'Follow narration'),
            onTap: () => _pickBookVoice(dialogue: true),
          ),
      ],
    );
  }
}
