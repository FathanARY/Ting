import 'package:material_ui/material_ui.dart';

import '../../../app/theme/ting_colors.dart';
import '../../../app/theme/ting_typography.dart';
import '../../../app/widgets/ting_primitives.dart';
import '../../../core/models/currency.dart';
import '../../../core/utils/money_formatter.dart';

/// Monthly Budget health card per docs/DESIGN.md.
/// - `<80%`: calm dark card (`#14171A`) + Mint progress bar.
/// - `80–99%`: translucent Amber card surface & border + Amber bar.
/// - `>=100%`: translucent Coral card surface & border + Coral bar.
/// The outer screen canvas always stays calm `#0B0D0F`.
class MonthlyBudgetCard extends StatelessWidget {
  const MonthlyBudgetCard({
    super.key,
    required this.monthSpent,
    required this.monthlyBudget,
    required this.selectedMonth,
    required this.onTapEditBudget,
    this.currency = CurrencyRegistry.defaultCode,
  });

  final int monthSpent;
  final int monthlyBudget;
  final DateTime selectedMonth;
  final VoidCallback onTapEditBudget;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final c = context.tingColors;

    if (monthlyBudget <= 0) {
      return TingCard(
        onTap: onTapEditBudget,
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Monthly Budget',
                    style: TingTypography.sectionTitle(c.textPrimary),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Set a monthly limit to track daily pace',
                    style: TingTypography.caption(c.textMuted),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(
                color: c.surfaceElevated,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: c.borderSubtle),
              ),
              child: Text(
                'Set cap',
                style: TingTypography.caption(c.textPrimary, weight: FontWeight.w600),
              ),
            ),
          ],
        ),
      );
    }

    final rawPct = (monthSpent * 100) ~/ monthlyBudget;
    final progress = (monthSpent / monthlyBudget).clamp(0.0, 1.0);
    final isDanger = monthSpent >= monthlyBudget;
    final isWarning = !isDanger && rawPct >= 80;

    final Color accentColor;
    final Color cardBg;
    final Color cardBorder;

    if (isDanger) {
      accentColor = c.semanticDanger;
      cardBg = c.semanticDangerSurface;
      cardBorder = c.semanticDangerBorder;
    } else if (isWarning) {
      accentColor = c.semanticWarning;
      cardBg = c.semanticWarningSurface;
      cardBorder = c.semanticWarningBorder;
    } else {
      accentColor = c.semanticSafe;
      cardBg = c.surface;
      cardBorder = c.borderSubtle;
    }

    final remaining = monthlyBudget - monthSpent;
    final now = DateTime.now();
    final daysInMonth =
        DateTime(selectedMonth.year, selectedMonth.month + 1, 0).day;
    final remainingDays =
        (selectedMonth.year == now.year && selectedMonth.month == now.month)
            ? (daysInMonth - now.day + 1).clamp(1, daysInMonth)
            : daysInMonth;
    final dailyPace = remaining > 0 ? remaining ~/ remainingDays : 0;

    final leftLabel = remaining >= 0
        ? '${MoneyFormatter.format(remaining, currency)} left · ${MoneyFormatter.format(monthlyBudget, currency)}'
        : 'Over by ${MoneyFormatter.format(remaining.abs(), currency)} · ${MoneyFormatter.format(monthlyBudget, currency)}';

    return TingCard(
      onTap: onTapEditBudget,
      backgroundColor: cardBg,
      borderColor: cardBorder,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Monthly Budget',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TingTypography.sectionTitle(c.textPrimary),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '$rawPct% used',
                style: TingTypography.caption(
                  accentColor,
                  weight: FontWeight.w600,
                ).copyWith(fontSize: 13),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 8,
              backgroundColor: c.surfaceElevated,
              valueColor: AlwaysStoppedAnimation<Color>(accentColor),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Text(
                  leftLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TingTypography.caption(c.textSecondary),
                ),
              ),
              if (remaining > 0) ...[
                const SizedBox(width: 8),
                Text(
                  '~${MoneyFormatter.format(dailyPace, currency)}/day',
                  style: TingTypography.caption(c.textMuted),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}
