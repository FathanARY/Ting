import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/ting_colors.dart';
import '../../../app/theme/ting_typography.dart';

/// Arrow-free horizontal swipeable 3-month slider per docs/PRD.md (F1) & docs/DESIGN.md.
///
/// - Displays 3 visible months at a time (defaults to the 3 most recent months).
/// - Selected month is bright (`textPrimary`, bold); inactive months are muted (`textMuted`).
/// - Supports horizontal swipe/slide & direct tap selection to browse older months.
/// - Strictly clamps at the current month on the right (no future months).
/// - Subtle left horizontal edge fade affords swiping when older months exist, with zero arrows.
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
  late final List<DateTime> _months;
  bool _hasLeftFade = true;
  bool _didInitialScroll = false;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _months = List<DateTime>.generate(
      widget.historyMonths,
      (i) => DateTime(now.year, now.month - (widget.historyMonths - 1 - i), 1),
    );
    _scrollController = ScrollController()..addListener(_updateFade);
  }

  void _updateFade() {
    if (!_scrollController.hasClients) return;
    final showLeft = _scrollController.offset > 8;
    if (showLeft != _hasLeftFade) {
      setState(() => _hasLeftFade = showLeft);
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

  void _scrollToSelected(double slotWidth, {bool animate = true}) {
    if (!_scrollController.hasClients) return;
    final idx = _months.indexWhere((m) => _isSameMonth(m, widget.selectedMonth));
    if (idx < 0) return;

    // Keep 3 slots visible; clamp right edge at current month (maxScrollExtent).
    final targetOffset = ((idx - 1) * slotWidth).clamp(
      0.0,
      _scrollController.position.maxScrollExtent,
    );
    if (animate) {
      _scrollController.animateTo(
        targetOffset,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    } else {
      _scrollController.jumpTo(targetOffset);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.tingColors;
    final currentYear = DateTime.now().year;

    return LayoutBuilder(
      builder: (context, constraints) {
        // Center 3 visible months cleanly inside the header strip (~300px max width).
        final stripWidth = constraints.maxWidth.clamp(240.0, 324.0);
        final slotWidth = stripWidth / 3;

        if (!_didInitialScroll) {
          _didInitialScroll = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!_scrollController.hasClients) return;
            // Default to the 3 most recent months (right-clamped at current month).
            _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
            _updateFade();
          });
        }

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
                controller: _scrollController,
                scrollDirection: Axis.horizontal,
                physics: const BouncingScrollPhysics(),
                itemCount: _months.length,
                itemBuilder: (context, index) {
                  final month = _months[index];
                  final isSelected = _isSameMonth(month, widget.selectedMonth);
                  final shortMonth = DateFormat('MMM').format(month);
                  final showYear = isSelected || month.year != currentYear;
                  final label =
                      showYear ? '$shortMonth ${month.year}' : shortMonth;

                  return SizedBox(
                    width: slotWidth,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(999),
                      onTap: () {
                        widget.onMonthSelected(month);
                        _scrollToSelected(slotWidth);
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
