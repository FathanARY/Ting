import '../models/domain_enums.dart';

/// Pure-Dart view of a subscription row for deterministic matching,
/// monthly cost normalization, date advancement, and reminder scheduling.
class SubscriptionSpec {
  const SubscriptionSpec({
    required this.id,
    required this.name,
    required this.amount,
    required this.billingCycle,
    required this.nextBillingDateMs,
    required this.reminderDaysBefore,
    this.matchKeyword,
    this.categoryId,
    this.isActive = true,
    this.lastRemindedAtMs,
  });

  final String id;
  final String name;
  final int amount;
  final BillingCycle billingCycle;
  final int nextBillingDateMs;
  final int reminderDaysBefore;
  final String? matchKeyword;
  final String? categoryId;
  final bool isActive;
  final int? lastRemindedAtMs;
}

enum SubscriptionUrgency { overdue, dueToday, dueSoon, upcoming }

class SubscriptionDueInfo {
  const SubscriptionDueInfo({
    required this.daysUntilDue,
    required this.urgency,
    required this.label,
  });

  final int daysUntilDue;
  final SubscriptionUrgency urgency;
  final String label;
}

/// Pure-Dart subscription matching, billing-cycle math, and reminder engine
/// (PRD Sections 5.4 & F3). Zero Flutter, DB, or platform dependencies.
class SubscriptionMatcher {
  const SubscriptionMatcher();

  /// Maximum billing-date drift allowed when auto-matching an incoming charge.
  static const int matchDateToleranceDays = 5;

  /// Normalizes any subscription billing cycle to whole-integer monthly IDR
  /// (yearly = amount / 12, weekly = amount * 4.33, monthly = amount).
  static int monthlyNormalizedIdr(int amount, BillingCycle cycle) {
    if (amount <= 0) return 0;
    return switch (cycle) {
      BillingCycle.monthly => amount,
      BillingCycle.yearly => (amount / 12).round(),
      BillingCycle.weekly => (amount * 4.33).round(),
    };
  }

  /// Sums monthly normalized fixed cost across active subscriptions only.
  static int totalMonthlyFixedCost(Iterable<SubscriptionSpec> subs) {
    var total = 0;
    for (final s in subs) {
      if (!s.isActive) continue;
      total += monthlyNormalizedIdr(s.amount, s.billingCycle);
    }
    return total;
  }

  /// Advances a local billing date by exactly one cycle while clamping
  /// month-end dates cleanly (e.g., Jan 31 -> Feb 28/29, leap Feb 29 -> Feb 28).
  static DateTime advanceBillingDate(DateTime current, BillingCycle cycle) {
    final base = DateTime(current.year, current.month, current.day);
    return switch (cycle) {
      BillingCycle.weekly => DateTime(base.year, base.month, base.day + 7),
      BillingCycle.monthly => _addMonthsClamped(base, 1),
      BillingCycle.yearly => _addMonthsClamped(base, 12),
    };
  }

  static DateTime _addMonthsClamped(DateTime date, int monthsToAdd) {
    final totalMonths = (date.year * 12 + (date.month - 1)) + monthsToAdd;
    final targetYear = totalMonths ~/ 12;
    final targetMonth = (totalMonths % 12) + 1;
    final lastDayOfTargetMonth = DateTime(targetYear, targetMonth + 1, 0).day;
    final clampedDay =
        date.day > lastDayOfTargetMonth ? lastDayOfTargetMonth : date.day;
    return DateTime(targetYear, targetMonth, clampedDay);
  }

  /// Computes calendar-day difference between `now` and `nextBillingDate`.
  static int calendarDaysUntil(DateTime nextBillingDate, DateTime now) {
    final dueDay = DateTime(
      nextBillingDate.year,
      nextBillingDate.month,
      nextBillingDate.day,
    );
    final today = DateTime(now.year, now.month, now.day);
    return dueDay.difference(today).inDays;
  }

  /// Builds semantic countdown label & urgency for UI badges.
  static SubscriptionDueInfo dueInfo({
    required DateTime nextBillingDate,
    required int reminderDaysBefore,
    DateTime? now,
  }) {
    final current = now ?? DateTime.now();
    final days = calendarDaysUntil(nextBillingDate, current);
    if (days < 0) {
      final overdueDays = -days;
      return SubscriptionDueInfo(
        daysUntilDue: days,
        urgency: SubscriptionUrgency.overdue,
        label: overdueDays == 1 ? 'Overdue 1d' : 'Overdue ${overdueDays}d',
      );
    }
    if (days == 0) {
      return const SubscriptionDueInfo(
        daysUntilDue: 0,
        urgency: SubscriptionUrgency.dueToday,
        label: 'Due today',
      );
    }
    if (days <= reminderDaysBefore) {
      return SubscriptionDueInfo(
        daysUntilDue: days,
        urgency: SubscriptionUrgency.dueSoon,
        label: 'Due in ${days}d',
      );
    }
    return SubscriptionDueInfo(
      daysUntilDue: days,
      urgency: SubscriptionUrgency.upcoming,
      label: 'In ${days}d',
    );
  }

