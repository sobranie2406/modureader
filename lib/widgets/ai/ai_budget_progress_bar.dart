import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/l10n/modu_strings.dart';
import 'package:modu_reader/service/ai/ai_budget.dart';
import 'package:modu_reader/service/ai/ai_usage_record.dart';
import 'package:modu_reader/service/ai/ai_usage_store.dart';
import 'package:flutter/material.dart';

/// Compact monthly AI budget progress shown at the top of the chat view.
///
/// Renders nothing until a monthly limit is enabled with a positive amount.
/// The bar turns orange from the warning threshold and red at the limit.
class AiBudgetProgressBar extends StatefulWidget {
  const AiBudgetProgressBar({super.key, this.store});

  /// Test hook; defaults to the app-wide store.
  final AiUsageStore? store;

  @override
  State<AiBudgetProgressBar> createState() => _AiBudgetProgressBarState();
}

class _AiBudgetProgressBarState extends State<AiBudgetProgressBar> {
  late final AiUsageStore _store;
  late final Listenable _listenable;

  @override
  void initState() {
    super.initState();
    _store = widget.store ?? AiUsageStore.instance;
    _listenable = Listenable.merge([_store, Prefs()]);
    if (Prefs().aiBudgetEnabled) _store.ensureLoaded();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _listenable,
      builder: (context, _) {
        final budget = const AiBudgetService().evaluate(store: _store);
        if (!budget.configured) return const SizedBox.shrink();
        final theme = Theme.of(context);
        final scheme = theme.colorScheme;
        final ratio = budget.ratio;
        final accent = budget.reachedLimit
            ? scheme.error
            : budget.reachedWarn
                ? Colors.orange
                : scheme.primary;
        final spent = formatAiCost(budget.spent, budget.currency);
        final amount = formatAiCost(budget.amount, budget.currency);
        final otherSpending = aiBudgetOtherCurrenciesText(budget);
        final otherText = otherSpending.isEmpty
            ? ''
            : ModuStrings.format(
                context,
                ' · 另有 {other}',
                ' · plus {other}',
                values: {'other': otherSpending},
              );
        return Container(
          key: const ValueKey('ai-budget-progress-bar'),
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      ModuStrings.text(context, '本月额度', 'Monthly budget'),
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                  Text(
                    '$spent / $amount$otherText',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: budget.reachedWarn
                          ? accent
                          : scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              LinearProgressIndicator(
                key: const ValueKey('ai-budget-progress'),
                value: ratio.clamp(0.0, 1.0).toDouble(),
                color: accent,
                backgroundColor: scheme.surfaceContainerHighest,
                minHeight: 4,
                semanticsLabel: ModuStrings.text(
                  context,
                  '本月额度使用进度',
                  'Monthly budget usage',
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
