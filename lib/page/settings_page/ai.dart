import 'package:modu_reader/widgets/settings/setting_help_title.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/enums/ai_chat_display_mode.dart';
import 'package:modu_reader/enums/ai_panel_position.dart';
import 'package:modu_reader/l10n/generated/L10n.dart';
import 'package:modu_reader/l10n/modu_strings.dart';
import 'package:modu_reader/page/settings_page/ai_provider_list_page.dart';
import 'package:modu_reader/page/settings_page/ai_usage_page.dart';
import 'package:modu_reader/page/settings_page/ai_reading_skills.dart';
import 'package:modu_reader/page/settings_page/settings_page.dart';
import 'package:modu_reader/providers/ai_providers.dart';
import 'package:modu_reader/service/ai/ai_budget.dart';
import 'package:modu_reader/service/ai/ai_estimate_calibrator.dart';
import 'package:modu_reader/service/ai/tools/ai_tool_registry.dart';
import 'package:modu_reader/service/ai/ai_usage_record.dart';
import 'package:modu_reader/service/ai/ai_usage_store.dart';
import 'package:modu_reader/widgets/common/anx_segmented_button.dart';
import 'package:modu_reader/widgets/settings/settings_section.dart';
import 'package:modu_reader/widgets/settings/settings_tile.dart';
import 'package:modu_reader/widgets/settings/settings_title.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class AISettings extends ConsumerStatefulWidget {
  const AISettings({super.key, this.estimateCalibrator});

  /// Test hook; defaults to the app-wide estimate calibrator.
  final AiEstimateCalibrator? estimateCalibrator;

  @override
  ConsumerState<AISettings> createState() => _AISettingsState();
}

class _AISettingsState extends ConsumerState<AISettings> {
  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    ref.watch(aiProvidersProvider);

    final toolDefs = AiToolRegistry.current.definitions;
    final enabledToolIds = Prefs().enabledAiToolIds;

