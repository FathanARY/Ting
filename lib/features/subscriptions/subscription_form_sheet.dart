import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../app/theme/ting_colors.dart';
import '../../app/theme/ting_typography.dart';
import '../../app/widgets/currency_picker_sheet.dart';
import '../../app/widgets/ting_primitives.dart';
import '../../core/database/database_provider.dart';
import '../../core/database/default_seeds.dart';
import '../../core/database/ting_database.dart';
import '../../core/models/currency.dart';
import '../../core/models/domain_enums.dart';
import '../../core/services/reminder_service.dart';
import '../../core/utils/money_formatter.dart';

/// Add / Edit Subscription bottom sheet matching Stitch `ting-add-subscription-clean.png`.
Future<bool?> showSubscriptionFormSheet({
  required BuildContext context,
  Subscription? existing,
  VoidCallback? onMarkPaid,
}) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _SubscriptionFormSheet(
      existing: existing,
      onMarkPaid: onMarkPaid,
    ),
  );
}

class _SubscriptionFormSheet extends ConsumerStatefulWidget {
  const _SubscriptionFormSheet({
    this.existing,
    this.onMarkPaid,
  });

  final Subscription? existing;
  final VoidCallback? onMarkPaid;

  @override
  ConsumerState<_SubscriptionFormSheet> createState() =>
      _SubscriptionFormSheetState();
}

