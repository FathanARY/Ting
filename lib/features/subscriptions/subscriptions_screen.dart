import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../app/theme/ting_colors.dart';
import '../../app/theme/ting_typography.dart';
import '../../app/widgets/ting_primitives.dart';
import '../../core/database/database_provider.dart';
import '../../core/database/default_seeds.dart';
import '../../core/database/ting_database.dart';
import '../../core/models/currency.dart';
import '../../core/models/domain_enums.dart';
import '../../core/parser/subscription_matcher.dart';
import '../../core/services/background_worker.dart';
import '../../core/utils/money_formatter.dart';
import 'subscription_form_sheet.dart';

/// Subscriptions Tab (F3) strictly matching Stitch `ting-subscriptions-clean.png`.
class SubscriptionsScreen extends ConsumerWidget {
  const SubscriptionsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.tingColors;
    final allSubs =
        ref.watch(subscriptionsStreamProvider).valueOrNull ?? const [];
    final categoriesById = ref.watch(categoriesByIdProvider);
    final baseCurrency = ref.watch(baseCurrencyProvider);
    final fxRates = ref.watch(fxRateTableProvider);
    final reminderTime =
        ref.watch(reminderTimeConfigProvider).valueOrNull ?? '09:00';

    final activeSubs = allSubs.where((s) => s.isActive).toList()
      ..sort((a, b) => a.nextBillingDate.compareTo(b.nextBillingDate));
    final pausedSubs = allSubs.where((s) => !s.isActive).toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

    final monthlyFixedCost = SubscriptionMatcher.totalMonthlyFixedCostInCurrency(
      activeSubs.map(
        (s) => SubscriptionSpec(
          id: s.id,
          name: s.name,
          amount: s.amount,
          currency: s.currency,
          billingCycle: BillingCycle.fromDb(s.billingCycle),
          nextBillingDateMs: s.nextBillingDate,
          reminderDaysBefore: s.reminderDaysBefore,
          matchKeyword: s.matchKeyword,
          categoryId: s.categoryId,
          isActive: s.isActive,
          lastRemindedAtMs: s.lastRemindedAt,
        ),
      ),
      targetCurrency: baseCurrency,
      fxRates: fxRates,
    );

