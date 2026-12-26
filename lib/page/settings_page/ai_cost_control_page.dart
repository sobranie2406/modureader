import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/l10n/modu_strings.dart';
import 'package:modu_reader/service/ai/ai_budget.dart';
import 'package:modu_reader/service/ai/ai_estimate_calibrator.dart';
import 'package:modu_reader/service/ai/ai_tokenizer_registry.dart';
import 'package:modu_reader/service/ai/ai_usage_record.dart';
import 'package:modu_reader/service/ai/ai_usage_store.dart';
import 'package:modu_reader/widgets/common/anx_segmented_button.dart';
import 'package:modu_reader/widgets/settings/settings_section.dart';
import 'package:modu_reader/widgets/settings/settings_tile.dart';

/// Cost, live estimate and estimate-source controls on one dedicated page.
class AiCostControlPage extends StatefulWidget {
  const AiCostControlPage({super.key, this.estimateCalibrator});

  /// Test hook; defaults to the app-wide estimate calibrator.
  final AiEstimateCalibrator? estimateCalibrator;

  @override
  State<AiCostControlPage> createState() => _AiCostControlPageState();
}

class _AiCostControlPageState extends State<AiCostControlPage> {
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
            ModuStrings.text(context, '费用控制', 'Cost control')),
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          SettingsSectionTitle(
            child: Text(
                ModuStrings.text(context, '月度费用限额', 'Monthly limit')),
          ),
          const CustomSettingsTile(child: _AiBudgetSettingsTile()),
          SettingsSectionTitle(
            child: Text(
                ModuStrings.text(context, '实时估算', 'Live estimate')),
          ),
          CustomSettingsTile(
            key: const ValueKey('ai-live-estimate-settings'),
            child: _AiLiveEstimateSettingsTile(
              onChanged: () => setState(() {}),
              calibrator: widget.estimateCalibrator,
            ),
          ),
          const CustomSettingsTile(child: _AiEstimateSourceTile()),
        ],
      ),
    );
  }
}

class _AiEstimateSourceTile extends StatefulWidget {
  const _AiEstimateSourceTile();

  @override
  State<_AiEstimateSourceTile> createState() => _AiEstimateSourceTileState();
}

class _AiEstimateSourceTileState extends State<_AiEstimateSourceTile> {
  late final AiTokenizerRegistry _registry;

  @override
  void initState() {
    super.initState();
    _registry = AiTokenizerRegistry.instance;
    _registry.addListener(_handleChanged);
  }

  @override
  void dispose() {
    _registry.removeListener(_handleChanged);
    super.dispose();
  }

  void _handleChanged() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final source = Prefs().aiEstimateSource;
    final rules = _registry.rules;
    final available = <String>['builtin', 'auto', ...rules.map((r) => r.id)];
    final value = available.contains(source) ? source : 'auto';
    final autoLabel = rules.isEmpty
        ? ModuStrings.text(context, '自动匹配（未安装词表）',
            'Auto match (no vocabulary installed)')
        : ModuStrings.format(
            context,
            '自动匹配（{names}）',
            'Auto match ({names})',
            values: {'names': rules.map((r) => r.name).join('、')},
          );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            ModuStrings.text(context, '估算来源', 'Estimate source'),
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 4),
          Text(
            ModuStrings.text(
              context,
              '安装 Tokenizer 插件后可选外部词表，让 Token 与费用估算更精确。',
              'Install a tokenizer plugin to use an external vocabulary for more accurate token and cost estimates.',
            ),
            style: theme.textTheme.bodySmall?.copyWith(color: muted),
          ),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
            key: const ValueKey('ai-estimate-source'),
            initialValue: value,
            isExpanded: true,
            decoration: const InputDecoration(
              contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              border: OutlineInputBorder(),
              isDense: true,
            ),
            items: [
              DropdownMenuItem(
                value: 'builtin',
                child: Text(
                  ModuStrings.text(context, '内置', 'Built-in'),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              DropdownMenuItem(
                value: 'auto',
                child: Text(
                  autoLabel,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              for (final rule in rules)
                DropdownMenuItem(
                  value: rule.id,
                  child: Text(
                    rule.name,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: (selected) {
              if (selected == null) return;
              Prefs().aiEstimateSource = selected;
              setState(() {});
            },
          ),
          if (value == 'auto' && _registry.rules.isEmpty) ...[
            const SizedBox(height: 6),
            Text(
              ModuStrings.text(
                context,
                '未检测到 Tokenizer 插件，暂用软件自带估算',
                'No tokenizer plugin found; using built-in estimates',
              ),
              key: const ValueKey('ai-estimate-source-hint'),
              style: theme.textTheme.bodySmall?.copyWith(color: muted),
            ),
          ],
        ],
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
