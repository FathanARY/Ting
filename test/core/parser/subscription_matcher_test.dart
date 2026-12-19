import 'package:flutter_test/flutter_test.dart';
import 'package:ting/core/models/domain_enums.dart';
import 'package:ting/core/parser/subscription_matcher.dart';

void main() {
  const matcher = SubscriptionMatcher();

  group('SubscriptionMatcher normalization & cycle advancement', () {
    test('normalizes monthly, yearly, and weekly plans to whole-integer IDR', () {
      expect(
        SubscriptionMatcher.monthlyNormalizedIdr(120000, BillingCycle.monthly),
        120000,
      );
      expect(
        SubscriptionMatcher.monthlyNormalizedIdr(1200000, BillingCycle.yearly),
        100000,
      );
      expect(
        SubscriptionMatcher.monthlyNormalizedIdr(50000, BillingCycle.weekly),
        216500,
      );
    });

    test('sums monthly fixed cost across active subscriptions only', () {
      final subs = [
        SubscriptionSpec(
          id: '1',
          name: 'Netflix',
          amount: 120000,
          billingCycle: BillingCycle.monthly,
          nextBillingDateMs: 0,
          reminderDaysBefore: 3,
        ),
        SubscriptionSpec(
          id: '2',
          name: 'Domain',
          amount: 240000,
          billingCycle: BillingCycle.yearly,
          nextBillingDateMs: 0,
          reminderDaysBefore: 3,
        ),
        SubscriptionSpec(
          id: '3',
          name: 'YouTube Paused',
          amount: 69000,
          billingCycle: BillingCycle.monthly,
          nextBillingDateMs: 0,
          reminderDaysBefore: 3,
          isActive: false,
        ),
      ];
      expect(SubscriptionMatcher.totalMonthlyFixedCost(subs), 140000);
    });

    test('advances dates cleanly including month-end and leap year clamping', () {
      expect(
        SubscriptionMatcher.advanceBillingDate(
          DateTime(2026, 1, 31),
          BillingCycle.monthly,
        ),
        DateTime(2026, 2, 28),
      );
      expect(
        SubscriptionMatcher.advanceBillingDate(
          DateTime(2024, 2, 29),
          BillingCycle.yearly,
        ),
        DateTime(2025, 2, 28),
      );
      expect(
        SubscriptionMatcher.advanceBillingDate(
          DateTime(2026, 12, 19),
          BillingCycle.weekly,
        ),
        DateTime(2026, 12, 26),
      );
    });
  });

  group('SubscriptionMatcher auto-matching (±10% & ±5 days)', () {
    final dueDec22 = DateTime(2026, 12, 22).toUtc().millisecondsSinceEpoch;
    final netflix = SubscriptionSpec(
      id: 'sub-netflix',
      name: 'Netflix Standard',
      amount: 120000,
      billingCycle: BillingCycle.monthly,
      nextBillingDateMs: dueDec22,
      reminderDaysBefore: 3,
      matchKeyword: 'netflix',
    );

    test('matches expense within ±10% FX drift and ±5 days due window', () {
      final match = matcher.findMatch(
        amount: 129000, // +7.5% FX drift
        type: TransactionType.expense,
        merchant: 'NETFLIX.COM',
        rawText: 'Jenius: Transaksi Rp 129.000 di NETFLIX.COM berhasil',
        timestamp: DateTime(2026, 12, 20, 10, 0), // 2 days before due
        activeSubscriptions: [netflix],
      );
      expect(match?.id, 'sub-netflix');
    });

    test('rejects amount drift > 10%, date outside ±5 days, or income', () {
      expect(
        matcher.findMatch(
          amount: 140000, // +16.7%
          type: TransactionType.expense,
          merchant: 'NETFLIX.COM',
          rawText: 'NETFLIX.COM Rp 140.000',
          timestamp: DateTime(2026, 12, 22),
          activeSubscriptions: [netflix],
        ),
        isNull,
      );
      expect(
        matcher.findMatch(
          amount: 120000,
          type: TransactionType.expense,
          merchant: 'NETFLIX.COM',
          rawText: 'NETFLIX.COM Rp 120.000',
          timestamp: DateTime(2026, 12, 10), // 12 days early
          activeSubscriptions: [netflix],
        ),
        isNull,
      );
      expect(
        matcher.findMatch(
          amount: 120000,
          type: TransactionType.income,
          merchant: 'NETFLIX Refund',
          rawText: 'Refund NETFLIX Rp 120.000',
          timestamp: DateTime(2026, 12, 22),
          activeSubscriptions: [netflix],
        ),
        isNull,
      );
    });
  });

  group('SubscriptionMatcher reminder eligibility', () {
    test('triggers on H-3 and H-0 and blocks same-day duplicate reminders', () {
      final due = DateTime(2026, 12, 22).toUtc().millisecondsSinceEpoch;
      final sub = SubscriptionSpec(
        id: 'sub-1',
        name: 'Spotify Premium',
        amount: 55000,
        billingCycle: BillingCycle.monthly,
        nextBillingDateMs: due,
        reminderDaysBefore: 3,
      );

      // H-3 (19 Dec) -> remind
      expect(
        SubscriptionMatcher.shouldRemindToday(sub, DateTime(2026, 12, 19, 9)),
        isTrue,
      );
      // H-2 (20 Dec) -> do not spam between H-3 and H-0
      expect(
        SubscriptionMatcher.shouldRemindToday(sub, DateTime(2026, 12, 20, 9)),
        isFalse,
      );
      // H-0 (22 Dec) -> remind
      expect(
        SubscriptionMatcher.shouldRemindToday(sub, DateTime(2026, 12, 22, 9)),
        isTrue,
      );

      // Already reminded today -> block duplicate
      final alreadyReminded = SubscriptionSpec(
        id: sub.id,
        name: sub.name,
        amount: sub.amount,
        billingCycle: sub.billingCycle,
        nextBillingDateMs: sub.nextBillingDateMs,
        reminderDaysBefore: sub.reminderDaysBefore,
        lastRemindedAtMs:
            DateTime(2026, 12, 19, 8, 55).toUtc().millisecondsSinceEpoch,
      );
      expect(
        SubscriptionMatcher.shouldRemindToday(
          alreadyReminded,
          DateTime(2026, 12, 19, 14),
        ),
        isFalse,
      );
    });
  });
}