    final toolsTile = CustomSettingsTile(
      key: const ValueKey('ai-tools'),
      child: Column(
        children: [
          for (final tool in toolDefs)
            SettingsTile.switchTile(
              key: ValueKey('ai-tool-${tool.id}'),
              initialValue: enabledToolIds.contains(tool.id),
              onToggle: (value) {
                final next = Set<String>.from(enabledToolIds);
                if (value) {
                  next.add(tool.id);
                } else {
                  next.remove(tool.id);
                }
                Prefs().enabledAiToolIds = next.toList();
                setState(() {});
              },
              title: Text(tool.displayName(l10n)),
              description: Text(tool.description(l10n)),
            ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              key: const ValueKey('ai-tools-reset'),
              onPressed: () {
                Prefs().resetEnabledAiTools();
                setState(() {});
              },
              child: Text(l10n.commonReset),
            ),
          ),
        ],
      ),
    );

    return settingsSections(sections: [
      SettingsSection(
        title: Text(L10n.of(context).settingsAiServices),
        tiles: [
          SettingsTile.navigation(
            key: const ValueKey('ai-provider-center'),
            title: Text(l10n.settingsAiProviders),
            descriptionAsHelp: false,
            description: _buildProviderDescription(),
            onPressed: (context) {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => const AiProviderListPage(),
                ),
              );
            },
          ),
          SettingsTile.navigation(
            key: const ValueKey('ai-usage-center'),
            leading: const Icon(Icons.receipt_long_outlined),
            title: Text(ModuStrings.text(context, 'AI 调用记录', 'AI usage')),
            descriptionAsHelp: false,
            description: Text(ModuStrings.text(context, '查看 Token 用量与预估费用',
                'Review token usage and estimated cost')),
            onPressed: (context) {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => const AiUsagePage(),
                ),
              );
            },
          ),
          CustomSettingsTile(
              key: const ValueKey('ai-rpm'),
              child: _AiRpmTile(setState: () => setState(() {}))),
          // SettingsTile.navigation(
          //   leading: const Icon(Icons.chat),
          //   title: Text(L10n.of(context).aiChat),
          //   onPressed: (context) {
          //     Navigator.push(
          //       context,
          //       MotionCupertinoPageRoute(
          //         builder: (context) => const AiChatPage(),
          //       ),
          //     );
          //   },
          // ),
        ],
      ),
      SettingsSection(
        title: Text(ModuStrings.text(context, '费用控制', 'Cost control')),
        tiles: [
          CustomSettingsTile(
            key: const ValueKey('ai-budget-settings'),
            child: const _AiBudgetSettingsTile(),
          ),
          CustomSettingsTile(
            key: const ValueKey('ai-live-estimate-settings'),
            child: _AiLiveEstimateSettingsTile(
              onChanged: () => setState(() {}),
              calibrator: widget.estimateCalibrator,
            ),
          ),
        ],
      ),
      SettingsSection(
        title: Text(ModuStrings.text(context, 'AI 阅读技能', 'AI Reading Skills')),
        tiles: [
          SettingsTile.navigation(
            key: const ValueKey('ai-reading-skills-settings'),
            leading: const Icon(Icons.extension_outlined),
            title: Text(ModuStrings.text(
                context, '阅读技能与提示词', 'Reading skills and prompts')),
            description: Text(ModuStrings.text(context, '内置技能、自定义技能与功能提示词',
                'Built-in skills, custom skills and feature prompts')),
            onPressed: (context) => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => SettingsPageBody(
                  title:
                      ModuStrings.text(context, 'AI 阅读技能', 'AI Reading Skills'),
                  isMobile: true,
                  sections: const AiReadingSkillsSettings(),
                ),
              ),
            ),
          ),
        ],
      ),
      SettingsSection(
        title: Text(L10n.of(context).settingsAiChatDisplay),
        tiles: [
          aiChatDisplayModeTile(),
          if (Prefs().aiChatDisplayMode == AiChatDisplayMode.popup)
            SettingsTile.switchTile(
              key: const ValueKey('adjustable-reader-popups'),
              initialValue: Prefs().adjustableReaderPopups,
              onToggle: (value) {
                Prefs().adjustableReaderPopups = value;
                setState(() {});
              },
              title: Text(ModuStrings.text(
                  context, '允许移动和调整弹窗大小', 'Move and resize popups')),
              description: Text(ModuStrings.text(context, "拖动顶部移动窗口，拖动边缘调整大小。",
                  "Drag the top to move the window or its edges to resize it.")),
            ),
          if (Prefs().aiChatDisplayMode != AiChatDisplayMode.popup)
            aiPanelPositionTile(),
        ],
      ),
      SettingsSection(
        title: Text(l10n.settingsAiTools),
        tiles: [
          toolsTile,
        ],
      ),
      SettingsSection(
        title: Text(ModuStrings.text(context, 'AI 对话历史', 'AI chat history')),
        tiles: [
          CustomSettingsTile(
            key: const ValueKey('ai-chat-history'),
            child: ListTile(
              title: SettingHelp(
                  title: Text(
                      ModuStrings.text(context, '保留对话历史', 'Keep chat history')),
                  description: Text(ModuStrings.text(
                      context,
                      "在“AI 对话历史”中查看和管理对话。",
                      "View and manage conversations in AI chat history."))),
            ),
          ),
        ],
      ),
    ]);
  }

  // Build description showing current selected provider
  Widget? _buildProviderDescription() {
    final provider =
        ref.read(aiProvidersProvider.notifier).getSelectedProvider();
    if (provider == null) {
      return null;
    }
    return Text(provider.title);
  }

  // AI chat display mode configuration
  AbstractSettingsTile aiChatDisplayModeTile() {
    final l10n = L10n.of(context);
    return CustomSettingsTile(
      key: const ValueKey('ai-chat-display-mode'),
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.settingsAiChatDisplayMode,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: AnxSegmentedButton<AiChatDisplayMode>(
                    segments: [
                      SegmentButtonItem(
                        value: AiChatDisplayMode.adaptive,
                        label: l10n.settingsAiChatDisplayModeAdaptive,
                        icon: const Icon(Icons.auto_awesome, size: 18),
                      ),
                      SegmentButtonItem(
                        value: AiChatDisplayMode.split,
                        label: l10n.settingsAiChatDisplayModeSplit,
                        icon: const Icon(Icons.splitscreen, size: 18),
                      ),
                      SegmentButtonItem(
                        value: AiChatDisplayMode.popup,
                        label: l10n.settingsAiChatDisplayModePopup,
                        icon: const Icon(Icons.open_in_new, size: 18),
                      ),
                    ],
                    selected: {Prefs().aiChatDisplayMode},
                    onSelectionChanged: (Set<AiChatDisplayMode> selected) {
                      if (selected.isNotEmpty) {
                        Prefs().aiChatDisplayMode = selected.first;
                        setState(() {});
                      }
                    },
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // AI panel position configuration (only shown when not in popup mode)
  AbstractSettingsTile aiPanelPositionTile() {
    final l10n = L10n.of(context);
    return CustomSettingsTile(
      key: const ValueKey('ai-panel-position'),
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.settingsAiPanelPosition,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: AnxSegmentedButton<AiPanelPositionEnum>(
                    segments: [
                      SegmentButtonItem(
                        value: AiPanelPositionEnum.bottom,
                        label: l10n.settingsAiPanelPositionBottom,
                        icon: const Icon(Icons.vertical_align_bottom, size: 18),
                      ),
                      SegmentButtonItem(
                        value: AiPanelPositionEnum.right,
                        label: l10n.settingsAiPanelPositionRight,
                        icon: const Icon(Icons.border_right, size: 18),
                      ),
                    ],
                    selected: {Prefs().aiPanelPosition},
                    onSelectionChanged: (Set<AiPanelPositionEnum> selected) {
                      if (selected.isNotEmpty) {
                        Prefs().aiPanelPosition = selected.first;
                        setState(() {});
                      }
                    },
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _AiBudgetSettingsTile extends StatefulWidget {
  const _AiBudgetSettingsTile();

  @override
  State<_AiBudgetSettingsTile> createState() => _AiBudgetSettingsTileState();
}

class _AiBudgetSettingsTileState extends State<_AiBudgetSettingsTile> {
  late final AiUsageStore _store;
  late final TextEditingController _amountController;
  bool _enabled = false;
  String _currency = 'CNY';
  bool _enforce = true;

  static final TextInputFormatter _amountFormatter =
      TextInputFormatter.withFunction((oldValue, newValue) {
    if (newValue.text.isEmpty ||
        RegExp(r'^\d{0,7}(\.\d{0,2})?$').hasMatch(newValue.text)) {
      return newValue;
    }
    return oldValue;
  });

  @override
  void initState() {
    super.initState();
    _store = AiUsageStore.instance;
    final prefs = Prefs();
    _enabled = prefs.aiBudgetEnabled;
    _currency = prefs.aiBudgetCurrency;
    _enforce = prefs.aiBudgetEnforce;
    final amount = prefs.aiBudgetAmount;
    _amountController = TextEditingController(
      text: amount > 0 ? _formatAmount(amount) : '',
    );
    _store.addListener(_handleStoreChanged);
    _loadStore();
  }

  Future<void> _loadStore() async {
    try {
      await _store.ensureLoaded();
    } catch (_) {
      // The store keeps an empty view when storage is unavailable.
    }
    if (mounted) setState(() {});
  }

  void _handleStoreChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _store.removeListener(_handleStoreChanged);
    _amountController.dispose();
    super.dispose();
  }

  String _formatAmount(double value) {
    if (value == value.roundToDouble()) return value.toStringAsFixed(0);
    return value.toString();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final budget = const AiBudgetService().evaluate(store: _store);
    final otherSpending = aiBudgetOtherCurrenciesText(budget);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  ModuStrings.text(context, '月度费用限额', 'Monthly spending limit'),
                  style: theme.textTheme.titleMedium,
                ),
              ),
              Switch(
                key: const ValueKey('ai-budget-enabled'),
                value: _enabled,
                onChanged: (value) {
                  setState(() => _enabled = value);
                  Prefs().aiBudgetEnabled = value;
                },
              ),
            ],
          ),
          if (_enabled) ...[
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('ai-budget-amount'),
                    controller: _amountController,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [_amountFormatter],
                    decoration: InputDecoration(
                      labelText:
                          ModuStrings.text(context, '每月限额', 'Monthly limit'),
                      prefixText: aiCurrencySymbol(_currency),
                      errorText: _enabled && budget.amount <= 0
                          ? ModuStrings.text(context, '请输入金额', 'Enter an amount')
                          : null,
                      border: const OutlineInputBorder(),
                    ),
                    onChanged: (value) {
                      final parsed = double.tryParse(value.trim()) ?? 0;
                      Prefs().aiBudgetAmount = parsed;
                      setState(() {});
                    },
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: AnxSegmentedButton<String>(
                    key: const ValueKey('ai-budget-currency'),
                    showSelectedIcon: false,
                    segments: const [
                      SegmentButtonItem(value: 'CNY', label: 'CNY · ¥'),
                      SegmentButtonItem(value: 'USD', label: 'USD · \$'),
                      SegmentButtonItem(value: 'EUR', label: 'EUR · €'),
                    ],
                    selected: {_currency},
                    onSelectionChanged: (selection) {
                      if (selection.isEmpty) return;
                      setState(() => _currency = selection.first);
                      Prefs().aiBudgetCurrency = _currency;
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              key: const ValueKey('ai-budget-enforce'),
              contentPadding: EdgeInsets.zero,
              title: Text(ModuStrings.text(
                  context, '达到上限后暂停 AI 调用', 'Pause AI calls at the limit')),
              value: _enforce,
              onChanged: (value) {
                setState(() => _enforce = value);
                Prefs().aiBudgetEnforce = value;
              },
            ),
            if (budget.configured) ...[
              const SizedBox(height: 4),
              LinearProgressIndicator(
                value: budget.ratio.clamp(0.0, 1.0).toDouble(),
                color: budget.reachedLimit
                    ? scheme.error
                    : budget.reachedWarn
                        ? Colors.orange
                        : scheme.primary,
                backgroundColor: scheme.surfaceContainerHighest,
                minHeight: 6,
              ),
              const SizedBox(height: 6),
              Text(
                '${ModuStrings.format(
                  context,
                  '本月已用 {spent} / {limit}',
                  'Spent {spent} / {limit}',
                  values: {
                    'spent': formatAiCost(budget.spent, budget.currency),
                    'limit': formatAiCost(budget.amount, budget.currency),
                  },
                )}${otherSpending.isEmpty ? '' : ModuStrings.format(context, ' · 另有 {other}', ' · plus {other}', values: {'other': otherSpending})}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: budget.reachedLimit
                      ? scheme.error
                      : budget.reachedWarn
                          ? Colors.orange
                          : scheme.onSurfaceVariant,
                ),
              ),
              if (budget.reachedLimit) ...[
                const SizedBox(height: 2),
                Text(
                  budget.enforce
                      ? ModuStrings.text(
                          context, '已达限额，AI 调用已暂停', 'Limit reached; AI calls paused')
                      : ModuStrings.text(
                          context, '已达本月限额', 'Limit reached'),
                  style:
                      theme.textTheme.bodySmall?.copyWith(color: scheme.error),
                ),
              ],
            ],
          ],
        ],
      ),
    );
  }
}

