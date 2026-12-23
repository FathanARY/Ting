import 'package:drift/drift.dart' show Value;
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
import '../../core/models/domain_enums.dart';
import '../../core/services/ingestion_pipeline.dart';
import '../../core/utils/money_formatter.dart';
import '../settings/custom_parsers_screen.dart';
import '../transactions/transaction_detail_screen.dart';
import '../transactions/widgets/quick_entry_sheet.dart';

enum RawLogsFilter {
  all('All', null),
  failed('Failed', 'failed'),
  parsed('Parsed', 'parsed'),
  duplicate('Duplicate', 'duplicate'),
  ignored('Ignored', 'ignored');

  const RawLogsFilter(this.label, this.dbStatus);
  final String label;
  final String? dbStatus;
}

final _rawLogsStreamProvider = StreamProvider<List<RawLog>>((ref) {
  return ref.watch(databaseProvider).watchRawLogs();
});

/// Raw Logs Debugger (F5) strictly matching `ting-raw-logs-clean.png`.
class RawLogsScreen extends ConsumerStatefulWidget {
  const RawLogsScreen({
    super.key,
    this.initialFilter = RawLogsFilter.all,
  });

  final RawLogsFilter initialFilter;

  @override
  ConsumerState<RawLogsScreen> createState() => _RawLogsScreenState();
}

class _RawLogsScreenState extends ConsumerState<RawLogsScreen> {
  late RawLogsFilter _filter;
  bool _reparsingAll = false;

  @override
  void initState() {
    super.initState();
    _filter = widget.initialFilter;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.tingColors;
    final allLogs = ref.watch(_rawLogsStreamProvider).valueOrNull ?? const [];
    final allTxs =
        ref.watch(allTransactionsStreamProvider).valueOrNull ?? const [];
    final txById = {for (final t in allTxs) t.id: t};
    final failedCount = allLogs.where((l) => l.status == 'failed').length;

    final visibleLogs = _filter.dbStatus == null
        ? allLogs
        : allLogs.where((l) => l.status == _filter.dbStatus).toList();

    return Scaffold(
      backgroundColor: c.background,
      body: SafeArea(
        child: Column(
          children: [
            // Header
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
                      'Raw Logs',
                      textAlign: TextAlign.center,
                      style: TingTypography.sectionTitle(c.textPrimary)
                          .copyWith(fontSize: 16),
                    ),
                  ),
                  TextButton(
                    onPressed: failedCount > 0 && !_reparsingAll
                        ? _reparseAll
                        : null,
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: Text(
                      'Re-parse All',
                      style: TingTypography.caption(
                        failedCount > 0 ? c.textSecondary : c.textMuted,
                        weight: FontWeight.w600,
                      ).copyWith(fontSize: 13),
                    ),
                  ),
                ],
              ),
            ),

            // Compact 5-pill filter bar (unclipped, horizontal scrollable on narrow widths).
            SizedBox(
              height: 38,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 20),
                children: RawLogsFilter.values.map((f) {
                  final active = f == _filter;
                  final label = f == RawLogsFilter.failed && failedCount > 0
                      ? 'Failed ($failedCount)'
                      : f.label;
                  return Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(999),
                      onTap: () => setState(() => _filter = f),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 140),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: active ? c.primary : c.surface,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: active ? c.primary : c.borderSubtle,
                          ),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          label,
                          style: TingTypography.caption(
                            active ? c.onPrimary : c.textSecondary,
                            weight:
                                active ? FontWeight.w600 : FontWeight.w500,
                          ),
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
            const SizedBox(height: 14),

            Expanded(
              child: visibleLogs.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(32),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              LucideIcons.terminal,
                              size: 28,
                              color: c.textMuted,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              'No logs here',
                              style: TingTypography.sectionTitle(c.textPrimary),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Every captured notification, email, or scan appears here for inspection.',
                              textAlign: TextAlign.center,
                              style: TingTypography.caption(c.textMuted),
                            ),
                          ],
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
                      itemCount: visibleLogs.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 12),
                      itemBuilder: (context, index) {
                        final log = visibleLogs[index];
                        final linkedTx = log.transactionId != null
                            ? txById[log.transactionId!]
                            : null;
                        return _RawLogCard(
                          log: log,
                          linkedTransaction: linkedTx,
                          onReparse: () => _reparseSingle(log),
                          onConvert: () => _convertLog(log),
                          onCreateParser: () => _createParserFromLog(log),
                          onIgnore: () => _ignoreLog(log),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _reparseAll() async {
    setState(() => _reparsingAll = true);
    final count = await ref.read(ingestionPipelineProvider).reparseAllFailed();
    if (!mounted) return;
    setState(() => _reparsingAll = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          count > 0
              ? 'Re-parsed $count ${count == 1 ? 'log' : 'logs'}'
              : 'No failed logs could be parsed yet',
        ),
      ),
    );
  }

  Future<void> _reparseSingle(RawLog log) async {
    final res = await ref.read(ingestionPipelineProvider).reparseRawLog(log);
    if (!mounted) return;
    final msg = switch (res.status) {
      RawLogStatus.parsed => 'Parsed and added to Transactions',
      RawLogStatus.duplicate => 'Matched an existing transaction',
      RawLogStatus.ignored => 'Marked as ignored (${res.errorReason ?? ''})',
      _ => res.errorReason ?? 'Still could not parse',
    };
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _convertLog(RawLog log) async {
    final created = await showQuickEntrySheet(
      context: context,
      initialSource: log.sourceApp == 'Receipt Scan' ? 'QRIS' : log.sourceApp,
      initialNote: log.rawText,
      initialTimestamp: DateTime.fromMillisecondsSinceEpoch(
        log.createdAt,
        isUtc: true,
      ).toLocal(),
      fromRawLogId: log.id,
    );
    if (created == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Converted to transaction')),
      );
    }
  }

  Future<void> _createParserFromLog(RawLog log) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => CustomParserEditorScreen(
          initialSource: log.sourceApp,
          initialSampleText: log.rawText,
        ),
      ),
    );
    if (saved == true && mounted) {
      await _reparseSingle(log);
    }
  }

  Future<void> _ignoreLog(RawLog log) async {
    await ref.read(databaseProvider).updateRawLog(
          log.id,
          RawLogsCompanion(
            status: Value(RawLogStatus.ignored.dbValue),
            errorReason: const Value('Dismissed by user'),
          ),
        );
  }
}

