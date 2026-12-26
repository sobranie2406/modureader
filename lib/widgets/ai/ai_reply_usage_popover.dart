import 'dart:async';

import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/l10n/modu_strings.dart';
import 'package:modu_reader/service/ai/ai_budget.dart';
import 'package:modu_reader/service/ai/ai_pricing.dart';
import 'package:modu_reader/service/ai/ai_usage_record.dart';
import 'package:modu_reader/service/ai/ai_usage_store.dart';
import 'package:modu_reader/utils/app_motion.dart';
import 'package:flutter/material.dart';

/// Entry shown to the right of the copy action of an assistant reply. Tapping
/// it opens a compact breakdown of the usage and estimated cost of that reply.
class AiReplyUsageButton extends StatelessWidget {
  const AiReplyUsageButton({
    super.key,
    required this.recordId,
    this.enabled = true,
    this.store,
  });

  final String? recordId;
  final bool enabled;
  final AiUsageStore? store;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    return IconButton(
      key: const ValueKey('ai-reply-usage-button'),
      tooltip: ModuStrings.text(context, '本轮消耗', 'Usage for this reply'),
      onPressed: enabled ? () => _open(context) : null,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
      visualDensity: VisualDensity.compact,
      iconSize: 18,
      icon: Icon(
        Icons.storage_outlined,
        size: 18,
        color: enabled ? color : color.withValues(alpha: 0.38),
      ),
    );
  }

  void _open(BuildContext context) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    // The button can live inside a popup whose MediaQuery is shrunk to the
    // popup size. Measure and position against the root overlay instead, so
    // the card is sized to the real window and never runs off screen.
    final overlay = Overlay.of(context, rootOverlay: true)
        .context
        .findRenderObject() as RenderBox?;
    final Size screen;
    final Offset buttonTopLeft;
    if (overlay != null && overlay.hasSize) {
      screen = overlay.size;
      buttonTopLeft = box.localToGlobal(Offset.zero, ancestor: overlay);
    } else {
      screen = MediaQuery.sizeOf(context);
      buttonTopLeft = box.localToGlobal(Offset.zero);
    }
    // Phones and narrow/short windows use a bottom sheet, like DeepSeek's
    // mobile usage card, so the breakdown can never run off the screen.
    if (screen.width < 480 || screen.height < 480) {
      _openSheet(context, screen);
      return;
    }
    final button = buttonTopLeft & box.size;
    final localizations = MaterialLocalizations.of(context);
    const preferredWidth = 296.0;
    final cardWidth = preferredWidth < screen.width - 16
        ? preferredWidth
        : screen.width - 16;
    final left =
        (button.right - cardWidth).clamp(8.0, screen.width - cardWidth - 8.0);
    final below = button.bottom + 6;
    final above = button.top - 6;
    final spaceBelow = (screen.height - below - 8).clamp(0.0, double.infinity);
    final spaceAbove = (above - 8).clamp(0.0, double.infinity);
    final showAbove = spaceBelow < 220 && spaceAbove > spaceBelow;
    final available = (showAbove ? spaceAbove : spaceBelow).clamp(120.0, 420.0);
    final top = showAbove ? null : below;
    final bottom = showAbove ? screen.height - button.top + 6 : null;
    unawaited(showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: localizations.modalBarrierDismissLabel,
      barrierColor: Colors.transparent,
      transitionDuration: AppMotion.duration(const Duration(milliseconds: 140)),
      pageBuilder: (dialogContext, _, __) {
        final theme = Theme.of(dialogContext);
        return Stack(
          children: [
            Positioned(
              left: left,
              top: top,
              bottom: bottom,
              width: cardWidth,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: available),
                child: SingleChildScrollView(
                  child: Material(
                    color: theme.colorScheme.surfaceContainerHigh,
                    elevation: 8,
                    shadowColor: Colors.black.withValues(alpha: 0.45),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: BorderSide(
                          color: theme.colorScheme.outlineVariant
                              .withValues(alpha: 0.9)),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: AiReplyUsageCard(recordId: recordId, store: store),
                  ),
                ),
              ),
            ),
          ],
        );
      },
      transitionBuilder: (context, animation, _, child) =>
          FadeTransition(opacity: animation, child: child),
    ));
  }

  void _openSheet(BuildContext context, Size screen) {
    unawaited(showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black54,
      builder: (sheetContext) {
        final theme = Theme.of(sheetContext);
        return SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: screen.height * 0.78),
            child: Material(
              color: theme.colorScheme.surfaceContainerHigh,
              shape: RoundedRectangleBorder(
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(20)),
                side: BorderSide(
                    color: theme.colorScheme.outlineVariant
                        .withValues(alpha: 0.9)),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 10, bottom: 4),
                    child: Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: theme.colorScheme.onSurfaceVariant
                            .withValues(alpha: 0.4),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: AiReplyUsageCard(recordId: recordId, store: store),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ));
  }
}

