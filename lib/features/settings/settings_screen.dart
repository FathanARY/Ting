import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/ting_colors.dart';
import '../../app/theme/ting_typography.dart';
import '../../app/widgets/ting_primitives.dart';
import '../../core/database/database_provider.dart';
import '../../core/database/default_seeds.dart';
import '../../core/models/currency.dart';
import '../../core/models/domain_enums.dart';
import '../../core/models/raw_input.dart';
import '../../core/services/background_worker.dart';
import '../../core/services/custom_parser_service.dart';
import '../../core/services/fx_rate_service.dart';
import '../../core/services/ingestion_pipeline.dart';
import '../../core/services/sample_data_service.dart';
import '../../core/services/transaction_alert_service.dart';
import '../../core/utils/money_formatter.dart';
import '../categories/categories_rules_screen.dart';
import '../ingestion/android_notif_bridge.dart';
import '../ingestion/android_notif_catalog.dart';
import '../ingestion/email_ingestor.dart';
import '../ingestion/email_models.dart';
import '../raw_logs/raw_logs_screen.dart';
import 'backup_export_screen.dart';
import 'currency_settings_screen.dart';
import 'custom_parsers_screen.dart';
import 'email_sync_screen.dart';
import 'ios_quick_capture_screen.dart';
import 'notification_capture_screen.dart';
import 'widgets/owner_name_sheet.dart';