class _RawLogCard extends StatelessWidget {
  const _RawLogCard({
    required this.log,
    required this.linkedTransaction,
    required this.onReparse,
    required this.onConvert,
    required this.onCreateParser,
    required this.onIgnore,
  });

  final RawLog log;
  final Transaction? linkedTransaction;
  final VoidCallback onReparse;
  final VoidCallback onConvert;
  final VoidCallback onCreateParser;
  final VoidCallback onIgnore;

  @override
  Widget build(BuildContext context) {
    final c = context.tingColors;
    final status = RawLogStatus.fromDb(log.status);
    final method = CaptureMethod.fromDb(log.captureMethod);
    final microIcon = captureMethodMicroIcon(method) ?? LucideIcons.terminal;
    final formattedTime = DateFormat('d MMM HH:mm').format(
      DateTime.fromMillisecondsSinceEpoch(log.createdAt, isUtc: true).toLocal(),
    );

    final (Color pillFg, Color pillBg) = switch (status) {
      RawLogStatus.failed => (c.semanticDanger, c.semanticDangerSurface),
      RawLogStatus.parsed => (c.semanticSafe, c.semanticSafeSurface),
      RawLogStatus.duplicate => (c.semanticWarning, c.semanticWarningSurface),
      _ => (c.textSecondary, c.surfaceElevated),
    };

    return TingCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Top row: micro-icon + source + timestamp + status pill
          Row(
            children: [
              Icon(microIcon, size: 15, color: c.textSecondary),
              const SizedBox(width: 7),
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        log.sourceApp,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TingTypography.body(
                          c.textPrimary,
                          weight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '· $formattedTime',
                      style: TingTypography.caption(c.textMuted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: pillBg,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  status.label,
                  style: TingTypography.caption(
                    pillFg,
                    weight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Dark inset JetBrains Mono raw payload block
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: c.background,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: c.borderSubtle),
            ),
            child: SelectableText(
              log.rawText,
              style: TingTypography.monoLog(c.textSecondary),
            ),
          ),

          // Failed state: humanized error + Re-parse / Convert / Ignore actions
          if (status == RawLogStatus.failed) ...[
            if (log.errorReason != null && log.errorReason!.isNotEmpty) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  Icon(
                    LucideIcons.circleAlert,
                    size: 14,
                    color: c.semanticDanger,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      log.errorReason!,
                      style: TingTypography.caption(c.semanticDanger),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                InkWell(
                  borderRadius: BorderRadius.circular(999),
                  onTap: onReparse,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: c.surfaceElevated,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: c.borderSubtle),
                    ),
                    child: Text(
                      'Re-parse',
                      style: TingTypography.caption(
                        c.textPrimary,
                        weight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                InkWell(
                  borderRadius: BorderRadius.circular(999),
                  onTap: onConvert,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: c.primary,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      'Convert',
                      style: TingTypography.caption(
                        c.onPrimary,
                        weight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                InkWell(
                  borderRadius: BorderRadius.circular(999),
                  onTap: onCreateParser,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: c.surfaceElevated,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: c.borderSubtle),
                    ),
                    child: Text(
                      'Create Parser',
                      style: TingTypography.caption(
                        c.textPrimary,
                        weight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                TextButton(
                  onPressed: onIgnore,
                  child: Text(
                    'Ignore',
                    style: TingTypography.caption(c.textMuted),
                  ),
                ),
              ],
            ),
          ],

          // Parsed / Duplicate link back to the transaction
          if (linkedTransaction != null) ...[
            const SizedBox(height: 10),
            InkWell(
              onTap: () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => TransactionDetailScreen(
                      transaction: linkedTransaction!,
                    ),
                  ),
                );
              },
              child: Row(
                children: [
                  Icon(
                    LucideIcons.arrowRight,
                    size: 13,
                    color: c.textMuted,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '${linkedTransaction!.merchant} · ${MoneyFormatter.formatSigned(linkedTransaction!.amount, linkedTransaction!.currency, isExpense: linkedTransaction!.type == 'expense')}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TingTypography.caption(c.textMuted),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
