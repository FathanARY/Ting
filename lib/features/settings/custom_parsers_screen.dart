import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/ting_colors.dart';
import '../../app/theme/ting_typography.dart';
import '../../app/widgets/currency_picker_sheet.dart';
import '../../app/widgets/ting_primitives.dart';
import '../../core/models/domain_enums.dart';
import '../../core/models/raw_input.dart';
import '../../core/parser/custom_parser_rule.dart';
import '../../core/parser/transaction_parser.dart';
import '../../core/services/custom_parser_service.dart';
import '../../core/utils/money_formatter.dart';

/// Custom Parsers management screen (`Settings → Data → Custom Parsers`).
class CustomParsersScreen extends ConsumerWidget {
  const CustomParsersScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.tingColors;
    final rules =
        ref.watch(customParserRulesStreamProvider).valueOrNull ?? const [];

    return Scaffold(
      backgroundColor: c.background,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
              child: Row(
                children: [
                  TingCircleIconButton(
                    icon: LucideIcons.chevronLeft,
                    onTap: () => Navigator.of(context).pop(),
                  ),
                  Expanded(
                    child: Text(
                      'Custom Parsers',
                      textAlign: TextAlign.center,
                      style: TingTypography.sectionTitle(c.textPrimary)
                          .copyWith(fontSize: 17, fontWeight: FontWeight.w700),
                    ),
                  ),
                  TingCircleIconButton(
                    icon: LucideIcons.plus,
                    tooltip: 'New Parser',
                    onTap: () => _openEditor(context),
                  ),
                ],
              ),
            ),
            Expanded(
              child: rules.isEmpty
                  ? ListView(
                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
                      children: [
                        TingCard(
                          padding: const EdgeInsets.all(22),
                          child: Column(
                            children: [
                              Container(
                                width: 46,
                                height: 46,
                                decoration: BoxDecoration(
                                  color: c.surfaceElevated,
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                alignment: Alignment.center,
                                child: Icon(
                                  LucideIcons.code,
                                  size: 20,
                                  color: c.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 14),
                              Text(
                                'No custom parsers yet',
                                style:
                                    TingTypography.sectionTitle(c.textPrimary),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'Add a guided template or custom pattern for banks and e-wallets not recognized automatically.',
                                textAlign: TextAlign.center,
                                style: TingTypography.caption(c.textMuted),
                              ),
                              const SizedBox(height: 18),
                              TingPrimaryButton(
                                label: 'Create Parser',
                                icon: LucideIcons.plus,
                                onPressed: () => _openEditor(context),
                              ),
                            ],
                          ),
                        ),
                      ],
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
                      itemCount: rules.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 12),
                      itemBuilder: (context, index) {
                        final rule = rules[index];
                        return _CustomParserCard(
                          rule: rule,
                          onTap: () => _openEditor(context, existing: rule),
                          onToggle: (enabled) => ref
                              .read(customParserServiceProvider)
                              .toggleRule(rule.id, enabled: enabled),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openEditor(
    BuildContext context, {
    CustomParserRule? existing,
  }) async {
    await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => CustomParserEditorScreen(existingRule: existing),
      ),
    );
  }
}

class _CustomParserCard extends StatelessWidget {
  const _CustomParserCard({
    required this.rule,
    required this.onTap,
    required this.onToggle,
  });

  final CustomParserRule rule;
  final VoidCallback onTap;
  final ValueChanged<bool> onToggle;

  @override
  Widget build(BuildContext context) {
    final c = context.tingColors;
    return TingCard(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: c.surfaceElevated,
              borderRadius: BorderRadius.circular(11),
            ),
            alignment: Alignment.center,
            child: Icon(
              rule.isGuided ? LucideIcons.wandSparkles : LucideIcons.code,
              size: 17,
              color: rule.enabled ? c.textPrimary : c.textMuted,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  rule.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TingTypography.body(
                    rule.enabled ? c.textPrimary : c.textMuted,
                    weight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '${rule.sourceApp} · ${rule.typeMode.label} · ${rule.isGuided ? 'Guided' : 'Regex'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TingTypography.caption(c.textMuted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Switch.adaptive(
            value: rule.enabled,
            onChanged: onToggle,
          ),
        ],
      ),
    );
  }
}

enum _BuilderMode { guided, regex }

/// Full-screen Guided + Regex Custom Parser Editor with live sample tester.
/// Can be pushed from `CustomParsersScreen` or directly from `Raw Logs → Failed`.
class CustomParserEditorScreen extends ConsumerStatefulWidget {
  const CustomParserEditorScreen({
    super.key,
    this.existingRule,
    this.initialSource,
    this.initialSampleText,
  });

