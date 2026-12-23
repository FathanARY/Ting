import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/ting_colors.dart';
import '../../app/theme/ting_typography.dart';
import '../../app/widgets/capture_method_icon.dart';
import '../../app/widgets/ting_primitives.dart';
import '../../core/database/database_provider.dart';
import '../../core/database/ting_database.dart';
import '../../core/models/currency.dart';
import '../../core/models/domain_enums.dart';
import '../../core/utils/money_formatter.dart';
import 'transaction_detail_screen.dart';
import 'widgets/category_override_sheet.dart';

enum _InboxFilter {
  all('All'),
  expense('Expense'),
  income('Income'),
  autoCaptured('Auto-Captured');

  const _InboxFilter(this.label);
  final String label;
}

/// Transactions & Auto-Capture Inbox (F2) matching `ting-transactions-v2.png`.
class TransactionsScreen extends ConsumerStatefulWidget {
  const TransactionsScreen({
    super.key,
    required this.onOpenRawLogs,
  });

  final VoidCallback onOpenRawLogs;

  @override
  ConsumerState<TransactionsScreen> createState() => _TransactionsScreenState();
}

enum _DateRangePreset {
  all('All Time'),
  thisMonth('This Month'),
  last30Days('Last 30 Days'),
  custom('Custom Range');

  const _DateRangePreset(this.label);
  final String label;
}

class _TransactionsScreenState extends ConsumerState<TransactionsScreen> {
  final _searchCtrl = TextEditingController();
  _InboxFilter _quickFilter = _InboxFilter.all;
  String? _filterCategoryId;
  String? _filterSourceApp;
  String? _filterCurrency;
  CaptureMethod? _filterCaptureMethod;
  _DateRangePreset _dateRangePreset = _DateRangePreset.all;
  DateTimeRange? _customDateRange;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  bool get _hasAdvancedFilter =>
      _filterCategoryId != null ||
      _filterSourceApp != null ||
      _filterCurrency != null ||
      _filterCaptureMethod != null ||
      _dateRangePreset != _DateRangePreset.all;

