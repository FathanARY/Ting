import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/ting_colors.dart';
import '../../../app/theme/ting_typography.dart';
import '../../../app/widgets/ting_primitives.dart';
import '../../../core/models/currency.dart';
import '../../../core/utils/money_formatter.dart';
import '../dashboard_providers.dart';

/// Daily Spending rounded bar chart via `fl_chart` matching `ting-dashboard-v4.png`.
class DailySpendingChartCard extends StatefulWidget {
  const DailySpendingChartCard({
    super.key,
    required this.selectedMonth,
    required this.buckets,
    required this.defaultHighlightIndex,
    this.currency = CurrencyRegistry.defaultCode,
  });

  final DateTime selectedMonth;
  final List<DailySpendBucket> buckets;
  final int defaultHighlightIndex;
  final String currency;

  @override
  State<DailySpendingChartCard> createState() => _DailySpendingChartCardState();
}

class _DailySpendingChartCardState extends State<DailySpendingChartCard> {
  int? _touchedIndex;

  @override
  void didUpdateWidget(covariant DailySpendingChartCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedMonth != widget.selectedMonth) {
      _touchedIndex = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.tingColors;
    final monthShort = DateFormat('MMM').format(widget.selectedMonth);
    final rangeLabel = widget.buckets.isEmpty
        ? monthShort
        : '$monthShort 1 – ${widget.buckets.last.dayOfMonth}';

    final maxAmount = widget.buckets.fold<int>(
      0,
      (prev, b) => math.max(prev, b.amount),
    );
    final niceMax =
        MoneyFormatter.computeNiceAxisMax(maxAmount, widget.currency);
    final activeIndex = _touchedIndex ?? widget.defaultHighlightIndex;
    final activeBucket =
        (activeIndex >= 0 && activeIndex < widget.buckets.length)
            ? widget.buckets[activeIndex]
            : null;

    return TingCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Daily Spending',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TingTypography.sectionTitle(c.textPrimary),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                rangeLabel,
                style: TingTypography.caption(c.textMuted),
              ),
            ],
          ),
          if (activeBucket != null && activeBucket.amount > 0) ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: c.surfaceElevated,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: c.borderSubtle),
                ),
                child: Text(
                  '$monthShort ${activeBucket.dayOfMonth} · ${MoneyFormatter.format(activeBucket.amount, widget.currency)}',
                  style: TingTypography.caption(
                    c.textPrimary,
                    weight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ] else
            const SizedBox(height: 16),
          const SizedBox(height: 10),
          SizedBox(
            height: 148,
            child: BarChart(
              BarChartData(
                alignment: BarChartAlignment.spaceBetween,
                maxY: niceMax.toDouble(),
                minY: 0,
                gridData: FlGridData(
                  show: true,
                  drawVerticalLine: false,
                  horizontalInterval: (niceMax / 2).toDouble(),
                  getDrawingHorizontalLine: (_) => FlLine(
                    color: c.chartGridline,
                    strokeWidth: 1,
                  ),
                ),
                borderData: FlBorderData(show: false),
                titlesData: FlTitlesData(
                  topTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  rightTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  bottomTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 46,
                      interval: (niceMax / 2).toDouble(),
                      getTitlesWidget: (value, meta) {
                        final intVal = value.round();
                        return Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: Text(
                            MoneyFormatter.formatCompactAxis(
                              intVal,
                              widget.currency,
                            ),
                            textAlign: TextAlign.right,
                            style: TingTypography.caption(c.textMuted)
                                .copyWith(fontSize: 11),
                          ),
                        );
                      },
                    ),
                  ),
                ),
                barTouchData: BarTouchData(
                  enabled: true,
                  touchTooltipData: BarTouchTooltipData(
                    getTooltipItem: (_, _, _, _) => null,
                  ),
                  touchCallback: (event, response) {
                    if (response != null && response.spot != null) {
                      final idx = response.spot!.touchedBarGroupIndex;
                      if (idx != _touchedIndex) {
                        setState(() => _touchedIndex = idx);
                      }
                    }
                  },
                ),
                barGroups: List.generate(widget.buckets.length, (i) {
                  final bucket = widget.buckets[i];
                  final isActive = i == activeIndex;
                  final barWidth = widget.buckets.length > 22
                      ? 6.0
                      : widget.buckets.length > 14
                          ? 9.0
                          : 12.0;

                  // Keep tiny visible stub for zero days only when there is data,
                  // matching the calm tactile rhythm of Stitch.
                  final yVal = bucket.amount > 0
                      ? bucket.amount.toDouble()
                      : (maxAmount > 0 ? niceMax * 0.04 : 0.0);

                  return BarChartGroupData(
                    x: i,
                    barRods: [
                      BarChartRodData(
                        toY: yVal,
                        width: barWidth,
                        color: isActive ? c.primary : c.chartBarInactive,
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(4),
                          bottom: Radius.circular(2),
                        ),
                      ),
                    ],
                  );
                }),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