class _SubscriptionFormSheetState
    extends ConsumerState<_SubscriptionFormSheet> {
  late TextEditingController _amountCtrl;
  late TextEditingController _nameCtrl;
  late TextEditingController _keywordCtrl;
  late String _currency;
  late BillingCycle _cycle;
  late DateTime _nextBillingDate;
  late int _reminderDaysBefore;
  late String _categoryId;
  late bool _isActive;
  bool _keywordEditedManually = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final sub = widget.existing;
    _currency = sub != null
        ? CurrencyRegistry.normalizeCode(sub.currency)
        : ref.read(baseCurrencyProvider);
    _amountCtrl = TextEditingController(
      text: sub != null && sub.amount > 0
          ? MoneyFormatter.formatInputInitial(sub.amount, _currency)
          : '',
    );
    _nameCtrl = TextEditingController(text: sub?.name ?? '');
    _keywordCtrl = TextEditingController(text: sub?.matchKeyword ?? '');
    _keywordEditedManually = (sub?.matchKeyword ?? '').trim().isNotEmpty;
    _cycle = sub != null
        ? BillingCycle.fromDb(sub.billingCycle)
        : BillingCycle.monthly;
    _nextBillingDate = sub != null
        ? DateTime.fromMillisecondsSinceEpoch(sub.nextBillingDate, isUtc: true)
            .toLocal()
        : DateTime.now().add(const Duration(days: 30));
    _reminderDaysBefore = sub?.reminderDaysBefore ?? 3;
    _categoryId = sub?.categoryId ?? DefaultCategoryIds.subscriptions;
    _isActive = sub?.isActive ?? true;
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _nameCtrl.dispose();
    _keywordCtrl.dispose();
    super.dispose();
  }

  int get _amountInt =>
      MoneyFormatter.parseInputToMinor(_amountCtrl.text, _currency) ?? 0;

  Future<void> _pickCurrency() async {
    FocusScope.of(context).unfocus();
    final picked = await showCurrencyPickerSheet(
      context: context,
      selectedCode: _currency,
      title: 'Billing Currency',
    );
    if (picked != null && picked != _currency && mounted) {
      final oldMinor = _amountInt;
      final oldSpec = CurrencyRegistry.of(_currency);
      final newSpec = CurrencyRegistry.of(picked);
      setState(() {
        _currency = picked;
        if (oldMinor > 0) {
          final adjusted = oldSpec.decimalDigits == newSpec.decimalDigits
              ? oldMinor
              : (oldSpec.hasDecimals
                  ? (oldMinor / oldSpec.minorFactor).round()
                  : oldMinor * newSpec.minorFactor);
          _amountCtrl.text = MoneyFormatter.formatInputInitial(adjusted, picked);
        }
      });
    }
  }

  void _onNameChanged(String value) {
    if (_keywordEditedManually) return;
    final words = value
        .trim()
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    _keywordCtrl.text = words.isEmpty ? '' : words.first;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.tingColors;
    final categories =
        ref.watch(categoriesStreamProvider).valueOrNull ?? const [];
    final selectedCat = categories.cast<Category?>().firstWhere(
          (cat) => cat?.id == _categoryId,
          orElse: () => categories.cast<Category?>().firstWhere(
                (cat) => cat?.id == DefaultCategoryIds.subscriptions,
                orElse: () => categories.isNotEmpty ? categories.first : null,
              ),
        );

    final isEditing = widget.existing != null;
    final canSave = !_saving &&
        _amountInt > 0 &&
        _nameCtrl.text.trim().isNotEmpty;

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          0,
          20,
          MediaQuery.of(context).viewInsets.bottom + 20,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const TingSheetHandle(),
            // Title bar
            Row(
              children: [
                Text(
                  isEditing ? 'Edit Subscription' : 'New Subscription',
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
            const SizedBox(height: 16),

            // Centered Billing Amount Hero (tappable to edit cleanly)
            Center(
              child: Text(
                'Billing Amount',
                style: TingTypography.caption(c.textMuted),
              ),
            ),
            const SizedBox(height: 6),
            GestureDetector(
              onTap: _openAmountDialog,
              child: Center(
                child: MoneyHeroAmount(
                  amount: _amountInt,
                  currency: _currency,
                  onTapPrefix: _pickCurrency,
                  fontSize: 34,
                  prefixFontSize: 20,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Center(
              child: InkWell(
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
            ),
            const SizedBox(height: 16),

            // Weekly | Monthly | Yearly pill switcher
            TingSegmentedControl<BillingCycle>(
              expand: true,
              items: const [
                (value: BillingCycle.weekly, label: 'Weekly'),
                (value: BillingCycle.monthly, label: 'Monthly'),
                (value: BillingCycle.yearly, label: 'Yearly'),
              ],
              selected: _cycle,
              onChanged: (next) => setState(() => _cycle = next),
            ),
            const SizedBox(height: 14),

            // Service Name field
            TextField(
              controller: _nameCtrl,
              textCapitalization: TextCapitalization.words,
              style: TingTypography.body(c.textPrimary),
              onChanged: (v) {
                _onNameChanged(v);
                setState(() {});
              },
              decoration: InputDecoration(
                hintText: 'Service name (e.g. Netflix Standard)',
                prefixIcon: Padding(
                  padding: const EdgeInsets.all(10),
                  child: CategorySquircle(
                    iconKey: selectedCat?.icon ?? 'repeat',
                    colorHex: selectedCat?.colorHex ?? '#A78BFA',
                    size: 28,
                    iconSize: 14,
                    radius: 8,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),

            // Side-by-side Next Billing & Category cards
            Row(
              children: [
                Expanded(
                  child: TingCard(
                    radius: 14,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 11,
                    ),
                    backgroundColor: c.surfaceElevated,
                    onTap: _pickNextBillingDate,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Next Billing',
                          style: TingTypography.caption(c.textMuted)
                              .copyWith(fontSize: 11),
                        ),
                        const SizedBox(height: 5),
                        Row(
                          children: [
                            Icon(
                              LucideIcons.calendar,
                              size: 14,
                              color: c.textSecondary,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                DateFormat('d MMM yyyy')
                                    .format(_nextBillingDate),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TingTypography.body(
                                  c.textPrimary,
                                  weight: FontWeight.w600,
                                ).copyWith(
                                  fontSize: 13,
                                  fontFeatures: TingTypography.tabularNums,
                                ),
                              ),
                            ),
                          ],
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
                      vertical: 11,
                    ),
                    backgroundColor: c.surfaceElevated,
                    onTap: () => _pickCategory(categories),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Category',
                          style: TingTypography.caption(c.textMuted)
                              .copyWith(fontSize: 11),
                        ),
                        const SizedBox(height: 5),
                        Row(
                          children: [
                            if (selectedCat != null) ...[
                              CategorySquircle(
                                iconKey: selectedCat.icon,
                                colorHex: selectedCat.colorHex,
                                size: 20,
                                iconSize: 11,
                                radius: 6,
                              ),
                              const SizedBox(width: 6),
                            ],
                            Expanded(
                              child: Text(
                                selectedCat?.name ?? 'Subscriptions',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TingTypography.body(
                                  c.textPrimary,
                                  weight: FontWeight.w600,
                                ).copyWith(fontSize: 13),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // Remind before due stepper card
            TingCard(
              radius: 14,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              backgroundColor: c.surfaceElevated,
              child: Row(
                children: [
                  Icon(LucideIcons.bell, size: 17, color: c.semanticSafe),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Remind before due',
                      style: TingTypography.body(c.textPrimary),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: c.surface,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: c.borderSubtle),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _StepButton(
                          icon: LucideIcons.minus,
                          onTap: _reminderDaysBefore > 0
                              ? () => setState(() => _reminderDaysBefore--)
                              : null,
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          child: Text(
                            _reminderDaysBefore == 0
                                ? 'Due day'
                                : '$_reminderDaysBefore ${_reminderDaysBefore == 1 ? 'day' : 'days'}',
                            style: TingTypography.caption(
                              c.textPrimary,
                              weight: FontWeight.w600,
                            ).copyWith(
                              fontFeatures: TingTypography.tabularNums,
                            ),
                          ),
                        ),
                        _StepButton(
                          icon: LucideIcons.plus,
                          onTap: _reminderDaysBefore < 14
                              ? () => setState(() => _reminderDaysBefore++)
                              : null,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // Auto-match keyword field
            TingCard(
              radius: 14,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
              backgroundColor: c.surfaceElevated,
              child: Row(
                children: [
                  Icon(LucideIcons.sparkles, size: 16, color: c.textMuted),
                  const SizedBox(width: 10),
                  Text(
                    'Keyword',
                    style: TingTypography.body(c.textMuted),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _keywordCtrl,
                      textAlign: TextAlign.right,
                      style: TingTypography.body(
                        c.textPrimary,
                        weight: FontWeight.w500,
                      ),
                      onChanged: (_) => _keywordEditedManually = true,
                      decoration: const InputDecoration(
                        hintText: 'e.g. netflix',
                        filled: false,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        contentPadding: EdgeInsets.symmetric(vertical: 10),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // Active / Reminders switch card
            TingCard(
              radius: 14,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              backgroundColor: c.surfaceElevated,
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Reminders',
                      style: TingTypography.body(c.textPrimary),
                    ),
                  ),
                  Switch(
                    value: _isActive,
                    onChanged: (v) => setState(() => _isActive = v),
                    activeTrackColor: c.semanticSafe,
                    activeThumbColor: const Color(0xFFF4F6F8),
                    inactiveTrackColor: c.surface,
                    inactiveThumbColor: c.textMuted,
                    trackOutlineColor:
                        const WidgetStatePropertyAll(Colors.transparent),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),

            TingPrimaryButton(
              label: _saving ? 'Saving...' : 'Save Subscription',
              enabled: canSave,
              onPressed: _save,
            ),

            if (isEditing) ...[
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (_isActive && widget.onMarkPaid != null) ...[
                    TextButton(
                      onPressed: () {
                        Navigator.of(context).pop();
                        widget.onMarkPaid!.call();
                      },
                      child: Text(
                        'Mark Paid',
                        style: TingTypography.body(
                          c.semanticSafe,
                          weight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                  ],
                  TextButton(
                    onPressed: _confirmDelete,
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
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _openAmountDialog() async {
    final spec = CurrencyRegistry.of(_currency);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => TingTextControllerHost(
        initialTexts: [MoneyFormatter.formatInputInitial(_amountInt, _currency)],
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
                  'Billing Amount (${spec.code})',
                  style: TingTypography.screenTitle(c.textPrimary)
                      .copyWith(fontSize: 18),
                ),
                const SizedBox(height: 12),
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
                    hintText: spec.hasDecimals ? '20.00' : '120000',
                  ),
                ),
                const SizedBox(height: 16),
                TingPrimaryButton(
                  label: 'Set Amount',
                  onPressed: () {
                    final parsed = MoneyFormatter.parseInputToMinor(
                      ctrl.text,
                      _currency,
                    );
                    setState(() {
                      _amountCtrl.text = parsed != null && parsed > 0
                          ? MoneyFormatter.formatInputInitial(parsed, _currency)
                          : '';
                    });
                    Navigator.of(ctx).pop();
                  },
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _pickNextBillingDate() async {
    FocusScope.of(context).unfocus();
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _nextBillingDate,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 5),
    );
    if (picked != null && mounted) {
      setState(() {
        _nextBillingDate = DateTime(picked.year, picked.month, picked.day);
      });
    }
  }

  Future<void> _pickCategory(List<Category> categories) async {
    FocusScope.of(context).unfocus();
    final expenseCats = categories.where((c) => c.type == 'expense').toList();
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
              const SizedBox(height: 10),
              for (final cat in expenseCats)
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

  Future<void> _save() async {
    if (_amountInt <= 0 || _nameCtrl.text.trim().isEmpty) return;
    setState(() => _saving = true);

    final db = ref.read(databaseProvider);
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    final dueBoundary = DateTime(
      _nextBillingDate.year,
      _nextBillingDate.month,
      _nextBillingDate.day,
    );
    final keyword = _keywordCtrl.text.trim();

    await db.upsertSubscription(
      SubscriptionsCompanion(
        id: Value(widget.existing?.id ?? const Uuid().v4()),
        name: Value(_nameCtrl.text.trim()),
        amount: Value(_amountInt),
        currency: Value(_currency),
        billingCycle: Value(_cycle.dbValue),
        nextBillingDate: Value(dueBoundary.toUtc().millisecondsSinceEpoch),
        reminderDaysBefore: Value(_reminderDaysBefore),
        matchKeyword: Value(keyword.isEmpty ? null : keyword),
        categoryId: Value(_categoryId),
        isActive: Value(_isActive),
        lastRemindedAt: Value(widget.existing?.lastRemindedAt),
        createdAt: Value(widget.existing?.createdAt ?? nowMs),
        updatedAt: Value(nowMs),
      ),
    );

    if (_isActive) {
      await ref.read(reminderServiceProvider).requestPermissions();
    }

    if (mounted) Navigator.of(context).pop(true);
  }

  Future<void> _confirmDelete() async {
    final existing = widget.existing;
    if (existing == null) return;
    final c = context.tingColors;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: c.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: c.borderSubtle),
        ),
        title: Text(
          'Delete ${existing.name}?',
          style: TingTypography.sectionTitle(c.textPrimary),
        ),
        content: Text(
          'Removes this recurring bill. Past linked transactions stay in your ledger.',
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
    if (ok == true) {
      await ref.read(databaseProvider).deleteSubscriptionById(existing.id);
      if (mounted) Navigator.of(context).pop(true);
    }
  }
}

class _StepButton extends StatelessWidget {
  const _StepButton({
    required this.icon,
    required this.onTap,
  });

  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.tingColors;
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(5),
        child: Icon(
          icon,
          size: 13,
          color: onTap == null ? c.textMuted.withValues(alpha: 0.4) : c.textPrimary,
        ),
      ),
    );
  }
}
