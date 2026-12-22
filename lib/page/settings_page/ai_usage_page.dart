import 'package:modu_reader/l10n/modu_strings.dart';
import 'package:modu_reader/service/ai/ai_budget.dart';
import 'package:modu_reader/service/ai/ai_call_purpose.dart';
import 'package:modu_reader/service/ai/ai_usage_record.dart';
import 'package:modu_reader/service/ai/ai_usage_store.dart';
import 'package:modu_reader/utils/app_motion.dart';
import 'package:modu_reader/widgets/common/container/filled_container.dart';
import 'package:modu_reader/widgets/settings/settings_section.dart';
import 'package:flutter/material.dart';

enum _UsageRange { today, week, month, thisMonth, all }

class AiUsagePage extends StatefulWidget {
  const AiUsagePage({super.key, this.store});

  /// Test hook; defaults to the app-wide store.
  final AiUsageStore? store;

  @override
  State<AiUsagePage> createState() => _AiUsagePageState();
}

class _AiUsagePageState extends State<AiUsagePage> {
  late final AiUsageStore _store;
  _UsageRange _range = _UsageRange.all;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _store = widget.store ?? AiUsageStore.instance;
    _store.addListener(_handleStoreChanged);
    if (_store.isLoaded) {
      _loading = false;
    } else {
      _load();
    }
  }

  @override
  void dispose() {
    _store.removeListener(_handleStoreChanged);
    super.dispose();
  }

  void _handleStoreChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _load() async {
    try {
      await _store.ensureLoaded();
    } catch (_) {
      // The store keeps an empty in-memory view when storage is unavailable.
    }
    if (mounted) setState(() => _loading = false);
  }

  DateTime? get _rangeStart {
    final now = DateTime.now();
    switch (_range) {
      case _UsageRange.today:
        return DateTime(now.year, now.month, now.day);
      case _UsageRange.week:
        return now.subtract(const Duration(days: 7));
      case _UsageRange.month:
        return now.subtract(const Duration(days: 30));
      case _UsageRange.thisMonth:
        return DateTime(now.year, now.month);
      case _UsageRange.all:
        return null;
    }
  }

  List<AiUsageRecord> get _filteredRecords {
    final start = _rangeStart;
    if (start == null) return _store.records;
    return _store.records
        .where((record) => !record.dateTime.isBefore(start))
        .toList(growable: false);
  }

  AiUsageSummary get _summary {
    if (_range == _UsageRange.all) return _store.lifetime;
    return AiUsageSummary.fromRecords(_filteredRecords);
  }

  @override
  Widget build(BuildContext context) {
    final records = _filteredRecords;
    final summary = _summary;
    final budget = const AiBudgetService().evaluate(store: _store);
    final hasRecords =
        _store.records.isNotEmpty || _store.lifetime.calls > 0;
    return Scaffold(
      appBar: AppBar(
        title: Text(ModuStrings.text(context, 'AI 调用记录', 'AI usage')),
        actions: [
          if (hasRecords)
            IconButton(
              key: const ValueKey('ai-usage-clear'),
              icon: const Icon(Icons.delete_sweep_outlined),
              tooltip: ModuStrings.text(context, '清除记录', 'Clear records'),
              onPressed: _confirmClear,
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.only(bottom: 24),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _rangeChip(_UsageRange.today, '今天', 'Today'),
                      _rangeChip(_UsageRange.week, '近 7 天', '7 days'),
                      _rangeChip(_UsageRange.month, '近 30 天', '30 days'),
                      _rangeChip(_UsageRange.thisMonth, '本月', 'This month'),
                      _rangeChip(_UsageRange.all, '全部', 'All'),
                    ],
                  ),
                ),
                if (budget.configured) _BudgetCard(status: budget),
                _SummaryCard(
                  summary: summary,
                  store: _store,
                  includeLifetimeHint: _range == _UsageRange.all,
                ),
                SettingsSectionTitle(
                  child: Text(ModuStrings.text(context, '调用明细', 'Call details')),
                ),
                if (records.isEmpty)
                  _EmptyState(range: _range)
                else
                  ...records.map((record) => _UsageRecordTile(record: record)),
              ],
            ),
    );
  }

  Widget _rangeChip(_UsageRange value, String zh, String en) {
    return ChoiceChip(
      key: ValueKey('ai-usage-range-${value.name}'),
      label: Text(ModuStrings.text(context, zh, en)),
      selected: _range == value,
      onSelected: (_) => setState(() => _range = value),
    );
  }

  Future<void> _confirmClear() async {
    final confirmed = await showDialog<bool>(
      animationStyle: AppMotion.style,
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(ModuStrings.text(context, '清除调用记录？', 'Clear usage records?')),
        content: Text(ModuStrings.text(
            context,
            '将删除全部调用明细与累计统计，本月限额进度不受影响。',
            'Usage details and running totals will be deleted; this month\'s budget progress is kept.')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(ModuStrings.text(context, '取消', 'Cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(ModuStrings.text(context, '清除', 'Clear')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await _store.clear();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(ModuStrings.format(
            context, '清除失败：{error}', 'Could not clear: {error}',
            values: {'error': error.toString()})),
      ));
    }
  }
}

