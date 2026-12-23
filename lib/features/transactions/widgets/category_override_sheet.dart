import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../../app/theme/ting_colors.dart';
import '../../../app/theme/ting_typography.dart';
import '../../../app/widgets/category_icon_registry.dart';
import '../../../app/widgets/ting_primitives.dart';
import '../../../core/database/database_provider.dart';
import '../../../core/database/ting_database.dart';
import '../../../core/models/domain_enums.dart';
import '../../../core/utils/money_formatter.dart';

/// 1-Tap Category Override Bottom Sheet matching `ting-category-override-v2.png`.
/// Triggered directly by tapping a transaction row's 40x40 category squircle.
Future<void> showCategoryOverrideSheet({
  required BuildContext context,
  required Transaction transaction,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _CategoryOverrideSheet(transaction: transaction),
  );
}

class _CategoryOverrideSheet extends ConsumerStatefulWidget {
  const _CategoryOverrideSheet({required this.transaction});

  final Transaction transaction;

  @override
  ConsumerState<_CategoryOverrideSheet> createState() =>
      _CategoryOverrideSheetState();
}

class _CategoryOverrideSheetState
    extends ConsumerState<_CategoryOverrideSheet> {
  late String _selectedCategoryId;
  bool _saveAsRule = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _selectedCategoryId = widget.transaction.categoryId ?? 'transfer_other';
  }

  @override
  Widget build(BuildContext context) {
    final c = context.tingColors;
    final categories =
        ref.watch(categoriesStreamProvider).valueOrNull ?? const [];
    final selectedCat = categories.cast<Category?>().firstWhere(
          (cat) => cat?.id == _selectedCategoryId,
          orElse: () => null,
        );
    final isExpense =
        TransactionType.fromDb(widget.transaction.type) == TransactionType.expense;
    final amountText = MoneyFormatter.formatSigned(
      widget.transaction.amount,
      widget.transaction.currency,
      isExpense: isExpense,
    );

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const TingSheetHandle(),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Change Category',
                        style: TingTypography.screenTitle(c.textPrimary)
                            .copyWith(fontSize: 19),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '${widget.transaction.merchant} · $amountText',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TingTypography.caption(c.textMuted),
                      ),
                    ],
                  ),
                ),
                TingCircleIconButton(
                  icon: LucideIcons.x,
                  size: 34,
                  iconSize: 16,
                  onTap: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            const SizedBox(height: 18),

            // 3-column category grid matching Stitch.
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: categories.length + 1,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: 1.05,
              ),
              itemBuilder: (context, index) {
                if (index == categories.length) {
                  return _NewCategoryTile(
                    onTap: () => _showCreateQuickCategoryDialog(context),
                  );
                }
                final cat = categories[index];
                final selected = cat.id == _selectedCategoryId;
                return InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => setState(() => _selectedCategoryId = cat.id),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 140),
                    decoration: BoxDecoration(
                      color: c.surfaceElevated,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: selected ? c.primary : c.borderSubtle,
                        width: selected ? 1.5 : 1,
                      ),
                    ),
                    padding: const EdgeInsets.all(10),
                    child: Stack(
                      children: [
                        if (selected)
                          Positioned(
                            top: 0,
                            right: 0,
                            child: Container(
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(
                                color: c.primary,
                                shape: BoxShape.circle,
                              ),
                            ),
                          ),
                        Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              CategorySquircle(
                                iconKey: cat.icon,
                                colorHex: cat.colorHex,
                                size: 38,
                                iconSize: 18,
                                radius: 11,
                              ),
                              const SizedBox(height: 8),
                              Text(
                                cat.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: TingTypography.caption(
                                  selected ? c.textPrimary : c.textSecondary,
                                  weight: selected
                                      ? FontWeight.w600
                                      : FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 16),

            // "Always categorize <Merchant>" rule toggle card.
            TingCard(
              radius: 16,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              backgroundColor: c.surfaceElevated,
              child: Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: c.surface,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: c.borderSubtle),
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      LucideIcons.sparkles,
                      size: 16,
                      color: c.textSecondary,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Always categorize ${widget.transaction.merchant}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TingTypography.body(
                            c.textPrimary,
                            weight: FontWeight.w600,
                          ).copyWith(fontSize: 13),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Save rule for ${selectedCat?.name ?? 'selected category'}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TingTypography.caption(c.textMuted),
                        ),
                      ],
                    ),
                  ),
                  Switch(
                    value: _saveAsRule,
                    activeThumbColor: Colors.white,
                    activeTrackColor: c.semanticSafe,
                    onChanged: (val) => setState(() => _saveAsRule = val),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            TingPrimaryButton(
              label: _saving ? 'Applying...' : 'Apply Category',
              enabled: !_saving,
              onPressed: _apply,
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _apply() async {
    setState(() => _saving = true);
    final db = ref.read(databaseProvider);
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;

    await db.updateTransactionFields(
      widget.transaction.id,
      TransactionsCompanion(
        categoryId: Value(_selectedCategoryId),
        isAutoCategorized: const Value(false),
        updatedAt: Value(nowMs),
      ),
    );

    if (_saveAsRule && widget.transaction.merchant.trim().isNotEmpty) {
      final keyword = widget.transaction.merchant.trim().toLowerCase();
      await db.upsertCategoryRule(
        CategoryRulesCompanion.insert(
          id: const Uuid().v4(),
          categoryId: _selectedCategoryId,
          pattern: keyword,
          isRegex: const Value(false),
          priority: const Value(120),
        ),
      );
    }

    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _showCreateQuickCategoryDialog(BuildContext context) async {
    var selectedColor = CategoryIconRegistry.colorPalette.first;
    var selectedIcon = 'tag';

    final createdId = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => TingTextControllerHost(
        initialTexts: const [''],
        builder: (ctx, controllers) {
          final nameCtrl = controllers.first;
          return StatefulBuilder(
            builder: (ctx, setModalState) {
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
                      'New Category',
                      style: TingTypography.screenTitle(c.textPrimary)
                          .copyWith(fontSize: 18),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: nameCtrl,
                      autofocus: true,
                      style: TingTypography.body(c.textPrimary),
                      decoration: const InputDecoration(
                        hintText: 'Category name (e.g. Health)',
                      ),
                    ),
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: CategoryIconRegistry.colorPalette.map((hex) {
                        final active = hex == selectedColor;
                        return GestureDetector(
                          onTap: () => setModalState(() => selectedColor = hex),
                          child: Container(
                            width: 28,
                            height: 28,
                            decoration: BoxDecoration(
                              color: TingColors.fromHex(hex),
                              shape: BoxShape.circle,
                              border: active
                                  ? Border.all(color: c.primary, width: 2.5)
                                  : null,
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: CategoryIconRegistry.icons.keys.take(12).map((key) {
                        final active = key == selectedIcon;
                        return GestureDetector(
                          onTap: () => setModalState(() => selectedIcon = key),
                          child: Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color: active ? c.primary : c.surfaceElevated,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: c.borderSubtle),
                            ),
                            alignment: Alignment.center,
                            child: Icon(
                              CategoryIconRegistry.resolve(key),
                              size: 18,
                              color: active ? c.onPrimary : c.textSecondary,
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 18),
                    TingPrimaryButton(
                      label: 'Create Category',
                      onPressed: () async {
                        final name = nameCtrl.text.trim();
                        if (name.isEmpty) return;
                        final id = const Uuid().v4();
                        await ref.read(databaseProvider).upsertCategory(
                              CategoriesCompanion.insert(
                                id: id,
                                name: name,
                                type: widget.transaction.type,
                                icon: selectedIcon,
                                colorHex: selectedColor,
                                isDefault: const Value(false),
                              ),
                            );
                        if (ctx.mounted) Navigator.of(ctx).pop(id);
                      },
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );

    if (createdId != null && mounted) {
      setState(() => _selectedCategoryId = createdId);
    }
  }
}

class _NewCategoryTile extends StatelessWidget {
  const _NewCategoryTile({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.tingColors;
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: c.borderStrong, width: 1),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: c.surfaceElevated,
                borderRadius: BorderRadius.circular(10),
              ),
              alignment: Alignment.center,
              child: Icon(LucideIcons.plus, size: 18, color: c.textSecondary),
            ),
            const SizedBox(height: 8),
            Text(
              '+ New',
              style: TingTypography.caption(c.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}
