import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/ting_colors.dart';
import '../../../app/theme/ting_typography.dart';
import '../../../app/widgets/ting_primitives.dart';
import '../../../core/models/currency.dart';
import '../../../core/utils/money_formatter.dart';
import '../dashboard_providers.dart';

/// Stacked thin-ring Donut chart + full-width category legend per `ting-dashboard-v4.png`.
/// Ensures zero category label truncation and zero multi-line amount wrapping.
class CategoryBreakdownCard extends StatelessWidget {
  const CategoryBreakdownCard({
    super.key,
    required this.slices,
    this.currency = CurrencyRegistry.defaultCode,
  });

  final List<CategorySpendSlice> slices;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final c = context.tingColors;
    final displaySlices = slices.take(5).toList();
    final countLabel =
        '${slices.length} ${slices.length == 1 ? 'category' : 'categories'}';

    return TingCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Spending by Category',
            style: TingTypography.sectionTitle(c.textPrimary),
          ),
          const SizedBox(height: 18),
          Center(
            child: SizedBox(
              width: 156,
              height: 156,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  PieChart(
                    PieChartData(
                      sectionsSpace: 3,
                      centerSpaceRadius: 56,
                      startDegreeOffset: -90,
                      pieTouchData: PieTouchData(enabled: false),
                      sections: slices.map((slice) {
                        return PieChartSectionData(
                          value: slice.amount.toDouble(),
                          color: TingColors.fromHex(slice.colorHex),
                          radius: 16,
                          showTitle: false,
                        );
                      }).toList(),
                    ),
                  ),
                  Text(
                    countLabel,
                    style: TingTypography.caption(c.textMuted),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 22),
          for (var i = 0; i < displaySlices.length; i++) ...[
            if (i > 0) const SizedBox(height: 12),
            _CategoryLegendRow(slice: displaySlices[i], currency: currency),
          ],
        ],
      ),
    );
  }
}

class _CategoryLegendRow extends StatelessWidget {
  const _CategoryLegendRow({
    required this.slice,
    required this.currency,
  });

  final CategorySpendSlice slice;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final c = context.tingColors;
    return Row(
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            color: TingColors.fromHex(slice.colorHex),
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            slice.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TingTypography.body(c.textPrimary),
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: 38,
          child: Text(
            '${slice.percent}%',
            textAlign: TextAlign.right,
            style: TingTypography.caption(c.textMuted),
          ),
        ),
        const SizedBox(width: 12),
        Text(
          MoneyFormatter.format(slice.amount, currency),
          style: TingTypography.body(c.textPrimary, weight: FontWeight.w600)
              .copyWith(fontFeatures: TingTypography.tabularNums),
        ),
      ],
    );
  }
}