  /// Finds the best matching active subscription for an incoming expense
  /// per PRD Section 5.4:
  ///  - Expense only
  ///  - Keyword (or name) match against merchant + rawText
  ///  - Amount within ±10% tolerance (integer arithmetic)
  ///  - Transaction date within ±5 calendar days of `nextBillingDate`
  SubscriptionSpec? findMatch({
    required int amount,
    required TransactionType type,
    required String merchant,
    required String rawText,
    required DateTime timestamp,
    required List<SubscriptionSpec> activeSubscriptions,
  }) {
    if (type != TransactionType.expense || amount <= 0) return null;

    final haystack = '${merchant.trim()} ${rawText.trim()}'.toLowerCase();
    if (haystack.trim().isEmpty) return null;

    SubscriptionSpec? best;
    var bestDayDiff = 9999;
    var bestAmountDiff = 1 << 60;

    for (final sub in activeSubscriptions) {
      if (!sub.isActive || sub.amount <= 0) continue;

      final keyword = _effectiveKeyword(sub);
      if (keyword.isEmpty || !haystack.contains(keyword)) continue;

      // Exact integer ±10% tolerance: |tx - sub| * 10 <= sub
      final amountDiff = (amount - sub.amount).abs();
      if (amountDiff * 10 > sub.amount) continue;

      final dueLocal = DateTime.fromMillisecondsSinceEpoch(
        sub.nextBillingDateMs,
        isUtc: true,
      ).toLocal();
      final dayDiff = calendarDaysUntil(dueLocal, timestamp).abs();
      if (dayDiff > matchDateToleranceDays) continue;

      if (best == null ||
          dayDiff < bestDayDiff ||
          (dayDiff == bestDayDiff && amountDiff < bestAmountDiff)) {
        best = sub;
        bestDayDiff = dayDiff;
        bestAmountDiff = amountDiff;
      }
    }

    return best;
  }

  /// Returns true when an active subscription should trigger a local reminder
  /// on `now`: due in `reminderDaysBefore` days (H-N) or due today (H-0),
  /// and not already reminded earlier on the same local calendar day.
  static bool shouldRemindToday(SubscriptionSpec sub, DateTime now) {
    if (!sub.isActive) return false;

    if (sub.lastRemindedAtMs != null) {
      final lastLocal = DateTime.fromMillisecondsSinceEpoch(
        sub.lastRemindedAtMs!,
        isUtc: true,
      ).toLocal();
      if (lastLocal.year == now.year &&
          lastLocal.month == now.month &&
          lastLocal.day == now.day) {
        return false;
      }
    }

    final dueLocal = DateTime.fromMillisecondsSinceEpoch(
      sub.nextBillingDateMs,
      isUtc: true,
    ).toLocal();
    final days = calendarDaysUntil(dueLocal, now);
    return days == 0 || (sub.reminderDaysBefore > 0 && days == sub.reminderDaysBefore);
  }

  /// Calculates duration from `now` until the next local `HH:mm` reminder slot.
  static Duration initialDelayUntilReminderTime(
    String reminderTimeHHmm, {
    DateTime? now,
  }) {
    final current = now ?? DateTime.now();
    final parts = reminderTimeHHmm.split(':');
    final hour = parts.isNotEmpty ? (int.tryParse(parts[0]) ?? 9).clamp(0, 23) : 9;
    final minute =
        parts.length > 1 ? (int.tryParse(parts[1]) ?? 0).clamp(0, 59) : 0;

    var target = DateTime(
      current.year,
      current.month,
      current.day,
      hour,
      minute,
    );
    if (!target.isAfter(current)) {
      target = target.add(const Duration(days: 1));
    }
    return target.difference(current);
  }

  static String _effectiveKeyword(SubscriptionSpec sub) {
    final explicit = sub.matchKeyword?.trim().toLowerCase() ?? '';
    if (explicit.isNotEmpty) return explicit;
    return sub.name.trim().toLowerCase();
  }
}
