import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:workmanager/workmanager.dart';

import '../database/ting_database.dart';
import '../parser/subscription_matcher.dart';
import 'reminder_service.dart';

/// Background task identifiers registered with `workmanager`.
class TingBackgroundTasks {
  const TingBackgroundTasks._();

  static const String dailyRemindersUniqueName = 'ting.daily_bill_reminders';
  static const String dailyRemindersTask = 'ting_daily_bill_reminders';

  static const String emailSyncUniqueName = 'ting.periodic_email_sync';
  static const String emailSyncTask = 'ting_periodic_email_sync';
}

/// Optional callback hook wired by Email Auto-Sync so `background_worker.dart`
/// stays cleanly decoupled while supporting both periodic workers in one dispatcher.
Future<void> Function()? _backgroundEmailSyncHook;

void registerBackgroundEmailSyncHook(Future<void> Function() hook) {
  _backgroundEmailSyncHook = hook;
}

/// Top-level isolate entrypoint required by `workmanager`.
@pragma('vm:entry-point')
void tingWorkmanagerDispatcher() {
  Workmanager().executeTask((taskName, inputData) async {
    WidgetsFlutterBinding.ensureInitialized();
    try {
      switch (taskName) {
        case TingBackgroundTasks.dailyRemindersTask:
          final db = TingDatabase();
          try {
            final reminders = ReminderService(
              database: db,
              dispatcher: FlutterLocalReminderDispatcher(),
            );
            await reminders.checkAndSendDueReminders();
          } finally {
            await db.close();
          }
          return true;

        case TingBackgroundTasks.emailSyncTask:
          if (_backgroundEmailSyncHook != null) {
            await _backgroundEmailSyncHook!.call();
          }
          return true;

        default:
          return true;
      }
    } catch (_) {
      return false;
    }
  });
}

/// Coordinates Android WorkManager & iOS BGAppRefreshTask scheduling cleanly
/// without executing platform channels inside unit tests or desktop builds.
class BackgroundWorker {
  const BackgroundWorker._();

  static bool _initialized = false;

  static bool get isSupported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  static Future<void> initialize() async {
    if (_initialized || !isSupported) return;
    try {
      await Workmanager().initialize(tingWorkmanagerDispatcher);
      _initialized = true;
    } catch (_) {
      // Safe no-op in widget test environments without plugin bindings.
    }
  }

  static Future<void> scheduleDailyReminders(String reminderTimeHHmm) async {
    if (!isSupported) return;
    await initialize();
    if (!_initialized) return;

    final delay = SubscriptionMatcher.initialDelayUntilReminderTime(
      reminderTimeHHmm,
    );
    try {
      await Workmanager().registerPeriodicTask(
        TingBackgroundTasks.dailyRemindersUniqueName,
        TingBackgroundTasks.dailyRemindersTask,
        frequency: const Duration(hours: 24),
        initialDelay: delay,
        existingWorkPolicy: ExistingPeriodicWorkPolicy.replace,
      );
    } catch (_) {
      // Safe no-op if platform workmanager rejects registration.
    }
  }

  static Future<void> scheduleEmailSync({required bool enabled}) async {
    if (!isSupported) return;
    await initialize();
    if (!_initialized) return;

    try {
      if (!enabled) {
        await Workmanager().cancelByUniqueName(
          TingBackgroundTasks.emailSyncUniqueName,
        );
        return;
      }
      await Workmanager().registerPeriodicTask(
        TingBackgroundTasks.emailSyncUniqueName,
        TingBackgroundTasks.emailSyncTask,
        frequency: const Duration(minutes: 30),
        constraints: Constraints(networkType: NetworkType.connected),
        existingWorkPolicy: ExistingPeriodicWorkPolicy.replace,
      );
    } catch (_) {
      // Safe no-op outside mobile runtime.
    }
  }
}
