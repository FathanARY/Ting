import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/ting_colors.dart';
import '../../app/theme/ting_typography.dart';
import '../../app/widgets/currency_picker_sheet.dart';
import '../../app/widgets/ting_primitives.dart';
import '../../core/models/domain_enums.dart';
import '../../core/parser/statement_parser.dart';
import '../../core/utils/money_formatter.dart';
import '../ingestion/statement_importer.dart';

enum _PreviewFilter { all, newOnly, duplicatesOnly, selfTransfersOnly }

const List<String> _kBankSourceOptions = [
  'Auto',
  'BCA',
  'Mandiri',
  'Bank Jago',
  'SeaBank',
  'Jenius',
  'blu',
  'BRI',
  'BNI',
  'GoPay',
  'OVO',
  'DANA',
  'ShopeePay',
  'Other',
];

/// Interactive preview & import confirmation screen for Option D Bulk Statement
/// Importer (PDF, CSV, XLSX) with password unlock, CSV/XLSX column override,
/// and same-day smart deduplication toggles.
class StatementImportScreen extends ConsumerStatefulWidget {
  const StatementImportScreen({
    super.key,
    required this.file,
  });

  final PickedStatementFile file;

  @override
  ConsumerState<StatementImportScreen> createState() =>
      _StatementImportScreenState();
}

class _StatementImportScreenState extends ConsumerState<StatementImportScreen> {
  final _passwordCtrl = TextEditingController();
  bool _obscurePassword = true;
  bool _loading = true;
  bool _importing = false;

  StatementLoadOutcome? _outcome;
  List<StatementImportCandidate> _candidates = const [];
  String _selectedBank = 'Auto';
  String _selectedCurrency = 'Auto';
  _PreviewFilter _filter = _PreviewFilter.all;

  @override
  void initState() {
    super.initState();
    _loadStatement();
  }

