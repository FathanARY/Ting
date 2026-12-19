import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../features/dashboard/dashboard_screen.dart';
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

class _TingShellState extends ConsumerState<TingShell> {
  int _tabIndex = 0;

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
