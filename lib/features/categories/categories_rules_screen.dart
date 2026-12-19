import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../app/theme/ting_colors.dart';
import '../../app/theme/ting_typography.dart';
import '../../app/widgets/category_icon_registry.dart';
import '../../app/widgets/ting_primitives.dart';
import '../../core/database/database_provider.dart';
import '../../core/database/ting_database.dart';
import '../../core/models/raw_input.dart';
import '../../core/parser/auto_categorizer.dart';

enum _CatTab {
  categories('Categories'),
  rules('Keyword Rules');

  const _CatTab(this.label);
  final String label;
}

/// Categories & Keyword Rules management screen (F4) matching `ting-categories-clean.png`.
/// Clean copy: no priority dev chips (`P10–P6`) or filler text.
class CategoriesRulesScreen extends ConsumerStatefulWidget {
  const CategoriesRulesScreen({super.key});

  @override
  ConsumerState<CategoriesRulesScreen> createState() =>
      _CategoriesRulesScreenState();
}

class _CategoriesRulesScreenState extends ConsumerState<CategoriesRulesScreen> {
  static const _categorizer = AutoCategorizer();

  _CatTab _tab = _CatTab.rules;
  final _testCtrl = TextEditingController();

  @override
  void dispose() {
    _testCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.tingColors;
    final categories =
        ref.watch(categoriesStreamProvider).valueOrNull ?? const [];
    final categoriesMap = ref.watch(categoriesByIdProvider);
    final rules =
        ref.watch(categoryRulesStreamProvider).valueOrNull ?? const [];

    return Scaffold(
      backgroundColor: c.background,
      body: SafeArea(
        child: Column(
          children: [
            // Top bar
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
              child: Row(
                children: [
                  TingCircleIconButton(
                    icon: LucideIcons.chevronLeft,
                    onTap: () => Navigator.of(context).pop(),
                  ),
                  Expanded(
                    child: Text(
                      'Categories & Rules',
                      textAlign: TextAlign.center,
                      style: TingTypography.sectionTitle(c.textPrimary)
                          .copyWith(fontSize: 16),
                    ),
                  ),
                  InkWell(
                    borderRadius: BorderRadius.circular(999),
                    onTap: () {
                      if (_tab == _CatTab.rules) {
                        _showRuleEditorSheet(context, categories: categories);
                      } else {
                        _showCategoryEditorSheet(context);
                      }
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: c.primary,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        _tab == _CatTab.rules ? '+ Rule' : '+ Add',
                        style: TingTypography.caption(
                          c.onPrimary,
                          weight: FontWeight.w600,
                        ).copyWith(fontSize: 13),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: TingSegmentedControl<_CatTab>(
                expand: true,
                items: const [
                  (value: _CatTab.categories, label: 'Categories'),
                  (value: _CatTab.rules, label: 'Keyword Rules'),
                ],
                selected: _tab,
                onChanged: (next) => setState(() => _tab = next),
              ),
            ),
            const SizedBox(height: 16),

            Expanded(
              child: _tab == _CatTab.rules
                  ? _buildRulesView(context, categories, categoriesMap, rules)
                  : _buildCategoriesView(context, categories, rules),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRulesView(
    BuildContext context,
    List<Category> categories,
    Map<String, Category> categoriesMap,
    List<CategoryRule> rules,
  ) {
    final c = context.tingColors;
    final sampleText = _testCtrl.text.trim();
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
    final match = sampleText.isNotEmpty
        ? _categorizer.match(merchant: sampleText, rules: specs)
        : null;
    final matchedCat = match != null ? categoriesMap[match.categoryId] : null;

    // Group rules by categoryId keeping category display order.
    final rulesByCat = <String, List<CategoryRule>>{};
    for (final rule in rules) {
      rulesByCat.putIfAbsent(rule.categoryId, () => []).add(rule);
    }
    final catsWithRules =
        categories.where((cat) => (rulesByCat[cat.id]?.isNotEmpty ?? false)).toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
      children: [
        // Live keyword tester card matching `ting-categories-clean.png`.
        TingCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Test a keyword',
                style: TingTypography.caption(c.textSecondary)
                    .copyWith(fontSize: 13),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _testCtrl,
                onChanged: (_) => setState(() {}),
                style: TingTypography.body(c.textPrimary),
                decoration: InputDecoration(
                  hintText: 'e.g. FORE COFFEE SUDIRMAN',
                  suffixIcon: sampleText.isNotEmpty
                      ? IconButton(
                          icon: Icon(LucideIcons.x, size: 16, color: c.textMuted),
                          onPressed: () {
                            _testCtrl.clear();
                            setState(() {});
                          },
                        )
                      : null,
                ),
              ),
              if (sampleText.isNotEmpty) ...[
                const SizedBox(height: 12),
                if (matchedCat != null && match != null)
                  Row(
                    children: [
                      Icon(
                        LucideIcons.circleCheck,
                        size: 16,
                        color: c.semanticSafe,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Matched:',
                        style: TingTypography.caption(c.textMuted),
                      ),
                      const SizedBox(width: 8),
                      CategorySquircle(
                        iconKey: matchedCat.icon,
                        colorHex: matchedCat.colorHex,
                        size: 22,
                        iconSize: 12,
                        radius: 6,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          matchedCat.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TingTypography.caption(
                            c.textPrimary,
                            weight: FontWeight.w600,
                          ),
                        ),
                      ),
                      Text(
                        'via "${match.matchedPattern}"',
                        style: TingTypography.caption(c.textMuted),
                      ),
                    ],
                  )
                else
                  Row(
                    children: [
                      Icon(
                        LucideIcons.circleMinus,
                        size: 15,
                        color: c.textMuted,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'No rule matched — defaults to Transfer & Others',
                        style: TingTypography.caption(c.textMuted),
                      ),
                    ],
                  ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 20),

        Text(
          'Rules',
          style: TingTypography.sectionTitle(c.textSecondary),
        ),
        const SizedBox(height: 10),

        if (catsWithRules.isEmpty)
          TingCard(
            child: Text(
              'No keyword rules yet. Tap + Rule to add your first rule.',
              style: TingTypography.body(c.textMuted),
            ),
          )
        else
          TingCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (var i = 0; i < catsWithRules.length; i++) ...[
                  if (i > 0) Divider(height: 1, color: c.borderSubtle),
                  _CategoryRulesGroupRow(
                    category: catsWithRules[i],
                    rules: rulesByCat[catsWithRules[i].id]!,
                    onTapRule: (rule) => _showRuleEditorSheet(
                      context,
                      categories: categories,
                      existing: rule,
                    ),
                    onAddForCategory: () => _showRuleEditorSheet(
                      context,
                      categories: categories,
                      initialCategoryId: catsWithRules[i].id,
                    ),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildCategoriesView(
    BuildContext context,
    List<Category> categories,
    List<CategoryRule> rules,
  ) {
    final c = context.tingColors;
    final counts = <String, int>{};
    for (final r in rules) {
      counts[r.categoryId] = (counts[r.categoryId] ?? 0) + 1;
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
      children: [
        TingCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (var i = 0; i < categories.length; i++) ...[
                if (i > 0)
                  Divider(height: 1, indent: 68, color: c.borderSubtle),
                InkWell(
                  onTap: () => _showCategoryEditorSheet(
                    context,
                    existing: categories[i],
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    child: Row(
                      children: [
                        CategorySquircle(
                          iconKey: categories[i].icon,
                          colorHex: categories[i].colorHex,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                categories[i].name,
                                style: TingTypography.body(
                                  c.textPrimary,
                                  weight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${counts[categories[i].id] ?? 0} keywords · ${categories[i].type == 'income' ? 'Income' : 'Expense'}',
                                style: TingTypography.caption(c.textMuted),
                              ),
                            ],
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
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _showRuleEditorSheet(
    BuildContext context, {
    required List<Category> categories,
    CategoryRule? existing,
    String? initialCategoryId,
  }) async {
    if (categories.isEmpty) return;
    var selectedCatId =
        existing?.categoryId ?? initialCategoryId ?? categories.first.id;
    var isRegex = existing?.isRegex ?? false;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => TingTextControllerHost(
        initialTexts: [existing?.pattern ?? ''],
        builder: (ctx, controllers) {
          final patternCtrl = controllers.first;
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
                    Row(
                      children: [
                        Text(
                          existing == null ? 'New Keyword Rule' : 'Edit Rule',
                          style: TingTypography.screenTitle(c.textPrimary)
                              .copyWith(fontSize: 18),
                        ),
                        const Spacer(),
                        if (existing != null)
                          IconButton(
                            icon: Icon(
                              LucideIcons.trash2,
                              size: 18,
                              color: c.semanticDanger,
                            ),
                            onPressed: () async {
                              await ref
                                  .read(databaseProvider)
                                  .deleteCategoryRuleById(existing.id);
                              if (ctx.mounted) Navigator.of(ctx).pop();
                            },
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: patternCtrl,
                      autofocus: true,
                      style: TingTypography.body(c.textPrimary),
                      decoration: const InputDecoration(
                        hintText: 'Keyword (e.g. fore, indomaret, spotify)',
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Category',
                      style: TingTypography.caption(c.textMuted),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: categories.map((cat) {
                        final active = cat.id == selectedCatId;
                        return InkWell(
                          borderRadius: BorderRadius.circular(999),
                          onTap: () =>
                              setModalState(() => selectedCatId = cat.id),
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
                    const SizedBox(height: 12),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        'Match as regular expression',
                        style: TingTypography.body(c.textPrimary),
                      ),
                      value: isRegex,
                      activeThumbColor: Colors.white,
                      activeTrackColor: c.semanticSafe,
                      onChanged: (v) => setModalState(() => isRegex = v),
                    ),
                    const SizedBox(height: 12),
                    TingPrimaryButton(
                      label: existing == null ? 'Save Rule' : 'Update Rule',
                      onPressed: () async {
                        final pattern = patternCtrl.text.trim();
                        if (pattern.isEmpty) return;
                        await ref.read(databaseProvider).upsertCategoryRule(
                              CategoryRulesCompanion.insert(
                                id: existing?.id ?? const Uuid().v4(),
                                categoryId: selectedCatId,
                                pattern: pattern,
                                isRegex: Value(isRegex),
                                priority: Value(existing?.priority ?? 110),
                              ),
                            );
                        if (ctx.mounted) Navigator.of(ctx).pop();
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
  }

  Future<void> _showCategoryEditorSheet(
    BuildContext context, {
    Category? existing,
  }) async {
    var type = existing?.type ?? 'expense';
    var selectedColor =
        existing?.colorHex ?? CategoryIconRegistry.colorPalette.first;
    var selectedIcon = existing?.icon ?? 'tag';

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => TingTextControllerHost(
        initialTexts: [existing?.name ?? ''],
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
                    Row(
                      children: [
                        Text(
                          existing == null ? 'New Category' : 'Edit Category',
                          style: TingTypography.screenTitle(c.textPrimary)
                              .copyWith(fontSize: 18),
                        ),
                        const Spacer(),
                        if (existing != null && !existing.isDefault)
                          IconButton(
                            icon: Icon(
                              LucideIcons.trash2,
                              size: 18,
                              color: c.semanticDanger,
                            ),
                            onPressed: () async {
                              await ref
                                  .read(databaseProvider)
                                  .deleteCategoryById(existing.id);
                              if (ctx.mounted) Navigator.of(ctx).pop();
                            },
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: nameCtrl,
                      autofocus: existing == null,
                      style: TingTypography.body(c.textPrimary),
                      decoration: const InputDecoration(
                        hintText: 'Category name',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TingSegmentedControl<String>(
                      expand: true,
                      items: const [
                        (value: 'expense', label: 'Expense'),
                        (value: 'income', label: 'Income'),
                      ],
                      selected: type,
                      onChanged: (v) => setModalState(() => type = v),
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
                      children: CategoryIconRegistry.icons.keys.map((key) {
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
                      label: existing == null
                          ? 'Create Category'
                          : 'Save Category',
                      onPressed: () async {
                        final name = nameCtrl.text.trim();
                        if (name.isEmpty) return;
                        await ref.read(databaseProvider).upsertCategory(
                              CategoriesCompanion.insert(
                                id: existing?.id ?? const Uuid().v4(),
                                name: name,
                                type: type,
                                icon: selectedIcon,
                                colorHex: selectedColor,
                                isDefault: Value(existing?.isDefault ?? false),
                              ),
                            );
                        if (ctx.mounted) Navigator.of(ctx).pop();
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
  }
}

class _CategoryRulesGroupRow extends StatelessWidget {
  const _CategoryRulesGroupRow({
    required this.category,
    required this.rules,
    required this.onTapRule,
    required this.onAddForCategory,
  });

  final Category category;
  final List<CategoryRule> rules;
  final ValueChanged<CategoryRule> onTapRule;
  final VoidCallback onAddForCategory;

  @override
  Widget build(BuildContext context) {
    final c = context.tingColors;
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CategorySquircle(
            iconKey: category.icon,
            colorHex: category.colorHex,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        category.name,
                        style: TingTypography.body(
                          c.textPrimary,
                          weight: FontWeight.w600,
                        ),
                      ),
                    ),
                    GestureDetector(
                      onTap: onAddForCategory,
                      child: Icon(
                        LucideIcons.plus,
                        size: 16,
                        color: c.textMuted,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: rules.map((rule) {
                    return InkWell(
                      borderRadius: BorderRadius.circular(999),
                      onTap: () => onTapRule(rule),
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
                        child: Text(
                          rule.pattern,
                          style: TingTypography.caption(c.textSecondary),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
