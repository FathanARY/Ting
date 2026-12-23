import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';

import '../../core/database/database_provider.dart';
import '../../core/database/default_seeds.dart';
import '../../core/models/domain_enums.dart';
import '../../core/services/background_worker.dart';
import '../../core/services/fx_rate_service.dart';
import '../../core/services/reminder_service.dart';
import '../../core/services/transaction_alert_service.dart';
import '../../core/utils/money_formatter.dart';
import '../../features/dashboard/dashboard_screen.dart';
import '../../features/ingestion/android_notif_bridge.dart';
import '../../features/ingestion/email_ingestor.dart';
import '../../features/ingestion/ios_shortcut_bridge.dart';
import '../../features/ingestion/share_ocr_ingestor.dart';
import '../../features/raw_logs/raw_logs_screen.dart';
import '../../features/settings/settings_screen.dart';
import '../../features/settings/widgets/owner_name_sheet.dart';
import '../../features/subscriptions/subscriptions_screen.dart';
import '../../features/transactions/transaction_detail_screen.dart';
import '../../features/transactions/transactions_screen.dart';
import '../../features/transactions/widgets/quick_entry_sheet.dart';
import '../theme/ting_colors.dart';
import 'floating_bottom_dock.dart';

/// Root tabbed shell hosting the 4 main screens and the Floating 5-Slot Bottom Dock.
class TingShell extends ConsumerStatefulWidget {
  const TingShell({super.key});

  @override
  ConsumerState<TingShell> createState() => _TingShellState();
}

class _TingShellState extends ConsumerState<TingShell>
    with WidgetsBindingObserver {
  int _tabIndex = 0;
  StreamSubscription<List<SharedMediaFile>>? _shareSub;
  bool _ownerPromptChecked = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      try {
        ref.read(androidNotifBridgeProvider).initialize();
        ref.read(iosShortcutBridgeProvider).initialize();
        final reminders = ref.read(reminderServiceProvider);
        await reminders.initialize();
        await ref
            .read(transactionAlertServiceProvider)
            .ensurePermissionsIfEnabled();
        final reminderTime =
            await ref.read(databaseProvider).getConfig('reminder_time') ??
                '09:00';
        await BackgroundWorker.scheduleDailyReminders(reminderTime);
        ref.read(emailIngestorProvider).syncIfStale();
        ref.read(fxRateServiceProvider).maybeAutoRefreshIfEnabled();
        _initShareSheetListener();
      } catch (_) {
        // Never allow background/platform setup issues to block onboarding UI.
      }
      await _maybePromptOwnerName();
    });
  }

  Future<void> _maybePromptOwnerName() async {
    if (_ownerPromptChecked || !mounted) return;
    _ownerPromptChecked = true;
    final db = ref.read(databaseProvider);
    final results = await Future.wait<String?>([
      db.getConfig(AppConfigKeys.ownerNamePrompted),
      db.getConfig(AppConfigKeys.ownerName),
    ]);
    final prompted = results[0];
    final existingName = results[1];
    if (!mounted) return;
    if (prompted != 'true' &&
        (existingName == null || existingName.trim().isEmpty)) {
      await showOwnerNameOnboardingSheet(context, ref);
    }
  }

  void _initShareSheetListener() {
    if (kIsWeb ||
        WidgetsBinding.instance is! WidgetsFlutterBinding ||
        (defaultTargetPlatform != TargetPlatform.android &&
            defaultTargetPlatform != TargetPlatform.iOS)) {
      return;
    }
    try {
      _shareSub = ReceiveSharingIntent.instance.getMediaStream().listen(
        _handleSharedMediaBatch,
        onError: (_) {},
      );
      ReceiveSharingIntent.instance.getInitialMedia().then((files) {
        if (files.isNotEmpty) {
          _handleSharedMediaBatch(files);
          ReceiveSharingIntent.instance.reset();
        }
      }).catchError((_) {});
    } catch (_) {
      // Safe no-op in widget test harnesses without Share Sheet plugin bindings.
    }
  }

  Future<void> _handleSharedMediaBatch(List<SharedMediaFile> files) async {
    if (!mounted || files.isEmpty) return;
    final ocr = ref.read(shareOcrIngestorProvider);
    for (final file in files) {
      final outcome = await ocr.processSharedMedia(file);
      if (!mounted) return;
      await _presentShareOutcome(outcome);
    }
  }

  Future<void> _presentShareOutcome(ShareOcrOutcome outcome) async {
    switch (outcome.kind) {
      case ShareOcrOutcomeKind.saved:
        final db = ref.read(databaseProvider);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Saved ${outcome.merchant} · ${MoneyFormatter.formatSigned(outcome.amount, outcome.currency, isExpense: outcome.type == TransactionType.expense)}',
            ),
            action: outcome.transactionId == null
                ? null
                : SnackBarAction(
                    label: 'Edit',
                    onPressed: () async {
                      final tx =
                          await db.getTransactionById(outcome.transactionId!);
                      if (tx != null && mounted) {
                        Navigator.of(context).push(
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
        if (outcome.transactionId != null) {
          final tx = await ref
              .read(databaseProvider)
              .getTransactionById(outcome.transactionId!);
          if (tx != null && mounted) {
            Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => TransactionDetailScreen(transaction: tx),
              ),
            );
          }
        }

      case ShareOcrOutcomeKind.duplicate:
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(outcome.message ?? 'Receipt already captured'),
          ),
        );

      case ShareOcrOutcomeKind.needsReview:
        await showQuickEntrySheet(
          context: context,
          initialAmount: outcome.amount,
          initialCurrency: outcome.currency,
          initialMerchant: outcome.merchant,
          initialSource: outcome.sourceApp,
          initialNote: outcome.rawText.replaceAll('\n', ' ').trim(),
          fromRawLogId: outcome.rawLogId,
        );

      case ShareOcrOutcomeKind.ignored:
      case ShareOcrOutcomeKind.empty:
        if (outcome.message != null) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(outcome.message!)),
          );
        }
    }
  }

  @override
  void dispose() {
    _shareSub?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.invalidate(androidNotifAccessProvider);
      ref.read(androidNotifBridgeProvider).drainPendingQueue();
      ref.read(iosShortcutBridgeProvider).drainPendingInputs();
      ref.read(emailIngestorProvider).syncIfStale();
      ref.read(fxRateServiceProvider).maybeAutoRefreshIfEnabled();
    }
  }

  void _openRawLogsFailed() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const RawLogsScreen(
          initialFilter: RawLogsFilter.failed,
        ),
      ),
    );
  }

  void _openQuickEntry() {
    showQuickEntrySheet(context: context);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.tingColors;
    return Scaffold(
      backgroundColor: c.background,
      body: Stack(
        children: [
          IndexedStack(
            index: _tabIndex,
            children: [
              DashboardScreen(
                onOpenRawLogs: _openRawLogsFailed,
                onOpenQuickEntry: _openQuickEntry,
                onOpenSubscriptions: () => setState(() => _tabIndex = 2),
              ),
              TransactionsScreen(
                onOpenRawLogs: _openRawLogsFailed,
              ),
              const SubscriptionsScreen(),
              const SettingsScreen(),
            ],
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: FloatingBottomDock(
              currentIndex: _tabIndex,
              onTabSelected: (index) => setState(() => _tabIndex = index),
              onQuickAddPressed: _openQuickEntry,
            ),
          ),
        ],
      ),
    );
  }
}
