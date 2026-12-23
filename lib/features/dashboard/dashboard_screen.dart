import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/ting_colors.dart';
import '../../app/theme/ting_typography.dart';
import '../../app/widgets/currency_picker_sheet.dart';
import '../../app/widgets/ting_primitives.dart';
import '../../core/database/database_provider.dart';
import '../../core/models/currency.dart';
import '../../core/services/fx_rate_service.dart';
import '../../core/services/sample_data_service.dart';
import '../../core/utils/money_formatter.dart';
import 'dashboard_providers.dart';
import 'widgets/budget_card.dart';
import 'widgets/category_breakdown_card.dart';
import 'widgets/daily_spending_chart.dart';
import 'widgets/month_slider_header.dart';
import 'widgets/upcoming_subscriptions_card.dart';

/// Dashboard (Home Tab — F1) implementing `ting-dashboard-v4.png` and docs/DESIGN.md.
class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({
    super.key,
    required this.onOpenRawLogs,
    required this.onOpenQuickEntry,
    required this.onOpenSubscriptions,
  });

  final VoidCallback onOpenRawLogs;
  final VoidCallback onOpenQuickEntry;
  final VoidCallback onOpenSubscriptions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.tingColors;
    final summary = ref.watch(dashboardSummaryProvider);
    final baseCurrency = summary.currency;
    final budget = ref.watch(monthlyBudgetInBaseCurrencyProvider);
    final failedCount = ref.watch(failedRawLogCountProvider).valueOrNull ?? 0;

    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 112),
        children: [
          // 1. Arrow-free swipeable 3-month slider header (zero permanent Auto badge).
          MonthSliderHeader(
            selectedMonth: summary.selectedMonth,
            onMonthSelected: (month) {
              ref.read(selectedDashboardMonthProvider.notifier).state = month;
              ref.read(dashboardTimeframeProvider.notifier).state =
                  DashboardTimeframe.month;
            },
          ),
          const SizedBox(height: 14),

          // 2. Centered Total Spent Hero + DaySpend timeframe pill switcher.
          Center(
            child: Column(
              children: [
                Text(
                  'Total Spent',
                  style: TingTypography.caption(c.textMuted)
                      .copyWith(fontSize: 13),
                ),
                const SizedBox(height: 4),
                MoneyHeroAmount(
                  amount: summary.totalSpent,
                  currency: baseCurrency,
                  onTapPrefix: () =>
                      _quickSwitchBaseCurrency(context, ref, baseCurrency),
                ),
                const SizedBox(height: 16),
                TingSegmentedControl<DashboardTimeframe>(
                  items: const [
                    (value: DashboardTimeframe.today, label: 'Today'),
                    (value: DashboardTimeframe.week, label: 'Week'),
                    (value: DashboardTimeframe.month, label: 'Month'),
                  ],
                  selected: summary.timeframe,
                  onChanged: (tf) {
                    ref.read(dashboardTimeframeProvider.notifier).state = tf;
                  },
                ),
              ],
            ),
          ),

          // Exception-only subtle coral banner if unreviewed failed raw_logs exist.
          if (failedCount > 0) ...[
            const SizedBox(height: 18),
            _FailedLogsExceptionBanner(
              count: failedCount,
              onTap: onOpenRawLogs,
            ),
          ],

          const SizedBox(height: 20),

          // 3. Monthly Budget Card (color-tinted strictly inside card when >=80% / >=100%).
          MonthlyBudgetCard(
            monthSpent: summary.monthSpent,
            monthlyBudget: budget,
            currency: baseCurrency,
            selectedMonth: summary.selectedMonth,
            onTapEditBudget: () =>
                _showEditBudgetSheet(context, ref, budget, baseCurrency),
          ),
          const SizedBox(height: 14),

          // 4. Compact Cashflow Pair (Income | Net Cashflow).
          Row(
            children: [
              Expanded(
                child: TingCard(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            LucideIcons.arrowDownLeft,
                            size: 14,
                            color: c.semanticSafe,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            'Income',
                            style: TingTypography.caption(c.textSecondary),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          summary.totalIncome > 0
                              ? MoneyFormatter.formatSigned(
                                  summary.totalIncome,
                                  baseCurrency,
                                  isExpense: false,
                                )
                              : MoneyFormatter.format(0, baseCurrency),
                          style: TingTypography.sectionTitle(
                            summary.totalIncome > 0
                                ? c.semanticSafe
                                : c.textPrimary,
                          ).copyWith(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            fontFeatures: TingTypography.tabularNums,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TingCard(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Net Cashflow',
                        style: TingTypography.caption(c.textSecondary),
                      ),
                      const SizedBox(height: 8),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          MoneyFormatter.formatNet(
                            summary.netCashflow,
                            baseCurrency,
                          ),
                          style: TingTypography.sectionTitle(
                            summary.netCashflow < 0
                                ? c.semanticDanger
                                : c.textPrimary,
                          ).copyWith(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            fontFeatures: TingTypography.tabularNums,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // 5. Charts or clean first-launch empty state.
          if (summary.transactionCount == 0)
            _DashboardEmptyState(
              onAddManual: onOpenQuickEntry,
              onLoadSample: () async {
                await ref.read(sampleDataServiceProvider).loadSampleData();
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Sample transactions loaded'),
                    ),
                  );
                }
              },
            )
          else ...[
            DailySpendingChartCard(
              selectedMonth: summary.selectedMonth,
              buckets: summary.dailyBuckets,
              defaultHighlightIndex: summary.highlightedDayIndex,
              currency: baseCurrency,
            ),
            if (summary.categoryBreakdown.isNotEmpty) ...[
              const SizedBox(height: 16),
              CategoryBreakdownCard(
                slices: summary.categoryBreakdown,
                currency: baseCurrency,
              ),
            ],
          ],
          if ((ref.watch(subscriptionsStreamProvider).valueOrNull ?? const [])
              .any((s) => s.isActive)) ...[
            const SizedBox(height: 16),
            UpcomingSubscriptionsCard(
              onTapOpenSubscriptions: onOpenSubscriptions,
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _quickSwitchBaseCurrency(
    BuildContext context,
    WidgetRef ref,
    String currentCode,
  ) async {
    final picked = await showCurrencyPickerSheet(
      context: context,
      selectedCode: currentCode,
      title: 'Base Currency',
      subtitle: 'Totals, charts, and budget convert to this currency.',
    );
    if (picked != null && picked != currentCode) {
      await ref.read(fxRateServiceProvider).setBaseCurrency(picked);
    }
  }

  Future<void> _showEditBudgetSheet(
    BuildContext context,
    WidgetRef ref,
    int currentBudget,
    String currency,
  ) async {
    final spec = CurrencyRegistry.of(currency);
    final initialText = MoneyFormatter.formatInputInitial(
      currentBudget,
      currency,
    );
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => TingTextControllerHost(
        initialTexts: [initialText],
        builder: (ctx, controllers) {
          final controller = controllers.first;
          final c = ctx.tingColors;
          return Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              0,
              20,
              MediaQuery.of(ctx).viewInsets.bottom + 24,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const TingSheetHandle(),
                Text(
                  'Monthly Budget (${spec.code})',
                  style: TingTypography.screenTitle(c.textPrimary)
                      .copyWith(fontSize: 18),
                ),
                const SizedBox(height: 6),
                Text(
                  'Monthly spending limit in ${spec.name} (0 to disable).',
                  style: TingTypography.caption(c.textMuted),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: controller,
                  autofocus: true,
                  keyboardType:
                      TextInputType.numberWithOptions(decimal: spec.hasDecimals),
                  style: TingTypography.sectionTitle(c.textPrimary).copyWith(
                    fontFeatures: TingTypography.tabularNums,
                  ),
                  decoration: InputDecoration(
                    prefixText: spec.prefixWithSpacing,
                    prefixStyle: TingTypography.sectionTitle(c.textMuted),
                    hintText: spec.hasDecimals ? '500.00' : '6000000',
                  ),
                ),
                const SizedBox(height: 18),
                TingPrimaryButton(
                  label: 'Save Budget',
                  onPressed: () async {
                    final parsed = MoneyFormatter.parseInputToMinor(
                          controller.text,
                          currency,
                        ) ??
                        0;
                    await ref.read(fxRateServiceProvider).setMonthlyBudget(
                          amountMinor: parsed,
                          currency: currency,
                        );
                    if (ctx.mounted) Navigator.of(ctx).pop();
                  },
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _FailedLogsExceptionBanner extends StatelessWidget {
  const _FailedLogsExceptionBanner({
    required this.count,
    required this.onTap,
  });

  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.tingColors;
    final label = count == 1
        ? '1 unrecognized capture'
        : '$count unrecognized captures';
    return TingCard(
      onTap: onTap,
      radius: 16,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      backgroundColor: c.semanticDangerSurface,
      borderColor: c.semanticDangerBorder,
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              color: c.semanticDanger,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              label,
              style: TingTypography.body(c.textPrimary),
            ),
          ),
          Text(
            'Review',
            style: TingTypography.caption(
              c.semanticDanger,
              weight: FontWeight.w600,
            ),
          ),
          const SizedBox(width: 2),
          Icon(LucideIcons.chevronRight, size: 15, color: c.semanticDanger),
        ],
      ),
    );
  }
}

class _DashboardEmptyState extends StatelessWidget {
  const _DashboardEmptyState({
    required this.onAddManual,
    required this.onLoadSample,
  });

  final VoidCallback onAddManual;
  final VoidCallback onLoadSample;

  @override
  Widget build(BuildContext context) {
    final c = context.tingColors;
    return TingCard(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
      child: Column(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: c.surfaceElevated,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: c.borderSubtle),
            ),
            alignment: Alignment.center,
            child: Icon(
              LucideIcons.wallet,
              size: 22,
              color: c.textSecondary,
            ),
          ),
          const SizedBox(height: 14),
          Text(
            'No spending yet this month',
            style: TingTypography.sectionTitle(c.textPrimary),
          ),
          const SizedBox(height: 6),
          Text(
            'Tap + to record a transaction, or load sample data to explore charts and rules.',
            textAlign: TextAlign.center,
            style: TingTypography.caption(c.textMuted),
          ),
          const SizedBox(height: 18),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 10,
            runSpacing: 10,
            children: [
              InkWell(
                borderRadius: BorderRadius.circular(999),
                onTap: onAddManual,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: c.primary,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    'Add Transaction',
                    style: TingTypography.caption(
                      c.onPrimary,
                      weight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              InkWell(
                borderRadius: BorderRadius.circular(999),
                onTap: onLoadSample,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: c.surfaceElevated,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: c.borderSubtle),
                  ),
                  child: Text(
                    'Load Sample Data',
                    style: TingTypography.caption(
                      c.textPrimary,
                      weight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