  DateTimeRange? _resolveActiveDateRange() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    switch (_dateRangePreset) {
      case _DateRangePreset.all:
        return null;
      case _DateRangePreset.thisMonth:
        return DateTimeRange(
          start: DateTime(now.year, now.month, 1),
          end: today,
        );
      case _DateRangePreset.last30Days:
        return DateTimeRange(
          start: today.subtract(const Duration(days: 29)),
          end: today,
        );
      case _DateRangePreset.custom:
        return _customDateRange;
    }
  }

  String _dateRangeBadgeLabel() {
    if (_dateRangePreset == _DateRangePreset.custom &&
        _customDateRange != null) {
      final fmt = DateFormat('d MMM');
      return '${fmt.format(_customDateRange!.start)} – ${fmt.format(_customDateRange!.end)}';
    }
    return _dateRangePreset.label;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.tingColors;
    final allTxs =
        ref.watch(allTransactionsStreamProvider).valueOrNull ?? const [];
    final categoriesMap = ref.watch(categoriesByIdProvider);
    final baseCurrency = ref.watch(baseCurrencyProvider);
    final fxRates = ref.watch(fxRateTableProvider);
    final failedCount = ref.watch(failedRawLogCountProvider).valueOrNull ?? 0;
    final query = _searchCtrl.text.trim().toLowerCase();

    final filtered = allTxs.where((tx) {
      if (query.isNotEmpty) {
        final catName = categoriesMap[tx.categoryId]?.name.toLowerCase() ?? '';
        final hit = tx.merchant.toLowerCase().contains(query) ||
            tx.sourceApp.toLowerCase().contains(query) ||
            tx.currency.toLowerCase().contains(query) ||
            (tx.note?.toLowerCase().contains(query) ?? false) ||
            catName.contains(query);
        if (!hit) return false;
      }

      switch (_quickFilter) {
        case _InboxFilter.all:
          break;
        case _InboxFilter.expense:
          if (tx.type != 'expense') return false;
          break;
        case _InboxFilter.income:
          if (tx.type != 'income') return false;
          break;
        case _InboxFilter.autoCaptured:
          if (!CaptureMethod.fromDb(tx.captureMethod).isAutomated) return false;
          break;
      }

      if (_filterCategoryId != null && tx.categoryId != _filterCategoryId) {
        return false;
      }
      if (_filterSourceApp != null && tx.sourceApp != _filterSourceApp) {
        return false;
      }
      if (_filterCurrency != null &&
          CurrencyRegistry.normalizeCode(tx.currency) != _filterCurrency) {
        return false;
      }
      if (_filterCaptureMethod != null &&
          CaptureMethod.fromDb(tx.captureMethod) != _filterCaptureMethod) {
        return false;
      }
      final activeRange = _resolveActiveDateRange();
      if (activeRange != null) {
        final local = DateTime.fromMillisecondsSinceEpoch(
          tx.timestamp,
          isUtc: true,
        ).toLocal();
        final day = DateTime(local.year, local.month, local.day);
        if (day.isBefore(activeRange.start) || day.isAfter(activeRange.end)) {
          return false;
        }
      }
      return true;
    }).toList();

    final groups = _groupByLocalDate(
      filtered,
      baseCurrency: baseCurrency,
      fxRates: fxRates,
    );

    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 112),
        children: [
          // Header
          Row(
            children: [
              Text(
                'Transactions',
                style: TingTypography.screenTitle(c.textPrimary),
              ),
              const Spacer(),
              Stack(
                clipBehavior: Clip.none,
                children: [
                  TingCircleIconButton(
                    icon: LucideIcons.slidersHorizontal,
                    tooltip: 'Filters',
                    onTap: () => _showAdvancedFilterSheet(context, allTxs),
                  ),
                  if (_hasAdvancedFilter)
                    Positioned(
                      top: 0,
                      right: 0,
                      child: Container(
                        width: 9,
                        height: 9,
                        decoration: BoxDecoration(
                          color: c.primary,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Search bar
          TextField(
            controller: _searchCtrl,
            onChanged: (_) => setState(() {}),
            style: TingTypography.body(c.textPrimary),
            decoration: InputDecoration(
              hintText: 'Search merchant or source...',
              prefixIcon: Icon(
                LucideIcons.search,
                size: 18,
                color: c.textMuted,
              ),
              suffixIcon: query.isNotEmpty
                  ? IconButton(
                      icon: Icon(LucideIcons.x, size: 16, color: c.textMuted),
                      onPressed: () {
                        _searchCtrl.clear();
                        setState(() {});
                      },
                    )
                  : null,
            ),
          ),
          const SizedBox(height: 12),

          // 4 unclipped filter pills matching `ting-transactions-v2.png`.
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: _InboxFilter.values.map((f) {
                final active = f == _quickFilter;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(999),
                    onTap: () => setState(() => _quickFilter = f),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 140),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: active ? c.primary : c.surface,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: active ? c.primary : c.borderSubtle,
                        ),
                      ),
                      child: Text(
                        f.label,
                        style: TingTypography.caption(
                          active ? c.onPrimary : c.textSecondary,
                          weight: active ? FontWeight.w600 : FontWeight.w500,
                        ).copyWith(fontSize: 13),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),

          // Active advanced filter chip strip (if applied)
          if (_hasAdvancedFilter) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                if (_dateRangePreset != _DateRangePreset.all)
                  _RemovableFilterTag(
                    label: _dateRangeBadgeLabel(),
                    onRemove: () => setState(() {
                      _dateRangePreset = _DateRangePreset.all;
                      _customDateRange = null;
                    }),
                  ),
                if (_filterCategoryId != null)
                  _RemovableFilterTag(
                    label: categoriesMap[_filterCategoryId]?.name ?? 'Category',
                    onRemove: () => setState(() => _filterCategoryId = null),
                  ),
                if (_filterCaptureMethod != null)
                  _RemovableFilterTag(
                    label: _filterCaptureMethod!.label,
                    onRemove: () => setState(() => _filterCaptureMethod = null),
                  ),
                if (_filterSourceApp != null)
                  _RemovableFilterTag(
                    label: _filterSourceApp!,
                    onRemove: () => setState(() => _filterSourceApp = null),
                  ),
                if (_filterCurrency != null)
                  _RemovableFilterTag(
                    label: _filterCurrency!,
                    onRemove: () => setState(() => _filterCurrency = null),
                  ),
              ],
            ),
          ],

          // Unrecognized notifications banner (when failed raw_logs exist).
          if (failedCount > 0) ...[
            const SizedBox(height: 14),
            TingCard(
              onTap: widget.onOpenRawLogs,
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
                      failedCount == 1
                          ? '1 unrecognized notification'
                          : '$failedCount unrecognized notifications',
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
                  Icon(
                    LucideIcons.chevronRight,
                    size: 15,
                    color: c.semanticDanger,
                  ),
                ],
              ),
            ),
          ],

          const SizedBox(height: 18),

          if (groups.isEmpty)
            TingCard(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 32),
              child: Column(
                children: [
                  Icon(
                    LucideIcons.receiptText,
                    size: 28,
                    color: c.textMuted,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    allTxs.isEmpty
                        ? 'No transactions yet'
                        : 'No matching transactions',
                    style: TingTypography.sectionTitle(c.textPrimary),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    allTxs.isEmpty
                        ? 'Tap + to add an expense, or load sample data in Settings.'
                        : 'Try clearing your search or filter selection.',
                    textAlign: TextAlign.center,
                    style: TingTypography.caption(c.textMuted),
                  ),
                ],
              ),
            )
          else
            for (var g = 0; g < groups.length; g++) ...[
              if (g > 0) const SizedBox(height: 18),
              _DateGroupSection(
                group: groups[g],
                categoriesMap: categoriesMap,
                baseCurrency: baseCurrency,
                fxRates: fxRates,
              ),
            ],
        ],
      ),
    );
  }

  List<_DayGroup> _groupByLocalDate(
    List<Transaction> txs, {
    required String baseCurrency,
    required FxRateTable fxRates,
  }) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final yesterday = today.subtract(const Duration(days: 1));
    final map = <DateTime, List<Transaction>>{};

    for (final tx in txs) {
      final local = DateTime.fromMillisecondsSinceEpoch(
        tx.timestamp,
        isUtc: true,
      ).toLocal();
      final dayKey = DateTime(local.year, local.month, local.day);
      map.putIfAbsent(dayKey, () => []).add(tx);
    }

    final sortedKeys = map.keys.toList()..sort((a, b) => b.compareTo(a));
    return sortedKeys.map((day) {
      final items = map[day]!;
      var net = 0;
      for (final tx in items) {
        final effective = fxRates.effectiveAmountIn(
          amountMinor: tx.amount,
          currency: tx.currency,
          targetCurrency: baseCurrency,
          settledAmount: tx.settledAmount,
          settledCurrency: tx.settledCurrency,
        );
        net += tx.type == 'income' ? effective : -effective;
      }
      final String title;
      if (day == today) {
        title = 'Today';
      } else if (day == yesterday) {
        title = 'Yesterday';
      } else if (day.year == now.year) {
        title = DateFormat('d MMM').format(day);
      } else {
        title = DateFormat('d MMM yyyy').format(day);
      }
      return _DayGroup(title: title, netTotal: net, items: items);
    }).toList();
  }

  Future<void> _showAdvancedFilterSheet(
    BuildContext context,
    List<Transaction> allTxs,
  ) async {
    final categories =
        ref.read(categoriesStreamProvider).valueOrNull ?? const [];
    final availableSources = {
      ...allTxs.map((t) => t.sourceApp),
    }.toList()
      ..sort();
    final availableCurrencies = {
      ...allTxs.map((t) => CurrencyRegistry.normalizeCode(t.currency)),
    }.toList()
      ..sort();

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final c = ctx.tingColors;
            return SafeArea(
              top: false,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(ctx).size.height * 0.82,
                ),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const TingSheetHandle(),
                      Row(
                        children: [
                          Text(
                            'Filter Transactions',
                            style: TingTypography.screenTitle(c.textPrimary)
                                .copyWith(fontSize: 18),
                          ),
                          const Spacer(),
                          TextButton(
                            onPressed: () {
                              setState(() {
                                _filterCategoryId = null;
                                _filterSourceApp = null;
                                _filterCurrency = null;
                                _filterCaptureMethod = null;
                                _dateRangePreset = _DateRangePreset.all;
                                _customDateRange = null;
                              });
                              setModalState(() {});
                            },
                            child: Text(
                              'Reset',
                              style: TingTypography.caption(c.textSecondary),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Date Range',
                        style: TingTypography.caption(c.textMuted),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: _DateRangePreset.values.map((preset) {
                          final active = _dateRangePreset == preset;
                          final label = preset == _DateRangePreset.custom &&
                                  active &&
                                  _customDateRange != null
                              ? _dateRangeBadgeLabel()
                              : preset.label;
                          return InkWell(
                            borderRadius: BorderRadius.circular(999),
                            onTap: () async {
                              if (preset == _DateRangePreset.custom) {
                                final now = DateTime.now();
                                final picked = await showDateRangePicker(
                                  context: ctx,
                                  firstDate: DateTime(2020, 1, 1),
                                  lastDate: DateTime(
                                    now.year,
                                    now.month,
                                    now.day,
                                  ),
                                  initialDateRange: _customDateRange ??
                                      DateTimeRange(
                                        start: DateTime(now.year, now.month, 1),
                                        end: DateTime(
                                          now.year,
                                          now.month,
                                          now.day,
                                        ),
                                      ),
                                );
                                if (picked == null) return;
                                setState(() {
                                  _dateRangePreset = _DateRangePreset.custom;
                                  _customDateRange = DateTimeRange(
                                    start: DateTime(
                                      picked.start.year,
                                      picked.start.month,
                                      picked.start.day,
                                    ),
                                    end: DateTime(
                                      picked.end.year,
                                      picked.end.month,
                                      picked.end.day,
                                    ),
                                  );
                                });
                                setModalState(() {});
                              } else {
                                setState(() {
                                  _dateRangePreset = preset;
                                  if (preset != _DateRangePreset.custom) {
                                    _customDateRange = null;
                                  }
                                });
                                setModalState(() {});
                              }
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 7,
                              ),
                              decoration: BoxDecoration(
                                color: active ? c.primary : c.surfaceElevated,
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: active ? c.primary : c.borderSubtle,
                                ),
                              ),
                              child: Text(
                                label,
                                style: TingTypography.caption(
                                  active ? c.onPrimary : c.textPrimary,
                                  weight: FontWeight.w600,
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'Capture Method',
                        style: TingTypography.caption(c.textMuted),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: CaptureMethod.values.map((method) {
                          final active = _filterCaptureMethod == method;
                          return InkWell(
                            borderRadius: BorderRadius.circular(999),
                            onTap: () {
                              setState(() {
                                _filterCaptureMethod = active ? null : method;
                              });
                              setModalState(() {});
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 7,
                              ),
                              decoration: BoxDecoration(
                                color: active ? c.primary : c.surfaceElevated,
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: active ? c.primary : c.borderSubtle,
                                ),
                              ),
                              child: Text(
                                method.label,
                                style: TingTypography.caption(
                                  active ? c.onPrimary : c.textPrimary,
                                  weight: FontWeight.w600,
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'Category',
                        style: TingTypography.caption(c.textMuted),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: categories.map((cat) {
                          final active = _filterCategoryId == cat.id;
                          return InkWell(
                            borderRadius: BorderRadius.circular(999),
                            onTap: () {
                              setState(() {
                                _filterCategoryId = active ? null : cat.id;
                              });
                              setModalState(() {});
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 7,
                              ),
                              decoration: BoxDecoration(
                                color: active ? c.primary : c.surfaceElevated,
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: active ? c.primary : c.borderSubtle,
                                ),
                              ),
                              child: Text(
                                cat.name,
                                style: TingTypography.caption(
                                  active ? c.onPrimary : c.textPrimary,
                                  weight: FontWeight.w600,
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                      if (availableSources.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        Text(
                          'Source',
                          style: TingTypography.caption(c.textMuted),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: availableSources.map((src) {
                            final active = _filterSourceApp == src;
                            return InkWell(
                              borderRadius: BorderRadius.circular(999),
                              onTap: () {
                                setState(() {
                                  _filterSourceApp = active ? null : src;
                                });
                                setModalState(() {});
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 7,
                                ),
                                decoration: BoxDecoration(
                                  color: active ? c.primary : c.surfaceElevated,
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(
                                    color: active ? c.primary : c.borderSubtle,
                                  ),
                                ),
                                child: Text(
                                  src,
                                  style: TingTypography.caption(
                                    active ? c.onPrimary : c.textPrimary,
                                    weight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                      ],
                      if (availableCurrencies.length > 1) ...[
                        const SizedBox(height: 16),
                        Text(
                          'Currency',
                          style: TingTypography.caption(c.textMuted),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: availableCurrencies.map((code) {
                            final active = _filterCurrency == code;
                            return InkWell(
                              borderRadius: BorderRadius.circular(999),
                              onTap: () {
                                setState(() {
                                  _filterCurrency = active ? null : code;
                                });
                                setModalState(() {});
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 7,
                                ),
                                decoration: BoxDecoration(
                                  color: active ? c.primary : c.surfaceElevated,
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(
                                    color: active ? c.primary : c.borderSubtle,
                                  ),
                                ),
                                child: Text(
                                  code,
                                  style: TingTypography.caption(
                                    active ? c.onPrimary : c.textPrimary,
                                    weight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                      ],
                      const SizedBox(height: 20),
                      TingPrimaryButton(
                        label: 'Done',
                        onPressed: () => Navigator.of(ctx).pop(),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _DayGroup {
  const _DayGroup({
    required this.title,
    required this.netTotal,
    required this.items,
  });

  final String title;
  final int netTotal;
  final List<Transaction> items;
}

class _DateGroupSection extends StatelessWidget {
  const _DateGroupSection({
    required this.group,
    required this.categoriesMap,
    required this.baseCurrency,
    required this.fxRates,
  });

  final _DayGroup group;
  final Map<String, Category> categoriesMap;
  final String baseCurrency;
  final FxRateTable fxRates;

  @override
  Widget build(BuildContext context) {
    final c = context.tingColors;
    final totalPositive = group.netTotal > 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: Row(
            children: [
              Text(
                group.title,
                style: TingTypography.caption(
                  c.textSecondary,
                  weight: FontWeight.w600,
                ).copyWith(fontSize: 13),
              ),
              const Spacer(),
              Text(
                MoneyFormatter.formatNet(group.netTotal, baseCurrency),
                style: TingTypography.caption(
                  totalPositive ? c.semanticSafe : c.textMuted,
                  weight: FontWeight.w600,
                ).copyWith(fontSize: 13),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        TingCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (var i = 0; i < group.items.length; i++) ...[
                if (i > 0)
                  Divider(
                    height: 1,
                    indent: 68,
                    color: c.borderSubtle,
                  ),
                _TransactionRow(
                  transaction: group.items[i],
                  category: categoriesMap[group.items[i].categoryId],
                  baseCurrency: baseCurrency,
                  fxRates: fxRates,
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// Clean 2-line transaction row matching `ting-transactions-v2.png` & docs/DESIGN.md.
/// Tapping the 40x40 category squircle triggers 1-tap category override;
/// tapping the row opens Transaction Detail & Edit.
class _TransactionRow extends StatelessWidget {
  const _TransactionRow({
    required this.transaction,
    required this.category,
    required this.baseCurrency,
    required this.fxRates,
  });

  final Transaction transaction;
  final Category? category;
  final String baseCurrency;
  final FxRateTable fxRates;

  @override
  Widget build(BuildContext context) {
    final c = context.tingColors;
    final isExpense =
        TransactionType.fromDb(transaction.type) == TransactionType.expense;
    final txCurr = CurrencyRegistry.normalizeCode(transaction.currency);
    final showConverted = txCurr != baseCurrency;
    final convertedMinor = showConverted
        ? fxRates.effectiveAmountIn(
            amountMinor: transaction.amount,
            currency: txCurr,
            targetCurrency: baseCurrency,
            settledAmount: transaction.settledAmount,
            settledCurrency: transaction.settledCurrency,
          )
        : transaction.amount;
    final isExactConverted = fxRates.isExactIn(
      currency: txCurr,
      targetCurrency: baseCurrency,
      settledAmount: transaction.settledAmount,
      settledCurrency: transaction.settledCurrency,
    );
    final captureMethod = CaptureMethod.fromDb(transaction.captureMethod);
    final microIcon = captureMethodMicroIcon(captureMethod);
    final localTime = DateFormat('HH:mm').format(
      DateTime.fromMillisecondsSinceEpoch(
        transaction.timestamp,
        isUtc: true,
      ).toLocal(),
    );

    return InkWell(
      onTap: () {
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => TransactionDetailScreen(transaction: transaction),
          ),
        );
      },
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 64),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              // Left: direct 1-tap category override target
              CategorySquircle(
                iconKey: category?.icon ?? 'tag',
                colorHex: category?.colorHex ?? '#94A3B8',
                semanticLabel: 'Change category for ${transaction.merchant}',
                onTap: () => showCategoryOverrideSheet(
                  context: context,
                  transaction: transaction,
                ),
              ),
              const SizedBox(width: 12),
              // Center: 2 lines max (Merchant + Source · Time [micro-icon])
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      transaction.merchant,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TingTypography.body(
                        c.textPrimary,
                        weight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            '${transaction.sourceApp} · $localTime',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TingTypography.caption(c.textMuted),
                          ),
                        ),
                        if (microIcon != null) ...[
                          const SizedBox(width: 5),
                          Icon(microIcon, size: 12, color: c.textMuted),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              // Right: tabular original amount + muted converted line when foreign
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    MoneyFormatter.formatSigned(
                      transaction.amount,
                      txCurr,
                      isExpense: isExpense,
                    ),
                    style: TingTypography.rowAmount(
                      isExpense ? c.textPrimary : c.semanticSafe,
                    ),
                  ),
                  if (showConverted) ...[
                    const SizedBox(height: 2),
                    Text(
                      '${isExactConverted ? '' : '≈ '}${MoneyFormatter.formatSigned(convertedMinor, baseCurrency, isExpense: isExpense)}',
                      style: TingTypography.caption(c.textMuted).copyWith(
                        fontSize: 11.5,
                        fontFeatures: TingTypography.tabularNums,
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RemovableFilterTag extends StatelessWidget {
  const _RemovableFilterTag({
    required this.label,
    required this.onRemove,
  });

  final String label;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final c = context.tingColors;
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 5, 6, 5),
      decoration: BoxDecoration(
        color: c.surfaceElevated,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: c.borderSubtle),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: TingTypography.caption(c.textPrimary)),
          const SizedBox(width: 4),
          GestureDetector(
            onTap: onRemove,
            child: Icon(LucideIcons.x, size: 13, color: c.textMuted),
          ),
        ],
      ),
    );
  }
}