  @override
  void dispose() {
    _passwordCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadStatement({String? password}) async {
    setState(() => _loading = true);
    try {
      final importer = ref.read(statementImporterProvider);
      final outcome = await importer.loadFile(
        widget.file,
        password: password,
        sourceBankOverride: _selectedBank == 'Auto' ? null : _selectedBank,
        currencyOverride:
            _selectedCurrency == 'Auto' ? null : _selectedCurrency,
      );
      if (!mounted) return;
      setState(() {
        _outcome = outcome;
        _candidates = outcome.candidates;
        if (_selectedBank == 'Auto' &&
            outcome.detectedBank.isNotEmpty &&
            outcome.detectedBank != 'Unknown') {
          _selectedBank = _kBankSourceOptions.contains(outcome.detectedBank)
              ? outcome.detectedBank
              : 'Auto';
        }
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _outcome = StatementLoadOutcome(
          file: widget.file,
          candidates: const [],
          detectedBank: 'Unknown',
          errorMessage: 'Unable to parse statement file',
        );
        _candidates = const [];
        _loading = false;
      });
    }
  }

  Future<void> _reapplyMapping(StatementColumnMapping nextMapping) async {
    final current = _outcome;
    if (current == null || !current.isTabular) return;
    setState(() => _loading = true);
    final importer = ref.read(statementImporterProvider);
    final updated = await importer.buildPreviewFromTable(
      file: widget.file,
      table: current.table,
      overrideMapping: nextMapping,
      sourceBankOverride: _selectedBank == 'Auto' ? null : _selectedBank,
      currencyOverride: _selectedCurrency == 'Auto' ? null : _selectedCurrency,
    );
    if (!mounted) return;
    setState(() {
      _outcome = updated;
      _candidates = updated.candidates;
      _loading = false;
    });
  }

  Future<void> _commitImport() async {
    if (_importing) return;
    final selectedCount = _candidates.where((c) => c.selected).length;
    if (selectedCount == 0) return;

    setState(() => _importing = true);
    try {
      final summary = await ref
          .read(statementImporterProvider)
          .commitCandidates(
            _candidates,
            sourceAppOverride: _selectedBank == 'Auto' ? null : _selectedBank,
          );
      if (!mounted) return;
      Navigator.of(context).pop(summary);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not import selected rows')),
        );
        setState(() => _importing = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.tingColors;
    final outcome = _outcome;
    final totalCount = _candidates.length;
    final dupCount = _candidates.where((e) => e.isDuplicate).length;
    final selfTransferCount = _candidates.where((e) => e.isSelfTransfer).length;
    final newCount = _candidates
        .where((e) => !e.isDuplicate && !e.isSelfTransfer)
        .length;
    final selectedCount = _candidates.where((e) => e.selected).length;

    final visible = _candidates.where((item) {
      switch (_filter) {
        case _PreviewFilter.all:
          return true;
        case _PreviewFilter.newOnly:
          return !item.isDuplicate && !item.isSelfTransfer;
        case _PreviewFilter.duplicatesOnly:
          return item.isDuplicate;
        case _PreviewFilter.selfTransfersOnly:
          return item.isSelfTransfer;
      }
    }).toList();

    return Scaffold(
      backgroundColor: c.background,
      body: SafeArea(
        child: Column(
          children: [
            // Top bar
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
              child: Row(
                children: [
                  TingCircleIconButton(
                    icon: LucideIcons.chevronLeft,
                    onTap: () => Navigator.of(context).pop(),
                  ),
                  Expanded(
                    child: Column(
                      children: [
                        Text(
                          'Import Statement',
                          style: TingTypography.sectionTitle(c.textPrimary)
                              .copyWith(fontSize: 17, fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          widget.file.fileName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TingTypography.caption(c.textMuted),
                        ),
                      ],
                    ),
                  ),
                  if (outcome != null && outcome.isTabular && !_loading)
                    TingCircleIconButton(
                      icon: LucideIcons.columns3,
                      tooltip: 'Adjust Columns',
                      onTap: () => _openColumnMappingSheet(outcome),
                    )
                  else
                    const SizedBox(width: 38),
                ],
              ),
            ),

            if (_loading)
              Expanded(
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircularProgressIndicator(color: c.primary, strokeWidth: 2.5),
                      const SizedBox(height: 14),
                      Text(
                        'Reading statement...',
                        style: TingTypography.body(c.textSecondary),
                      ),
                    ],
                  ),
                ),
              )
            else if (outcome != null && outcome.needsPassword)
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
                  children: [
                    TingCard(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 42,
                            height: 42,
                            decoration: BoxDecoration(
                              color: c.surfaceElevated,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            alignment: Alignment.center,
                            child: Icon(
                              LucideIcons.lock,
                              size: 19,
                              color: c.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 14),
                          Text(
                            'Password-Protected PDF',
                            style: TingTypography.sectionTitle(c.textPrimary),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Indonesian bank e-Statements are often locked with your birth date (e.g., DDMMYYYY). Password stays strictly on your device.',
                            style: TingTypography.caption(c.textMuted),
                          ),
                          const SizedBox(height: 16),
                          TextField(
                            controller: _passwordCtrl,
                            obscureText: _obscurePassword,
                            style: TingTypography.body(c.textPrimary),
                            onSubmitted: (val) =>
                                _loadStatement(password: val.trim()),
                            decoration: InputDecoration(
                              hintText: 'Enter PDF password',
                              errorText: outcome.wrongPassword
                                  ? 'Incorrect password. Try again.'
                                  : null,
                              suffixIcon: IconButton(
                                icon: Icon(
                                  _obscurePassword
                                      ? LucideIcons.eye
                                      : LucideIcons.eyeOff,
                                  size: 17,
                                  color: c.textMuted,
                                ),
                                onPressed: () => setState(
                                  () => _obscurePassword = !_obscurePassword,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 16),
                          TingPrimaryButton(
                            label: 'Unlock Statement',
                            onPressed: () {
                              final pwd = _passwordCtrl.text.trim();
                              if (pwd.isEmpty) return;
                              _loadStatement(password: pwd);
                            },
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              )
            else if (outcome != null && outcome.errorMessage != null)
              Expanded(
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: TingCard(
                      padding: const EdgeInsets.all(22),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            LucideIcons.circleAlert,
                            size: 28,
                            color: c.semanticDanger,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            outcome.errorMessage!,
                            textAlign: TextAlign.center,
                            style: TingTypography.sectionTitle(c.textPrimary),
                          ),
                          const SizedBox(height: 16),
                          TingPrimaryButton(
                            label: 'Go Back',
                            onPressed: () => Navigator.of(context).pop(),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              )
            else ...[
              // Bank override & summary controls
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        InkWell(
                          borderRadius: BorderRadius.circular(999),
                          onTap: _openBankPicker,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: c.surface,
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(color: c.borderSubtle),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  LucideIcons.landmark,
                                  size: 13,
                                  color: c.textSecondary,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  _selectedBank == 'Auto'
                                      ? 'Bank: ${outcome?.detectedBank ?? 'Auto'}'
                                      : _selectedBank,
                                  style: TingTypography.caption(
                                    c.textPrimary,
                                    weight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Icon(
                                  LucideIcons.chevronDown,
                                  size: 13,
                                  color: c.textMuted,
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        InkWell(
                          borderRadius: BorderRadius.circular(999),
                          onTap: _openCurrencyPicker,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 11,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: c.surface,
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(color: c.borderSubtle),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  _selectedCurrency == 'Auto'
                                      ? (outcome?.detectedCurrency ?? 'IDR')
                                      : _selectedCurrency,
                                  style: TingTypography.caption(
                                    c.textPrimary,
                                    weight: FontWeight.w600,
                                  ).copyWith(
                                    fontFeatures: TingTypography.tabularNums,
                                  ),
                                ),
                                const SizedBox(width: 3),
                                Icon(
                                  LucideIcons.chevronDown,
                                  size: 13,
                                  color: c.textMuted,
                                ),
                              ],
                            ),
                          ),
                        ),
                        const Spacer(),
                        if (totalCount > 0)
                          TextButton(
                            onPressed: () {
                              final selectNew = selectedCount == 0;
                              setState(() {
                                _candidates = _candidates
                                    .map(
                                      (item) => item.copyWith(
                                        selected: selectNew
                                            ? (!item.isDuplicate &&
                                                !item.isSelfTransfer)
                                            : false,
                                      ),
                                    )
                                    .toList();
                              });
                            },
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(horizontal: 8),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            child: Text(
                              selectedCount == 0 ? 'Select New' : 'Clear',
                              style: TingTypography.caption(
                                c.textSecondary,
                                weight: FontWeight.w600,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          _FilterPill(
                            label: 'All ($totalCount)',
                            active: _filter == _PreviewFilter.all,
                            onTap: () =>
                                setState(() => _filter = _PreviewFilter.all),
                          ),
                          const SizedBox(width: 8),
                          _FilterPill(
                            label: 'New ($newCount)',
                            active: _filter == _PreviewFilter.newOnly,
                            onTap: () => setState(
                              () => _filter = _PreviewFilter.newOnly,
                            ),
                          ),
                          if (dupCount > 0) ...[
                            const SizedBox(width: 8),
                            _FilterPill(
                              label: 'Already Recorded ($dupCount)',
                              active: _filter == _PreviewFilter.duplicatesOnly,
                              onTap: () => setState(
                                () => _filter = _PreviewFilter.duplicatesOnly,
                              ),
                            ),
                          ],
                          if (selfTransferCount > 0) ...[
                            const SizedBox(width: 8),
                            _FilterPill(
                              label: 'Self-transfer ($selfTransferCount)',
                              active:
                                  _filter == _PreviewFilter.selfTransfersOnly,
                              onTap: () => setState(
                                () =>
                                    _filter = _PreviewFilter.selfTransfersOnly,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (outcome != null && outcome.usedOcrFallback) ...[
                      const SizedBox(height: 8),
                      Text(
                        'Scanned PDF read with on-device OCR. Verify amounts before importing.',
                        style: TingTypography.caption(c.textMuted),
                      ),
                    ],
                  ],
                ),
              ),

              Expanded(
                child: visible.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(28),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                LucideIcons.fileSearch,
                                size: 28,
                                color: c.textMuted,
                              ),
                              const SizedBox(height: 12),
                              Text(
                                totalCount == 0
                                    ? 'No transactions detected'
                                    : 'No rows in this filter',
                                style: TingTypography.sectionTitle(c.textPrimary),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                totalCount == 0 && (outcome?.isTabular ?? false)
                                    ? 'Tap the columns icon at the top right to map Date, Merchant, and Amount manually.'
                                    : 'Switch filter pills above to inspect other rows.',
                                textAlign: TextAlign.center,
                                style: TingTypography.caption(c.textMuted),
                              ),
                            ],
                          ),
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
                        itemCount: visible.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (context, idx) {
                          final item = visible[idx];
                          return _CandidateTile(
                            item: item,
                            bankOverride: _selectedBank == 'Auto'
                                ? null
                                : _selectedBank,
                            onToggle: () {
                              setState(() {
                                _candidates = _candidates
                                    .map(
                                      (e) => e.id == item.id
                                          ? e.copyWith(selected: !e.selected)
                                          : e,
                                    )
                                    .toList();
                              });
                            },
                          );
                        },
                      ),
              ),

              // Bottom pinned CTA
              Container(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
                decoration: BoxDecoration(
                  color: c.background,
                  border: Border(top: BorderSide(color: c.borderSubtle)),
                ),
                child: TingPrimaryButton(
                  label: _importing
                      ? 'Importing...'
                      : selectedCount == 1
                          ? 'Import 1 Transaction'
                          : 'Import $selectedCount Transactions',
                  enabled: !_importing && selectedCount > 0,
                  onPressed: _commitImport,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _openCurrencyPicker() async {
    final picked = await showCurrencyPickerSheet(
      context: context,
      selectedCode: _selectedCurrency,
      title: 'Statement Currency',
      allowAuto: true,
    );
    if (picked == null || picked == _selectedCurrency || !mounted) return;
    setState(() => _selectedCurrency = picked);
    final current = _outcome;
    if (current != null && current.isTabular) {
      await _reapplyMapping(current.mapping!);
    } else {
      final pwd = _passwordCtrl.text.trim();
      await _loadStatement(password: pwd.isEmpty ? null : pwd);
    }
  }

  Future<void> _openBankPicker() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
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
                  'Source Bank',
                  style: TingTypography.screenTitle(c.textPrimary)
                      .copyWith(fontSize: 18),
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: _kBankSourceOptions.map((bank) {
                    final active = _selectedBank == bank;
                    return InkWell(
                      borderRadius: BorderRadius.circular(999),
                      onTap: () {
                        setState(() => _selectedBank = bank);
                        Navigator.of(ctx).pop();
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: active ? c.primary : c.surfaceElevated,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: active ? c.primary : c.borderSubtle,
                          ),
                        ),
                        child: Text(
                          bank,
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
  }

  Future<void> _openColumnMappingSheet(StatementLoadOutcome outcome) async {
    final baseMapping = outcome.mapping;
    if (baseMapping == null) return;
    final headers = outcome.headers;
    if (headers.isEmpty) return;

    var draft = baseMapping;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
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
                    'Adjust Columns',
                    style: TingTypography.screenTitle(c.textPrimary)
                        .copyWith(fontSize: 18),
                  ),
                  const SizedBox(height: 14),
                  _ColumnDropdownRow(
                    label: 'Date',
                    headers: headers,
                    value: draft.dateCol,
                    onChanged: (v) => setModalState(
                      () => draft = draft.copyWith(
                        dateCol: v,
                        clearDateCol: v == null,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  _ColumnDropdownRow(
                    label: 'Merchant',
                    headers: headers,
                    value: draft.merchantCol,
                    onChanged: (v) => setModalState(
                      () => draft = draft.copyWith(
                        merchantCol: v,
                        clearMerchantCol: v == null,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  _ColumnDropdownRow(
                    label: 'Amount',
                    headers: headers,
                    value: draft.amountCol,
                    onChanged: (v) => setModalState(
                      () => draft = draft.copyWith(
                        amountCol: v,
                        clearAmountCol: v == null,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  _ColumnDropdownRow(
                    label: 'Debit (Out)',
                    headers: headers,
                    value: draft.debitCol,
                    onChanged: (v) => setModalState(
                      () => draft = draft.copyWith(
                        debitCol: v,
                        clearDebitCol: v == null,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  _ColumnDropdownRow(
                    label: 'Credit (In)',
                    headers: headers,
                    value: draft.creditCol,
                    onChanged: (v) => setModalState(
                      () => draft = draft.copyWith(
                        creditCol: v,
                        clearCreditCol: v == null,
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  TingPrimaryButton(
                    label: 'Apply Mapping',
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      _reapplyMapping(draft);
                    },
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _FilterPill extends StatelessWidget {
  const _FilterPill({
    required this.label,
    required this.active,
    required this.onTap,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.tingColors;
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: active ? c.primary : c.surface,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: active ? c.primary : c.borderSubtle),
        ),
        child: Text(
          label,
          style: TingTypography.caption(
            active ? c.onPrimary : c.textSecondary,
            weight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

class _CandidateTile extends StatelessWidget {
  const _CandidateTile({
    required this.item,
    required this.bankOverride,
    required this.onToggle,
  });

  final StatementImportCandidate item;
  final String? bankOverride;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final c = context.tingColors;
    final isExpense = item.type == TransactionType.expense;
    final dateStr = DateFormat('d MMM yyyy').format(item.timestamp);
    final source = bankOverride ?? item.sourceApp;

    return TingCard(
      onTap: onToggle,
      radius: 16,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      backgroundColor: item.selected ? c.surface : c.background,
      borderColor: item.selected ? c.borderSubtle : c.borderSubtle.withValues(alpha: 0.6),
      child: Row(
        children: [
          Icon(
            item.selected ? LucideIcons.circleCheck : LucideIcons.circle,
            size: 19,
            color: item.selected ? c.primary : c.textMuted,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.merchant,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TingTypography.body(
                    item.selected ? c.textPrimary : c.textSecondary,
                    weight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 3),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      '$source · $dateStr',
                      style: TingTypography.caption(c.textMuted),
                    ),
                    if (item.isDuplicate)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: c.semanticWarningSurface,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          'Already recorded',
                          style: TingTypography.caption(
                            c.semanticWarning,
                            weight: FontWeight.w600,
                          ).copyWith(fontSize: 10.5),
                        ),
                      ),
                    if (item.isSelfTransfer)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: c.surfaceElevated,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: c.borderSubtle),
                        ),
                        child: Text(
                          'Self-transfer',
                          style: TingTypography.caption(
                            c.textSecondary,
                            weight: FontWeight.w600,
                          ).copyWith(fontSize: 10.5),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Text(
            MoneyFormatter.formatSigned(
              item.amount,
              item.currency,
              isExpense: isExpense,
            ),
            style: TingTypography.rowAmount(
              isExpense
                  ? (item.selected ? c.textPrimary : c.textMuted)
                  : c.semanticSafe,
            ),
          ),
        ],
      ),
    );
  }
}

class _ColumnDropdownRow extends StatelessWidget {
  const _ColumnDropdownRow({
    required this.label,
    required this.headers,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final List<String> headers;
  final int? value;
  final ValueChanged<int?> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.tingColors;
    return Row(
      children: [
        SizedBox(
          width: 96,
          child: Text(
            label,
            style: TingTypography.body(c.textSecondary, weight: FontWeight.w600),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: c.surfaceElevated,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: c.borderSubtle),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<int?>(
                value: (value != null && value! < headers.length) ? value : null,
                isExpanded: true,
                dropdownColor: c.surface,
                style: TingTypography.body(c.textPrimary),
                items: [
                  const DropdownMenuItem<int?>(
                    value: null,
                    child: Text('None'),
                  ),
                  for (var i = 0; i < headers.length; i++)
                    DropdownMenuItem<int?>(
                      value: i,
                      child: Text(
                        headers[i].isEmpty ? 'Column ${i + 1}' : headers[i],
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: onChanged,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
