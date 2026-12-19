import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/database/database_provider.dart';
import '../../core/services/background_worker.dart';
import '../../core/services/reminder_service.dart';
import '../../features/dashboard/dashboard_screen.dart';
import '../../features/ingestion/android_notif_bridge.dart';
import '../../features/ingestion/email_ingestor.dart';
import '../../features/raw_logs/raw_logs_screen.dart';
import '../../features/settings/settings_screen.dart';
import '../../features/subscriptions/subscriptions_screen.dart';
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

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      ref.read(androidNotifBridgeProvider).initialize();
      final reminders = ref.read(reminderServiceProvider);
      await reminders.initialize();
      final reminderTime =
          await ref.read(databaseProvider).getConfig('reminder_time') ?? '09:00';
      await BackgroundWorker.scheduleDailyReminders(reminderTime);
      ref.read(emailIngestorProvider).syncIfStale();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.invalidate(androidNotifAccessProvider);
      ref.read(androidNotifBridgeProvider).drainPendingQueue();
      ref.read(emailIngestorProvider).syncIfStale();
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