class _BudgetCard extends StatelessWidget {
  const _BudgetCard({required this.status});

  final AiBudgetStatus status;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final ratio = status.ratio;
    final percent = (ratio * 100).clamp(0, 999).round();
    final limitReached = status.reachedLimit;
    final warn = status.reachedWarn;
    final accent = limitReached
        ? scheme.error
        : warn
            ? Colors.orange
            : scheme.primary;
    final spent = formatAiCost(status.spent, status.currency);
    final amount = formatAiCost(status.amount, status.currency);
    final otherSpending = aiBudgetOtherCurrenciesText(status);
    return FilledContainer(
      margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.savings_outlined, size: 20, color: accent),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    ModuStrings.text(context, '本月费用预算', 'Monthly budget'),
                    style: theme.textTheme.titleSmall,
                  ),
                ),
                Text(
                  ModuStrings.format(
                    context,
                    '已用 {percent}%',
                    '{percent}% used',
                    values: {'percent': percent},
                  ),
                  style: theme.textTheme.bodySmall?.copyWith(color: accent),
                ),
              ],
            ),
            const SizedBox(height: 8),
            LinearProgressIndicator(
              value: ratio.clamp(0.0, 1.0).toDouble(),
              color: accent,
              backgroundColor: scheme.surfaceContainerHighest,
              minHeight: 6,
            ),
            const SizedBox(height: 8),
            Text(
              '${ModuStrings.format(
                context,
                '本月已用 {spent} / {limit}',
                'Spent {spent} / {limit}',
                values: {'spent': spent, 'limit': amount},
              )}${otherSpending.isEmpty ? '' : ModuStrings.format(context, ' · 另有 {other}', ' · plus {other}', values: {'other': otherSpending})}',
              style: theme.textTheme.bodySmall,
            ),
            if (limitReached) ...[
              const SizedBox(height: 4),
              Text(
                status.enforce
                    ? ModuStrings.text(
                        context, '已达限额，AI 调用已暂停', 'Limit reached; AI calls paused',
                      )
                    : ModuStrings.text(
                        context, '已达本月限额', 'Limit reached',
                      ),
                style: theme.textTheme.bodySmall?.copyWith(color: scheme.error),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.summary,
    required this.store,
    required this.includeLifetimeHint,
  });

  final AiUsageSummary summary;
  final AiUsageStore store;
  final bool includeLifetimeHint;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final costs = summary.costByCurrency.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    final costText = costs.isEmpty
        ? '—'
        : costs
            .map((entry) => formatAiCost(entry.value, entry.key))
            .join(' + ');
    final anyPricing = store.records.any((record) => record.hasPricing);
    return FilledContainer(
      margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _Metric(
                    label: ModuStrings.text(context, '调用次数', 'Calls'),
                    value: _formatNumber(summary.calls),
                  ),
                ),
                Expanded(
                  child: _Metric(
                    label: ModuStrings.text(context, '总 Token', 'Total tokens'),
                    value: _formatNumber(summary.totalTokens),
                  ),
                ),
                Expanded(
                  child: _Metric(
                    label: ModuStrings.text(context, '预估费用', 'Est. cost'),
                    value: costText,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              ModuStrings.format(
                context,
                '输入 {input} · 输出 {output}',
                'Input {input} · Output {output}',
                values: {
                  'input': _formatNumber(summary.promptTokens),
                  'output': _formatNumber(summary.completionTokens),
                },
              ),
              style: theme.textTheme.bodySmall?.copyWith(color: muted),
            ),
            if (summary.cacheReadTokens > 0 ||
                summary.cacheWriteTokens > 0 ||
                summary.reasoningTokens > 0) ...[
              const SizedBox(height: 2),
              Text(
                ModuStrings.format(
                  context,
                  '缓存读取 {cacheRead} · 缓存写入 {cacheWrite} · 思考 {reasoning}',
                  'Cache read {cacheRead} · Cache write {cacheWrite} · Thinking {reasoning}',
                  values: {
                    'cacheRead': _formatNumber(summary.cacheReadTokens),
                    'cacheWrite': _formatNumber(summary.cacheWriteTokens),
                    'reasoning': _formatNumber(summary.reasoningTokens),
                  },
                ),
                style: theme.textTheme.bodySmall?.copyWith(color: muted),
              ),
            ],
            if (summary.estimatedCalls > 0) ...[
              const SizedBox(height: 4),
              Text(
                ModuStrings.format(
                  context,
                  '其中 {count} 次调用的 Token 为估算值',
                  '{count} calls used estimated tokens',
                  values: {'count': summary.estimatedCalls},
                ),
                style: theme.textTheme.bodySmall?.copyWith(color: muted),
              ),
            ],
            if (costs.isEmpty && anyPricing == false && summary.calls > 0) ...[
              const SizedBox(height: 4),
              Text(
                ModuStrings.text(
                    context,
                    '在服务商设置中填写模型价格后，可在这里查看预估费用。',
                    'Add model prices in provider settings to see estimated costs here.'),
                style: theme.textTheme.bodySmall?.copyWith(color: muted),
              ),
            ],
            if (includeLifetimeHint &&
                store.lifetime.calls > store.records.length) ...[
              const SizedBox(height: 4),
              Text(
                ModuStrings.format(
                  context,
                  '累计统计包含全部调用；明细仅保留最近 {count} 条。',
                  'Totals include every call; details keep the latest {count}.',
                  values: {'count': store.maxRecords},
                ),
                style: theme.textTheme.bodySmall?.copyWith(color: muted),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.range});

  final _UsageRange range;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final isAll = range == _UsageRange.all;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 24),
      child: Column(
        children: [
          Icon(Icons.receipt_long_outlined, size: 48, color: muted.withValues(alpha: 0.6)),
          const SizedBox(height: 12),
          Text(
            isAll
                ? ModuStrings.text(context, '还没有 AI 调用记录', 'No AI usage yet')
                : ModuStrings.text(context, '这段时间没有 AI 调用', 'No AI usage in this period'),
            style: theme.textTheme.titleMedium,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 6),
          Text(
            ModuStrings.text(
              context,
              '发起 AI 对话、翻译或连接测试后，调用明细与预估费用会显示在这里。',
              'AI chats, translations and connection tests appear here with their token usage and estimated cost.',
            ),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(color: muted),
          ),
        ],
      ),
    );
  }
}

