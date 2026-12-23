import 'package:drift/drift.dart' show Value;
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../../app/theme/ting_colors.dart';
import '../../../app/theme/ting_typography.dart';
import '../../../app/widgets/capture_method_icon.dart';
import '../../../app/widgets/currency_picker_sheet.dart';
import '../../../app/widgets/ting_primitives.dart';
import '../../../core/database/database_provider.dart';
import '../../../core/database/default_seeds.dart';
import '../../../core/database/ting_database.dart';
import '../../../core/models/currency.dart';
import '../../../core/models/domain_enums.dart';
import '../../../core/models/raw_input.dart';
import '../../../core/parser/auto_categorizer.dart';
import '../../../core/utils/money_formatter.dart';
import '../../ingestion/share_ocr_ingestor.dart';
import '../transaction_detail_screen.dart';

/// Manual Quick Entry Bottom Sheet matching `ting-quick-entry-clean.png`.
/// Features an inline Currency selector, adaptive `000` / `.` keypad, and live auto-category matching.
Future<bool?> showQuickEntrySheet({
  required BuildContext context,
  int initialAmount = 0,
  String? initialCurrency,
  TransactionType initialType = TransactionType.expense,
  String initialMerchant = '',
  String initialSource = 'Cash',
  String initialNote = '',
  DateTime? initialTimestamp,
  String? fromRawLogId,
}) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _QuickEntrySheet(
      initialAmount: initialAmount,
      initialCurrency: initialCurrency,
      initialType: initialType,
      initialMerchant: initialMerchant,
      initialSource: initialSource,
      initialNote: initialNote,
      initialTimestamp: initialTimestamp,
      fromRawLogId: fromRawLogId,
    ),
  );
}

class _QuickEntrySheet extends ConsumerStatefulWidget {
  const _QuickEntrySheet({
    required this.initialAmount,
    this.initialCurrency,
    required this.initialType,
    required this.initialMerchant,
    required this.initialSource,
    required this.initialNote,
    this.initialTimestamp,
    this.fromRawLogId,
  });

  final int initialAmount;
  final String? initialCurrency;
  final TransactionType initialType;
  final String initialMerchant;
  final String initialSource;
  final String initialNote;
  final DateTime? initialTimestamp;
  final String? fromRawLogId;

  @override
  ConsumerState<_QuickEntrySheet> createState() => _QuickEntrySheetState();
}

class _QuickEntrySheetState extends ConsumerState<_QuickEntrySheet> {
  static const _categorizer = AutoCategorizer();

  late String _currency;
  late String _amountInput;
  late TransactionType _type;
  late TextEditingController _merchantCtrl;
  late TextEditingController _noteCtrl;
  late String _sourceApp;
  late DateTime _timestamp;
  String? _categoryId;
  bool _isAutoMatched = false;
  bool _manualCategoryChosen = false;
  bool _showNoteField = false;
  bool _saving = false;
  bool _scanning = false;
  String? _rawLogId;

  @override
  void initState() {
    super.initState();
    _currency = widget.initialCurrency != null
        ? CurrencyRegistry.normalizeCode(widget.initialCurrency)
        : ref.read(baseCurrencyProvider);
    _amountInput = widget.initialAmount > 0
        ? MoneyFormatter.formatInputInitial(widget.initialAmount, _currency)
        : '';
    _type = widget.initialType;
    _merchantCtrl = TextEditingController(text: widget.initialMerchant);
    _noteCtrl = TextEditingController(text: widget.initialNote);
    _sourceApp = widget.initialSource;
    _timestamp = widget.initialTimestamp ?? DateTime.now();
    _showNoteField = widget.initialNote.isNotEmpty;
    _rawLogId = widget.fromRawLogId;
    _categoryId = _type == TransactionType.income
        ? DefaultCategoryIds.income
        : DefaultCategoryIds.foodDrink;
  }