/// Breakdown of one assistant reply: token lines with their unit prices and
/// amounts, the pricing rule that applied, and the monthly budget progress.
class AiReplyUsageCard extends StatefulWidget {
  const AiReplyUsageCard({
    super.key,
    this.recordId,
    this.store,
    this.now,
  });

  final String? recordId;
  final AiUsageStore? store;
  final DateTime? now;

  @override
  State<AiReplyUsageCard> createState() => _AiReplyUsageCardState();
}

class _AiReplyUsageCardState extends State<AiReplyUsageCard> {
  late final AiUsageStore _store;
  late final Listenable _listenable;

  @override
  void initState() {
    super.initState();
    _store = widget.store ?? AiUsageStore.instance;
    _listenable = Listenable.merge([_store, Prefs()]);
    unawaited(_store.ensureLoaded());
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _listenable,
      builder: (context, _) {
        AiUsageRecord? record;
        final id = widget.recordId;
        if (id != null && id.isNotEmpty) {
          for (final item in _store.records) {
            if (item.id == id) {
              record = item;
              break;
            }
          }
        }
        return _buildCard(context, record);
      },
    );
  }

  Widget _buildCard(BuildContext context, AiUsageRecord? record) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final muted = scheme.onSurfaceVariant;
    final titleStyle = theme.textTheme.titleSmall?.copyWith(
      fontWeight: FontWeight.w600,
      color: scheme.onSurface,
    );
    if (record == null) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.storage_outlined, size: 18, color: scheme.onSurface),
                const SizedBox(width: 6),
                Text(
                  ModuStrings.text(context, '本轮消耗额度', 'This reply cost'),
                  style: titleStyle,
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              widget.recordId == null
                  ? ModuStrings.text(context, '这条回复没有保存用量记录。',
                      'No usage record was saved for this reply.')
                  : ModuStrings.text(context, '本轮用量记录暂不可用。',
                      'The usage record for this reply is unavailable.'),
              style: theme.textTheme.bodySmall?.copyWith(color: muted),
            ),
          ],
        ),
      );
    }

    final currency = record.currency ?? 'CNY';
    final cost = record.cost;
    final isFree = cost != null && cost == 0;
    final badge = isFree
        ? ModuStrings.text(context, '免费', 'Free')
        : record.estimated
            ? ModuStrings.text(context, '估算', 'Estimated')
            : null;
    final groups = _groupCostLines(record);
    final unpricedRequests =
        record.requests.where((request) => request.cost == null).length;
    final budget = const AiBudgetService().evaluate(
      store: _store,
      now: widget.now,
    );
    final requestCount = record.requestCount > 0
        ? record.requestCount
        : record.requests.length;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
            Row(
              children: [
                Icon(Icons.storage_outlined, size: 18, color: scheme.onSurface),
                const SizedBox(width: 6),
                Expanded(
                  child: Row(
                    children: [
                      Flexible(
                        child: Text(
                          ModuStrings.text(
                              context, '本轮消耗额度', 'This reply cost'),
                          style: titleStyle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (badge != null) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 1),
                          decoration: BoxDecoration(
                            color: scheme.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Text(
                            badge,
                            style: theme.textTheme.labelSmall
                                ?.copyWith(color: muted),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  cost == null
                      ? ModuStrings.text(context, '未定价', 'Unpriced')
                      : formatAiCost(cost, currency),
                  key: const ValueKey('ai-reply-usage-total'),
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurface,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 2),
            Padding(
              padding: const EdgeInsets.only(left: 24),
              child: Text(
                _pricingNote(context, record),
                key: const ValueKey('ai-reply-usage-rule'),
                style: theme.textTheme.bodySmall?.copyWith(color: muted),
              ),
            ),
            const Divider(height: 16),
            if (groups.isNotEmpty)
              for (final group in groups) _buildGroup(context, group, currency)
            else
              _buildTokensOnly(context, record),
            if (unpricedRequests > 0) ...[
              const SizedBox(height: 6),
              Text(
                ModuStrings.format(
                  context,
                  '其中 {count} 次模型请求未匹配到计费规则。',
                  '{count} model request(s) had no matching pricing rule.',
                  values: {'count': '$unpricedRequests'},
                ),
                style: theme.textTheme.labelSmall?.copyWith(color: muted),
              ),
            ],
            const Divider(height: 16),
            Row(
              children: [
                Expanded(
                  child: Text(
                    [
                      if (requestCount > 0)
                        ModuStrings.format(
                          context,
                          '本轮共 {count} 次模型请求',
                          '{count} model request(s)',
                          values: {'count': '$requestCount'},
                        ),
                      _formatDuration(record.durationMs),
                      if (!record.success)
                        record.cancelled
                            ? ModuStrings.text(context, '已取消', 'Cancelled')
                            : ModuStrings.text(context, '失败', 'Failed'),
                    ].join(' · '),
                    style: theme.textTheme.labelSmall?.copyWith(color: muted),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (budget.configured) ...[
              Text(
                ModuStrings.format(
                  context,
                  '截至本轮，本月额度已用 {percent}%',
                  'This month’s budget used: {percent}%',
                  values: {
                    'percent':
                        '${(budget.ratio * 100).clamp(0, 999).round()}',
                  },
                ),
                key: const ValueKey('ai-reply-usage-budget'),
                style: theme.textTheme.bodySmall?.copyWith(color: muted),
              ),
              const SizedBox(height: 5),
              ClipRRect(
                borderRadius: BorderRadius.circular(2),
                child: LinearProgressIndicator(
                  value: budget.ratio.clamp(0.0, 1.0).toDouble(),
                  minHeight: 4,
                  color: budget.reachedLimit
                      ? scheme.error
                      : budget.reachedWarn
                          ? Colors.orange
                          : scheme.primary,
                  backgroundColor: scheme.surfaceContainerHighest,
                ),
              ),
            ] else
              Text(
                ModuStrings.text(
                    context, '未设置月度预算', 'No monthly budget set'),
                key: const ValueKey('ai-reply-usage-budget'),
                style: theme.textTheme.bodySmall?.copyWith(color: muted),
              ),
        ],
      ),
    );
  }

  Widget _buildGroup(BuildContext context, _UsageGroup group, String currency) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    Widget row(String label, String value) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: theme.textTheme.bodySmall?.copyWith(color: muted),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  value,
                  textAlign: TextAlign.right,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurface,
                  ),
                ),
              ),
            ],
          ),
        );
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 6),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: Row(
              children: [
                Text(
                  group.title,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: theme.colorScheme.onSurface,
                  ),
                ),
                if (group.hint != null) ...[
                  const SizedBox(width: 6),
                  Text(
                    group.hint!,
                    style: theme.textTheme.labelSmall?.copyWith(color: muted),
                  ),
                ],
              ],
            ),
          ),
          row(
            ModuStrings.text(context, '单价', 'Unit price'),
            group.mixedPrice
                ? ModuStrings.text(context, '多档单价', 'Multiple rates')
                : '${_formatPrice(group.unitPrice ?? 0, currency)} / ${ModuStrings.text(context, '百万 tokens', '1M tokens')}',
          ),
          row(
            ModuStrings.text(context, '用量', 'Tokens'),
            '${_formatTokens(group.tokens)} tokens',
          ),
          row(
            ModuStrings.text(context, '金额', 'Amount'),
            formatAiCost(group.cost, currency),
          ),
          ],
        ),
      ),
    );
  }

  Widget _buildTokensOnly(BuildContext context, AiUsageRecord record) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    Widget row(String label, int value) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(
            children: [
              Text(
                label,
                style: theme.textTheme.bodySmall?.copyWith(color: muted),
              ),
              const Spacer(),
              Text(
                '${_formatTokens(value)} tokens',
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.onSurface),
              ),
            ],
          ),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        row(ModuStrings.text(context, '输入', 'Input'), record.promptTokens),
        row(ModuStrings.text(context, '输出', 'Output'), record.completionTokens),
      ],
    );
  }

  String _pricingNote(BuildContext context, AiUsageRecord record) {
    final timeLabels = <String>{};
    final ruleNames = <String>{};
    var pricedRequests = 0;
    String? source;
    for (final request in record.requests) {
      final cost = request.cost;
      if (cost == null) continue;
      pricedRequests++;
      if (cost.timeLabel != null && cost.timeLabel!.trim().isNotEmpty) {
        timeLabels.add(cost.timeLabel!.trim());
      }
      if (cost.ruleName.trim().isNotEmpty && cost.ruleSource != 'custom') {
        ruleNames.add(cost.ruleName.trim());
      }
      source ??= cost.ruleSource;
    }
    if (pricedRequests == 0 && record.cost == null) {
      return ModuStrings.text(context, '未匹配到计费规则，仅显示用量',
          'No pricing rule matched; usage only');
    }
    if (timeLabels.isNotEmpty) {
      return ModuStrings.format(
        context,
        '按「{label}」价格计算',
        'Priced with the “{label}” rates',
        values: {'label': timeLabels.join(' / ')},
      );
    }
    source ??= record.ruleSource;
    if (source == 'custom') {
      return ModuStrings.text(
          context, '按自定义价格计算', 'Priced with custom rates');
    }
    if (source == 'plugin') {
      final name = ruleNames.isNotEmpty ? '「${ruleNames.join(' / ')}」' : '';
      return ModuStrings.format(
        context,
        '按插件规则{name}计算',
        'Priced with the plugin rule {name}',
        values: {'name': name},
      );
    }
    if (ruleNames.isNotEmpty) {
      return ModuStrings.format(
        context,
        '按「{rule}」规则计算',
        'Priced with the “{rule}” rule',
        values: {'rule': ruleNames.join(' / ')},
      );
    }
    return ModuStrings.text(
        context, '按本地规则估算', 'Estimated with local rates');
  }

  String _formatPrice(double value, String currency) {
    final symbol = aiCurrencySymbol(currency);
    final digits = value == value.roundToDouble()
        ? value.toStringAsFixed(0)
        : value.toString();
    return '$symbol$digits';
  }

  String _formatDuration(int milliseconds) {
    if (milliseconds <= 0) return '';
    if (milliseconds < 1000) return '$milliseconds ms';
    return '${(milliseconds / 1000).toStringAsFixed(1)} s';
  }
}

