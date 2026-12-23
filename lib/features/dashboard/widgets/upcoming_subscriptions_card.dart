import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/ting_colors.dart';
import '../../../app/theme/ting_typography.dart';
import '../../../app/widgets/ting_primitives.dart';
import '../../../core/database/database_provider.dart';
import '../../../core/database/default_seeds.dart';
import '../../../core/models/currency.dart';
import '../../../core/models/domain_enums.dart';
import '../../../core/parser/subscription_matcher.dart';
import '../../../core/utils/money_formatter.dart';

/// Compact Dashboard Upcoming Subscriptions Card (PRD F1 & docs/DESIGN.md).
/// Displays up to 3 renewals due within the next 14 days plus total monthly fixed cost.
class UpcomingSubscriptionsCard extends ConsumerWidget {
  const UpcomingSubscriptionsCard({
    super.key,
    required this.onTapOpenSubscriptions,
  });

  final VoidCallback onTapOpenSubscriptions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.tingColors;
    final allSubs =
        ref.watch(subscriptionsStreamProvider).valueOrNull ?? const [];
    final categoriesById = ref.watch(categoriesByIdProvider);
    final baseCurrency = ref.watch(baseCurrencyProvider);
    final fxRates = ref.watch(fxRateTableProvider);

    final activeSubs = allSubs.where((s) => s.isActive).toList();
    if (activeSubs.isEmpty) {
      return const SizedBox.shrink();
    }

    final now = DateTime.now();
    final monthlyTotal = SubscriptionMatcher.totalMonthlyFixedCostInCurrency(
      activeSubs.map(
        (s) => SubscriptionSpec(
          id: s.id,
          name: s.name,
          amount: s.amount,
          currency: s.currency,
          billingCycle: BillingCycle.fromDb(s.billingCycle),
          nextBillingDateMs: s.nextBillingDate,
          reminderDaysBefore: s.reminderDaysBefore,
          isActive: s.isActive,
        ),
      ),
      targetCurrency: baseCurrency,
      fxRates: fxRates,
    );

    final dueSoon = activeSubs.where((s) {
      final dueLocal = DateTime.fromMillisecondsSinceEpoch(
        s.nextBillingDate,
        isUtc: true,
      ).toLocal();
      final days = SubscriptionMatcher.calendarDaysUntil(dueLocal, now);
      return days <= 14;
    }).toList()
      ..sort((a, b) => a.nextBillingDate.compareTo(b.nextBillingDate));

    final visible = dueSoon.take(3).toList();

    return TingCard(
      onTap: onTapOpenSubscriptions,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Upcoming Subscriptions',
                  style: TingTypography.sectionTitle(c.textPrimary),
                ),
              ),
              Text(
                '${MoneyFormatter.format(monthlyTotal, baseCurrency)}/mo',
                style: TingTypography.caption(
                  c.textMuted,
                  weight: FontWeight.w600,
                ).copyWith(fontFeatures: TingTypography.tabularNums),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (visible.isEmpty)
            Text(
              'No renewals due in the next 14 days',
              style: TingTypography.caption(c.textMuted),
            )
          else
            for (var i = 0; i < visible.length; i++) ...[
              if (i > 0)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Divider(height: 1, color: c.borderSubtle),
                ),
              Builder(
                builder: (_) {
                  final sub = visible[i];
                  final cat = categoriesById[
                      sub.categoryId ?? DefaultCategoryIds.subscriptions];
                  final dueLocal = DateTime.fromMillisecondsSinceEpoch(
                    sub.nextBillingDate,
                    isUtc: true,
                  ).toLocal();
                  final info = SubscriptionMatcher.dueInfo(
                    nextBillingDate: dueLocal,
                    reminderDaysBefore: sub.reminderDaysBefore,
                    now: now,
                  );
                  final pillColor = switch (info.urgency) {
                    SubscriptionUrgency.overdue ||
                    SubscriptionUrgency.dueToday =>
                      c.semanticDanger,
                    SubscriptionUrgency.dueSoon => c.semanticWarning,
                    SubscriptionUrgency.upcoming => c.textMuted,
                  };

                  return Row(
                    children: [
                      CategorySquircle(
                        iconKey: cat?.icon ?? 'repeat',
                        colorHex: cat?.colorHex ?? '#A78BFA',
                        size: 34,
                        iconSize: 16,
                        radius: 10,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              sub.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TingTypography.body(
                                c.textPrimary,
                                weight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              '${DateFormat('d MMM').format(dueLocal)} · ${info.label}',
                              style: TingTypography.caption(pillColor).copyWith(
                                fontFeatures: TingTypography.tabularNums,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            MoneyFormatter.format(sub.amount, sub.currency),
                            style: TingTypography.rowAmount(c.textPrimary),
                          ),
                          if (CurrencyRegistry.normalizeCode(sub.currency) !=
                              baseCurrency)
                            Text(
                              '≈ ${MoneyFormatter.format(fxRates.convertMinor(amountMinor: sub.amount, fromCurrency: sub.currency, toCurrency: baseCurrency), baseCurrency)}',
                              style: TingTypography.caption(c.textMuted).copyWith(
                                fontSize: 11,
                                fontFeatures: TingTypography.tabularNums,
                              ),
                            ),
                        ],
                      ),
                    ],
                  );
                },
              ),
            ],
        ],
      ),
    );
  }
}