  @override
  void dispose() {
    _merchantCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  CurrencySpec get _currencySpec => CurrencyRegistry.of(_currency);

  int get _amountMinor =>
      MoneyFormatter.parseInputToMinor(_amountInput, _currency) ?? 0;

  String get _liveDisplayNumber {
    final spec = _currencySpec;
    if (!spec.hasDecimals) {
      return MoneyFormatter.formatNumber(_amountMinor, _currency);
    }
    if (_amountInput.isEmpty) {
      return MoneyFormatter.formatNumber(0, _currency);
    }
    final dotIdx = _amountInput.indexOf('.');
    if (dotIdx == -1) {
      final wholeInt = int.tryParse(_amountInput) ?? 0;
      return MoneyFormatter.formatNumber(wholeInt, 'IDR')
          .replaceAll('.', spec.thousandsSeparator);
    }
    final wholeRaw = _amountInput.substring(0, dotIdx);
    final fracRaw = _amountInput.substring(dotIdx + 1);
    final wholeInt = int.tryParse(wholeRaw) ?? 0;
    final wholeFormatted = MoneyFormatter.formatNumber(wholeInt, 'IDR')
        .replaceAll('.', spec.thousandsSeparator);
    return '$wholeFormatted${spec.decimalSeparator}$fracRaw';
  }

  void _appendKey(String key) {
    final spec = _currencySpec;
    setState(() {
      if (!spec.hasDecimals) {
        if (_amountInput.length >= 11) return;
        if (_amountInput.isEmpty && (key == '0' || key == '000')) {
          return;
        }
        final candidate = '$_amountInput$key';
        if (candidate.length <= 11) {
          _amountInput = candidate;
        }
        return;
      }

      // Decimal currency input (max 2 fractional digits).
      if (key == '.') {
        if (_amountInput.contains('.')) return;
        _amountInput = _amountInput.isEmpty ? '0.' : '$_amountInput.';
        return;
      }

      final dotIdx = _amountInput.indexOf('.');
      if (dotIdx != -1) {
        final fracLen = _amountInput.length - dotIdx - 1;
        if (fracLen >= spec.decimalDigits) return;
        _amountInput = '$_amountInput$key';
        return;
      }

      if (_amountInput.length >= 9) return;
      if (_amountInput == '0') {
        _amountInput = key;
      } else {
        _amountInput = '$_amountInput$key';
      }
    });
  }

  void _backspace() {
    if (_amountInput.isEmpty) return;
    setState(() {
      _amountInput = _amountInput.substring(0, _amountInput.length - 1);
    });
  }

  Future<void> _pickCurrency() async {
    FocusScope.of(context).unfocus();
    final picked = await showCurrencyPickerSheet(
      context: context,
      selectedCode: _currency,
      title: 'Transaction Currency',
    );
    if (picked != null && picked != _currency && mounted) {
      final nextSpec = CurrencyRegistry.of(picked);
      setState(() {
        _currency = picked;
        if (!nextSpec.hasDecimals && _amountInput.contains('.')) {
          _amountInput = _amountInput.split('.').first;
          if (_amountInput == '0') _amountInput = '';
        }
      });
    }
  }

  void _onMerchantChanged(
    String value,
    List<CategoryRule> rules,
    List<Category> categories,
  ) {
    if (_manualCategoryChosen) return;
    final specs = rules
        .map(
          (r) => CategoryRuleSpec(
            id: r.id,
            categoryId: r.categoryId,
            pattern: r.pattern,
            isRegex: r.isRegex,
            priority: r.priority,
          ),
        )
        .toList();
    final categoryTypesById = {
      for (final c in categories) c.id: c.type,
    };
    final match = _categorizer.match(
      merchant: value,
      rules: specs,
      transactionType: _type,
      categoryTypesById: categoryTypesById,
    );
    setState(() {
      if (match != null) {
        _categoryId = match.categoryId;
        _isAutoMatched = true;
      } else {
        _isAutoMatched = false;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.tingColors;
    final categories =
        ref.watch(categoriesStreamProvider).valueOrNull ?? const [];
    final rules =
        ref.watch(categoryRulesStreamProvider).valueOrNull ?? const [];
    final selectedCat = categories.cast<Category?>().firstWhere(
          (cat) => cat?.id == _categoryId,
          orElse: () => categories.isNotEmpty ? categories.first : null,
        );

    final keyboardOpen = MediaQuery.of(context).viewInsets.bottom > 40;
    final now = DateTime.now();
    final isToday = _timestamp.year == now.year &&
        _timestamp.month == now.month &&
        _timestamp.day == now.day;
    final dateLabel = isToday
        ? 'Today, ${DateFormat('HH:mm').format(_timestamp)}'
        : DateFormat('d MMM, HH:mm').format(_timestamp);

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          0,
          20,
          MediaQuery.of(context).viewInsets.bottom + 18,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const TingSheetHandle(),
            // Title bar
            Row(
              children: [
                Text(
                  'New Transaction',
                  style: TingTypography.screenTitle(c.textPrimary)
                      .copyWith(fontSize: 20),
                ),
                const Spacer(),
                TingCircleIconButton(
                  icon: LucideIcons.x,
                  size: 34,
                  iconSize: 16,
                  onTap: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            const SizedBox(height: 14),

            // Scan Receipt top pill (Phase 3 on-device ML Kit OCR).
            TingCard(
              radius: 14,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              backgroundColor: c.surfaceElevated,
              onTap: _scanning ? null : () => _startReceiptScan(rules, categories),
              child: Row(
                children: [
                  Icon(
                    LucideIcons.receiptText,
                    size: 18,
                    color: c.textPrimary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _scanning ? 'Scanning receipt...' : 'Scan Receipt',
                      style: TingTypography.body(
                        c.textPrimary,
                        weight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Icon(
                    LucideIcons.chevronRight,
                    size: 16,
                    color: c.textMuted,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // Expense | Income segmented toggle.
            TingSegmentedControl<TransactionType>(
              expand: true,
              items: const [
                (value: TransactionType.expense, label: 'Expense'),
                (value: TransactionType.income, label: 'Income'),
              ],
              selected: _type,
              onChanged: (t) {
                setState(() {
                  _type = t;
                  if (!_manualCategoryChosen) {
                    _categoryId = t == TransactionType.income
                        ? DefaultCategoryIds.income
                        : DefaultCategoryIds.foodDrink;
                    _isAutoMatched = false;
                  }
                });
                if (!_manualCategoryChosen && _merchantCtrl.text.isNotEmpty) {
                  _onMerchantChanged(_merchantCtrl.text, rules, categories);
                }
              },
            ),
            const SizedBox(height: 18),

            // Centered large monetary display + inline currency switcher chip.
            GestureDetector(
              onTap: () => FocusScope.of(context).unfocus(),
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: MoneyHeroAmount(
                      amount: _amountMinor,
                      currency: _currency,
                      displayNumberOverride: _liveDisplayNumber,
                      onTapPrefix: _pickCurrency,
                      amountColor:
                          _type == TransactionType.income && _amountMinor > 0
                              ? c.semanticSafe
                              : c.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  InkWell(
                    borderRadius: BorderRadius.circular(999),
                    onTap: _pickCurrency,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: c.surfaceElevated,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: c.borderSubtle),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            _currency,
                            style: TingTypography.caption(
                              c.textSecondary,
                              weight: FontWeight.w600,
                            ).copyWith(fontFeatures: TingTypography.tabularNums),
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
                ],
              ),
            ),
            const SizedBox(height: 16),

            // Merchant input with live Auto-matched indicator.
            TextField(
              controller: _merchantCtrl,
              textCapitalization: TextCapitalization.words,
              style: TingTypography.body(c.textPrimary),
              onChanged: (v) => _onMerchantChanged(v, rules, categories),
              decoration: InputDecoration(
                hintText: 'Merchant or description',
                prefixIcon: Icon(
                  LucideIcons.store,
                  size: 18,
                  color: c.textMuted,
                ),
                suffixIcon: _isAutoMatched
                    ? Padding(
                        padding: const EdgeInsets.only(right: 12),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              'Auto-matched',
                              style: TingTypography.caption(
                                c.semanticSafe,
                                weight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      )
                    : null,
              ),
            ),
            const SizedBox(height: 10),

            // Category & Source pickers side-by-side.
            Row(
              children: [
                Expanded(
                  child: TingCard(
                    radius: 14,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 10,
                    ),
                    backgroundColor: c.surfaceElevated,
                    onTap: () => _pickCategory(context, categories),
                    child: Row(
                      children: [
                        if (selectedCat != null)
                          CategorySquircle(
                            iconKey: selectedCat.icon,
                            colorHex: selectedCat.colorHex,
                            size: 28,
                            iconSize: 14,
                            radius: 8,
                          ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            selectedCat?.name ?? 'Category',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TingTypography.body(c.textPrimary)
                                .copyWith(fontSize: 13),
                          ),
                        ),
                        Icon(
                          LucideIcons.chevronDown,
                          size: 15,
                          color: c.textMuted,
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TingCard(
                    radius: 14,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 13,
                    ),
                    backgroundColor: c.surfaceElevated,
                    onTap: () => _pickSource(context),
                    child: Row(
                      children: [
                        Icon(
                          LucideIcons.wallet,
                          size: 16,
                          color: c.textSecondary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _sourceApp,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TingTypography.body(c.textPrimary)
                                .copyWith(fontSize: 13),
                          ),
                        ),
                        Icon(
                          LucideIcons.chevronDown,
                          size: 15,
                          color: c.textMuted,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),

            // Date/Time + Note toggle row.
            TingCard(
              radius: 14,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
              backgroundColor: c.surfaceElevated,
              onTap: () => _pickDateTime(context),
              child: Row(
                children: [
                  Icon(LucideIcons.clock, size: 16, color: c.textMuted),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      dateLabel,
                      style: TingTypography.body(c.textPrimary)
                          .copyWith(fontSize: 13),
                    ),
                  ),
                  GestureDetector(
                    onTap: () => setState(() => _showNoteField = !_showNoteField),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Icon(
                        LucideIcons.filePenLine,
                        size: 17,
                        color:
                            _showNoteField ? c.textPrimary : c.textMuted,
                      ),
                    ),
                  ),
                ],
              ),
            ),

            if (_showNoteField) ...[
              const SizedBox(height: 10),
              TextField(
                controller: _noteCtrl,
                style: TingTypography.body(c.textPrimary),
                decoration: const InputDecoration(
                  hintText: 'Optional note (e.g. Iced Aren Latte — Office)',
                ),
              ),
            ],

            // Adaptive Keypad (000 for zero-decimal, . for 2-decimal; hides when OS keyboard is open).
            if (!keyboardOpen) ...[
              const SizedBox(height: 14),
              _MoneyKeypad(
                decimalMode: _currencySpec.hasDecimals,
                onKey: _appendKey,
                onBackspace: _backspace,
              ),
            ],

            const SizedBox(height: 14),
            TingPrimaryButton(
              label: _saving ? 'Saving...' : 'Save Transaction',
              enabled: !_saving && _amountMinor > 0,
              onPressed: _save,
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _pickCategory(
    BuildContext context,
    List<Category> categories,
  ) async {
    FocusScope.of(context).unfocus();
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
                'Select Category',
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
      setState(() {
        _categoryId = picked;
        _manualCategoryChosen = true;
        _isAutoMatched = false;
      });
    }
  }

  Future<void> _pickSource(BuildContext context) async {
    FocusScope.of(context).unfocus();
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
                  'Source Account',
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

  Future<void> _pickDateTime(BuildContext context) async {
    FocusScope.of(context).unfocus();
    final date = await showDatePicker(
      context: context,
      initialDate: _timestamp,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
    );
    if (date == null || !context.mounted) return;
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

  Future<void> _save() async {
    if (_amountMinor <= 0) return;
    setState(() => _saving = true);

    final db = ref.read(databaseProvider);
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    final txId = const Uuid().v4();
    final merchant = _merchantCtrl.text.trim().isEmpty
        ? (_type == TransactionType.income ? 'Income' : 'Expense')
        : _merchantCtrl.text.trim();
    final note = _noteCtrl.text.trim();

    await db.transaction(() async {
      await db.insertTransaction(
        TransactionsCompanion.insert(
          id: txId,
          amount: _amountMinor,
          currency: Value(_currency),
          type: _type.dbValue,
          merchant: merchant,
          note: Value(note.isEmpty ? null : note),
          categoryId: Value(_categoryId),
          sourceApp: _sourceApp,
          captureMethod: CaptureMethod.manual.dbValue,
          timestamp: _timestamp.toUtc().millisecondsSinceEpoch,
          isAutoCategorized: Value(_isAutoMatched),
          createdAt: nowMs,
          updatedAt: nowMs,
        ),
      );
      if (_rawLogId != null) {
        await db.updateRawLog(
          _rawLogId!,
          RawLogsCompanion(
            status: Value(RawLogStatus.parsed.dbValue),
            transactionId: Value(txId),
            errorReason: const Value(null),
          ),
        );
      }
    });

    if (mounted) Navigator.of(context).pop(true);
  }

  Future<void> _startReceiptScan(
    List<CategoryRule> rules,
    List<Category> categories,
  ) async {
    FocusScope.of(context).unfocus();
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) {
        final c = ctx.tingColors;
        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const TingSheetHandle(),
                Text(
                  'Scan Receipt',
                  style: TingTypography.screenTitle(c.textPrimary)
                      .copyWith(fontSize: 18),
                ),
                const SizedBox(height: 12),
                TingCard(
                  padding: EdgeInsets.zero,
                  child: Column(
                    children: [
                      ListTile(
                        leading: Icon(
                          LucideIcons.camera,
                          size: 18,
                          color: c.textPrimary,
                        ),
                        title: Text(
                          'Take Photo',
                          style: TingTypography.body(c.textPrimary),
                        ),
                        trailing: Icon(
                          LucideIcons.chevronRight,
                          size: 16,
                          color: c.textMuted,
                        ),
                        onTap: () => Navigator.of(ctx).pop('camera'),
                      ),
                      Divider(height: 1, color: c.borderSubtle),
                      ListTile(
                        leading: Icon(
                          LucideIcons.image,
                          size: 18,
                          color: c.textPrimary,
                        ),
                        title: Text(
                          'Choose from Gallery',
                          style: TingTypography.body(c.textPrimary),
                        ),
                        trailing: Icon(
                          LucideIcons.chevronRight,
                          size: 16,
                          color: c.textMuted,
                        ),
                        onTap: () => Navigator.of(ctx).pop('gallery'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );

    if (choice == null || !mounted) return;
    final ocr = ref.read(shareOcrIngestorProvider);
    String? path;
    try {
      path = choice == 'camera'
          ? await ocr.capturePhotoFromCamera()
          : await ocr.pickImageFromGallery();
    } on PlatformException catch (err) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              err.message?.trim().isNotEmpty == true
                  ? err.message!.trim()
                  : 'Unable to open ${choice == 'camera' ? 'camera' : 'photo library'}',
            ),
          ),
        );
      }
      return;
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Unable to open ${choice == 'camera' ? 'camera' : 'photo library'}',
            ),
          ),
        );
      }
      return;
    }
    if (path == null || path.isEmpty || !mounted) return;

    setState(() => _scanning = true);
    try {
      final outcome = await ocr.processImageFile(path);
      if (!mounted) return;

      switch (outcome.kind) {
        case ShareOcrOutcomeKind.saved:
          final nav = Navigator.of(context);
          final messenger = ScaffoldMessenger.of(context);
          final db = ref.read(databaseProvider);
          nav.pop(true);
          messenger.showSnackBar(
            SnackBar(
              content: Text(
                'Saved ${outcome.merchant} · ${MoneyFormatter.formatSigned(outcome.amount, outcome.currency, isExpense: outcome.type == TransactionType.expense)}',
              ),
              action: outcome.transactionId == null
                  ? null
                  : SnackBarAction(
                      label: 'Edit',
                      onPressed: () async {
                        final tx = await db
                            .getTransactionById(outcome.transactionId!);
                        if (tx != null && nav.mounted) {
                          nav.push(
                            MaterialPageRoute<void>(
                              builder: (_) =>
                                  TransactionDetailScreen(transaction: tx),
                            ),
                          );
                        }
                      },
                    ),
            ),
          );

        case ShareOcrOutcomeKind.savedPartial:
          final nav = Navigator.of(context);
          final db = ref.read(databaseProvider);
          nav.pop(true);
          if (outcome.transactionId != null) {
            final tx = await db.getTransactionById(outcome.transactionId!);
            if (tx != null && nav.mounted) {
              nav.push(
                MaterialPageRoute<void>(
                  builder: (_) => TransactionDetailScreen(transaction: tx),
                ),
              );
            }
          }

        case ShareOcrOutcomeKind.duplicate:
          Navigator.of(context).pop(true);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(outcome.message ?? 'Receipt already captured'),
            ),
          );

        case ShareOcrOutcomeKind.needsReview:
          // Pre-fill this Quick Entry sheet so user completes partial OCR cleanly.
          setState(() {
            _currency = CurrencyRegistry.normalizeCode(outcome.currency);
            if (outcome.amount > 0) {
              _amountInput = MoneyFormatter.formatInputInitial(
                outcome.amount,
                _currency,
              );
            }
            if (outcome.merchant.isNotEmpty) {
              _merchantCtrl.text = outcome.merchant;
              _onMerchantChanged(outcome.merchant, rules, categories);
            }
            if (outcome.sourceApp.isNotEmpty) {
              _sourceApp = outcome.sourceApp;
            }
            if (outcome.rawText.isNotEmpty) {
              _noteCtrl.text = outcome.rawText.replaceAll('\n', ' ').trim();
              _showNoteField = true;
            }
            _rawLogId = outcome.rawLogId;
          });
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                outcome.message ?? 'Could not parse full receipt — review below',
              ),
            ),
          );

        case ShareOcrOutcomeKind.ignored:
        case ShareOcrOutcomeKind.empty:
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(outcome.message ?? 'No receipt transaction detected'),
            ),
          );
      }
    } on PlatformException catch (err) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              err.message?.trim().isNotEmpty == true
                  ? 'Could not scan receipt: ${err.message!.trim()}'
                  : 'Could not scan receipt image — enter details manually',
            ),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Could not scan receipt image — enter details manually',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }
}

class _MoneyKeypad extends StatelessWidget {
  const _MoneyKeypad({
    required this.decimalMode,
    required this.onKey,
    required this.onBackspace,
  });

  final bool decimalMode;
  final ValueChanged<String> onKey;
  final VoidCallback onBackspace;

  @override
  Widget build(BuildContext context) {
    final c = context.tingColors;
    final rows = [
      const ['1', '2', '3'],
      const ['4', '5', '6'],
      const ['7', '8', '9'],
      [decimalMode ? '.' : '000', '0', 'BACK'],
    ];

    return Column(
      children: [
        for (var r = 0; r < rows.length; r++) ...[
          if (r > 0) const SizedBox(height: 8),
          Row(
            children: [
              for (var col = 0; col < 3; col++) ...[
                if (col > 0) const SizedBox(width: 8),
                Expanded(
                  child: Material(
                    color: c.surfaceElevated,
                    borderRadius: BorderRadius.circular(14),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () {
                        final key = rows[r][col];
                        if (key == 'BACK') {
                          onBackspace();
                        } else {
                          onKey(key);
                        }
                      },
                      child: SizedBox(
                        height: 46,
                        child: Center(
                          child: rows[r][col] == 'BACK'
                              ? Icon(
                                  LucideIcons.delete,
                                  size: 18,
                                  color: c.textSecondary,
                                )
                              : Text(
                                  rows[r][col],
                                  style: TextStyle(
                                    fontFamily: TingTypography.uiFont,
                                    fontSize: rows[r][col] == '000' ? 15 : 19,
                                    fontWeight: FontWeight.w600,
                                    fontFeatures: TingTypography.tabularNums,
                                    color: c.textPrimary,
                                  ),
                                ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ],
    );
  }
}
