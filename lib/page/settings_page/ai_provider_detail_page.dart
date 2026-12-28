import 'package:modu_reader/widgets/settings/setting_help_title.dart';
import 'package:modu_reader/utils/app_motion.dart';
import 'package:modu_reader/l10n/modu_strings.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/enums/ai_reasoning_effort.dart';
import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/models/ai_provider.dart';
import 'package:modu_reader/providers/ai_providers.dart';
import 'package:modu_reader/service/ai/ai_builtin_pricing.dart';
import 'package:modu_reader/service/ai/ai_model_service.dart';
import 'package:modu_reader/service/ai/provider_brand.dart';
import 'package:modu_reader/service/ai/ai_pricing.dart';
import 'package:modu_reader/service/ai/ai_pricing_registry.dart';
import 'package:modu_reader/service/ai/ai_usage_record.dart';
import 'package:modu_reader/service/ai/langchain_ai_config.dart';
import 'package:modu_reader/service/ai/prompt_generate.dart';
import 'package:modu_reader/widgets/ai/ai_stream.dart';
import 'package:modu_reader/widgets/ai/ai_provider_logo.dart';
import 'package:modu_reader/widgets/ai/ai_provider_actions.dart';
import 'package:modu_reader/widgets/common/anx_button.dart';
import 'package:modu_reader/widgets/common/anx_segmented_button.dart';
import 'package:modu_reader/widgets/common/container/filled_container.dart';
import 'package:modu_reader/widgets/settings/settings_section.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:uuid/uuid.dart';

class AiProviderDetailPage extends ConsumerStatefulWidget {
  final String? providerId; // null for new provider

  const AiProviderDetailPage({
    super.key,
    required this.providerId,
  });

  @override
  ConsumerState<AiProviderDetailPage> createState() =>
      _AiProviderDetailPageState();
}

class _AiProviderDetailPageState extends ConsumerState<AiProviderDetailPage> {
  late TextEditingController _nameController;
  late TextEditingController _urlController;
  late TextEditingController _modelController;
  late TextEditingController _inputPriceController;
  late TextEditingController _outputPriceController;
  String _priceCurrency = 'CNY';
  String? _selectedRuleId;

  AiProtocol _selectedProtocol = AiProtocol.openai;
  AiReasoningEffort _reasoningEffort = AiReasoningEffort.auto;
  late double _temperature;
  late int _maxTokens;
  late int _contextTurns;
  List<AiApiKey> _apiKeys = [];
  bool _isModified = false;
  bool _isFetchingModels = false;
  final GlobalKey _fetchButtonKey = GlobalKey();

  @override
  void initState() {
    super.initState();

    final provider = widget.providerId != null
        ? ref
            .read(aiProvidersProvider)
            .where((p) => p.id == widget.providerId)
            .firstOrNull
        : null;

    _nameController = TextEditingController(text: provider?.title ?? '');
    _urlController = TextEditingController(text: provider?.url ?? '');
    _modelController = TextEditingController(text: provider?.model ?? '');
    final pricing = provider?.pricing;
    _inputPriceController = TextEditingController(
        text: _formatPriceInput(pricing?.inputPerMillion));
    _outputPriceController = TextEditingController(
        text: _formatPriceInput(pricing?.outputPerMillion));
    _priceCurrency = pricing?.currency ?? 'CNY';
    final selectedRule = provider?.pricingRuleId?.trim();
    _selectedRuleId =
        selectedRule == null || selectedRule.isEmpty ? null : selectedRule;
    _selectedProtocol = provider?.protocol ?? AiProtocol.openai;
    _reasoningEffort = provider?.reasoningEffort ?? AiReasoningEffort.auto;
    final prefs = Prefs();
    _temperature = normalizeAiTemperatureForModel(
      provider?.model ?? '',
      provider?.temperature ?? prefs.aiTemperature,
    )!
        .clamp(0.0, 1.0)
        .toDouble();
    _maxTokens =
        (provider?.maxTokens ?? prefs.aiMaxTokens).clamp(1024, 32768).toInt();
    _contextTurns =
        (provider?.contextTurns ?? prefs.aiContextTurns).clamp(2, 30).toInt();
    _apiKeys = provider?.apiKeys.toList() ?? [];

    _nameController.addListener(() => setState(() => _isModified = true));
    _urlController.addListener(() => setState(() => _isModified = true));
    _modelController.addListener(() => setState(() => _isModified = true));
    _inputPriceController.addListener(_handlePricingChanged);
    _outputPriceController.addListener(_handlePricingChanged);
    AiPricingRegistry.instance.addListener(_handlePricingRegistryChanged);
  }