  final CustomParserRule? existingRule;
  final String? initialSource;
  final String? initialSampleText;

  @override
  ConsumerState<CustomParserEditorScreen> createState() =>
      _CustomParserEditorScreenState();
}

class _CustomParserEditorScreenState
    extends ConsumerState<CustomParserEditorScreen> {
  static const _parser = TransactionParser();

  late final TextEditingController _nameCtrl;
  late final TextEditingController _sourceCtrl;
  late final TextEditingController _triggerCtrl;
  late final TextEditingController _amountPrefixCtrl;
  late final TextEditingController _merchantPrefixCtrl;
  late final TextEditingController _regexCtrl;
  late final TextEditingController _sampleCtrl;

  late _BuilderMode _mode;
  late CustomParserTypeMode _typeMode;
  String? _defaultCurrency;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final r = widget.existingRule;
    final defaultSource =
        (r?.sourceApp ?? widget.initialSource ?? '').trim();

    _mode = (r != null && !r.isGuided) ? _BuilderMode.regex : _BuilderMode.guided;
    _typeMode = r?.typeMode ?? CustomParserTypeMode.auto;
    _defaultCurrency = r?.defaultCurrency;

    _nameCtrl = TextEditingController(
      text: r?.name ?? (defaultSource.isNotEmpty ? '$defaultSource Parser' : ''),
    );
    _sourceCtrl = TextEditingController(text: defaultSource);
    _triggerCtrl = TextEditingController(
      text: r?.sourceContains ?? (defaultSource == 'Unknown' ? '' : defaultSource),
    );
    _amountPrefixCtrl = TextEditingController(text: r?.amountPrefix ?? 'Rp');
    _merchantPrefixCtrl = TextEditingController(text: r?.merchantPrefix ?? '');
    _regexCtrl = TextEditingController(
      text: r?.pattern ??
          CustomParserRule.buildGuidedRegex(
            triggerKeyword:
                defaultSource == 'Unknown' ? '' : defaultSource,
            amountPrefix: 'Rp',
          ),
    );
    _sampleCtrl = TextEditingController(
      text: widget.initialSampleText ?? '',
    );
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _sourceCtrl.dispose();
    _triggerCtrl.dispose();
    _amountPrefixCtrl.dispose();
    _merchantPrefixCtrl.dispose();
    _regexCtrl.dispose();
    _sampleCtrl.dispose();
    super.dispose();
  }

  String get _effectivePattern {
    if (_mode == _BuilderMode.guided) {
      return CustomParserRule.buildGuidedRegex(
        triggerKeyword: _triggerCtrl.text,
        amountPrefix: _amountPrefixCtrl.text,
        merchantPrefix: _merchantPrefixCtrl.text,
      );
    }
    return _regexCtrl.text.trim();
  }