class _UsageGroup {
  _UsageGroup(this.title, this.hint);

  final String title;
  final String? hint;
  int tokens = 0;
  double cost = 0;
  double? unitPrice;
  bool mixedPrice = false;

  void add(AiCostLine line) {
    tokens += line.tokens;
    cost += line.cost;
    final unit = line.unitPricePerMillion;
    if (unitPrice == null) {
      unitPrice = unit;
    } else if (unitPrice != unit) {
      mixedPrice = true;
    }
  }
}

List<_UsageGroup> _groupCostLines(AiUsageRecord record) {
  final groups = <String, _UsageGroup>{};
  for (final request in record.requests) {
    final cost = request.cost;
    if (cost == null) continue;
    for (final line in cost.lines) {
      final category = line.category;
      final _UsageGroup Function() create = switch (category) {
        'input' => () => _UsageGroup(
            '输入', '缓存未命中'),
        'cacheRead' => () => _UsageGroup(
            '输入', '缓存命中'),
        'cacheWrite' => () => _UsageGroup(
            '输入',
            line.label.trim().isEmpty
                ? '缓存写入'
                : '缓存写入 ${line.label}'),
        'output' => () => _UsageGroup('输出', null),
        'reasoning' => () => _UsageGroup('思考', null),
        _ => () => _UsageGroup(
            line.label.isEmpty ? category : line.label, null),
      };
      groups.putIfAbsent('$category|${line.label}', create).add(line);
    }
  }
  if (groups.isEmpty &&
      record.cost != null &&
      (record.inputPricePerMillion != null ||
          record.outputPricePerMillion != null)) {
    // Legacy aggregated records have no per-request cost lines.
    final inputPrice = record.inputPricePerMillion ?? 0;
    final outputPrice = record.outputPricePerMillion ?? 0;
    final inputCost = record.promptTokens / 1000000 * inputPrice;
    final outputCost =
        (record.cost! - inputCost).clamp(0.0, double.infinity);
    final input = _UsageGroup('输入', '缓存未命中')
      ..tokens = record.promptTokens
      ..cost = inputCost
      ..unitPrice = inputPrice;
    final output = _UsageGroup('输出', null)
      ..tokens = record.completionTokens
      ..cost = outputCost
      ..unitPrice = outputPrice;
    return [input, output];
  }
  int order(String key) => switch (key.split('|').first) {
        'input' => 0,
        'cacheRead' => 1,
        'cacheWrite' => 2,
        'output' => 3,
        'reasoning' => 4,
        _ => 5,
      };
  final entries = groups.entries.toList()
    ..sort((a, b) {
      final byKind = order(a.key).compareTo(order(b.key));
      return byKind != 0 ? byKind : a.key.compareTo(b.key);
    });
  return entries.map((entry) => entry.value).toList(growable: false);
}

String _formatTokens(int value) {
  final digits = value.abs().toString();
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buffer.write(',');
    buffer.write(digits[i]);
  }
  return value < 0 ? '-$buffer' : buffer.toString();
}