class _UsageRecordTile extends StatelessWidget {
  const _UsageRecordTile({required this.record});

  final AiUsageRecord record;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final purpose = AiCallPurpose.fromCode(record.purpose);
    final cost = record.cost;
    return FilledContainer(
      margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: ListTile(
        leading: Icon(_purposeIcon(purpose)),
        title: Text(
          record.model.isEmpty ? record.providerTitle : record.model,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${record.providerTitle} · ${_purposeLabel(context, purpose)} · ${_formatDateTime(record.dateTime)}',
              style: theme.textTheme.bodySmall?.copyWith(color: muted),
            ),
            const SizedBox(height: 2),
            Wrap(
              spacing: 8,
              runSpacing: 2,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  ModuStrings.format(
                    context,
                    '输入 {input} · 输出 {output}',
                    'In {input} · Out {output}',
                    values: {
                      'input': _formatNumber(record.promptTokens),
                      'output': _formatNumber(record.completionTokens),
                    },
                  ),
                  style: theme.textTheme.bodySmall,
                ),
                if (record.estimated)
                  Text(
                    ModuStrings.text(context, '估算', 'estimated'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.secondary,
                    ),
                  ),
                if (!record.success)
                  Text(
                    record.cancelled
                        ? ModuStrings.text(context, '已取消', 'cancelled')
                        : ModuStrings.text(context, '失败', 'failed'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
              ],
            ),
          ],
        ),
        trailing: cost == null
            ? null
            : Text(
                formatAiCost(cost, record.currency ?? 'CNY'),
                style: theme.textTheme.titleSmall,
              ),
        onTap: () => _showDetails(context, record),
      ),
    );
  }
}