/// Settings & Phase 1 Controls screen matching `ting-settings-clean.png`.
/// Includes Monthly Budget, Appearance (OLED Dark/Light/System), Categories & Rules,
/// Raw Logs, Capture Simulator, and Sample Data controls.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.tingColors;
    final ownerProfile = ref.watch(ownerProfileProvider);
    final baseCurrency = ref.watch(baseCurrencyProvider);
    final budget = ref.watch(monthlyBudgetInBaseCurrencyProvider);
    final reminderTime =
        ref.watch(reminderTimeConfigProvider).valueOrNull ?? '09:00';
    final txAlertsEnabled =
        ref.watch(transactionAlertsEnabledProvider).valueOrNull ?? true;
    final themeMode =
        ref.watch(themeModeConfigProvider).valueOrNull ?? ThemeMode.dark;
    final failedCount = ref.watch(failedRawLogCountProvider).valueOrNull ?? 0;
    final customParsersCount =
        ref.watch(customParserRulesStreamProvider).valueOrNull?.length ?? 0;
    final notifEnabled =
        ref.watch(androidNotifAccessProvider).valueOrNull ?? false;
    final emailAccount = ref.watch(emailAccountStateProvider).valueOrNull ??
        const EmailAccountState();
    final allowedPackages = ref.watch(allowedPackagesStreamProvider).valueOrNull ??
        AndroidNotifCatalog.defaultAllowedPackages;
    final customApps =
        ref.watch(customNotifAppsStreamProvider).valueOrNull ?? const [];
    final activeCuratedCount = AndroidNotifCatalog.curatedApps
        .where((app) => app.packageIds.any(allowedPackages.contains))
        .length;
    final activeCustomCount = customApps
        .where((app) => allowedPackages.contains(app.packageName))
        .length;
    final activeAppsCount = activeCuratedCount + activeCustomCount;
    final isIos = !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
    final isAndroid =
        !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

    final themeLabel = switch (themeMode) {
      ThemeMode.dark => 'Dark',
      ThemeMode.light => 'Light',
      ThemeMode.system => 'System',
    };

    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 112),
        children: [
          Text(
            'Settings',
            style: TingTypography.screenTitle(c.textPrimary),
          ),
          const SizedBox(height: 20),

          // ACCOUNT OWNER section (local-only identity for recipient/self-transfer detection)
          _SectionLabel('ACCOUNT'),
          const SizedBox(height: 8),
          TingCard(
            padding: EdgeInsets.zero,
            child: _SettingsRow(
              icon: LucideIcons.user,
              title: 'Your Name',
              subtitle: ownerProfile.isConfigured
                  ? (ownerProfile.aliases.isNotEmpty
                      ? '${ownerProfile.aliases.length} ${ownerProfile.aliases.length == 1 ? 'alias' : 'aliases'}'
                      : 'Matches transfers to you')
                  : 'Detect incoming & self-transfers',
              trailing: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 148),
                child: Text(
                  ownerProfile.allNames.isNotEmpty
                      ? ownerProfile.allNames.first
                      : 'Not set',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                  style: TingTypography.body(
                    ownerProfile.allNames.isNotEmpty
                        ? c.textPrimary
                        : c.textMuted,
                    weight: FontWeight.w600,
                  ),
                ),
              ),
              onTap: () =>
                  showOwnerProfileEditorSheet(context, ref, ownerProfile),
            ),
          ),
          const SizedBox(height: 22),

          // CAPTURE section — adapts cleanly to Android vs iOS (PRD F6).
          _SectionLabel('CAPTURE'),
          const SizedBox(height: 8),
          TingCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                if (!isIos) ...[
                  _SettingsRow(
                    icon: LucideIcons.zap,
                    title: 'Notifications',
                    trailing: _StatusDotLabel(
                      label: notifEnabled ? 'Active' : 'Setup',
                      color: notifEnabled ? c.semanticSafe : c.semanticWarning,
                    ),
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const NotificationCaptureScreen(),
                        ),
                      );
                    },
                  ),
                  Divider(height: 1, indent: 58, color: c.borderSubtle),
                  _SettingsRow(
                    icon: LucideIcons.layoutGrid,
                    title: 'Allowed Apps',
                    subtitle: activeAppsCount == 0
                        ? 'None selected'
                        : '$activeAppsCount active',
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const NotificationCaptureScreen(),
                        ),
                      );
                    },
                  ),
                  Divider(height: 1, indent: 58, color: c.borderSubtle),
                ],
                _SettingsRow(
                  icon: LucideIcons.mail,
                  title: 'Email Sync',
                  subtitle: emailAccount.isConnected
                      ? emailAccount.emailAddress
                      : 'Gmail & IMAP',
                  trailing: _StatusDotLabel(
                    label: emailAccount.isConnected ? 'Active' : 'Setup',
                    color: emailAccount.isConnected
                        ? c.semanticSafe
                        : c.textMuted,
                  ),
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const EmailSyncScreen(),
                      ),
                    );
                  },
                ),
                if (!isAndroid) ...[
                  Divider(height: 1, indent: 58, color: c.borderSubtle),
                  _SettingsRow(
                    icon: LucideIcons.sparkles,
                    title: 'Shortcuts & Back Tap',
                    trailing: _StatusDotLabel(
                      label: 'Ready',
                      color: c.semanticSafe,
                    ),
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const IosQuickCaptureScreen(),
                        ),
                      );
                    },
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 22),

          // BUDGET & REMINDERS section
          _SectionLabel('BUDGET & REMINDERS'),
          const SizedBox(height: 8),
          TingCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                _SettingsRow(
                  icon: LucideIcons.coins,
                  title: 'Currency & Rates',
                  subtitle: CurrencyRegistry.of(baseCurrency).name,
                  trailing: Text(
                    baseCurrency,
                    style: TingTypography.body(
                      c.textPrimary,
                      weight: FontWeight.w600,
                    ).copyWith(fontFeatures: TingTypography.tabularNums),
                  ),
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const CurrencySettingsScreen(),
                      ),
                    );
                  },
                ),
                Divider(height: 1, indent: 58, color: c.borderSubtle),
                _SettingsRow(
                  icon: LucideIcons.target,
                  title: 'Monthly Budget',
                  trailing: Text(
                    budget > 0
                        ? MoneyFormatter.format(budget, baseCurrency)
                        : 'Not set',
                    style: TingTypography.body(
                      budget > 0 ? c.textPrimary : c.textMuted,
                      weight: FontWeight.w600,
                    ).copyWith(fontFeatures: TingTypography.tabularNums),
                  ),
                  onTap: () => _editBudget(context, ref, budget, baseCurrency),
                ),
                Divider(height: 1, indent: 58, color: c.borderSubtle),
                _SettingsRow(
                  icon: LucideIcons.bell,
                  title: 'Bill Reminders',
                  subtitle: '3 days before',
                  trailing: Text(
                    reminderTime,
                    style: TingTypography.body(c.textMuted).copyWith(
                      fontFeatures: TingTypography.tabularNums,
                    ),
                  ),
                  onTap: () => _pickReminderTime(context, ref, reminderTime),
                ),
                Divider(height: 1, indent: 58, color: c.borderSubtle),
                _SettingsRow(
                  icon: LucideIcons.bellRing,
                  title: 'Transaction Alerts',
                  subtitle: 'Notify on new expense or income',
                  showChevron: false,
                  trailing: Switch(
                    value: txAlertsEnabled,
                    onChanged: (enabled) => ref
                        .read(transactionAlertServiceProvider)
                        .setEnabled(enabled),
                    activeTrackColor: c.semanticSafe,
                    activeThumbColor: const Color(0xFFF4F6F8),
                    inactiveTrackColor: c.surfaceElevated,
                    inactiveThumbColor: c.textMuted,
                    trackOutlineColor:
                        const WidgetStatePropertyAll(Colors.transparent),
                  ),
                  onTap: () => ref
                      .read(transactionAlertServiceProvider)
                      .setEnabled(!txAlertsEnabled),
                ),
              ],
            ),
          ),
          const SizedBox(height: 22),

          // DATA section
          _SectionLabel('DATA'),
          const SizedBox(height: 8),
          TingCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                _SettingsRow(
                  icon: LucideIcons.layers,
                  title: 'Categories & Rules',
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const CategoriesRulesScreen(),
                      ),
                    );
                  },
                ),
                Divider(height: 1, indent: 58, color: c.borderSubtle),
                _SettingsRow(
                  icon: LucideIcons.code,
                  title: 'Custom Parsers',
                  subtitle: customParsersCount > 0
                      ? '$customParsersCount custom ${customParsersCount == 1 ? 'rule' : 'rules'}'
                      : 'Unsupported bank formats',
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const CustomParsersScreen(),
                      ),
                    );
                  },
                ),
                Divider(height: 1, indent: 58, color: c.borderSubtle),
                _SettingsRow(
                  icon: LucideIcons.terminal,
                  title: 'Raw Logs',
                  trailing: failedCount > 0
                      ? Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: c.semanticDangerSurface,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            '$failedCount',
                            style: TingTypography.caption(
                              c.semanticDanger,
                              weight: FontWeight.w700,
                            ),
                          ),
                        )
                      : null,
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => RawLogsScreen(
                          initialFilter: failedCount > 0
                              ? RawLogsFilter.failed
                              : RawLogsFilter.all,
                        ),
                      ),
                    );
                  },
                ),
                Divider(height: 1, indent: 58, color: c.borderSubtle),
                _SettingsRow(
                  icon: LucideIcons.download,
                  title: 'Backup & Export',
                  subtitle: 'Excel & full backup',
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const BackupExportScreen(),
                      ),
                    );
                  },
                ),
                Divider(height: 1, indent: 58, color: c.borderSubtle),
                _SettingsRow(
                  icon: LucideIcons.moon,
                  title: 'Appearance',
                  trailing: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: c.surfaceElevated,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: c.borderSubtle),
                    ),
                    child: Text(
                      themeLabel,
                      style: TingTypography.caption(c.textPrimary),
                    ),
                  ),
                  onTap: () => _pickThemeMode(context, ref, themeMode),
                ),
              ],
            ),
          ),
          const SizedBox(height: 22),

          // TEST & SIMULATOR section (Phase 1 verification tools per Q4)
          _SectionLabel('SIMULATOR & SAMPLE DATA'),
          const SizedBox(height: 8),
          TingCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                _SettingsRow(
                  icon: LucideIcons.flaskConical,
                  title: 'Simulate Capture',
                  subtitle: 'Test bank, e-wallet, or OTP parsing',
                  onTap: () => _openSimulateCaptureSheet(context, ref),
                ),
                Divider(height: 1, indent: 58, color: c.borderSubtle),
                _SettingsRow(
                  icon: LucideIcons.sparkles,
                  title: 'Load Sample Data',
                  subtitle: 'Populate realistic Indonesian ledger',
                  onTap: () async {
                    await ref.read(sampleDataServiceProvider).loadSampleData();
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Sample transactions & logs loaded'),
                        ),
                      );
                    }
                  },
                ),
                Divider(height: 1, indent: 58, color: c.borderSubtle),
                _SettingsRow(
                  icon: LucideIcons.trash2,
                  iconColor: c.semanticDanger,
                  title: 'Clear All Transactions',
                  titleColor: c.semanticDanger,
                  subtitle: 'Keeps categories & keyword rules',
                  showChevron: false,
                  onTap: () => _confirmClearData(context, ref),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _pickReminderTime(
    BuildContext context,
    WidgetRef ref,
    String currentHHmm,
  ) async {
    final parts = currentHHmm.split(':');
    final initial = TimeOfDay(
      hour: parts.isNotEmpty ? (int.tryParse(parts[0]) ?? 9).clamp(0, 23) : 9,
      minute: parts.length > 1 ? (int.tryParse(parts[1]) ?? 0).clamp(0, 59) : 0,
    );
    final picked = await showTimePicker(
      context: context,
      initialTime: initial,
    );
    if (picked == null) return;
    final formatted =
        '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
    await ref
        .read(databaseProvider)
        .setConfig(AppConfigKeys.reminderTime, formatted);
    await BackgroundWorker.scheduleDailyReminders(formatted);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Daily bill reminders set to $formatted')),
      );
    }
  }

  Future<void> _editBudget(
    BuildContext context,
    WidgetRef ref,
    int currentBudget,
    String currency,
  ) async {
    final spec = CurrencyRegistry.of(currency);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => TingTextControllerHost(
        initialTexts: [MoneyFormatter.formatInputInitial(currentBudget, currency)],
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
                  'Monthly Budget (${spec.code})',
                  style: TingTypography.screenTitle(c.textPrimary)
                      .copyWith(fontSize: 18),
                ),
                const SizedBox(height: 6),
                Text(
                  'Monthly cap in ${spec.name} (0 to disable).',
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
                    hintText: spec.hasDecimals ? '500.00' : '6000000',
                  ),
                ),
                const SizedBox(height: 16),
                TingPrimaryButton(
                  label: 'Save Budget',
                  onPressed: () async {
                    final parsed =
                        MoneyFormatter.parseInputToMinor(ctrl.text, currency) ??
                            0;
                    await ref.read(fxRateServiceProvider).setMonthlyBudget(
                          amountMinor: parsed,
                          currency: currency,
                        );
                    if (ctx.mounted) Navigator.of(ctx).pop();
                  },
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _pickThemeMode(
    BuildContext context,
    WidgetRef ref,
    ThemeMode current,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      builder: (ctx) {
        final c = ctx.tingColors;
        final options = [
          (mode: ThemeMode.dark, value: 'dark', label: 'Dark'),
          (mode: ThemeMode.light, value: 'light', label: 'Light'),
          (mode: ThemeMode.system, value: 'system', label: 'System Default'),
        ];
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
                  'Appearance',
                  style: TingTypography.screenTitle(c.textPrimary)
                      .copyWith(fontSize: 18),
                ),
                const SizedBox(height: 12),
                for (final opt in options)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      opt.label,
                      style: TingTypography.body(c.textPrimary),
                    ),
                    trailing: opt.mode == current
                        ? Icon(LucideIcons.check, size: 18, color: c.primary)
                        : null,
                    onTap: () async {
                      await ref
                          .read(databaseProvider)
                          .setConfig(AppConfigKeys.themeMode, opt.value);
                      if (ctx.mounted) Navigator.of(ctx).pop();
                    },
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _openSimulateCaptureSheet(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final presets = [
      (
        label: 'myBCA QRIS',
        source: 'BCA',
        method: CaptureMethod.androidNotif,
        text:
            'myBCA: Pembayaran QRIS sebesar Rp 42.000 di KOPI KENANGAN berhasil.',
      ),
      (
        label: 'blu Digital',
        source: 'blu',
        method: CaptureMethod.androidNotif,
        text:
            'blu: Pembayaran QRIS Rp 65.000 di STARBUCKS GRAND INDONESIA berhasil dari bluAccount.',
      ),
      (
        label: 'Bank Jago',
        source: 'Bank Jago',
        method: CaptureMethod.androidNotif,
        text:
            'Jago: Kamu bayar Rp 35.000 ke FORE COFFEE pakai Kantong Jajan.',
      ),
      (
        label: 'GoPay Ride',
        source: 'GoPay',
        method: CaptureMethod.androidNotif,
        text: 'GoPay: Pembayaran Rp 29.000 ke GoRide - Senayan berhasil.',
      ),
      (
        label: 'OpenAI USD',
        source: 'OpenAI',
        method: CaptureMethod.email,
        text: 'Your receipt from OpenAI: You paid \$20.00 for ChatGPT Plus.',
      ),
      (
        label: 'OTP (Ignored)',
        source: 'BCA',
        method: CaptureMethod.androidNotif,
        text: 'BCA: Kode OTP Anda 482910. JANGAN BERIKAN kepada siapapun.',
      ),
      (
        label: 'No Amount (Failed)',
        source: 'Bank Jago',
        method: CaptureMethod.androidNotif,
        text:
            'Jago: Transaksi Kantong Jajan selesai. Cek aplikasi untuk detail.',
      ),
    ];

    var source = presets.first.source;
    var method = presets.first.method;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => TingTextControllerHost(
        initialTexts: [presets.first.text],
        builder: (ctx, controllers) {
          final textCtrl = controllers.first;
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
                      'Simulate Capture',
                      style: TingTypography.screenTitle(c.textPrimary)
                          .copyWith(fontSize: 18),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Runs a raw notification or email through Ting!\'s parser, deduplicator, and auto-categorizer.',
                      style: TingTypography.caption(c.textMuted),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: presets.map((p) {
                        return InkWell(
                          borderRadius: BorderRadius.circular(999),
                          onTap: () {
                            setModalState(() {
                              source = p.source;
                              method = p.method;
                              textCtrl.text = p.text;
                            });
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: c.surfaceElevated,
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(color: c.borderSubtle),
                            ),
                            child: Text(
                              p.label,
                              style: TingTypography.caption(c.textPrimary),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: textCtrl,
                      maxLines: 3,
                      style: TingTypography.monoLog(c.textPrimary),
                      decoration: const InputDecoration(
                        hintText: 'Paste Indonesian bank notification text...',
                      ),
                    ),
                    const SizedBox(height: 14),
                    TingPrimaryButton(
                      label: 'Run Through Pipeline',
                      onPressed: () async {
                        final rawText = textCtrl.text.trim();
                        if (rawText.isEmpty) return;
                        final res =
                            await ref.read(ingestionPipelineProvider).ingest(
                                  RawInput(
                                    sourceApp: source,
                                    rawText: rawText,
                                    timestamp: DateTime.now(),
                                    captureMethod: method,
                                  ),
                                );
                        if (ctx.mounted) Navigator.of(ctx).pop();
                        if (context.mounted) {
                          final msg = switch (res.status) {
                            RawLogStatus.parsed =>
                              'Parsed & saved to Transactions',
                            RawLogStatus.duplicate => res.wasTier2Merged
                                ? 'Duplicate detected & merged (within ±5 min)'
                                : 'Exact duplicate skipped',
                            RawLogStatus.ignored =>
                              'Ignored (${res.errorReason ?? 'non-financial'})',
                            _ =>
                              'Failed (${res.errorReason ?? 'logged in Raw Logs'})',
                          };
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text(msg)),
                          );
                        }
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

  Future<void> _confirmClearData(BuildContext context, WidgetRef ref) async {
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
          'Clear all transactions?',
          style: TingTypography.sectionTitle(c.textPrimary),
        ),
        content: Text(
          'Removes all transactions and raw logs. Your categories and keyword rules stay intact.',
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
              'Clear',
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
      await ref.read(sampleDataServiceProvider).clearAllData();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Transactions & raw logs cleared')),
        );
      }
    }
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);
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

class _StatusDotLabel extends StatelessWidget {
  const _StatusDotLabel({
    required this.label,
    required this.color,
  });

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: TingTypography.caption(color, weight: FontWeight.w600),
        ),
      ],
    );
  }
}

class _SettingsRow extends StatelessWidget {
  const _SettingsRow({
    required this.icon,
    required this.title,
    this.subtitle,
    this.trailing,
    this.iconColor,
    this.titleColor,
    this.showChevron = true,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final Color? iconColor;
  final Color? titleColor;
  final bool showChevron;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.tingColors;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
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
              child: Icon(
                icon,
                size: 17,
                color: iconColor ?? c.textPrimary,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TingTypography.body(
                      titleColor ?? c.textPrimary,
                      weight: FontWeight.w600,
                    ),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TingTypography.caption(c.textMuted),
                    ),
                  ],
                ],
              ),
            ),
            if (trailing != null) ...[
              const SizedBox(width: 8),
              trailing!,
            ],
            if (showChevron) ...[
              const SizedBox(width: 6),
              Icon(
                LucideIcons.chevronRight,
                size: 16,
                color: c.textMuted,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
