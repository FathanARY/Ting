import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/ting_colors.dart';
import '../../app/theme/ting_typography.dart';
import '../../app/widgets/currency_picker_sheet.dart';
import '../../app/widgets/ting_primitives.dart';
import '../../core/database/database_provider.dart';
import '../../core/models/currency.dart';
import '../../core/services/fx_rate_service.dart';
import '../../core/utils/money_formatter.dart';

/// Settings → Currency & Exchange Rates screen (PRD F6 & docs/DESIGN.md).
/// Allows switching Base Currency, refreshing public market FX rates on demand,
/// opting into daily auto-refresh (OFF by default), and editing protected manual rates.
class CurrencySettingsScreen extends ConsumerStatefulWidget {
  const CurrencySettingsScreen({super.key});

  @override
  ConsumerState<CurrencySettingsScreen> createState() =>
      _CurrencySettingsScreenState();
}

class _CurrencySettingsScreenState
    extends ConsumerState<CurrencySettingsScreen> {
  final _searchCtrl = TextEditingController();
  bool _refreshing = false;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.tingColors;
    final baseCurrency = ref.watch(baseCurrencyProvider);
    final baseSpec = CurrencyRegistry.of(baseCurrency);
    final fxRates = ref.watch(fxRateTableProvider);
    final autoRefresh =
        ref.watch(fxAutoRefreshEnabledProvider).valueOrNull ?? false;
    final allTxs =
        ref.watch(allTransactionsStreamProvider).valueOrNull ?? const [];
    final allSubs =
        ref.watch(subscriptionsStreamProvider).valueOrNull ?? const [];

    // Prioritize currencies actively used in transactions or subscriptions.
    final usedCodes = <String>{
      for (final tx in allTxs) CurrencyRegistry.normalizeCode(tx.currency),
      for (final sub in allSubs) CurrencyRegistry.normalizeCode(sub.currency),
    }..remove(baseCurrency);

    final query = _searchCtrl.text.trim().toLowerCase();
    final otherCurrencies = CurrencyRegistry.supported
        .where((s) => s.code != baseCurrency)
        .where((s) {
          if (query.isEmpty) return true;
          return s.code.toLowerCase().contains(query) ||
              s.name.toLowerCase().contains(query) ||
              s.symbol.toLowerCase().contains(query);
        })
        .toList()
      ..sort((a, b) {
        final aUsed = usedCodes.contains(a.code) ? 0 : 1;
        final bUsed = usedCodes.contains(b.code) ? 0 : 1;
        if (aUsed != bUsed) return aUsed.compareTo(bUsed);
        final aManual = fxRates.isPairManuallyOverridden(
          currency: a.code,
          baseCurrency: baseCurrency,
        )
            ? 0
            : 1;
        final bManual = fxRates.isPairManuallyOverridden(
          currency: b.code,
          baseCurrency: baseCurrency,
        )
            ? 0
            : 1;
        if (aManual != bManual) return aManual.compareTo(bManual);
        return CurrencyRegistry.supported
            .indexOf(a)
            .compareTo(CurrencyRegistry.supported.indexOf(b));
      });

    final syncLabel = fxRates.lastSyncedAtMs != null
        ? 'Updated ${DateFormat('d MMM · HH:mm').format(DateTime.fromMillisecondsSinceEpoch(fxRates.lastSyncedAtMs!, isUtc: true).toLocal())}'
        : 'Using offline baseline rates';

    return Scaffold(
      backgroundColor: c.background,
      body: SafeArea(
        child: Column(
          children: [
            // Header
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
              child: Row(
                children: [
                  TingCircleIconButton(
                    icon: LucideIcons.chevronLeft,
                    onTap: () => Navigator.of(context).pop(),
                  ),
                  Expanded(
                    child: Text(
                      'Currency & Rates',
                      textAlign: TextAlign.center,
                      style: TingTypography.sectionTitle(c.textPrimary)
                          .copyWith(fontSize: 17, fontWeight: FontWeight.w700),
                    ),
                  ),
                  const SizedBox(width: 38),
                ],
              ),
            ),

            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 6, 20, 32),
                children: [
                  // 1. BASE CURRENCY section
                  _SectionHeading('BASE CURRENCY'),
                  const SizedBox(height: 8),
                  TingCard(
                    onTap: () => _pickBaseCurrency(baseCurrency),
                    child: Row(
                      children: [
                        CurrencyCodeBadge(code: baseSpec.code, active: true),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                baseSpec.name,
                                style: TingTypography.body(
                                  c.textPrimary,
                                  weight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Dashboard, budget & charts display in ${baseSpec.code}',
                                style: TingTypography.caption(c.textMuted),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Icon(
                          LucideIcons.chevronRight,
                          size: 16,
                          color: c.textMuted,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 22),

                  // 2. EXCHANGE RATE SYNC section
                  _SectionHeading('EXCHANGE RATES'),
                  const SizedBox(height: 8),
                  TingCard(
                    padding: EdgeInsets.zero,
                    child: Column(
                      children: [
                        Padding(
                          padding: const EdgeInsets.all(16),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Market Rates',
                                      style: TingTypography.body(
                                        c.textPrimary,
                                        weight: FontWeight.w600,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      syncLabel,
                                      style: TingTypography.caption(c.textMuted)
                                          .copyWith(
                                        fontFeatures: TingTypography.tabularNums,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 10),
                              InkWell(
                                borderRadius: BorderRadius.circular(999),
                                onTap: _refreshing ? null : _refreshRatesNow,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    color: c.primary,
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (_refreshing)
                                        SizedBox(
                                          width: 13,
                                          height: 13,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: c.onPrimary,
                                          ),
                                        )
                                      else
                                        Icon(
                                          LucideIcons.refreshCw,
                                          size: 13,
                                          color: c.onPrimary,
                                        ),
                                      const SizedBox(width: 6),
                                      Text(
                                        _refreshing ? 'Refreshing' : 'Refresh',
                                        style: TingTypography.caption(
                                          c.onPrimary,
                                          weight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Divider(height: 1, color: c.borderSubtle),
                        InkWell(
                          onTap: () => ref
                              .read(fxRateServiceProvider)
                              .setAutoRefreshEnabled(!autoRefresh),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 12,
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Auto-refresh daily',
                                        style: TingTypography.body(
                                          c.textPrimary,
                                          weight: FontWeight.w500,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        'Downloads public rates once a day · zero user data sent',
                                        style:
                                            TingTypography.caption(c.textMuted),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Switch(
                                  value: autoRefresh,
                                  onChanged: (val) => ref
                                      .read(fxRateServiceProvider)
                                      .setAutoRefreshEnabled(val),
                                  activeTrackColor: c.semanticSafe,
                                  activeThumbColor: const Color(0xFFF4F6F8),
                                  inactiveTrackColor: c.surfaceElevated,
                                  inactiveThumbColor: c.textMuted,
                                  trackOutlineColor:
                                      const WidgetStatePropertyAll(
                                    Colors.transparent,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),

                  // Search filter for rates list
                  TextField(
                    controller: _searchCtrl,
                    onChanged: (_) => setState(() {}),
                    style: TingTypography.body(c.textPrimary),
                    decoration: InputDecoration(
                      hintText: 'Filter rates (e.g. USD, SGD, JPY)...',
                      prefixIcon: Icon(
                        LucideIcons.search,
                        size: 17,
                        color: c.textMuted,
                      ),
                      suffixIcon: query.isNotEmpty
                          ? IconButton(
                              icon: Icon(
                                LucideIcons.x,
                                size: 15,
                                color: c.textMuted,
                              ),
                              onPressed: () {
                                _searchCtrl.clear();
                                setState(() {});
                              },
                            )
                          : null,
                    ),
                  ),
                  const SizedBox(height: 12),

                  // 3. Per-currency rate list (tap to override manually)
                  TingCard(
                    padding: EdgeInsets.zero,
                    child: Column(
                      children: [
                        for (var i = 0; i < otherCurrencies.length; i++) ...[
                          if (i > 0)
                            Divider(
                              height: 1,
                              indent: 70,
                              color: c.borderSubtle,
                            ),
                          _ExchangeRateRow(
                            spec: otherCurrencies[i],
                            baseCurrency: baseCurrency,
                            rate: fxRates.exchangeRate(
                              fromCurrency: otherCurrencies[i].code,
                              toCurrency: baseCurrency,
                            ),
                            isManual: fxRates.isPairManuallyOverridden(
                              currency: otherCurrencies[i].code,
                              baseCurrency: baseCurrency,
                            ),
                            isUsed: usedCodes.contains(otherCurrencies[i].code),
                            onTap: () => _editRateSheet(
                              spec: otherCurrencies[i],
                              baseCurrency: baseCurrency,
                              fxRates: fxRates,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _pickBaseCurrency(String current) async {
    final picked = await showCurrencyPickerSheet(
      context: context,
      selectedCode: current,
      title: 'Base Currency',
      subtitle: 'Dashboard, budget, and charts convert to this currency.',
    );
    if (picked != null && picked != current) {
      await ref.read(fxRateServiceProvider).setBaseCurrency(picked);
    }
  }

  Future<void> _refreshRatesNow() async {
    setState(() => _refreshing = true);
    final res = await ref.read(fxRateServiceProvider).refreshMarketRates();
    if (!mounted) return;
    setState(() => _refreshing = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          res.success
              ? 'Updated ${res.updatedCount} exchange rates'
              : 'Could not refresh rates — keeping local rates',
        ),
      ),
    );
  }

  Future<void> _editRateSheet({
    required CurrencySpec spec,
    required String baseCurrency,
    required FxRateTable fxRates,
  }) async {
    final currentRate = fxRates.exchangeRate(
      fromCurrency: spec.code,
      toCurrency: baseCurrency,
    );
    final isManual = fxRates.isPairManuallyOverridden(
      currency: spec.code,
      baseCurrency: baseCurrency,
    );
    final initialText = currentRate >= 100
        ? currentRate.toStringAsFixed(2).replaceAll(RegExp(r'\.?0+$'), '')
        : currentRate.toStringAsFixed(6).replaceAll(RegExp(r'\.?0+$'), '');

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
                  '1 ${spec.code} in $baseCurrency',
                  style: TingTypography.screenTitle(c.textPrimary)
                      .copyWith(fontSize: 18),
                ),
                const SizedBox(height: 6),
                Text(
                  'Manual rates stay pinned and are never overwritten by market refreshes.',
                  style: TingTypography.caption(c.textMuted),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: ctrl,
                  autofocus: true,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  style: TingTypography.sectionTitle(c.textPrimary).copyWith(
                    fontFeatures: TingTypography.tabularNums,
                  ),
                  decoration: InputDecoration(
                    prefixText: '1 ${spec.code} = ',
                    prefixStyle: TingTypography.body(c.textMuted),
                    suffixText: baseCurrency,
                    suffixStyle: TingTypography.body(c.textMuted),
                  ),
                ),
                const SizedBox(height: 16),
                TingPrimaryButton(
                  label: 'Save Custom Rate',
                  onPressed: () async {
                    final clean = ctrl.text.trim().replaceAll(',', '.');
                    final parsed = double.tryParse(clean);
                    if (parsed != null && parsed > 0 && parsed.isFinite) {
                      await ref.read(fxRateServiceProvider).setManualRateOverride(
                            currency: spec.code,
                            baseCurrency: baseCurrency,
                            rateInBase: parsed,
                          );
                    }
                    if (ctx.mounted) Navigator.of(ctx).pop();
                  },
                ),
                if (isManual) ...[
                  const SizedBox(height: 8),
                  Center(
                    child: TextButton(
                      onPressed: () async {
                        await ref
                            .read(fxRateServiceProvider)
                            .clearManualRateOverride(
                              currency: spec.code,
                              baseCurrency: baseCurrency,
                            );
                        if (ctx.mounted) Navigator.of(ctx).pop();
                      },
                      child: Text(
                        'Reset to Market Rate',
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
}

class _ExchangeRateRow extends StatelessWidget {
  const _ExchangeRateRow({
    required this.spec,
    required this.baseCurrency,
    required this.rate,
    required this.isManual,
    required this.isUsed,
    required this.onTap,
  });

  final CurrencySpec spec;
  final String baseCurrency;
  final double rate;
  final bool isManual;
  final bool isUsed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.tingColors;
    final baseSpec = CurrencyRegistry.of(baseCurrency);
    final rateText =
        '${baseSpec.prefixWithSpacing}${MoneyFormatter.formatRate(rate)}';

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            CurrencyCodeBadge(code: spec.code, compact: true),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          spec.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TingTypography.body(
                            c.textPrimary,
                            weight: FontWeight.w500,
                          ),
                        ),
                      ),
                      if (isManual) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: c.surfaceElevated,
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: c.borderStrong),
                          ),
                          child: Text(
                            'Custom',
                            style: TingTypography.caption(
                              c.textSecondary,
                              weight: FontWeight.w600,
                            ).copyWith(fontSize: 10),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    isUsed ? '1 ${spec.code} · Active in ledger' : '1 ${spec.code}',
                    style: TingTypography.caption(c.textMuted),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              rateText,
              style: TingTypography.body(
                c.textPrimary,
                weight: FontWeight.w600,
              ).copyWith(fontFeatures: TingTypography.tabularNums),
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.tingColors;
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Text(
        text,
        style: TingTypography.caption(c.textMuted, weight: FontWeight.w600)
            .copyWith(letterSpacing: 0.8, fontSize: 11),
      ),
    );
  }
}