  CustomParserRule _buildDraftRule() {
    final source = _sourceCtrl.text.trim().isEmpty
        ? _nameCtrl.text.trim()
        : _sourceCtrl.text.trim();
    return CustomParserRule(
      id: widget.existingRule?.id ?? 'preview',
      name: _nameCtrl.text.trim().isEmpty ? 'Draft' : _nameCtrl.text.trim(),
      sourceApp: source.isEmpty ? 'Custom' : source,
      sourceContains: _triggerCtrl.text.trim(),
      pattern: _effectivePattern,
      typeMode: _typeMode,
      defaultCurrency: _defaultCurrency,
      priority: widget.existingRule?.priority ?? 20,
      enabled: widget.existingRule?.enabled ?? true,
      isGuided: _mode == _BuilderMode.guided,
      amountPrefix: _amountPrefixCtrl.text.trim(),
      merchantPrefix: _merchantPrefixCtrl.text.trim(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.tingColors;
    final pattern = _effectivePattern;
    final regexError = CustomParserRule.validateRegex(pattern);
    final sampleText = _sampleCtrl.text.trim();

    ParseOutcome? liveOutcome;
    if (sampleText.isNotEmpty && regexError == null) {
      final draft = _buildDraftRule();
      liveOutcome = _parser.parse(
        RawInput(
          sourceApp: draft.sourceApp,
          rawText: sampleText,
          timestamp: DateTime.now(),
          captureMethod: CaptureMethod.androidNotif,
        ),
        customRules: [draft],
      );
    }

    final isCustomMatch = liveOutcome is ParseSuccess &&
        liveOutcome.transaction.matchedTemplate ==
            'custom:${widget.existingRule?.id ?? 'preview'}';

    return Scaffold(
      backgroundColor: c.background,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
              child: Row(
                children: [
                  TingCircleIconButton(
                    icon: LucideIcons.chevronLeft,
                    onTap: () => Navigator.of(context).pop(false),
                  ),
                  Expanded(
                    child: Text(
                      widget.existingRule == null
                          ? 'New Parser'
                          : 'Edit Parser',
                      textAlign: TextAlign.center,
                      style: TingTypography.sectionTitle(c.textPrimary)
                          .copyWith(fontSize: 17, fontWeight: FontWeight.w700),
                    ),
                  ),
                  if (widget.existingRule != null)
                    TingCircleIconButton(
                      icon: LucideIcons.trash2,
                      tooltip: 'Delete Parser',
                      onTap: _deleteRule,
                    )
                  else
                    const SizedBox(width: 38),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
                children: [
                  // Basic identity
                  TingCard(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _FieldLabel('Parser Name'),
                        const SizedBox(height: 6),
                        TextField(
                          controller: _nameCtrl,
                          onChanged: (_) => setState(() {}),
                          style: TingTypography.body(c.textPrimary),
                          decoration: const InputDecoration(
                            hintText: 'e.g., Bank Mega QRIS',
                          ),
                        ),
                        const SizedBox(height: 14),
                        _FieldLabel('Source Label'),
                        const SizedBox(height: 6),
                        TextField(
                          controller: _sourceCtrl,
                          onChanged: (_) => setState(() {}),
                          style: TingTypography.body(c.textPrimary),
                          decoration: const InputDecoration(
                            hintText: 'e.g., Bank Mega, Allo Bank',
                          ),
                        ),
                        const SizedBox(height: 14),
                        _FieldLabel('Transaction Type'),
                        const SizedBox(height: 8),
                        TingSegmentedControl<CustomParserTypeMode>(
                          expand: true,
                          items: const [
                            (value: CustomParserTypeMode.auto, label: 'Auto'),
                            (
                              value: CustomParserTypeMode.expense,
                              label: 'Expense',
                            ),
                            (
                              value: CustomParserTypeMode.income,
                              label: 'Income',
                            ),
                          ],
                          selected: _typeMode,
                          onChanged: (next) =>
                              setState(() => _typeMode = next),
                        ),
                        const SizedBox(height: 14),
                        _FieldLabel('Default Currency'),
                        const SizedBox(height: 8),
                        InkWell(
                          borderRadius: BorderRadius.circular(14),
                          onTap: () async {
                            final picked = await showCurrencyPickerSheet(
                              context: context,
                              selectedCode: _defaultCurrency ?? 'Auto',
                              title: 'Rule Currency',
                              allowAuto: true,
                            );
                            if (picked != null && mounted) {
                              setState(() {
                                _defaultCurrency =
                                    picked == 'Auto' ? null : picked;
                              });
                            }
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            decoration: BoxDecoration(
                              color: c.surfaceElevated,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: c.borderSubtle),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    _defaultCurrency ?? 'Auto-detect',
                                    style: TingTypography.body(c.textPrimary),
                                  ),
                                ),
                                Icon(
                                  LucideIcons.chevronDown,
                                  size: 16,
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

                  // Builder Mode: Guided vs Regex
                  TingSegmentedControl<_BuilderMode>(
                    expand: true,
                    items: const [
                      (value: _BuilderMode.guided, label: 'Guided'),
                      (value: _BuilderMode.regex, label: 'Regex'),
                    ],
                    selected: _mode,
                    onChanged: (next) {
                      setState(() {
                        if (next == _BuilderMode.regex &&
                            _mode == _BuilderMode.guided) {
                          _regexCtrl.text = _effectivePattern;
                        }
                        _mode = next;
                      });
                    },
                  ),
                  const SizedBox(height: 14),

                  TingCard(
                    padding: const EdgeInsets.all(16),
                    child: _mode == _BuilderMode.guided
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _FieldLabel('Must Contain Keyword (Optional)'),
                              const SizedBox(height: 6),
                              TextField(
                                controller: _triggerCtrl,
                                onChanged: (_) => setState(() {}),
                                style: TingTypography.body(c.textPrimary),
                                decoration: const InputDecoration(
                                  hintText: 'e.g., Allo, Bank Mega, Transaksi',
                                ),
                              ),
                              const SizedBox(height: 14),
                              _FieldLabel('Text Right Before Amount'),
                              const SizedBox(height: 6),
                              TextField(
                                controller: _amountPrefixCtrl,
                                onChanged: (_) => setState(() {}),
                                style: TingTypography.body(c.textPrimary),
                                decoration: const InputDecoration(
                                  hintText: 'e.g., sebesar, Nominal:, Rp',
                                ),
                              ),
                              const SizedBox(height: 14),
                              _FieldLabel('Text Before Merchant (Optional)'),
                              const SizedBox(height: 6),
                              TextField(
                                controller: _merchantPrefixCtrl,
                                onChanged: (_) => setState(() {}),
                                style: TingTypography.body(c.textPrimary),
                                decoration: const InputDecoration(
                                  hintText: 'e.g., di, ke, Merchant:',
                                ),
                              ),
                            ],
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _FieldLabel('Source Filter Keyword (Optional)'),
                              const SizedBox(height: 6),
                              TextField(
                                controller: _triggerCtrl,
                                onChanged: (_) => setState(() {}),
                                style: TingTypography.body(c.textPrimary),
                                decoration: const InputDecoration(
                                  hintText: 'Only run when message contains...',
                                ),
                              ),
                              const SizedBox(height: 14),
                              _FieldLabel('Regex Pattern'),
                              const SizedBox(height: 6),
                              TextField(
                                controller: _regexCtrl,
                                onChanged: (_) => setState(() {}),
                                minLines: 3,
                                maxLines: 5,
                                style: TingTypography.monoLog(c.textPrimary),
                                decoration: const InputDecoration(
                                  hintText:
                                      r'Nominal\s+(?<amount>[0-9.,]+)\s+di\s+(?<merchant>.+)',
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                regexError ??
                                    'Use (?<amount>...) and optional (?<merchant>...) capture groups.',
                                style: TingTypography.caption(
                                  regexError != null
                                      ? c.semanticDanger
                                      : c.textMuted,
                                ),
                              ),
                            ],
                          ),
                  ),
                  const SizedBox(height: 16),

                  // Live Tester Card
                  TingCard(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              LucideIcons.flaskConical,
                              size: 15,
                              color: c.textSecondary,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              'Live Test',
                              style: TingTypography.body(
                                c.textPrimary,
                                weight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _sampleCtrl,
                          onChanged: (_) => setState(() {}),
                          minLines: 2,
                          maxLines: 5,
                          style: TingTypography.monoLog(c.textPrimary),
                          decoration: const InputDecoration(
                            hintText:
                                'Paste a real notification or email message to test...',
                          ),
                        ),
                        if (sampleText.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          _LiveTestResultBanner(
                            regexError: regexError,
                            outcome: liveOutcome,
                            matchedByCustomRule: isCustomMatch,
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),

                  TingPrimaryButton(
                    label: _saving ? 'Saving...' : 'Save Parser',
                    enabled: !_saving &&
                        _nameCtrl.text.trim().isNotEmpty &&
                        regexError == null,
                    onPressed: _saveRule,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _saveRule() async {
    final name = _nameCtrl.text.trim();
    final pattern = _effectivePattern;
    final err = CustomParserRule.validateRegex(pattern);
    if (name.isEmpty || err != null) return;

    setState(() => _saving = true);
    try {
      final draft = _buildDraftRule().copyWith(
        id: widget.existingRule?.id ?? '',
      );
      await ref.read(customParserServiceProvider).saveRule(draft);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _deleteRule() async {
    final existing = widget.existingRule;
    if (existing == null) return;
    await ref.read(customParserServiceProvider).deleteRule(existing.id);
    if (!mounted) return;
    Navigator.of(context).pop(false);
  }
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: TingTypography.caption(
        context.tingColors.textMuted,
        weight: FontWeight.w600,
      ),
    );
  }
}

class _LiveTestResultBanner extends StatelessWidget {
  const _LiveTestResultBanner({
    required this.regexError,
    required this.outcome,
    required this.matchedByCustomRule,
  });

  final String? regexError;
  final ParseOutcome? outcome;
  final bool matchedByCustomRule;

  @override
  Widget build(BuildContext context) {
    final c = context.tingColors;

    if (regexError != null) {
      return _BannerShell(
        bg: c.semanticDangerSurface,
        border: c.semanticDangerBorder,
        icon: LucideIcons.circleAlert,
        iconColor: c.semanticDanger,
        title: 'Invalid pattern',
        subtitle: regexError!,
      );
    }

    if (outcome is ParseSuccess) {
      final tx = (outcome! as ParseSuccess).transaction;
      final isExpense = tx.type == TransactionType.expense;
      return _BannerShell(
        bg: matchedByCustomRule
            ? c.semanticSafeSurface
            : c.semanticWarningSurface,
        border: matchedByCustomRule
            ? c.semanticSafeBorder
            : c.semanticWarningBorder,
        icon: matchedByCustomRule
            ? LucideIcons.circleCheck
            : LucideIcons.info,
        iconColor: matchedByCustomRule ? c.semanticSafe : c.semanticWarning,
        title: matchedByCustomRule
            ? 'Matched · ${MoneyFormatter.formatSigned(tx.amount, tx.currency, isExpense: isExpense)}'
            : 'Matched by built-in parser · ${MoneyFormatter.formatSigned(tx.amount, tx.currency, isExpense: isExpense)}',
        subtitle: '${tx.merchant} · ${tx.sourceApp}',
      );
    }

    final reason = switch (outcome) {
      ParseIgnored(:final reason) => reason,
      ParseFailed(:final reason) => reason,
      _ => 'Pattern did not match sample text yet',
    };

    return _BannerShell(
      bg: c.surfaceElevated,
      border: c.borderSubtle,
      icon: LucideIcons.circleAlert,
      iconColor: c.textMuted,
      title: 'No match yet',
      subtitle: reason,
    );
  }
}

class _BannerShell extends StatelessWidget {
  const _BannerShell({
    required this.bg,
    required this.border,
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.subtitle,
  });

  final Color bg;
  final Color border;
  final IconData icon;
  final Color iconColor;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final c = context.tingColors;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: iconColor),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TingTypography.caption(
                    c.textPrimary,
                    weight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TingTypography.caption(c.textSecondary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