void _showDetails(BuildContext context, AiUsageRecord record) {
  final theme = Theme.of(context);
  final muted = theme.colorScheme.onSurfaceVariant;
  final purpose = AiCallPurpose.fromCode(record.purpose);
  final bothEstimated = record.promptEstimated && record.completionEstimated;
  final usageLabel = !record.estimated
      ? ModuStrings.text(context, '提供商返回', 'Reported by provider')
      : bothEstimated
          ? ModuStrings.text(context, '估算', 'Estimated')
          : ModuStrings.text(context, '部分估算', 'Partly estimated');
  Widget row(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 96,
              child: Text(
                label,
                style: theme.textTheme.bodySmall?.copyWith(color: muted),
              ),
            ),
            Expanded(child: Text(value, style: theme.textTheme.bodyMedium)),
          ],
        ),
      );
  final currency = record.currency ?? 'CNY';
  showDialog<void>(
    animationStyle: AppMotion.style,
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(
        record.model.isEmpty ? record.providerTitle : record.model,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            row(ModuStrings.text(context, '时间', 'Time'),
                _formatDateTime(record.dateTime)),
            row(ModuStrings.text(context, '服务商', 'Provider'),
                record.providerTitle),
            row(ModuStrings.text(context, '用途', 'Purpose'),
                _purposeLabel(context, purpose)),
            row(
                ModuStrings.text(context, '模型请求', 'Model requests'),
                ModuStrings.format(context, '{count} 次', '{count} requests',
                    values: {'count': record.requestCount})),
            row(ModuStrings.text(context, '耗时', 'Duration'),
                _formatDuration(record.durationMs)),
            row(
              ModuStrings.text(context, '输入 Token', 'Input tokens'),
              '${_formatNumber(record.promptTokens)}${record.promptEstimated ? ' (${ModuStrings.text(context, '估算', 'estimated')})' : ''}',
            ),
            row(
              ModuStrings.text(context, '输出 Token', 'Output tokens'),
              '${_formatNumber(record.completionTokens)}${record.completionEstimated ? ' (${ModuStrings.text(context, '估算', 'estimated')})' : ''}',
            ),
            row(ModuStrings.text(context, '合计 Token', 'Total tokens'),
                _formatNumber(record.totalTokens)),
            row(ModuStrings.text(context, '统计方式', 'Token source'), usageLabel),
            if (record.requests.isNotEmpty) ...[
              row(ModuStrings.text(context, '普通输入', 'Uncached input'),
                  _formatNumber(record.uncachedInputTokens)),
              row(ModuStrings.text(context, '缓存读取', 'Cache read'),
                  _formatNumber(record.cacheReadTokens)),
              if (record.cacheWriteTokens > 0)
                row(ModuStrings.text(context, '缓存写入', 'Cache write'),
                    _formatNumber(record.cacheWriteTokens)),
              if (record.reasoningTokens > 0)
                row(ModuStrings.text(context, '思考 Token', 'Thinking tokens'),
                    _formatNumber(record.reasoningTokens)),
            ],
            if (record.ruleName != null || record.ruleSource != null)
              row(ModuStrings.text(context, '计费规则', 'Pricing rule'),
                  _ruleText(context, record)),
            if (record.requests.isEmpty && record.hasPricing) ...[
              row(
                ModuStrings.text(context, '输入单价', 'Input price'),
                '${_priceText(record.inputPricePerMillion)} ${aiCurrencySymbol(currency)} / ${ModuStrings.text(context, '百万 Token', '1M tokens')}',
              ),
              row(
                ModuStrings.text(context, '输出单价', 'Output price'),
                '${_priceText(record.outputPricePerMillion)} ${aiCurrencySymbol(currency)} / ${ModuStrings.text(context, '百万 Token', '1M tokens')}',
              ),
            ],
            row(
              ModuStrings.text(context, '预估费用', 'Estimated cost'),
              record.cost == null
                  ? ModuStrings.text(context, '未设置价格', 'No price set')
                  : formatAiCost(record.cost!, currency),
            ),
            if (!record.success)
              row(
                ModuStrings.text(context, '状态', 'Status'),
                record.cancelled
                    ? ModuStrings.text(context, '已取消', 'Cancelled')
                    : ModuStrings.text(context, '失败', 'Failed'),
              ),
            if (record.requests.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                ModuStrings.text(context, '请求明细', 'Request breakdown'),
                style: theme.textTheme.titleSmall,
              ),
              for (var i = 0; i < record.requests.length; i++)
                _requestLine(context, i + 1, record.requests[i]),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: Text(ModuStrings.text(context, '关闭', 'Close')),
        ),
      ],
    ),
  );
}

String _ruleText(BuildContext context, AiUsageRecord record) {
  final source = record.ruleSource;
  final label = record.ruleSourceLabel;
  final base = switch (source) {
    'builtin' => ModuStrings.text(context, '内置规则', 'Built-in rule'),
    'plugin' => ModuStrings.text(context, '插件规则', 'Plugin rule'),
    'custom' => ModuStrings.text(context, '自定义价格', 'Custom price'),
    _ => source ?? '',
  };
  final withLabel =
      label == null || label.isEmpty || source == 'custom' ? base : '$base · $label';
  final name = record.ruleName;
  if (name == null || name.isEmpty || source == 'custom') return withLabel;
  return '$name · $withLabel';
}

