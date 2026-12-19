import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/ting_colors.dart';
import '../../../app/theme/ting_typography.dart';

/// Arrow-free horizontal swipeable 3-month slider per docs/PRD.md (F1) & docs/DESIGN.md.
///
/// Uses `reverse: true` with exact `itemExtent` so index `0` (current month) is
/// mathematically anchored at the right edge — zero future scrolling, zero initial-jump
/// flicker, and resilient across parent vertical scrolls.
class MonthSliderHeader extends StatefulWidget {
  const MonthSliderHeader({
    super.key,
    required this.selectedMonth,
    required this.onMonthSelected,
    this.historyMonths = 24,
  });

  final DateTime selectedMonth;
  final ValueChanged<DateTime> onMonthSelected;
  final int historyMonths;

  @override
  State<MonthSliderHeader> createState() => _MonthSliderHeaderState();
}

class _MonthSliderHeaderState extends State<MonthSliderHeader> {
  late final ScrollController _scrollController;
  late final List<DateTime> _monthsNewestFirst;
  bool _hasLeftFade = true;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    // Index 0 = current month (rightmost); index N-1 = oldest month (leftmost).
    _monthsNewestFirst = List<DateTime>.generate(
      widget.historyMonths,
      (i) => DateTime(now.year, now.month - i, 1),
    );
    _scrollController = ScrollController()..addListener(_updateFade);
  }

  void _updateFade() {
    if (!_scrollController.hasClients) return;
    // With reverse: true, maxScrollExtent is the oldest (leftmost) edge.
    final hasOlderLeft =
        _scrollController.offset < _scrollController.position.maxScrollExtent - 8;
    if (hasOlderLeft != _hasLeftFade) {
      setState(() => _hasLeftFade = hasOlderLeft);
    }
  }

  @override
  void dispose() {
    _scrollController
      ..removeListener(_updateFade)
      ..dispose();
    super.dispose();
  }

  bool _isSameMonth(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month;

  void _scrollToIndex(int reversedIndex, double slotWidth) {
    if (!_scrollController.hasClients) return;
    // Keep 3 visible slots; center selected month when older than latest,
    // or clamp cleanly at offset 0.0 when selecting the current month.
    final targetOffset = ((reversedIndex - 1) * slotWidth).clamp(
      0.0,
      _scrollController.position.maxScrollExtent,
    );
    _scrollController.animateTo(
      targetOffset,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.tingColors;
    final currentYear = DateTime.now().year;

    return LayoutBuilder(
      builder: (context, constraints) {
        final stripWidth = constraints.maxWidth.clamp(240.0, 324.0);
        final slotWidth = stripWidth / 3;

        return Center(
          child: SizedBox(
            width: stripWidth,
            height: 40,
            child: ShaderMask(
              shaderCallback: (rect) {
                return LinearGradient(
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                  colors: [
                    _hasLeftFade ? Colors.transparent : Colors.white,
                    Colors.white,
                    Colors.white,
                    Colors.white,
                  ],
                  stops: const [0.0, 0.14, 0.90, 1.0],
                ).createShader(rect);
              },
              blendMode: BlendMode.dstIn,
              child: ListView.builder(
                key: const PageStorageKey<String>('ting_dashboard_month_slider'),
                controller: _scrollController,
                scrollDirection: Axis.horizontal,
                reverse: true,
                itemExtent: slotWidth,
                physics: const BouncingScrollPhysics(),
                itemCount: _monthsNewestFirst.length,
                itemBuilder: (context, index) {
                  final month = _monthsNewestFirst[index];
                  final isSelected = _isSameMonth(month, widget.selectedMonth);
                  final shortMonth = DateFormat('MMM').format(month);
                  final showYear = isSelected || month.year != currentYear;
                  final label =
                      showYear ? '$shortMonth ${month.year}' : shortMonth;

                  return GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      widget.onMonthSelected(month);
                      _scrollToIndex(index, slotWidth);
                    },
                    child: Center(
                      child: AnimatedDefaultTextStyle(
                        duration: const Duration(milliseconds: 160),
                        style: TextStyle(
                          fontFamily: TingTypography.uiFont,
                          fontSize: isSelected ? 15 : 14,
                          fontWeight:
                              isSelected ? FontWeight.w700 : FontWeight.w500,
                          letterSpacing: isSelected ? -0.2 : 0,
                          color: isSelected ? c.textPrimary : c.textMuted,
                          fontFeatures: TingTypography.tabularNums,
                        ),
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.fade,
                          softWrap: false,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }
}