    final defaultRemindDays = activeSubs.isNotEmpty
        ? activeSubs.first.reminderDaysBefore
        : 3;

    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 112),
        children: [
          // Top header
          Row(
            children: [
              Text(
                'Subscriptions',
                style: TingTypography.screenTitle(c.textPrimary),
              ),
              const Spacer(),
              InkWell(
                borderRadius: BorderRadius.circular(999),
                onTap: () => showSubscriptionFormSheet(context: context),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: c.surfaceElevated,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: c.borderSubtle),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(LucideIcons.plus, size: 15, color: c.textPrimary),
                      const SizedBox(width: 5),
                      Text(
                        'Add',
                        style: TingTypography.caption(
                          c.textPrimary,
                          weight: FontWeight.w600,
                        ).copyWith(fontSize: 13),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 22),

          // Centered Hero Monthly Fixed Cost
          Center(
            child: Column(
              children: [
                Text(
                  'Monthly Fixed Cost',
                  style: TingTypography.caption(c.textMuted)
                      .copyWith(fontSize: 13),
                ),
                const SizedBox(height: 6),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    MoneyHeroAmount(
                      amount: monthlyFixedCost,
                      currency: baseCurrency,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      '/mo',
                      style: TingTypography.body(c.textMuted).copyWith(
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  activeSubs.length == 1
                      ? '1 active bill'
                      : '${activeSubs.length} active bills',
                  style: TingTypography.caption(c.textMuted),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          // Reminder schedule bar
          TingCard(
            radius: 16,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            onTap: () => _pickReminderTime(context, ref, reminderTime),
            child: Row(
              children: [
                Icon(LucideIcons.bell, size: 17, color: c.semanticSafe),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Reminders · $defaultRemindDays days before',
                    style: TingTypography.body(
                      c.textPrimary,
                      weight: FontWeight.w500,
                    ),
                  ),
                ),
                Text(
                  reminderTime,
                  style: TingTypography.body(c.textMuted).copyWith(
                    fontFeatures: TingTypography.tabularNums,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 22),

          if (activeSubs.isEmpty && pausedSubs.isEmpty)
            _EmptySubscriptionsState(
              onAdd: () => showSubscriptionFormSheet(context: context),
            )
          else ...[
            if (activeSubs.isNotEmpty) ...[
              Text(
                'Upcoming Renewals',
                style: TingTypography.sectionTitle(c.textSecondary),
              ),
              const SizedBox(height: 12),
              for (var i = 0; i < activeSubs.length; i++) ...[
                if (i > 0) const SizedBox(height: 10),
                _SubscriptionCard(
                  subscription: activeSubs[i],
                  category: categoriesById[activeSubs[i].categoryId ??
                      DefaultCategoryIds.subscriptions],
                  baseCurrency: baseCurrency,
                  fxRates: fxRates,
                  onTap: () => showSubscriptionFormSheet(
                    context: context,
                    existing: activeSubs[i],
                    onMarkPaid: () =>
                        _markPaidOneTap(context, ref, activeSubs[i]),
                  ),
                  onMarkPaid: () =>
                      _markPaidOneTap(context, ref, activeSubs[i]),
                ),
              ],
            ],

            if (pausedSubs.isNotEmpty) ...[
              const SizedBox(height: 22),
              Text(
                'Paused (${pausedSubs.length})',
                style: TingTypography.sectionTitle(c.textSecondary),
              ),
              const SizedBox(height: 10),
              for (var i = 0; i < pausedSubs.length; i++) ...[
                if (i > 0) const SizedBox(height: 8),
                _PausedSubscriptionRow(
                  subscription: pausedSubs[i],
                  onTap: () => showSubscriptionFormSheet(
                    context: context,
                    existing: pausedSubs[i],
                  ),
                ),
              ],
            ],
          ],
        ],
      ),
    );
  }

  /// 1-Tap Mark Paid (Q5): creates a linked expense transaction, advances
  /// `next_billing_date` by one billing cycle, and provides an Undo snackbar.
  Future<void> _markPaidOneTap(
    BuildContext context,
    WidgetRef ref,
    Subscription sub,
  ) async {
    final db = ref.read(databaseProvider);
    final now = DateTime.now();
    final nowMs = now.toUtc().millisecondsSinceEpoch;
    final cycle = BillingCycle.fromDb(sub.billingCycle);
    final previousDueMs = sub.nextBillingDate;
    final previousDueLocal = DateTime.fromMillisecondsSinceEpoch(
      previousDueMs,
      isUtc: true,
    ).toLocal();
    final nextDue = SubscriptionMatcher.advanceBillingDate(
      previousDueLocal,
      cycle,
    );
    final txId = const Uuid().v4();

    await db.transaction(() async {
      await db.insertTransaction(
        TransactionsCompanion.insert(
          id: txId,
          amount: sub.amount,
          currency: Value(sub.currency),
          type: TransactionType.expense.dbValue,
          merchant: sub.name,
          categoryId: Value(sub.categoryId ?? DefaultCategoryIds.subscriptions),
          subscriptionId: Value(sub.id),
          sourceApp: 'Manual',
          captureMethod: CaptureMethod.manual.dbValue,
          timestamp: nowMs,
          isAutoCategorized: const Value(true),
          createdAt: nowMs,
          updatedAt: nowMs,
        ),
      );
      await db.updateSubscriptionFields(
        sub.id,
        SubscriptionsCompanion(
          nextBillingDate: Value(nextDue.toUtc().millisecondsSinceEpoch),
          updatedAt: Value(nowMs),
        ),
      );
    });

    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            'Marked ${sub.name} paid · next ${DateFormat('d MMM').format(nextDue)}',
          ),
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () async {
              await db.transaction(() async {
                await db.deleteTransactionById(txId);
                await db.updateSubscriptionFields(
                  sub.id,
                  SubscriptionsCompanion(
                    nextBillingDate: Value(previousDueMs),
                    updatedAt: Value(
                      DateTime.now().toUtc().millisecondsSinceEpoch,
                    ),
                  ),
                );
              });
            },
          ),
        ),
      );
  }

  Future<void> _pickReminderTime(
    BuildContext context,
    WidgetRef ref,
    String currentHHmm,
  ) async {
    final parts = currentHHmm.split(':');
    final initial = TimeOfDay(
      hour: parts.isNotEmpty ? (int.tryParse(parts[0]) ?? 9).clamp(0, 23) : 9,
      minute: parts.length > 1 ? (int.tryParse(parts[1]) ?? 0).clamp(0, 59) : 0,
    );
    final picked = await showTimePicker(
      context: context,
      initialTime: initial,
    );
    if (picked == null) return;
    final formatted =
        '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
    await ref
        .read(databaseProvider)
        .setConfig(AppConfigKeys.reminderTime, formatted);
    await BackgroundWorker.scheduleDailyReminders(formatted);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Daily bill reminders set to $formatted')),
      );
    }
  }
}

class _SubscriptionCard extends StatelessWidget {
  const _SubscriptionCard({
    required this.subscription,
    required this.category,
    required this.baseCurrency,
    required this.fxRates,
    required this.onTap,
    required this.onMarkPaid,
  });

