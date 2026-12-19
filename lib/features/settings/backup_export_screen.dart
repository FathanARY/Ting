import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/ting_colors.dart';
import '../../app/theme/ting_typography.dart';
import '../../app/widgets/ting_primitives.dart';
import '../../core/database/database_provider.dart';
import '../../core/services/backup_export_service.dart';
import '../ingestion/statement_importer.dart';
import 'statement_import_screen.dart';

enum _ExcelScope { all, month }

enum _BackupAction {
  none,
  savingExcel,
  sharingExcel,
  importingStatement,
  savingBackup,
  restoring,
}

/// Backup & Export screen (PRD F6):
/// - Excel (`.xlsx`) transaction report export (All or Selected Month)
/// - Full lossless local backup save & restore (Replace or Merge)
/// Clean non-technical wording throughout.
class BackupExportScreen extends ConsumerStatefulWidget {
  const BackupExportScreen({super.key});

  @override
  ConsumerState<BackupExportScreen> createState() => _BackupExportScreenState();
}

class _BackupExportScreenState extends ConsumerState<BackupExportScreen> {
  _ExcelScope _scope = _ExcelScope.all;
  late DateTime _selectedMonth;
  _BackupAction _activeAction = _BackupAction.none;

  bool get _busy => _activeAction != _BackupAction.none;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _selectedMonth = DateTime(now.year, now.month);
  }

  bool get _canStepForward {
    final now = DateTime.now();
    return _selectedMonth.year < now.year ||
        (_selectedMonth.year == now.year && _selectedMonth.month < now.month);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.tingColors;
    final allTxs =
        ref.watch(allTransactionsStreamProvider).valueOrNull ?? const [];
    final subs =
        ref.watch(subscriptionsStreamProvider).valueOrNull ?? const [];

    final filteredTxCount = _scope == _ExcelScope.all
        ? allTxs.length
        : allTxs.where((tx) {
            final local = DateTime.fromMillisecondsSinceEpoch(
              tx.timestamp,
              isUtc: true,
            ).toLocal();
            return local.year == _selectedMonth.year &&
                local.month == _selectedMonth.month;
          }).length;

    return Scaffold(
      backgroundColor: c.background,
      body: SafeArea(
        child: Column(
          children: [
            // Top bar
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
                      'Backup & Export',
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
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
                children: [
                  _SectionHeading('SPREADSHEET'),
                  const SizedBox(height: 8),
                  TingCard(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                color: c.semanticSafeSurface,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              alignment: Alignment.center,
                              child: Icon(
                                LucideIcons.fileSpreadsheet,
                                size: 19,
                                color: c.semanticSafe,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Export to Excel',
                                    style: TingTypography.body(
                                      c.textPrimary,
                                      weight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'Ready for Excel & Google Sheets (.xlsx)',
                                    style: TingTypography.caption(c.textMuted),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),

                        // Scope selector: All Transactions | Selected Month
                        TingSegmentedControl<_ExcelScope>(
                          expand: true,
                          items: const [
                            (value: _ExcelScope.all, label: 'All Transactions'),
                            (value: _ExcelScope.month, label: 'Selected Month'),
                          ],
                          selected: _scope,
                          onChanged: (next) => setState(() => _scope = next),
                        ),

                        if (_scope == _ExcelScope.month) ...[
                          const SizedBox(height: 12),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: c.surfaceElevated,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: c.borderSubtle),
                            ),
                            child: Row(
                              children: [
                                IconButton(
                                  icon: Icon(
                                    LucideIcons.chevronLeft,
                                    size: 17,
                                    color: c.textPrimary,
                                  ),
                                  visualDensity: VisualDensity.compact,
                                  onPressed: () {
                                    setState(() {
                                      _selectedMonth = DateTime(
                                        _selectedMonth.year,
                                        _selectedMonth.month - 1,
                                      );
                                    });
                                  },
                                ),
                                Expanded(
                                  child: Text(
                                    DateFormat('MMMM yyyy')
                                        .format(_selectedMonth),
                                    textAlign: TextAlign.center,
                                    style: TingTypography.body(
                                      c.textPrimary,
                                      weight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                IconButton(
                                  icon: Icon(
                                    LucideIcons.chevronRight,
                                    size: 17,
                                    color: _canStepForward
                                        ? c.textPrimary
                                        : c.textMuted.withValues(alpha: 0.35),
                                  ),
                                  visualDensity: VisualDensity.compact,
                                  onPressed: _canStepForward
                                      ? () {
                                          setState(() {
                                            _selectedMonth = DateTime(
                                              _selectedMonth.year,
                                              _selectedMonth.month + 1,
                                            );
                                          });
                                        }
                                      : null,
                                ),
                              ],
                            ),
                          ),
                        ],
                        const SizedBox(height: 12),
                        Text(
                          filteredTxCount == 1
                              ? '1 transaction ready to export'
                              : '$filteredTxCount transactions ready to export',
                          style: TingTypography.caption(c.textMuted).copyWith(
                            fontFeatures: TingTypography.tabularNums,
                          ),
                        ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            Expanded(
                              flex: 3,
                              child: TingPrimaryButton(
                                label: _activeAction ==
                                        _BackupAction.savingExcel
                                    ? 'Saving...'
                                    : 'Save Excel',
                                icon: LucideIcons.download,
                                enabled: !_busy && filteredTxCount > 0,
                                onPressed: () => _exportExcel(share: false),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              flex: 2,
                              child: SizedBox(
                                height: 52,
                                child: TextButton(
                                  onPressed: (!_busy && filteredTxCount > 0)
                                      ? () => _exportExcel(share: true)
                                      : null,
                                  style: TextButton.styleFrom(
                                    backgroundColor: c.surfaceElevated,
                                    foregroundColor: c.textPrimary,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(999),
                                      side: BorderSide(color: c.borderSubtle),
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        LucideIcons.share2,
                                        size: 16,
                                        color: filteredTxCount > 0
                                            ? c.textPrimary
                                            : c.textMuted,
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        'Share',
                                        style: TingTypography.body(
                                          filteredTxCount > 0
                                              ? c.textPrimary
                                              : c.textMuted,
                                          weight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),

                  _SectionHeading('IMPORT STATEMENT'),
                  const SizedBox(height: 8),
                  TingCard(
                    padding: EdgeInsets.zero,
                    child: _BackupActionRow(
                      icon: LucideIcons.fileUp,
                      title: 'Import Bank Statement',
                      subtitle: 'PDF, CSV, or Excel (.xlsx) with preview',
                      onTap: _busy ? null : _pickAndImportStatement,
                    ),
                  ),
                  const SizedBox(height: 24),

                  _SectionHeading('FULL BACKUP'),
                  const SizedBox(height: 8),
                  TingCard(
                    padding: EdgeInsets.zero,
                    child: Column(
                      children: [
                        _BackupActionRow(
                          icon: LucideIcons.archive,
                          title: 'Save Full Backup',
                          subtitle:
                              '${allTxs.length} transactions · ${subs.length} bills · rules & settings',
                          onTap: _busy ? null : _saveFullBackup,
                        ),
                        Divider(height: 1, indent: 58, color: c.borderSubtle),
                        _BackupActionRow(
                          icon: LucideIcons.rotateCcw,
                          title: 'Restore from Backup',
                          subtitle: 'Replace or merge from a saved backup file',
                          onTap: _busy ? null : _pickAndRestoreBackup,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Text(
                      'Backups stay on your device and never include email login credentials.',
                      style: TingTypography.caption(c.textMuted),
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

  Future<void> _exportExcel({required bool share}) async {
    setState(
      () => _activeAction =
          share ? _BackupAction.sharingExcel : _BackupAction.savingExcel,
    );
    try {
      final service = ref.read(backupExportServiceProvider);
      final result = await service.buildTransactionsExcel(
        month: _scope == _ExcelScope.month ? _selectedMonth : null,
      );
      final ok = share
          ? await service.fileHelper.shareExportFile(
              bytes: result.bytes,
              fileName: result.fileName,
              mimeType: BackupExportService.xlsxMimeType,
            )
          : await service.fileHelper.saveExportFile(
              bytes: result.bytes,
              fileName: result.fileName,
              mimeType: BackupExportService.xlsxMimeType,
            );
      if (!mounted) return;
      if (ok) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              share
                  ? 'Shared ${result.fileName}'
                  : 'Saved ${result.fileName}',
            ),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not export Excel file')),
        );
      }
    } finally {
      if (mounted) setState(() => _activeAction = _BackupAction.none);
    }
  }

  Future<void> _pickAndImportStatement() async {
    setState(() => _activeAction = _BackupAction.importingStatement);
    try {
      final importer = ref.read(statementImporterProvider);
      final picked = await importer.platform.pickStatementFile();
      if (picked == null || !mounted) return;

      final summary = await Navigator.of(context).push<StatementCommitSummary>(
        MaterialPageRoute<StatementCommitSummary>(
          builder: (_) => StatementImportScreen(file: picked),
        ),
      );
      if (summary == null || !mounted) return;

      final dupSuffix = summary.skippedDuplicatesCount > 0
          ? ' · ${summary.skippedDuplicatesCount} duplicates skipped'
          : '';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Imported ${summary.importedCount} ${summary.importedCount == 1 ? 'transaction' : 'transactions'}$dupSuffix',
          ),
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not open statement file')),
        );
      }
    } finally {
      if (mounted) setState(() => _activeAction = _BackupAction.none);
    }
  }

  Future<void> _saveFullBackup() async {
    setState(() => _activeAction = _BackupAction.savingBackup);
    try {
      final service = ref.read(backupExportServiceProvider);
      final backup = await service.buildFullBackup();
      final ok = await service.fileHelper.saveExportFile(
        bytes: backup.bytes,
        fileName: backup.fileName,
        mimeType: BackupExportService.backupMimeType,
      );
      if (!mounted) return;
      if (ok) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Backup saved (${backup.preview.transactionCount} transactions)',
            ),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not save backup file')),
        );
      }
    } finally {
      if (mounted) setState(() => _activeAction = _BackupAction.none);
    }
  }

  Future<void> _pickAndRestoreBackup() async {
    setState(() => _activeAction = _BackupAction.restoring);
    try {
      final service = ref.read(backupExportServiceProvider);
      final content = await service.fileHelper.pickBackupFileText();
      if (content == null || content.trim().isEmpty || !mounted) return;

      final BackupPreview preview;
      try {
        preview = service.inspectBackupJson(content);
      } on FormatException catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(e.message)),
          );
        }
        return;
      }

      if (!mounted) return;
      final selectedMode = await _showRestoreModeSheet(preview);
      if (selectedMode == null || !mounted) return;

      final summary = await service.restoreBackupJson(
        content,
        mode: selectedMode,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            selectedMode == BackupRestoreMode.replace
                ? 'Restored ${summary.transactions} transactions & ${summary.subscriptions} bills'
                : 'Merged ${summary.transactions} transactions & ${summary.subscriptions} bills',
          ),
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not restore backup file')),
        );
      }
    } finally {
      if (mounted) setState(() => _activeAction = _BackupAction.none);
    }
  }

  Future<BackupRestoreMode?> _showRestoreModeSheet(BackupPreview preview) {
    var mode = BackupRestoreMode.replace;
    return showModalBottomSheet<BackupRestoreMode>(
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
                    'Restore Backup',
                    style: TingTypography.screenTitle(c.textPrimary)
                        .copyWith(fontSize: 18),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${preview.transactionCount} transactions · ${preview.subscriptionCount} bills · ${preview.categoryCount} categories',
                    style: TingTypography.caption(c.textMuted).copyWith(
                      fontFeatures: TingTypography.tabularNums,
                    ),
                  ),
                  const SizedBox(height: 16),
                  _RestoreModeOption(
                    title: 'Replace all data',
                    subtitle:
                        'Clears current entries and restores this backup cleanly',
                    selected: mode == BackupRestoreMode.replace,
                    onTap: () =>
                        setModalState(() => mode = BackupRestoreMode.replace),
                  ),
                  const SizedBox(height: 10),
                  _RestoreModeOption(
                    title: 'Merge with existing',
                    subtitle:
                        'Keeps current data and adds any missing records from backup',
                    selected: mode == BackupRestoreMode.merge,
                    onTap: () =>
                        setModalState(() => mode = BackupRestoreMode.merge),
                  ),
                  const SizedBox(height: 18),
                  TingPrimaryButton(
                    label: mode == BackupRestoreMode.replace
                        ? 'Replace & Restore'
                        : 'Merge Backup',
                    onPressed: () => Navigator.of(ctx).pop(mode),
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

class _BackupActionRow extends StatelessWidget {
  const _BackupActionRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.tingColors;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: c.surfaceElevated,
                borderRadius: BorderRadius.circular(10),
              ),
              alignment: Alignment.center,
              child: Icon(icon, size: 17, color: c.textPrimary),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TingTypography.body(
                      c.textPrimary,
                      weight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TingTypography.caption(c.textMuted),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            Icon(LucideIcons.chevronRight, size: 16, color: c.textMuted),
          ],
        ),
      ),
    );
  }
}

class _RestoreModeOption extends StatelessWidget {
  const _RestoreModeOption({
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.tingColors;
    return TingCard(
      onTap: onTap,
      radius: 14,
      padding: const EdgeInsets.all(14),
      backgroundColor: selected ? c.surfaceElevated : c.surface,
      borderColor: selected ? c.primary : c.borderSubtle,
      child: Row(
        children: [
          Icon(
            selected ? LucideIcons.circleCheck : LucideIcons.circle,
            size: 18,
            color: selected ? c.primary : c.textMuted,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TingTypography.body(
                    c.textPrimary,
                    weight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TingTypography.caption(c.textMuted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
