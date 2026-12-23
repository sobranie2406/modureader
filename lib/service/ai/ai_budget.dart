import 'package:modu_reader/config/shared_preference_provider.dart';
import 'package:modu_reader/service/ai/ai_usage_record.dart';
import 'package:modu_reader/service/ai/ai_usage_store.dart';

/// Monthly AI spending limit configured locally by the user.
class AiBudgetStatus {
  const AiBudgetStatus({
    required this.enabled,
    required this.amount,
    required this.currency,
    required this.warnPercent,
    required this.enforce,
    required this.spent,
    required this.unpricedCalls,
    required this.monthKey,
    this.otherCurrencies = const {},
  });

  final bool enabled;
  final double amount;
  final String currency;
  final int warnPercent;
  final bool enforce;
  final double spent;
  final int unpricedCalls;
  final String monthKey;

  /// Spending in other currencies this month, which is not counted toward the
  /// limit but is surfaced so a currency mismatch is visible to the user.
  final Map<String, double> otherCurrencies;

  bool get configured => enabled && amount > 0;
  double get ratio => configured ? spent / amount : 0;
  bool get reachedWarn => configured && ratio >= warnPercent / 100;
  bool get reachedLimit => configured && ratio >= 1;
  bool get blocked => reachedLimit && enforce;
  double get remaining =>
      configured ? (amount - spent).clamp(0.0, amount).toDouble() : 0;
}

class AiBudgetService {
  const AiBudgetService();

  /// Evaluates the current local calendar month. Returns a disabled status when
  /// preferences are unavailable so a budget check never breaks AI calls.
  AiBudgetStatus evaluate({
    required AiUsageStore store,
    DateTime? now,
    Prefs? prefs,
  }) {
    final month = now ?? DateTime.now();
    final key = aiMonthKey(month);
    try {
      final p = prefs ?? Prefs();
      final currency = p.aiBudgetCurrency.toUpperCase();
      final summary = store.monthlySummary(month);
      final other = <String, double>{
        for (final entry in summary.costByCurrency.entries)
          if (entry.key.toUpperCase() != currency && entry.value > 0)
            entry.key.toUpperCase(): entry.value,
      };
      return AiBudgetStatus(
        enabled: p.aiBudgetEnabled,
        amount: p.aiBudgetAmount,
        currency: currency,
        warnPercent: p.aiBudgetWarnPercent,
        enforce: p.aiBudgetEnforce,
        spent: summary.costByCurrency[currency] ?? 0,
        unpricedCalls: summary.unpricedCalls,
        monthKey: key,
        otherCurrencies: Map.unmodifiable(other),
      );
    } catch (_) {
      return AiBudgetStatus(
        enabled: false,
        amount: 0,
        currency: 'CNY',
        warnPercent: 80,
        enforce: true,
        spent: 0,
        unpricedCalls: 0,
        monthKey: key,
      );
    }
  }
}

/// Formats this month's spending in currencies other than the limit currency,
/// e.g. `$3.20 + €1.00`. Empty when there is none.
String aiBudgetOtherCurrenciesText(AiBudgetStatus status) {
  final entries = status.otherCurrencies.entries.toList()
    ..sort((a, b) => a.key.compareTo(b.key));
  return entries.map((entry) => formatAiCost(entry.value, entry.key)).join(' + ');
}