  final Subscription subscription;
  final Category? category;
  final String baseCurrency;
  final FxRateTable fxRates;
  final VoidCallback onTap;
  final VoidCallback onMarkPaid;

  @override
  Widget build(BuildContext context) {
    final c = context.tingColors;
    final cycle = BillingCycle.fromDb(subscription.billingCycle);
    final dueDate = DateTime.fromMillisecondsSinceEpoch(
      subscription.nextBillingDate,
      isUtc: true,
    ).toLocal();
    final info = SubscriptionMatcher.dueInfo(
      nextBillingDate: dueDate,
      reminderDaysBefore: subscription.reminderDaysBefore,
    );

    final (pillBg, pillText) = switch (info.urgency) {
      SubscriptionUrgency.overdue ||
      SubscriptionUrgency.dueToday =>
        (c.semanticDangerSurface, c.semanticDanger),
      SubscriptionUrgency.dueSoon =>
        (c.semanticWarningSurface, c.semanticWarning),
      SubscriptionUrgency.upcoming => (c.surfaceElevated, c.textMuted),
    };

    final showMarkPaidRow = info.urgency == SubscriptionUrgency.overdue ||
        info.urgency == SubscriptionUrgency.dueToday;

    return TingCard(
      onTap: onTap,
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                CategorySquircle(
                  iconKey: category?.icon ?? 'repeat',
                  colorHex: category?.colorHex ?? '#A78BFA',
                  size: 42,
                  iconSize: 20,
                  radius: 12,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        subscription.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TingTypography.body(
                          c.textPrimary,
                          weight: FontWeight.w600,
                        ).copyWith(fontSize: 15),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '${cycle.label} · ${DateFormat('d MMM').format(dueDate)}',
                        style: TingTypography.caption(c.textMuted).copyWith(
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
                      MoneyFormatter.format(
                        subscription.amount,
                        subscription.currency,
                      ),
                      style: TingTypography.rowAmount(c.textPrimary),
                    ),
                    if (CurrencyRegistry.normalizeCode(subscription.currency) !=
                        baseCurrency) ...[
                      const SizedBox(height: 1),
                      Text(
                        '≈ ${MoneyFormatter.format(fxRates.convertMinor(amountMinor: subscription.amount, fromCurrency: subscription.currency, toCurrency: baseCurrency), baseCurrency)}',
                        style: TingTypography.caption(c.textMuted).copyWith(
                          fontSize: 11,
                          fontFeatures: TingTypography.tabularNums,
                        ),
                      ),
                    ],
                    const SizedBox(height: 4),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: pillBg,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        info.label,
                        style: TingTypography.caption(
                          pillText,
                          weight: FontWeight.w600,
                        ).copyWith(
                          fontSize: 11,
                          fontFeatures: TingTypography.tabularNums,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (showMarkPaidRow) ...[
            Divider(height: 1, color: c.borderSubtle),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  InkWell(
                    borderRadius: BorderRadius.circular(999),
                    onTap: onMarkPaid,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: c.surfaceElevated,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: c.borderStrong),
                      ),
                      child: Text(
                        'Mark Paid',
                        style: TingTypography.caption(
                          c.textPrimary,
                          weight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _PausedSubscriptionRow extends StatelessWidget {
  const _PausedSubscriptionRow({
    required this.subscription,
    required this.onTap,
  });

  final Subscription subscription;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.tingColors;
    return TingCard(
      onTap: onTap,
      radius: 16,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: subscription.name,
                    style: TingTypography.body(c.textMuted),
                  ),
                  TextSpan(
                    text: ' · Paused',
                    style: TingTypography.caption(
                      c.textMuted.withValues(alpha: 0.7),
                    ),
                  ),
                ],
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            MoneyFormatter.format(subscription.amount, subscription.currency),
            style: TingTypography.rowAmount(c.textMuted),
          ),
        ],
      ),
    );
  }
}

class _EmptySubscriptionsState extends StatelessWidget {
  const _EmptySubscriptionsState({required this.onAdd});

  final VoidCallback onAdd;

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
              LucideIcons.calendarClock,
              size: 22,
              color: c.textSecondary,
            ),
          ),
          const SizedBox(height: 14),
          Text(
            'No recurring bills yet',
            style: TingTypography.sectionTitle(c.textPrimary),
          ),
          const SizedBox(height: 6),
          Text(
            'Track monthly subscriptions and bills with automatic renewal matching and H-3 reminders.',
            textAlign: TextAlign.center,
            style: TingTypography.caption(c.textMuted),
          ),
          const SizedBox(height: 18),
          TingPrimaryButton(
            label: 'Add Subscription',
            onPressed: onAdd,
          ),
        ],
      ),
    );
  }
}
