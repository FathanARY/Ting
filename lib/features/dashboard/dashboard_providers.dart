import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/database_provider.dart';
import '../../core/database/ting_database.dart';
import '../../core/models/currency.dart';
import '../../core/models/domain_enums.dart';

enum DashboardTimeframe {
  today('Today'),
  week('Week'),
  month('Month');

  const DashboardTimeframe(this.label);
  final String label;
}

/// Selected month (normalized to year & month, day = 1) for Dashboard browsing.
final selectedDashboardMonthProvider = StateProvider<DateTime>((ref) {
  final now = DateTime.now();
  return DateTime(now.year, now.month, 1);
});

/// Active timeframe pill on Dashboard (`Today | Week | Month`).
final dashboardTimeframeProvider = StateProvider<DashboardTimeframe>(
  (ref) => DashboardTimeframe.month,
);

/// Aggregated metrics in the active Base Currency (integer minor units).
class DashboardSummary {
  const DashboardSummary({
    required this.currency,
    required this.selectedMonth,
    required this.timeframe,
    required this.totalSpent,
    required this.monthSpent,
    required this.totalIncome,
    required this.netCashflow,
    required this.dailyBuckets,
    required this.daysInDisplayRange,
    required this.highlightedDayIndex,
    required this.categoryBreakdown,
    required this.transactionCount,
  });

  final String currency;
  final DateTime selectedMonth;
  final DashboardTimeframe timeframe;

  /// Total spent for the active timeframe pill (`Today`, `Week`, or `Month`).
  final int totalSpent;

  /// Always full-month expense total so Monthly Budget card stays accurate.
  final int monthSpent;
  final int totalIncome;
  final int netCashflow;

  /// Daily expense sums (1-indexed day of month -> integer minor units of [currency]).
  final List<DailySpendBucket> dailyBuckets;
  final int daysInDisplayRange;
  final int highlightedDayIndex;
  final List<CategorySpendSlice> categoryBreakdown;
  final int transactionCount;
}

class DailySpendBucket {
  const DailySpendBucket({required this.dayOfMonth, required this.amount});
  final int dayOfMonth;
  final int amount;
}

class CategorySpendSlice {
  const CategorySpendSlice({
    required this.categoryId,
    required this.name,
    required this.colorHex,
    required this.iconKey,
    required this.amount,
    required this.percent,
  });

  final String categoryId;
  final String name;
  final String colorHex;
  final String iconKey;
  final int amount;
  final int percent;
}

final dashboardSummaryProvider = Provider<DashboardSummary>((ref) {
  final selectedMonth = ref.watch(selectedDashboardMonthProvider);
  final timeframe = ref.watch(dashboardTimeframeProvider);
  final allTxs = ref.watch(allTransactionsStreamProvider).valueOrNull ?? const [];
  final categoriesMap = ref.watch(categoriesByIdProvider);
  final baseCurrency = ref.watch(baseCurrencyProvider);
  final fxRates = ref.watch(fxRateTableProvider);

  final now = DateTime.now();
  final isCurrentMonth =
      selectedMonth.year == now.year && selectedMonth.month == now.month;

  final monthStart = DateTime(selectedMonth.year, selectedMonth.month, 1);
  final monthEnd = DateTime(selectedMonth.year, selectedMonth.month + 1, 1);
  final daysInMonth =
      DateTime(selectedMonth.year, selectedMonth.month + 1, 0).day;
  final displayEndDay = isCurrentMonth ? now.day : daysInMonth;

  // Filter transactions belonging to the selected month (local timezone).
  final monthTxs = <Transaction>[];
  for (final tx in allTxs) {
    final localDt =
        DateTime.fromMillisecondsSinceEpoch(tx.timestamp, isUtc: true).toLocal();
    if (!localDt.isBefore(monthStart) && localDt.isBefore(monthEnd)) {
      monthTxs.add(tx);
    }
  }

  // Filter subset for active timeframe pill.
  bool inActiveTimeframe(DateTime localDt) {
    switch (timeframe) {
      case DashboardTimeframe.month:
        return true;
      case DashboardTimeframe.today:
        final anchor = isCurrentMonth
            ? DateTime(now.year, now.month, now.day)
            : DateTime(selectedMonth.year, selectedMonth.month, daysInMonth);
        return localDt.year == anchor.year &&
            localDt.month == anchor.month &&
            localDt.day == anchor.day;
      case DashboardTimeframe.week:
        final anchorEnd = isCurrentMonth
            ? DateTime(now.year, now.month, now.day, 23, 59, 59)
            : DateTime(
                selectedMonth.year,
                selectedMonth.month,
                daysInMonth,
                23,
                59,
                59,
              );
        final weekStart = DateTime(
          anchorEnd.year,
          anchorEnd.month,
          anchorEnd.day,
        ).subtract(const Duration(days: 6));
        return !localDt.isBefore(weekStart) && !localDt.isAfter(anchorEnd);
    }
  }

  var totalSpent = 0;
  var monthSpent = 0;
  var totalIncome = 0;
  final dailySums = List<int>.filled(displayEndDay, 0);
  final catTotals = <String, int>{};

  for (final tx in monthTxs) {
    final localDt =
        DateTime.fromMillisecondsSinceEpoch(tx.timestamp, isUtc: true).toLocal();
    final isExpense = TransactionType.fromDb(tx.type) == TransactionType.expense;
    final convertedAmount = fxRates.effectiveAmountIn(
      amountMinor: tx.amount,
      currency: tx.currency,
      targetCurrency: baseCurrency,
      settledAmount: tx.settledAmount,
      settledCurrency: tx.settledCurrency,
    );

    if (isExpense) {
      monthSpent += convertedAmount;
      if (localDt.day >= 1 && localDt.day <= displayEndDay) {
        dailySums[localDt.day - 1] += convertedAmount;
      }
    }

    if (!inActiveTimeframe(localDt)) continue;

    if (isExpense) {
      totalSpent += convertedAmount;
      final catId = tx.categoryId ?? 'transfer_other';
      catTotals[catId] = (catTotals[catId] ?? 0) + convertedAmount;
    } else {
      totalIncome += convertedAmount;
    }
  }

  final buckets = List<DailySpendBucket>.generate(
    displayEndDay,
    (idx) => DailySpendBucket(dayOfMonth: idx + 1, amount: dailySums[idx]),
  );

  // Sort categories descending by spend.
  final sortedCats = catTotals.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));

  final slices = sortedCats.map((entry) {
    final cat = categoriesMap[entry.key];
    final pct = totalSpent > 0 ? ((entry.value * 100) / totalSpent).round() : 0;
    return CategorySpendSlice(
      categoryId: entry.key,
      name: cat?.name ?? 'Others',
      colorHex: cat?.colorHex ?? '#94A3B8',
      iconKey: cat?.icon ?? 'tag',
      amount: entry.value,
      percent: pct,
    );
  }).toList();

  return DashboardSummary(
    currency: CurrencyRegistry.normalizeCode(baseCurrency),
    selectedMonth: selectedMonth,
    timeframe: timeframe,
    totalSpent: totalSpent,
    monthSpent: monthSpent,
    totalIncome: totalIncome,
    netCashflow: totalIncome - totalSpent,
    dailyBuckets: buckets,
    daysInDisplayRange: displayEndDay,
    highlightedDayIndex: displayEndDay - 1,
    categoryBreakdown: slices,
    transactionCount: monthTxs.length,
  );
});