Widget _requestLine(BuildContext context, int index, AiRequestUsage request) {
  final theme = Theme.of(context);
  final muted = theme.colorScheme.onSurfaceVariant;
  final tokens = request.tokens;
    final parts = <String>[
      ModuStrings.format(context, '普通输入 {n}', 'input {n}',
          values: {'n': _formatNumber(tokens.uncachedInputTokens)}),
      ModuStrings.format(context, '缓存读取 {n}', 'cache read {n}',
          values: {'n': _formatNumber(tokens.cacheReadTokens)}),
      for (final entry in tokens.cacheWriteTokens.entries)
        ModuStrings.format(context, '缓存写入({ttl}) {n}', 'cache write ({ttl}) {n}',
            values: {'ttl': entry.key, 'n': _formatNumber(entry.value)}),
    ModuStrings.format(context, '输出 {n}', 'output {n}',
        values: {'n': _formatNumber(tokens.outputTokens)}),
    if (tokens.reasoningTokens > 0)
      ModuStrings.format(context, '思考 {n}', 'thinking {n}',
          values: {'n': _formatNumber(tokens.reasoningTokens)}),
  ];
  final cost = request.cost;
  final details = <String>[];
  if (cost != null) {
    details.add(formatAiCost(cost.total, cost.currency));
    if (cost.timeLabel != null && cost.timeLabel!.isNotEmpty) {
      details.add(cost.timeLabel!);
    }
    if (cost.tierLabel != null && cost.tierLabel!.isNotEmpty) {
      details.add(ModuStrings.format(context, '档位 {label}', 'tier {label}',
          values: {'label': cost.tierLabel!}));
    }
  } else {
    details.add(ModuStrings.text(context, '未计费', 'Not priced'));
  }
  if (request.estimated) {
    details.add(ModuStrings.text(context, '估算', 'estimated'));
  }
  return Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('#$index · ${parts.join(' · ')}', style: theme.textTheme.bodySmall),
        Text(details.join(' · '),
            style: theme.textTheme.bodySmall?.copyWith(color: muted)),
      ],
    ),
  );
}

String _purposeLabel(BuildContext context, AiCallPurpose purpose) {
  return switch (purpose) {
    AiCallPurpose.chat => ModuStrings.text(context, 'AI 对话', 'AI chat'),
    AiCallPurpose.dictionary =>
      ModuStrings.text(context, '词典查询', 'Dictionary lookup'),
    AiCallPurpose.translation =>
      ModuStrings.text(context, 'AI 翻译', 'AI translation'),
    AiCallPurpose.classicalTranslation =>
      ModuStrings.text(context, '古文翻译', 'Classical translation'),
    AiCallPurpose.ttsRolePreprocess =>
      ModuStrings.text(context, '听书角色识别', 'Role detection for TTS'),
    AiCallPurpose.plugin => ModuStrings.text(context, '插件调用', 'Plugin call'),
    AiCallPurpose.connectionTest =>
      ModuStrings.text(context, '连接测试', 'Connection test'),
  };
}

IconData _purposeIcon(AiCallPurpose purpose) {
  return switch (purpose) {
    AiCallPurpose.chat => Icons.chat_bubble_outline,
    AiCallPurpose.dictionary => Icons.menu_book_outlined,
    AiCallPurpose.translation => Icons.translate,
    AiCallPurpose.classicalTranslation => Icons.history_edu_outlined,
    AiCallPurpose.ttsRolePreprocess => Icons.record_voice_over_outlined,
    AiCallPurpose.plugin => Icons.extension_outlined,
    AiCallPurpose.connectionTest => Icons.network_check_outlined,
  };
}

String _formatNumber(int value) {
  final digits = value.abs().toString();
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buffer.write(',');
    buffer.write(digits[i]);
  }
  return value < 0 ? '-$buffer' : buffer.toString();
}

String _twoDigits(int value) => value.toString().padLeft(2, '0');

String _formatDateTime(DateTime time) {
  return '${time.year}-${_twoDigits(time.month)}-${_twoDigits(time.day)} '
      '${_twoDigits(time.hour)}:${_twoDigits(time.minute)}';
}

String _formatDuration(int milliseconds) {
  if (milliseconds < 1000) return '$milliseconds ms';
  return '${(milliseconds / 1000).toStringAsFixed(1)} s';
}

String _priceText(double? value) {
  if (value == null) return '0';
  if (value == value.roundToDouble()) return value.toStringAsFixed(0);
  return value.toString();
}
