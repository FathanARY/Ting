import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/ting_colors.dart';
import '../../app/theme/ting_typography.dart';
import '../../app/widgets/capture_method_icon.dart';
import '../../app/widgets/currency_picker_sheet.dart';
import '../../app/widgets/ting_primitives.dart';
import '../../core/database/database_provider.dart';
import '../../core/database/ting_database.dart';
import '../../core/models/currency.dart';
import '../../core/models/domain_enums.dart';
import '../../core/utils/money_formatter.dart';

/// Transaction Detail & Edit screen strictly matching `ting-tx-detail-clean.png`.
/// Zero technical jargon (no SHA-256 hash labels or status chips).
class TransactionDetailScreen extends ConsumerStatefulWidget {
  const TransactionDetailScreen({
    super.key,
    required this.transaction,
  });

  final Transaction transaction;

  @override
  ConsumerState<TransactionDetailScreen> createState() =>
      _TransactionDetailScreenState();
}

class _TransactionDetailScreenState
    extends ConsumerState<TransactionDetailScreen> {
  late int _amount;
  late String _currency;
  int? _settledAmount;
  String? _settledCurrency;
  late TransactionType _type;
  late TextEditingController _merchantCtrl;
  late TextEditingController _noteCtrl;
  late String? _categoryId;
  late String _sourceApp;
  late DateTime _timestamp;
  RawLog? _originalLog;
  bool _originalLogExpanded = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _amount = widget.transaction.amount;
    _currency = CurrencyRegistry.normalizeCode(widget.transaction.currency);
    _settledAmount = widget.transaction.settledAmount;
    _settledCurrency = widget.transaction.settledCurrency != null
        ? CurrencyRegistry.normalizeCode(widget.transaction.settledCurrency)
        : null;
    _type = TransactionType.fromDb(widget.transaction.type);
    _merchantCtrl = TextEditingController(text: widget.transaction.merchant);
    _noteCtrl = TextEditingController(text: widget.transaction.note ?? '');
    _categoryId = widget.transaction.categoryId;
    _sourceApp = widget.transaction.sourceApp;
    _timestamp = DateTime.fromMillisecondsSinceEpoch(
      widget.transaction.timestamp,
      isUtc: true,
    ).toLocal();
    _loadOriginalLog();
  }

  Future<void> _loadOriginalLog() async {
    final log = await ref
        .read(databaseProvider)
        .findRawLogForTransaction(widget.transaction.id);
    if (mounted && log != null) {
      setState(() => _originalLog = log);
    }
  }

  @override
  void dispose() {
    _merchantCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.tingColors;
    final categories =
        ref.watch(categoriesStreamProvider).valueOrNull ?? const [];
    final subscriptions =
        ref.watch(subscriptionsStreamProvider).valueOrNull ?? const [];
    final baseCurrency = ref.watch(baseCurrencyProvider);
    final fxRates = ref.watch(fxRateTableProvider);
    final isForeign = _currency != baseCurrency;
    final effectiveInBase = fxRates.effectiveAmountIn(
      amountMinor: _amount,
      currency: _currency,
      targetCurrency: baseCurrency,
      settledAmount: _settledAmount,
      settledCurrency: _settledCurrency,
    );
    final hasExactSettledInBase = _settledAmount != null &&
        _settledAmount! > 0 &&
        _settledCurrency == baseCurrency;
    final linkedSub = widget.transaction.subscriptionId == null
        ? null
        : subscriptions.cast<Subscription?>().firstWhere(
              (s) => s?.id == widget.transaction.subscriptionId,
              orElse: () => null,
            );
    final cat = categories.cast<Category?>().firstWhere(
          (item) => item?.id == _categoryId,
          orElse: () => null,
        );
    final captureMethod = CaptureMethod.fromDb(widget.transaction.captureMethod);
    final microIcon = captureMethodMicroIcon(captureMethod);
    final isExpense = _type == TransactionType.expense;

    return Scaffold(
      backgroundColor: c.background,
      body: SafeArea(
        child: Column(
          children: [
            // Top Header
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
              child: Row(
                children: [
                  TingCircleIconButton(
                    icon: LucideIcons.chevronLeft,
                    onTap: () => Navigator.of(context).pop(),
                  ),
                  Expanded(
                    child: Text(
                      'Transaction',
                      textAlign: TextAlign.center,
                      style: TingTypography.sectionTitle(c.textPrimary)
                          .copyWith(fontSize: 16),
                    ),
                  ),
                  TingCircleIconButton(
                    icon: LucideIcons.trash2,
                    iconColor: c.semanticDanger,
                    onTap: _confirmDelete,
                  ),
                ],
              ),
            ),

            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
                children: [
                  // Centered Hero
                  Center(
                    child: Column(
                      children: [
                        CategorySquircle(
                          iconKey: cat?.icon ?? 'tag',
                          colorHex: cat?.colorHex ?? '#94A3B8',
                          size: 56,
                          iconSize: 26,
                          radius: 16,
                          onTap: () => _pickCategory(categories),
                        ),
                        const SizedBox(height: 14),
                        GestureDetector(
                          onTap: _editMerchantDialog,
                          child: Text(
                            _merchantCtrl.text.trim().isEmpty
                                ? 'Untitled'
                                : _merchantCtrl.text.trim(),
                            textAlign: TextAlign.center,
                            style: TingTypography.screenTitle(c.textPrimary),
                          ),
                        ),
                        const SizedBox(height: 6),
                        GestureDetector(
                          onTap: _editAmountDialog,
                          child: MoneyHeroAmount(
                            amount: _amount,
                            currency: _currency,
                            signPrefix: isExpense ? '-' : '+',
                            onTapPrefix: _pickCurrency,
                            prefixColor:
                                isExpense ? c.textMuted : c.semanticSafe,
                            amountColor:
                                isExpense ? c.textPrimary : c.semanticSafe,
                            fontSize: 34,
                            prefixFontSize: 20,
                          ),
                        ),
                        if (isForeign) ...[
                          const SizedBox(height: 4),
                          Text(
                            hasExactSettledInBase
                                ? 'Billed ${MoneyFormatter.formatSigned(effectiveInBase, baseCurrency, isExpense: isExpense)}'
                                : '≈ ${MoneyFormatter.formatSigned(effectiveInBase, baseCurrency, isExpense: isExpense)}',
                            style: TingTypography.caption(c.textMuted).copyWith(
                              fontFeatures: TingTypography.tabularNums,
                            ),
                          ),
                        ],
                        const SizedBox(height: 8),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (microIcon != null) ...[
                              Icon(microIcon, size: 13, color: c.textMuted),
                              const SizedBox(width: 5),
                            ],
                            Text(
                              captureMethodDisplaySubtitle(
                                _sourceApp,
                                captureMethod,
                              ),
                              style: TingTypography.caption(c.textMuted),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),

                  // Grouped Editable Fields Card
                  TingCard(
                    padding: EdgeInsets.zero,
                    child: Column(
                      children: [
                        _DetailRow(
                          label: 'Type',
                          onTap: () => setState(() {
                            _type = isExpense
                                ? TransactionType.income
                                : TransactionType.expense;
                          }),
                          trailing: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: c.surfaceElevated,
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(color: c.borderSubtle),
                            ),
                            child: Text(
                              isExpense ? 'Expense' : 'Income',
                              style: TingTypography.caption(
                                isExpense ? c.textPrimary : c.semanticSafe,
                                weight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                        Divider(height: 1, color: c.borderSubtle),
                        _DetailRow(
                          label: 'Currency',
                          onTap: _pickCurrency,
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              CurrencyCodeBadge(code: _currency, compact: true),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  CurrencyRegistry.of(_currency).name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TingTypography.body(c.textPrimary),
                                ),
                              ),
                              const SizedBox(width: 4),
                              Icon(
                                LucideIcons.chevronRight,
                                size: 15,
                                color: c.textMuted,
                              ),
                            ],
                          ),
                        ),
                        if (isForeign) ...[
                          Divider(height: 1, color: c.borderSubtle),
                          _DetailRow(
                            label: 'Billed ($baseCurrency)',
                            onTap: () => _editSettledAmountDialog(
                              baseCurrency,
                              effectiveInBase,
                              hasExactSettledInBase,
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Flexible(
                                  child: Text(
                                    hasExactSettledInBase
                                        ? MoneyFormatter.format(
                                            _settledAmount!,
                                            baseCurrency,
                                          )
                                        : '≈ ${MoneyFormatter.format(effectiveInBase, baseCurrency)} (Auto)',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TingTypography.body(
                                      hasExactSettledInBase
                                          ? c.textPrimary
                                          : c.textMuted,
                                    ).copyWith(
                                      fontFeatures: TingTypography.tabularNums,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Icon(
                                  LucideIcons.chevronRight,
                                  size: 15,
                                  color: c.textMuted,
                                ),
                              ],
                            ),
                          ),
                        ],
                        Divider(height: 1, color: c.borderSubtle),
                        _DetailRow(
                          label: 'Category',
                          onTap: () => _pickCategory(categories),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              CategorySquircle(
                                iconKey: cat?.icon ?? 'tag',
                                colorHex: cat?.colorHex ?? '#94A3B8',
                                size: 24,
                                iconSize: 13,
                                radius: 7,
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  cat?.name ?? 'Uncategorized',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TingTypography.body(c.textPrimary),
                                ),
                              ),
                              const SizedBox(width: 4),
                              Icon(
                                LucideIcons.chevronRight,
                                size: 15,
                                color: c.textMuted,
                              ),
                            ],
                          ),
                        ),
                        Divider(height: 1, color: c.borderSubtle),
                        _DetailRow(
                          label: 'Source',
                          onTap: _pickSource,
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(
                                child: Text(
                                  _sourceApp,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TingTypography.body(c.textPrimary),
                                ),
                              ),
                              const SizedBox(width: 4),
                              Icon(
                                LucideIcons.chevronRight,
                                size: 15,
                                color: c.textMuted,
                              ),
                            ],
                          ),
                        ),
                        Divider(height: 1, color: c.borderSubtle),
                        _DetailRow(
                          label: 'Date & Time',
                          onTap: _pickDateTime,
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(
                                child: Text(
                                  DateFormat('d MMM yyyy · HH:mm')
                                      .format(_timestamp),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TingTypography.body(c.textPrimary)
                                      .copyWith(
                                    fontFeatures: TingTypography.tabularNums,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 4),
                              Icon(
                                LucideIcons.chevronRight,
                                size: 15,
                                color: c.textMuted,
                              ),
                            ],
                          ),
                        ),
                        Divider(height: 1, color: c.borderSubtle),
                        _DetailRow(
                          label: 'Note',
                          onTap: _editNoteDialog,
                          trailing: Text(
                            _noteCtrl.text.trim().isEmpty
                                ? 'Add a note'
                                : _noteCtrl.text.trim(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.right,
                            style: TingTypography.body(
                              _noteCtrl.text.trim().isEmpty
                                  ? c.textMuted
                                  : c.textPrimary,
                            ),
                          ),
                        ),
                        if (linkedSub != null) ...[
                          Divider(height: 1, color: c.borderSubtle),
                          _DetailRow(
                            label: 'Linked Bill',
                            onTap: () {},
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  LucideIcons.repeat,
                                  size: 14,
                                  color: c.semanticSafe,
                                ),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    linkedSub.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TingTypography.body(c.textPrimary),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),

                  // Original Message card (only when captured from an automated RawLog)
                  if (_originalLog != null) ...[
                    const SizedBox(height: 16),
                    _OriginalMessageCard(
                      rawText: _originalLog!.rawText,
                      expanded: _originalLogExpanded,
                      onToggleExpanded: () => setState(
                        () => _originalLogExpanded = !_originalLogExpanded,
                      ),
                    ),
                  ],
                ],
              ),
            ),

            // Save Changes CTA
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 18),
              child: TingPrimaryButton(
                label: _saving ? 'Saving...' : 'Save Changes',
                enabled: !_saving && _amount > 0,
                onPressed: _saveChanges,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _editMerchantDialog() async {
    final updated = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => _SingleFieldSheet(
        title: 'Merchant',
        initialText: _merchantCtrl.text,
        hintText: 'Merchant name',
      ),
    );
    if (updated != null && updated.trim().isNotEmpty && mounted) {
      setState(() => _merchantCtrl.text = updated.trim());
    }
  }

  Future<void> _pickCurrency() async {
    final picked = await showCurrencyPickerSheet(
      context: context,
      selectedCode: _currency,
      title: 'Transaction Currency',
    );
    if (picked != null && picked != _currency && mounted) {
      final oldSpec = CurrencyRegistry.of(_currency);
      final newSpec = CurrencyRegistry.of(picked);
      // Preserve human-entered major number when toggling between 0-decimal and 2-decimal currencies
      final adjustedAmount = oldSpec.decimalDigits == newSpec.decimalDigits
          ? _amount
          : (oldSpec.hasDecimals
              ? (_amount / oldSpec.minorFactor).round()
              : _amount * newSpec.minorFactor);
      setState(() {
        _currency = picked;
        if (adjustedAmount > 0) _amount = adjustedAmount;
        if (_settledCurrency == picked) {
          _settledAmount = null;
          _settledCurrency = null;
        }
      });
    }
  }

  Future<void> _editSettledAmountDialog(
    String baseCurrency,
    int currentEffectiveInBase,
    bool hasOverride,
  ) async {
    final spec = CurrencyRegistry.of(baseCurrency);
    final initialText = hasOverride
        ? MoneyFormatter.formatInputInitial(_settledAmount!, baseCurrency)
        : MoneyFormatter.formatInputInitial(
            currentEffectiveInBase,
            baseCurrency,
          );
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => TingTextControllerHost(
        initialTexts: [initialText],
        builder: (ctx, controllers) {
          final ctrl = controllers.first;
          final c = ctx.tingColors;
          return Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              0,
              20,
              MediaQuery.of(ctx).viewInsets.bottom + 24,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const TingSheetHandle(),
                Text(
                  'Actual Billed Amount ($baseCurrency)',
                  style: TingTypography.screenTitle(c.textPrimary)
                      .copyWith(fontSize: 18),
                ),
                const SizedBox(height: 6),
                Text(
                  'Optional exact amount charged by your bank or card instead of estimated FX.',
                  style: TingTypography.caption(c.textMuted),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: ctrl,
                  autofocus: true,
                  keyboardType:
                      TextInputType.numberWithOptions(decimal: spec.hasDecimals),
                  style: TingTypography.sectionTitle(c.textPrimary).copyWith(
                    fontFeatures: TingTypography.tabularNums,
                  ),
                  decoration: InputDecoration(
                    prefixText: spec.prefixWithSpacing,
                    prefixStyle: TingTypography.sectionTitle(c.textMuted),
                    hintText: spec.hasDecimals ? '20.00' : '328450',
                  ),
                ),
                const SizedBox(height: 16),
                TingPrimaryButton(
                  label: 'Save Exact Billed Amount',
                  onPressed: () {
                    final parsed = MoneyFormatter.parseInputToMinor(
                      ctrl.text,
                      baseCurrency,
                    );
                    if (parsed != null && parsed > 0) {
                      setState(() {
                        _settledAmount = parsed;
                        _settledCurrency = baseCurrency;
                      });
                    }
                    Navigator.of(ctx).pop();
                  },
                ),
                if (hasOverride) ...[
                  const SizedBox(height: 8),
                  Center(
                    child: TextButton(
                      onPressed: () {
                        setState(() {
                          _settledAmount = null;
                          _settledCurrency = null;
                        });
                        Navigator.of(ctx).pop();
                      },
                      child: Text(
                        'Revert to Auto FX Rate',
                        style: TingTypography.caption(
                          c.textSecondary,
                          weight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _editAmountDialog() async {
    final spec = CurrencyRegistry.of(_currency);
    final updated = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => _SingleFieldSheet(
        title: 'Amount (${spec.code})',
        initialText: MoneyFormatter.formatInputInitial(_amount, _currency),
        hintText: spec.hasDecimals ? '19.99' : '50000',
        keyboardType:
            TextInputType.numberWithOptions(decimal: spec.hasDecimals),
        prefixText: spec.prefixWithSpacing,
      ),
    );
    if (updated != null && mounted) {
      final parsed = MoneyFormatter.parseInputToMinor(updated, _currency);
      if (parsed != null && parsed > 0) {
        setState(() => _amount = parsed);
      }
    }
  }

  Future<void> _editNoteDialog() async {
    final updated = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => _SingleFieldSheet(
        title: 'Note',
        initialText: _noteCtrl.text,
        hintText: 'Optional note',
      ),
    );
    if (updated != null && mounted) {
      setState(() => _noteCtrl.text = updated.trim());
    }
  }

  Future<void> _pickCategory(List<Category> categories) async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) {
        final c = ctx.tingColors;
        return SafeArea(
          top: false,
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            children: [
              const TingSheetHandle(),
              Text(
                'Category',
                style: TingTypography.screenTitle(c.textPrimary)
                    .copyWith(fontSize: 18),
              ),
              const SizedBox(height: 12),
              for (final cat in categories)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: CategorySquircle(
                    iconKey: cat.icon,
                    colorHex: cat.colorHex,
                    size: 36,
                    iconSize: 18,
                  ),
                  title: Text(
                    cat.name,
                    style: TingTypography.body(c.textPrimary),
                  ),
                  trailing: cat.id == _categoryId
                      ? Icon(LucideIcons.check, size: 18, color: c.primary)
                      : null,
                  onTap: () => Navigator.of(ctx).pop(cat.id),
                ),
            ],
          ),
        );
      },
    );
    if (picked != null && mounted) {
      setState(() => _categoryId = picked);
    }
  }

  Future<void> _pickSource() async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) {
        final c = ctx.tingColors;
        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const TingSheetHandle(),
                Text(
                  'Source',
                  style: TingTypography.screenTitle(c.textPrimary)
                      .copyWith(fontSize: 18),
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: kIndonesianSources.map((src) {
                    final active = src == _sourceApp;
                    return InkWell(
                      borderRadius: BorderRadius.circular(999),
                      onTap: () => Navigator.of(ctx).pop(src),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 9,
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
            ),
          ),
        );
      },
    );
    if (picked != null && mounted) {
      setState(() => _sourceApp = picked);
    }
  }

  Future<void> _pickDateTime() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _timestamp,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_timestamp),
    );
    if (!mounted) return;
    setState(() {
      _timestamp = DateTime(
        date.year,
        date.month,
        date.day,
        time?.hour ?? _timestamp.hour,
        time?.minute ?? _timestamp.minute,
      );
    });
  }

  Future<void> _saveChanges() async {
    setState(() => _saving = true);
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    final note = _noteCtrl.text.trim();
    await ref.read(databaseProvider).updateTransactionFields(
          widget.transaction.id,
          TransactionsCompanion(
            amount: Value(_amount),
            currency: Value(_currency),
            settledAmount: Value(_settledAmount),
            settledCurrency: Value(_settledCurrency),
            type: Value(_type.dbValue),
            merchant: Value(
              _merchantCtrl.text.trim().isEmpty
                  ? widget.transaction.merchant
                  : _merchantCtrl.text.trim(),
            ),
            note: Value(note.isEmpty ? null : note),
            categoryId: Value(_categoryId),
            sourceApp: Value(_sourceApp),
            timestamp: Value(_timestamp.toUtc().millisecondsSinceEpoch),
            updatedAt: Value(nowMs),
          ),
        );
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _confirmDelete() async {
    final c = context.tingColors;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: c.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: c.borderSubtle),
        ),
        title: Text(
          'Delete transaction?',
          style: TingTypography.sectionTitle(c.textPrimary),
        ),
        content: Text(
          'This removes ${widget.transaction.merchant} from your ledger.',
          style: TingTypography.body(c.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text('Cancel', style: TingTypography.body(c.textSecondary)),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(
              'Delete',
              style: TingTypography.body(
                c.semanticDanger,
                weight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await ref
          .read(databaseProvider)
          .deleteTransactionById(widget.transaction.id);
      if (mounted) Navigator.of(context).pop();
    }
  }
}

class _OriginalMessageCard extends StatelessWidget {
  const _OriginalMessageCard({
    required this.rawText,
    required this.expanded,
    required this.onToggleExpanded,
  });

  final String rawText;
  final bool expanded;
  final VoidCallback onToggleExpanded;

  static const int _collapsedMaxLines = 6;
  static const int _collapsibleCharThreshold = 260;

  bool get _isCollapsible {
    final lineCount = '\n'.allMatches(rawText).length + 1;
    return lineCount > _collapsedMaxLines ||
        rawText.length > _collapsibleCharThreshold;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.tingColors;
    final collapsible = _isCollapsible;
    final showCollapsed = collapsible && !expanded;

    return TingCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Original Message',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TingTypography.caption(c.textSecondary)
                      .copyWith(fontSize: 13),
                ),
              ),
              if (collapsible) ...[
                const SizedBox(width: 8),
                InkWell(
                  borderRadius: BorderRadius.circular(999),
                  onTap: onToggleExpanded,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          expanded ? 'Show less' : 'Show more',
                          style: TingTypography.caption(
                            c.textPrimary,
                            weight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(width: 3),
                        Icon(
                          expanded
                              ? LucideIcons.chevronUp
                              : LucideIcons.chevronDown,
                          size: 13,
                          color: c.textSecondary,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: c.background,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: c.borderSubtle),
            ),
            child: showCollapsed
                ? Text(
                    rawText,
                    maxLines: _collapsedMaxLines,
                    overflow: TextOverflow.ellipsis,
                    style: TingTypography.monoLog(c.textSecondary),
                  )
                : SelectableText(
                    rawText,
                    style: TingTypography.monoLog(c.textSecondary),
                  ),
          ),
        ],
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({
    required this.label,
    required this.trailing,
    required this.onTap,
  });

  final String label;
  final Widget trailing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.tingColors;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Text(label, style: TingTypography.body(c.textSecondary)),
            const SizedBox(width: 12),
            Expanded(
              child: Align(
                alignment: Alignment.centerRight,
                child: trailing,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SingleFieldSheet extends StatefulWidget {
  const _SingleFieldSheet({
    required this.title,
    required this.initialText,
    required this.hintText,
    this.keyboardType = TextInputType.text,
    this.prefixText,
  });

  final String title;
  final String initialText;
  final String hintText;
  final TextInputType keyboardType;
  final String? prefixText;

  @override
  State<_SingleFieldSheet> createState() => _SingleFieldSheetState();
}

class _SingleFieldSheetState extends State<_SingleFieldSheet> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialText);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.tingColors;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const TingSheetHandle(),
          Text(
            widget.title,
            style: TingTypography.screenTitle(c.textPrimary)
                .copyWith(fontSize: 18),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _controller,
            autofocus: true,
            keyboardType: widget.keyboardType,
            style: TingTypography.body(c.textPrimary),
            decoration: InputDecoration(
              hintText: widget.hintText,
              prefixText: widget.prefixText,
              prefixStyle: TingTypography.body(c.textMuted),
            ),
          ),
          const SizedBox(height: 16),
          TingPrimaryButton(
            label: 'Done',
            onPressed: () => Navigator.of(context).pop(_controller.text),
          ),
        ],
      ),
    );
  }
}