class _AiLiveEstimateSettingsTile extends StatefulWidget {
  const _AiLiveEstimateSettingsTile({required this.onChanged, this.calibrator});

  final VoidCallback onChanged;

  /// Test hook; defaults to the app-wide calibrator.
  final AiEstimateCalibrator? calibrator;

  @override
  State<_AiLiveEstimateSettingsTile> createState() =>
      _AiLiveEstimateSettingsTileState();
}

class _AiLiveEstimateSettingsTileState
    extends State<_AiLiveEstimateSettingsTile> {
  late final AiEstimateCalibrator _calibrator;

  @override
  void initState() {
    super.initState();
    _calibrator = widget.calibrator ?? AiEstimateCalibrator.instance;
    _calibrator.ensureLoaded().then((_) {
      if (mounted) setState(() {});
    });
  }

  Future<void> _openCalibrationDetails() async {
    await _calibrator.ensureLoaded();
    if (!mounted) return;
    final reset = await showDialog<bool>(
      context: context,
      builder: (_) => _CalibrationDetailsDialog(calibrator: _calibrator),
    );
    if (reset == true) {
      await _calibrator.clear();
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final mode = Prefs().aiLiveEstimateMode;
    final snapshots = _calibrator.snapshots;
    final samples = snapshots.fold<int>(0, (sum, item) => sum + item.samples);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            ModuStrings.text(
                context, '回复时实时估算', 'Live estimate while replying'),
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 4),
          Text(
            ModuStrings.text(
              context,
              '模型输出时显示估算。选择“花销”会同时计入输入内容，并尽量按对话前缀估算缓存命中；数值仅供参考。',
              'Shown while the model replies. Cost also estimates the input and prompt-cache reuse from the conversation prefix; values are approximate.',
            ),
            style: theme.textTheme.bodySmall?.copyWith(color: muted),
          ),
          const SizedBox(height: 10),
          SegmentedButton<String>(
            key: const ValueKey('ai-live-estimate-mode'),
            showSelectedIcon: false,
            segments: [
              ButtonSegment(
                value: 'tokens',
                label: Text(ModuStrings.text(context, 'Token 用量', 'Tokens')),
              ),
              ButtonSegment(
                value: 'cost',
                label: Text(ModuStrings.text(context, '花销', 'Cost')),
              ),
            ],
            selected: {mode},
            onSelectionChanged: (selection) {
              if (selection.isEmpty) return;
              Prefs().aiLiveEstimateMode = selection.first;
              setState(() {});
              widget.onChanged();
            },
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: Text(
                  snapshots.isEmpty
                      ? ModuStrings.text(
                          context, '暂无学习数据', 'No learned data yet')
                      : ModuStrings.format(
                          context,
                          '已学习 {models} 个模型 · {samples} 轮真实用量',
                          'Learned {models} models · {samples} real turns',
                          values: {
                            'models': '${snapshots.length}',
                            'samples': '$samples',
                          },
                        ),
                  key: const ValueKey('ai-calibration-summary'),
                  style: theme.textTheme.bodySmall?.copyWith(color: muted),
                ),
              ),
              TextButton(
                key: const ValueKey('ai-calibration-details'),
                onPressed: _openCalibrationDetails,
                child: Text(
                    ModuStrings.text(context, '查看 / 重置', 'View / reset')),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CalibrationDetailsDialog extends StatefulWidget {
  const _CalibrationDetailsDialog({required this.calibrator});

  final AiEstimateCalibrator calibrator;

  @override
  State<_CalibrationDetailsDialog> createState() =>
      _CalibrationDetailsDialogState();
}

class _CalibrationDetailsDialogState extends State<_CalibrationDetailsDialog> {
  bool _confirmReset = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final snapshots = widget.calibrator.snapshots;
    return AlertDialog(
      title: Text(
          ModuStrings.text(context, '估算学习数据', 'Learned estimate data')),
      content: SizedBox(
        width: double.maxFinite,
        child: snapshots.isEmpty
            ? Text(
                ModuStrings.text(
                  context,
                  '还没有可用的学习数据。真实对话几轮后，估算会按模型自动校准。',
                  'No learned data yet. A few real conversations will calibrate estimates per model.',
                ),
                style: theme.textTheme.bodyMedium,
              )
            : SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      ModuStrings.text(
                        context,
                        '估算会根据每个模型的真实用量逐步校准；系数越接近 1 表示与基础估算越接近。重置后将从零重新学习。',
                        'Estimates are tuned per model from real usage; a factor closer to 1 means it matches the base estimate. Resetting starts learning over.',
                      ),
                      style: theme.textTheme.bodySmall?.copyWith(color: muted),
                    ),
                    const SizedBox(height: 12),
                    for (final item in snapshots) _buildSnapshot(context, item),
                  ],
                ),
              ),
      ),
      actions: [
        if (snapshots.isNotEmpty)
          TextButton(
            key: const ValueKey('ai-calibration-reset'),
            style:
                TextButton.styleFrom(foregroundColor: theme.colorScheme.error),
            onPressed: () {
              if (!_confirmReset) {
                setState(() => _confirmReset = true);
                return;
              }
              Navigator.of(context).pop(true);
            },
            child: Text(
              _confirmReset
                  ? ModuStrings.text(
                      context, '再点一次确认重置', 'Tap again to reset')
                  : ModuStrings.text(
                      context, '重置学习数据', 'Reset learned data'),
            ),
          ),
        TextButton(
          key: const ValueKey('ai-calibration-close'),
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(ModuStrings.text(context, '关闭', 'Close')),
        ),
      ],
    );
  }

  Widget _buildSnapshot(
      BuildContext context, AiEstimateBucketSnapshot snapshot) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final parts = <String>[
      if (snapshot.inputRatio != null)
        ModuStrings.format(
          context,
          '输入 ×{value}',
          'Input ×{value}',
          values: {'value': snapshot.inputRatio!.toStringAsFixed(2)},
        ),
      if (snapshot.outputRatio != null)
        ModuStrings.format(
          context,
          '输出 ×{value}',
          'Output ×{value}',
          values: {'value': snapshot.outputRatio!.toStringAsFixed(2)},
        ),
      if (snapshot.reasoningRatio != null)
        ModuStrings.format(
          context,
          '思考 ×{value}',
          'Thinking ×{value}',
          values: {'value': snapshot.reasoningRatio!.toStringAsFixed(2)},
        ),
      if (snapshot.cacheHitRatio != null)
        ModuStrings.format(
          context,
          '缓存命中 {value}%',
          'Cache hit {value}%',
          values: {
            'value':
                '${(snapshot.cacheHitRatio!.clamp(0.0, 1.0) * 100).round()}',
          },
        ),
    ];
    String two(int value) => value.toString().padLeft(2, '0');
    final at = snapshot.lastCacheAt == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(snapshot.lastCacheAt!);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${snapshot.providerId} · ${snapshot.model}',
            style: theme.textTheme.titleSmall,
          ),
          const SizedBox(height: 2),
          Text(
            [
              ModuStrings.format(
                context,
                '{count} 轮样本',
                '{count} samples',
                values: {'count': '${snapshot.samples}'},
              ),
              if (at != null)
                '${at.year}-${two(at.month)}-${two(at.day)} ${two(at.hour)}:${two(at.minute)}',
            ].join(' · '),
            style: theme.textTheme.bodySmall?.copyWith(color: muted),
          ),
          if (parts.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(parts.join(' · '), style: theme.textTheme.bodySmall),
          ],
        ],
      ),
    );
  }
}
class _AiRpmTile extends StatefulWidget {
  const _AiRpmTile({required this.setState});

  final VoidCallback setState;

  @override
  State<_AiRpmTile> createState() => _AiRpmTileState();
}

class _AiRpmTileState extends State<_AiRpmTile> {
  late TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    final rpm = Prefs().aiRpm;
    _controller = TextEditingController(text: rpm == 0 ? '' : rpm.toString());
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    return ListTile(
      title: SettingHelp(
          title: Text(l10n.settingsAiRpm),
          description: Text(
            l10n.settingsAiRpmTip,
            style: TextStyle(fontSize: 12, color: Colors.grey[600]),
          )),
      trailing: SizedBox(
        width: 80,
        child: TextField(
          controller: _controller,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          textAlign: TextAlign.center,
          decoration: const InputDecoration(
            hintText: '0',
            border: OutlineInputBorder(),
            contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            isDense: true,
          ),
          onChanged: (value) {
            Prefs().aiRpm = int.tryParse(value) ?? 0;
            widget.setState();
          },
        ),
      ),
    );
  }
}
