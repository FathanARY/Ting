import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../database/database_provider.dart';
import '../database/ting_database.dart';
import '../models/domain_enums.dart';
import '../parser/subscription_matcher.dart';
import '../utils/money_formatter.dart';

enum NotificationChannelKind {
  billReminders,
  transactionAlerts,
}

/// Thin notification dispatch interface so [ReminderService] and
/// [TransactionAlertService] stay unit-testable.
abstract class LocalReminderDispatcher {
  Future<void> initialize();
  Future<void> requestPermissions();
  Future<void> show({
    required int id,
    required String title,
    required String body,
    String? payload,
    NotificationChannelKind channel = NotificationChannelKind.billReminders,
  });
}

class FlutterLocalReminderDispatcher implements LocalReminderDispatcher {
  FlutterLocalReminderDispatcher([FlutterLocalNotificationsPlugin? plugin])
      : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  final FlutterLocalNotificationsPlugin _plugin;
  bool _initialized = false;

  static const String channelId = 'ting_bill_reminders';
  static const String channelName = 'Bill Reminders';
  static const String channelDescription =
      'Upcoming and due-today recurring subscription reminders';

  static const String txAlertsChannelId = 'ting_transaction_alerts';
  static const String txAlertsChannelName = 'Transaction Alerts';
  static const String txAlertsChannelDescription =
      'Instant local alerts when expenses or income are captured automatically';

  bool get _isMobile =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  @override
  Future<void> initialize() async {
    if (_initialized || !_isMobile) return;
    try {
      const androidInit = AndroidInitializationSettings('@drawable/ic_stat_ting');
      const darwinInit = DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      );
      await _plugin.initialize(
        settings: const InitializationSettings(
          android: androidInit,
          iOS: darwinInit,
        ),
      );
      _initialized = true;
    } catch (_) {
      // Safe no-op when native plugin bindings are unavailable (e.g. widget tests).
    }
  }

  @override
  Future<void> requestPermissions() async {
    if (!_isMobile) return;
    try {
      await initialize();
      if (!_initialized) return;
      await _plugin
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>()
          ?.requestNotificationsPermission();
      await _plugin
          .resolvePlatformSpecificImplementation<
              IOSFlutterLocalNotificationsPlugin>()
          ?.requestPermissions(alert: true, badge: true, sound: true);
    } catch (_) {
      // Safe no-op outside mobile runtime.
    }
  }

  @override
  Future<void> show({
    required int id,
    required String title,
    required String body,
    String? payload,
    NotificationChannelKind channel = NotificationChannelKind.billReminders,
  }) async {
    if (!_isMobile) return;
    try {
      await initialize();
      if (!_initialized) return;
      final androidDetails = switch (channel) {
        NotificationChannelKind.billReminders => const AndroidNotificationDetails(
            channelId,
            channelName,
            channelDescription: channelDescription,
            importance: Importance.defaultImportance,
            priority: Priority.defaultPriority,
          ),
        NotificationChannelKind.transactionAlerts =>
          const AndroidNotificationDetails(
            txAlertsChannelId,
            txAlertsChannelName,
            channelDescription: txAlertsChannelDescription,
            importance: Importance.high,
            priority: Priority.high,
          ),
      };
      const darwinDetails = DarwinNotificationDetails(
        presentAlert: true,
        presentBanner: true,
        presentList: true,
        presentSound: true,
      );
      final details = NotificationDetails(
        android: androidDetails,
        iOS: darwinDetails,
      );
      await _plugin.show(
        id: id,
        title: title,
        body: body,
        notificationDetails: details,
        payload: payload,
      );
    } catch (_) {
      // Safe no-op outside mobile runtime.
    }
  }
}

/// Checks active subscriptions for H-N and H-0 due dates and fires local reminders
/// without sending duplicate alerts on the same calendar day (PRD F3).
class ReminderService {
  ReminderService({
    required TingDatabase database,
    required this.dispatcher,
  }) : _db = database;

  final TingDatabase _db;
  final LocalReminderDispatcher dispatcher;

  Future<void> initialize() => dispatcher.initialize();
  Future<void> requestPermissions() => dispatcher.requestPermissions();

  /// Evaluates all active subscriptions and notifies any due at H-N or H-0.
  /// Returns the count of notifications dispatched.
  Future<int> checkAndSendDueReminders({DateTime? now}) async {
    final current = now ?? DateTime.now();
    final active = await _db.getActiveSubscriptions();
    var sentCount = 0;

    for (final sub in active) {
      final spec = SubscriptionSpec(
        id: sub.id,
        name: sub.name,
        amount: sub.amount,
        billingCycle: BillingCycle.fromDb(sub.billingCycle),
        nextBillingDateMs: sub.nextBillingDate,
        reminderDaysBefore: sub.reminderDaysBefore,
        matchKeyword: sub.matchKeyword,
        categoryId: sub.categoryId,
        isActive: sub.isActive,
        lastRemindedAtMs: sub.lastRemindedAt,
      );

      if (!SubscriptionMatcher.shouldRemindToday(spec, current)) {
        continue;
      }

      final dueLocal = DateTime.fromMillisecondsSinceEpoch(
        sub.nextBillingDate,
        isUtc: true,
      ).toLocal();
      final days = SubscriptionMatcher.calendarDaysUntil(dueLocal, current);
      final title = days == 0
          ? '${sub.name} is due today'
          : '${sub.name} due in $days ${days == 1 ? 'day' : 'days'}';
      final body =
          '${MoneyFormatter.format(sub.amount, sub.currency)} · Renews ${DateFormat('d MMM').format(dueLocal)}';

      final notifId = sub.id.hashCode & 0x7FFFFFFF;
      await dispatcher.show(
        id: notifId,
        title: title,
        body: body,
        payload: 'subscription:${sub.id}',
      );
      await _db.updateSubscriptionFields(
        sub.id,
        SubscriptionsCompanion(
          lastRemindedAt: Value(current.toUtc().millisecondsSinceEpoch),
        ),
      );
      sentCount++;
    }

    return sentCount;
  }
}

final localReminderDispatcherProvider = Provider<LocalReminderDispatcher>((ref) {
  return FlutterLocalReminderDispatcher();
});

final reminderServiceProvider = Provider<ReminderService>((ref) {
  return ReminderService(
    database: ref.watch(databaseProvider),
    dispatcher: ref.watch(localReminderDispatcherProvider),
  );
});