  @override
  void dispose() {
    _nameController.dispose();
    _urlController.dispose();
    _modelController.dispose();
    _inputPriceController.dispose();
    _outputPriceController.dispose();
    AiPricingRegistry.instance.removeListener(_handlePricingRegistryChanged);
    super.dispose();
  }

  void _handlePricingRegistryChanged() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final provider = widget.providerId != null
        ? ref
            .watch(aiProvidersProvider)
            .where((p) => p.id == widget.providerId)
            .firstOrNull
        : null;

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.providerId == null
            ? l10n.settingsAiProvidersAdd
            : l10n.settingsAiProviderName),
        actions: [
          if (provider != null)
            IconButton(
              key: ValueKey(
                  provider.isBuiltin ? 'restore-provider' : 'delete-provider'),
              tooltip: provider.isBuiltin
                  ? ModuStrings.text(context, '恢复默认值', 'Restore defaults')
                  : ModuStrings.text(context, '删除供应商', 'Delete provider'),
              icon: Icon(
                  provider.isBuiltin ? Icons.restore : Icons.delete_outline),
              onPressed: _isFetchingModels
                  ? null
                  : () => provider.isBuiltin
                      ? _restoreDefaults(provider)
                      : _deleteProvider(provider),
            ),
          if (_isModified)
            TextButton(
              onPressed: _saveProvider,
              child: Text(l10n.commonSave),
            ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SettingsSection.content(
              title:
                  Text(ModuStrings.text(context, '服务连接', 'Service connection')),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Provider Name
                    TextField(
                      controller: _nameController,
                      decoration: InputDecoration(
                        labelText: l10n.settingsAiProviderName,
                        border: const OutlineInputBorder(),
                        prefixIcon: Padding(
                          padding: const EdgeInsets.all(10),
                          child: AiProviderLogo(
                            provider: AiProvider(
                              id: widget.providerId ?? 'preview',
                              title: _nameController.text,
                              url: _urlController.text,
                              model: _modelController.text,
                              protocol: _selectedProtocol,
                            ),
                            size: 28,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Protocol Type
                    Text(l10n.settingsAiProviderProtocol,
                        style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 8),
                    AnxSegmentedButton<AiProtocol>(
                      selected: {_selectedProtocol},
                      segments: [
                        SegmentButtonItem(
                          value: AiProtocol.openai,
                          label: l10n.settingsAiProviderProtocolOpenai,
                        ),
                        SegmentButtonItem(
                          value: AiProtocol.claude,
                          label: l10n.settingsAiProviderProtocolClaude,
                        ),
                        SegmentButtonItem(
                          value: AiProtocol.gemini,
                          label: l10n.settingsAiProviderProtocolGemini,
                        ),
                      ],
                      onSelectionChanged: (Set<AiProtocol> selection) {
                        setState(() {
                          _selectedProtocol = selection.first;
                          _isModified = true;
                        });
                      },
                    ),
                    const SizedBox(height: 16),

                    // API URL
                    TextField(
                      controller: _urlController,
                      decoration: InputDecoration(
                        labelText: l10n.settingsAiProviderUrl,
                        border: const OutlineInputBorder(),
                        helper: (_selectedProtocol == AiProtocol.openai
                                    ? l10n.settingsAiProviderUrlHint
                                    : null) ==
                                null
                            ? null
                            : SettingHelpTitle(
                                title: ModuStrings.text(context, "说明", "Help"),
                                description:
                                    (_selectedProtocol == AiProtocol.openai
                                        ? l10n.settingsAiProviderUrlHint
                                        : null)!),
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Model
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _modelController,
                            decoration: InputDecoration(
                              labelText: l10n.settingsAiProviderModel,
                              border: const OutlineInputBorder(),
                            ),
                          ),
                        ),
                        if (_selectedProtocol == AiProtocol.openai) ...[
                          const SizedBox(width: 8),
                          AnxButton(
                            key: _fetchButtonKey,
                            onPressed: _isFetchingModels ? null : _fetchModels,
                            isLoading: _isFetchingModels,
                            child: Text(l10n.settingsAiProviderFetchModels),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 24),
                  ]),
            ),

            SettingsSectionTitle(
                child: Text(
                    ModuStrings.text(context, '模型参数', 'Model parameters'))),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: _buildAdvancedSettingsCard(context),
            ),
            const SizedBox(height: 16),

            // Model pricing section
            SettingsSectionTitle(
                child: Text(
                    ModuStrings.text(context, '模型价格', 'Model pricing'))),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: _buildPricingCard(context),
            ),
            const SizedBox(height: 16),

            // API Keys Section
            SettingsSectionTitle(
                child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(l10n.settingsAiProviderApiKeys),
                IconButton(
                  icon: const Icon(Icons.add),
                  onPressed: _addApiKey,
                  tooltip: l10n.settingsAiProviderAddKey,
                ),
              ],
            )),
            const SizedBox(height: 8),

            if (_apiKeys.isEmpty)
              FilledContainer(
                margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Icon(
                        Icons.key_off_outlined,
                        color: Theme.of(context)
                            .colorScheme
                            .onSurface
                            .withAlpha(120),
                      ),
                      Text(
                        l10n.settingsAiProviderNoValidKeys,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurface
                                  .withAlpha(150),
                            ),
                        textAlign: TextAlign.center,
                      ),
                      AnxButton.icon(
                        onPressed: _addApiKey,
                        icon: const Icon(Icons.add),
                        label: Text(l10n.settingsAiProviderAddKey),
                      ),
                    ],
                  ),
                ),
              )
            else
              ..._apiKeys.asMap().entries.map((entry) {
                final index = entry.key;
                final apiKey = entry.value;
                return _buildApiKeyTile(apiKey, index);
              }),

            const SizedBox(height: 24),

            // Test Connection Button (at bottom)
            if (provider != null)
              SizedBox(
                width: double.infinity,
                child: AnxButton.outlined(
                  onPressed: _testConnection,
                  child: Text(l10n.settingsAiProviderTestConnection),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _restoreDefaults(AiProvider provider) async {
    final confirmed = await showDialog<bool>(
        animationStyle: AppMotion.style,
        context: context,
        builder: (context) => AlertDialog(
              title: Text(
                  ModuStrings.text(context, '恢复默认值？', 'Restore defaults?')),
              content: Text(ModuStrings.text(context, "恢复默认配置并清空此供应商的 API Key？",
                  "Reset this provider’s settings and clear its API keys?")),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: Text(ModuStrings.text(context, '取消', 'Cancel'))),
                TextButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: Text(
                        ModuStrings.text(context, '恢复默认值', 'Restore defaults')))
              ],
            ));
    if (confirmed != true || !mounted) return;
    final notifier = ref.read(aiProvidersProvider.notifier);
    if (notifier.getProviderById(provider.id) == null) return;
    final restored = notifier.restoreBuiltinDefaults(provider.id);
    _inputPriceController.removeListener(_handlePricingChanged);
    _outputPriceController.removeListener(_handlePricingChanged);
    _nameController.text = restored.title;
    _urlController.text = restored.url;
    _modelController.text = restored.model;
    _inputPriceController.text =
        _formatPriceInput(restored.pricing?.inputPerMillion);
    _outputPriceController.text =
        _formatPriceInput(restored.pricing?.outputPerMillion);
    _priceCurrency = restored.pricing?.currency ?? 'CNY';
    _selectedRuleId = restored.pricingRuleId;
    _inputPriceController.addListener(_handlePricingChanged);
    _outputPriceController.addListener(_handlePricingChanged);
    setState(() {
      _selectedProtocol = restored.protocol;
      _reasoningEffort = restored.reasoningEffort;
      _temperature = restored.temperature!;
      _maxTokens = restored.maxTokens!;
      _contextTurns = restored.contextTurns!;
      _apiKeys = restored.apiKeys.toList();
      _isModified = false;
    });
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content:
            Text(ModuStrings.text(context, '已恢复默认值', 'Defaults restored'))));
  }

  Future<void> _deleteProvider(AiProvider provider) async {
    if (!await confirmDeleteAiProvider(context, provider) || !mounted) return;
    ref.read(aiProvidersProvider.notifier).deleteProvider(provider.id);
    Navigator.of(context).pop();
  }

  Widget _buildAdvancedSettingsCard(BuildContext context) {
    final l10n = L10n.of(context);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final accent = colorScheme.secondary;
    return FilledContainer(
      child: ExpansionTile(
        initiallyExpanded: true,
        tilePadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        childrenPadding: const EdgeInsets.all(16),
        shape: const Border(),
        collapsedShape: const Border(),
        iconColor: accent,
        collapsedIconColor: accent.withValues(alpha: 0.82),
        title: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                Icons.tune_rounded,
                size: 18,
                color: accent,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                ModuStrings.format(
                  context,
                  '温度 {temperature} · 最大 {tokens} Token · {turns} 轮',
                  'Temperature {temperature} · {tokens} tokens · {turns} turns',
                  values: {
                    'temperature': _temperature.toStringAsFixed(1),
                    'tokens': _maxTokens,
                    'turns': _contextTurns
                  },
                ),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
        children: [
          _buildParameterSlider(
            title: ModuStrings.text(context, '温度', 'Temperature'),
            value: _temperature.toStringAsFixed(1),
            current: _temperature,
            min: 0,
            max: 1,
            divisions: 10,
            onChanged: (value) {
              setState(() {
                _temperature = value;
              });
              _saveParameters();
            },
          ),
          _buildParameterSlider(
            title: ModuStrings.text(context, '最大 Token 数', 'Max tokens'),
            value: _maxTokens.toString(),
            current: _maxTokens.toDouble(),
            min: 1024,
            max: 32768,
            divisions: 31,
            onChanged: (value) {
              setState(() {
                _maxTokens = value.round();
              });
              _saveParameters();
            },
          ),
          _buildParameterSlider(
            title: ModuStrings.text(context, '上下文轮数', 'Context turns'),
            value: _label('$_contextTurns 轮', '$_contextTurns turns'),
            current: _contextTurns.toDouble(),
            min: 2,
            max: 30,
            divisions: 28,
            onChanged: (value) {
              setState(() {
                _contextTurns = value.round();
              });
              _saveParameters();
            },
          ),
          const Divider(height: 28),
          DropdownButtonFormField<AiReasoningEffort>(
            initialValue: _reasoningEffort,
            decoration: InputDecoration(
              labelText: l10n.settingsAiProviderReasoningEffort,
              border: const OutlineInputBorder(),
            ),
            items: [
              DropdownMenuItem(
                value: AiReasoningEffort.auto,
                child: Text(l10n.settingsAiProviderReasoningEffortAuto),
              ),
              DropdownMenuItem(
                value: AiReasoningEffort.none,
                child: Text(ModuStrings.text(context, '关闭推理', 'Off')),
              ),
              DropdownMenuItem(
                value: AiReasoningEffort.low,
                child: Text(l10n.settingsAiProviderReasoningEffortLow),
              ),
              DropdownMenuItem(
                value: AiReasoningEffort.medium,
                child: Text(l10n.settingsAiProviderReasoningEffortMedium),
              ),
              DropdownMenuItem(
                value: AiReasoningEffort.high,
                child: Text(l10n.settingsAiProviderReasoningEffortHigh),
              ),
            ],
            onChanged: (value) {
              if (value == null) return;
              setState(() {
                _reasoningEffort = value;
              });
              _saveParameters();
            },
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.info_outline_rounded,
                size: 16,
                color: colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: SettingHelp(
                    title: Text(ModuStrings.text(
                        context, "推理设置", "Reasoning settings")),
                    description: Text(
                      ModuStrings.text(context, "选择模型的推理强度。不确定时选“自动”。",
                          "Choose the model’s reasoning level. Use Auto if unsure."),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                        height: 1.35,
                      ),
                    )),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildParameterSlider({
    required String title,
    required String value,
    required double current,
    required double min,
    required double max,
    required int divisions,
    required ValueChanged<double> onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('$title：$value'),
          Slider(
            value: current.clamp(min, max),
            min: min,
            max: max,
            divisions: divisions,
            label: value,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }

  Widget _buildPricingCard(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final custom = _currentPricing;
    final rule = const AiPricingEngine().resolveRule(
      providerId: widget.providerId ?? '',
      protocol: _selectedProtocol.code,
      model: _modelController.text.trim(),
      baseUrl: _urlController.text.trim(),
      preferredRuleId: _selectedRuleId,
      pluginRules: AiPricingRegistry.instance.pluginRules,
      customPricing: custom,
      builtinRules: aiBuiltinPricingRules,
    );
    return FilledContainer(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildActiveRuleInfo(context, custom, rule),
            const SizedBox(height: 4),
            _buildRuleSelector(context),
            const SizedBox(height: 12),
            Text(
              ModuStrings.text(
                context,
                '仅用于估算费用，不影响实际扣费。',
                'For cost estimates only; actual billing is unaffected.',
              ),
              style: theme.textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
                height: 1.35,
              ),
            ),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('ai-provider-input-price'),
                    controller: _inputPriceController,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [_priceInputFormatter],
                    decoration: InputDecoration(
                      labelText: ModuStrings.text(context, '输入价格', 'Input price'),
                      helperText:
                          ModuStrings.text(context, '每百万 Token', 'per 1M tokens'),
                      border: const OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    key: const ValueKey('ai-provider-output-price'),
                    controller: _outputPriceController,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [_priceInputFormatter],
                    decoration: InputDecoration(
                      labelText: ModuStrings.text(context, '输出价格', 'Output price'),
                      helperText:
                          ModuStrings.text(context, '每百万 Token', 'per 1M tokens'),
                      border: const OutlineInputBorder(),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              ModuStrings.text(context, '货币', 'Currency'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 6),
            AnxSegmentedButton<String>(
              key: const ValueKey('ai-provider-price-currency'),
              showSelectedIcon: false,
              segments: const [
                SegmentButtonItem(value: 'CNY', label: 'CNY · ¥'),
                SegmentButtonItem(value: 'USD', label: 'USD · \$'),
                SegmentButtonItem(value: 'EUR', label: 'EUR · €'),
              ],
              selected: {_priceCurrency},
              onSelectionChanged: (selection) {
                if (selection.isEmpty) return;
                setState(() => _priceCurrency = selection.first);
                _handlePricingChanged();
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildActiveRuleInfo(
    BuildContext context,
    AiModelPricing? custom,
    AiPricingRule? rule,
  ) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: colorScheme.onSurfaceVariant,
      height: 1.35,
    );
    final children = <Widget>[
      Text(
        ModuStrings.text(context, '当前计费规则', 'Active pricing rule'),
        style: theme.textTheme.titleSmall,
      ),
      const SizedBox(height: 4),
    ];
    if (custom != null && custom.isConfigured) {
      children.add(Text(
        ModuStrings.text(context, '正在使用自定义价格', 'Using custom prices'),
        style: muted,
      ));
    } else if (rule != null) {
      children.add(Text(
        '${rule.name} · ${_ruleSourceText(context, rule)}',
        style: theme.textTheme.bodyMedium,
      ));
      children.add(const SizedBox(height: 2));
      children.add(Text(_pricingRuleSummary(context, rule), style: muted));
      final extras = <String>[
        if (rule.contextTiers.isNotEmpty)
          ModuStrings.text(context, '含上下文阶梯', 'context tiers apply'),
        if (rule.timeRules.isNotEmpty)
          ModuStrings.text(context, '含时段计费', 'time windows apply'),
        if (rule.checkedAt != null)
          ModuStrings.format(context, '核对于 {date}', 'checked {date}',
              values: {'date': rule.checkedAt!}),
      ];
      if (extras.isNotEmpty) {
        children.add(const SizedBox(height: 2));
        children.add(Text(extras.join(' · '), style: muted));
      }
    } else {
      children.add(Text(
        ModuStrings.text(
          context,
          '未匹配到计费规则，可填写自定义价格。',
          'No matching rule; enter custom prices.',
        ),
        style: muted,
      ));
    }
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      ),
    );
  }

  String _ruleSourceText(BuildContext context, AiPricingRule rule) {
    final base = switch (rule.source) {
      AiPricingSource.builtin =>
        ModuStrings.text(context, '内置规则', 'Built-in rule'),
      AiPricingSource.plugin =>
        ModuStrings.text(context, '插件规则', 'Plugin rule'),
      AiPricingSource.custom =>
        ModuStrings.text(context, '自定义价格', 'Custom price'),
    };
    final label = rule.sourceLabel;
    return label == null || label.isEmpty ? base : '$base · $label';
  }

  String _pricingRuleSummary(BuildContext context, AiPricingRule rule) {
    final symbol = aiCurrencySymbol(rule.currency);
    String price(double value) => value == value.roundToDouble()
        ? value.toStringAsFixed(0)
        : value.toString();
    final pricing = rule.basePricing;
    final parts = <String>[
      ModuStrings.format(context, '输入 {price}', 'input {price}',
          values: {'price': '${price(pricing.inputPerMillion)} $symbol'}),
      if (pricing.cacheReadPerMillion != null)
        ModuStrings.format(context, '缓存读取 {price}', 'cache read {price}',
            values: {'price': '${price(pricing.cacheReadPerMillion!)} $symbol'}),
      if (pricing.cacheWriteTtlPerMillion.isNotEmpty)
        ModuStrings.format(context, '缓存写入 {prices}', 'cache write {prices}',
            values: {
              'prices': pricing.cacheWriteTtlPerMillion.entries
                  .map((entry) =>
                      '${entry.key} ${price(entry.value)} $symbol')
                  .join(' / '),
            })
      else if (pricing.cacheWritePerMillion != null)
        ModuStrings.format(context, '缓存写入 {price}', 'cache write {price}',
            values: {
              'price': '${price(pricing.cacheWritePerMillion!)} $symbol',
            }),
      ModuStrings.format(context, '输出 {price}', 'output {price}',
          values: {'price': '${price(pricing.outputPerMillion)} $symbol'}),
    ];
    return '${parts.join(' · ')} / ${ModuStrings.text(context, '百万 Token', '1M tokens')}';
  }

  static final TextInputFormatter _priceInputFormatter =
      TextInputFormatter.withFunction((oldValue, newValue) {
    if (newValue.text.isEmpty ||
        RegExp(r'^\d{0,6}(\.\d{0,4})?$').hasMatch(newValue.text)) {
      return newValue;
    }
    return oldValue;
  });

  String _formatPriceInput(double? value) {
    if (value == null) return '';
    if (value == value.roundToDouble()) return value.toStringAsFixed(0);
    return value.toString();
  }

  AiModelPricing? get _currentPricing {
    final input = double.tryParse(_inputPriceController.text.trim());
    final output = double.tryParse(_outputPriceController.text.trim());
    if (input == null && output == null) return null;
    return AiModelPricing(
      inputPerMillion: input,
      outputPerMillion: output,
      currency: _priceCurrency,
    );
  }

  void _handlePricingChanged() {
    if (_existingProvider() == null) {
      setState(() => _isModified = true);
      return;
    }
    // Prices are saved like the other model parameters: directly on the
    // existing provider, without committing unfinished endpoint/key drafts.
    _saveParameters();
  }

  Widget _buildRuleSelector(BuildContext context) {
    final theme = Theme.of(context);
    final selectedId = _selectedRuleId;
    final rules = <AiPricingRule>[
      ...aiBuiltinPricingRules,
      ...AiPricingRegistry.instance.pluginRules,
    ];
    final selectedRule = selectedId == null
        ? null
        : rules.where((rule) => rule.id == selectedId).firstOrNull;
    final label = selectedRule?.name ??
        ModuStrings.text(context, '自动匹配', 'Auto match');
    return Row(
      children: [
        Text(
          ModuStrings.text(context, '计费规则', 'Pricing rule'),
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              key: const ValueKey('ai-provider-rule-selector'),
              onPressed: () => _showRulePicker(context),
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _showRulePicker(BuildContext context) async {
    final rules = <AiPricingRule>[
      ...aiBuiltinPricingRules,
      ...AiPricingRegistry.instance.pluginRules,
    ];
    await showDialog<void>(
      animationStyle: AppMotion.style,
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(ModuStrings.text(context, '选择计费规则', 'Choose pricing rule')),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView(
            shrinkWrap: true,
            children: [
              ListTile(
                key: const ValueKey('ai-rule-option-auto'),
                title: Text(ModuStrings.text(context, '自动匹配', 'Auto match')),
                trailing:
                    _selectedRuleId == null ? const Icon(Icons.check) : null,
                onTap: () {
                  setState(() => _selectedRuleId = null);
                  Navigator.of(dialogContext).pop();
                  _handleRuleSelectionChanged();
                },
              ),
              const Divider(height: 1),
              for (final rule in rules)
                ListTile(
                  key: ValueKey('ai-rule-option-${rule.id}'),
                  title: Text(rule.name),
                  subtitle: Text(
                    '${_ruleSourceText(context, rule)} · ${_pricingRuleSummary(context, rule)}',
                  ),
                  trailing:
                      _selectedRuleId == rule.id ? const Icon(Icons.check) : null,
                  onTap: () {
                    setState(() => _selectedRuleId = rule.id);
                    Navigator.of(dialogContext).pop();
                    _handleRuleSelectionChanged();
                  },
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(ModuStrings.text(context, '取消', 'Cancel')),
          ),
        ],
      ),
    );
  }

  void _handleRuleSelectionChanged() {
    if (_existingProvider() == null) {
      setState(() => _isModified = true);
      return;
    }
    _saveParameters();
  }

  Widget _buildApiKeyTile(AiApiKey apiKey, int index) {
    final l10n = L10n.of(context);
    bool obscureKey = true;

    return FilledContainer(
      margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    apiKey.label?.isNotEmpty == true
                        ? apiKey.label!
                        : 'API Key ${index + 1}',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
                Switch(
                  value: apiKey.enabled,
                  onChanged: (value) {
                    setState(() {
                      _apiKeys[index] = AiApiKey(
                        id: apiKey.id,
                        key: apiKey.key,
                        enabled: value,
                        label: apiKey.label,
                        createdAt: apiKey.createdAt,
                      );
                      _isModified = true;
                    });
                  },
                ),
                IconButton(
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => _deleteApiKey(index),
                  tooltip: l10n.commonDelete,
                ),
              ],
            ),
            const SizedBox(height: 8),
            StatefulBuilder(
              builder: (context, setModalState) {
                return TextFormField(
                  initialValue: apiKey.key,
                  obscureText: obscureKey,
                  decoration: InputDecoration(
                    border: const OutlineInputBorder(),
                    suffixIcon: IconButton(
                      icon: Icon(
                          obscureKey ? Icons.visibility_off : Icons.visibility),
                      onPressed: () {
                        setModalState(() => obscureKey = !obscureKey);
                      },
                    ),
                  ),
                  onChanged: (value) {
                    _apiKeys[index] = AiApiKey(
                      id: apiKey.id,
                      key: value,
                      enabled: apiKey.enabled,
                      label: apiKey.label,
                      createdAt: apiKey.createdAt,
                    );
                    _isModified = true;
                  },
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  void _addApiKey() {
    final l10n = L10n.of(context);
    final labelController = TextEditingController();
    final keyController = TextEditingController();

    showDialog(
      animationStyle: AppMotion.style,
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.settingsAiProviderAddKey),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: labelController,
              decoration: InputDecoration(
                labelText: l10n.settingsAiProviderKeyLabel,
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: keyController,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'API Key',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(l10n.commonCancel),
          ),
          TextButton(
            onPressed: () {
              if (keyController.text.trim().isNotEmpty) {
                setState(() {
                  _apiKeys.add(AiApiKey(
                    id: const Uuid().v4(),
                    key: keyController.text.trim(),
                    enabled: true,
                    label: labelController.text.isNotEmpty
                        ? labelController.text
                        : null,
                    createdAt: DateTime.now(),
                  ));
                  _isModified = true;
                });
                Navigator.pop(context);
              }
            },
            child: Text(l10n.commonConfirm),
          ),
        ],
      ),
    );
  }

  Future<void> _deleteApiKey(int index) async {
    final l10n = L10n.of(context);
    bool confirmed = false;

    await SmartDialog.show(
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.commonConfirm),
        content: Text(l10n.commonDelete),
        actions: [
          TextButton(
            onPressed: () {
              confirmed = false;
              SmartDialog.dismiss();
            },
            child: Text(l10n.commonCancel),
          ),
          TextButton(
            onPressed: () {
              confirmed = true;
              SmartDialog.dismiss();
            },
            child: Text(l10n.commonConfirm),
          ),
        ],
      ),
    );

    if (confirmed) {
      setState(() {
        _apiKeys.removeAt(index);
        _isModified = true;
      });
    }
  }

  Future<void> _fetchModels() async {
    final l10n = L10n.of(context);
    final enabledKeys = _apiKeys.where((k) => k.enabled && k.key.isNotEmpty);
    if (enabledKeys.isEmpty || _urlController.text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.settingsAiProviderNoValidKeys)),
      );
      return;
    }

    setState(() => _isFetchingModels = true);

    try {
      final models = await fetchAiModels(
        url: _urlController.text.trim(),
        apiKey: enabledKeys.first.key,
        protocol: _selectedProtocol,
        liteLLM: resolveProviderBrand(_buildProviderDraft()) ==
            ProviderBrand.litellm,
      );

      if (!mounted) return;
      setState(() => _isFetchingModels = false);

      if (models.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.settingsAiProviderNoModelsFound)),
        );
        return;
      }

      // Position the dropdown below the fetch button
      final renderBox =
          _fetchButtonKey.currentContext?.findRenderObject() as RenderBox?;
      final offset = renderBox?.localToGlobal(Offset.zero) ?? Offset.zero;
      final size = renderBox?.size ?? Size.zero;

      final selected = await showMenu<String>(
        popUpAnimationStyle: AppMotion.style,
        context: context,
        position: RelativeRect.fromLTRB(
          offset.dx,
          offset.dy + size.height,
          offset.dx + size.width,
          offset.dy + size.height + 1,
        ),
        constraints: BoxConstraints(
          minWidth: 220,
          maxHeight: MediaQuery.of(context).size.height * 0.4,
        ),
        items: models
            .map(
              (modelId) => PopupMenuItem<String>(
                value: modelId,
                child: Text(modelId),
              ),
            )
            .toList(),
      );

      if (selected != null) {
        _modelController.text = selected;
        setState(() => _isModified = true);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isFetchingModels = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content:
                Text(l10n.settingsAiProviderFetchModelsFailed(e.toString())),
          ),
        );
      }
    }
  }

  void _saveProvider() {
    if (!_validateProviderDraft()) return;
    final provider = _buildProviderDraft();

    if (widget.providerId == null) {
      ref.read(aiProvidersProvider.notifier).addProvider(provider);
    } else {
      ref.read(aiProvidersProvider.notifier).updateProvider(provider);
    }

    setState(() => _isModified = false);
    Navigator.pop(context);
  }

  void _saveParameters() {
    final provider = _existingProvider();
    if (provider == null) {
      setState(() => _isModified = true);
      return;
    }
    // Parameter choices must not commit unfinished endpoint or key edits.
    ref.read(aiProvidersProvider.notifier).updateProvider(provider.copyWith(
          temperature:
              normalizeAiTemperatureForModel(provider.model, _temperature),
          maxTokens: _maxTokens,
          contextTurns: _contextTurns,
          reasoningEffort: _reasoningEffort,
          pricing: _currentPricing,
          pricingRuleId: _selectedRuleId,
        ));
  }

  void _testConnection() {
    final l10n = L10n.of(context);
    if (!_validateProviderDraft(requireApiKey: true)) return;
    final provider = _buildProviderDraft();

    SmartDialog.show(
      builder: (context) => AlertDialog(
        title: Text(l10n.commonTest),
        content: SizedBox(
          width: double.maxFinite,
          child: AiStream(
            prompt: generatePromptTest(),
            providerOverride: provider,
            regenerate: true,
          ),
        ),
      ),
    );
  }

  AiProvider? _existingProvider() {
    if (widget.providerId == null) return null;
    for (final provider in ref.read(aiProvidersProvider)) {
      if (provider.id == widget.providerId) return provider;
    }
    return null;
  }

  AiProvider _buildProviderDraft() {
    final existing = _existingProvider();
    return AiProvider(
      id: existing?.id ?? const Uuid().v4(),
      title: _nameController.text.trim(),
      url: _urlController.text.trim(),
      protocol: _selectedProtocol,
      enabled: existing?.enabled ?? true,
      isBuiltin: existing?.isBuiltin ?? false,
      apiKeys: _apiKeys,
      model: _modelController.text.trim(),
      temperature: normalizeAiTemperatureForModel(
        _modelController.text,
        _temperature,
      ),
      maxTokens: _maxTokens,
      contextTurns: _contextTurns,
      reasoningEffort: _reasoningEffort,
      keyIndex: existing?.keyIndex ?? 0,
      pricing: _currentPricing,
      pricingRuleId: _selectedRuleId,
      createdAt: existing?.createdAt ?? DateTime.now(),
      updatedAt: DateTime.now(),
    );
  }

  bool _validateProviderDraft({bool requireApiKey = false}) {
    final name = _nameController.text.trim();
    final model = _modelController.text.trim();
    final uri = Uri.tryParse(_urlController.text.trim());
    String? message;
    if (name.isEmpty) {
      message = ModuStrings.text(context, '请输入服务商名称', 'Enter a provider name');
    } else if (uri == null ||
        !uri.hasScheme ||
        uri.host.isEmpty ||
        (uri.scheme != 'http' && uri.scheme != 'https')) {
      message = ModuStrings.text(
          context, '请输入有效的 HTTP 或 HTTPS 地址', 'Enter a valid HTTP or HTTPS URL');
    } else if (model.isEmpty) {
      message =
          ModuStrings.text(context, '请输入或选择模型', 'Enter or select a model');
    } else if (requireApiKey &&
        !_apiKeys.any((key) => key.enabled && key.key.trim().isNotEmpty)) {
      message = ModuStrings.text(
          context, '请先添加并启用 API Key', 'Add and enable an API key first');
    }
    if (message == null) return true;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
    return false;
  }

  String _label(String zh, String en) {
    return Localizations.localeOf(context).languageCode == 'zh' ? zh : en;
  }
}
