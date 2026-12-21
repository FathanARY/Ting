import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../database/database_provider.dart';
import '../database/default_seeds.dart';
import '../database/ting_database.dart';
import '../models/domain_enums.dart';
import '../utils/idr_formatter.dart';
import 'reminder_service.dart';

/// Lightweight payload describing a newly captured transaction eligible for a
/// local OS notification alert.
class CapturedTransactionAlert {
  const CapturedTransactionAlert({
    required this.transactionId,
    required this.amount,
    required this.type,
    required this.merchant,
    required this.sourceApp,
    required this.captureMethod,
  });

  final String transactionId;
  final int amount;
  final TransactionType type;
  final String merchant;
  final String sourceApp;
  final CaptureMethod captureMethod;

  bool get isEligibleAutoCapture => switch (captureMethod) {
        CaptureMethod.androidNotif ||
        CaptureMethod.email ||
        CaptureMethod.ocrShare ||
        CaptureMethod.iosShortcut =>
          true,
        CaptureMethod.manual || CaptureMethod.statementImport => false,
      };
}

/// Dispatches on-device local notifications (`flutter_local_notifications`)
/// whenever automated capture channels record new expenses or income.
///
/// Behavior:
/// - Controlled by `AppConfigKeys.transactionAlertsEnabled` (defaults to `true`).
/// - Fires strictly for auto-capture channels (skips `manual` & `statementImport`).
/// - Posts individual alerts for 1–3 newly captured transactions, or collapses
///   batches of >3 transactions into 1 concise summary notification to avoid spam.
class TransactionAlertService {
  TransactionAlertService({
    required TingDatabase database,
    required this.dispatcher,
  }) : _db = database;

  final TingDatabase _db;
  final LocalReminderDispatcher dispatcher;

  /// Batches larger than this threshold collapse into 1 summary notification.
  static const int individualAlertLimit = 3;

  Future<bool> isEnabled() async {
    final raw = await _db.getConfig(AppConfigKeys.transactionAlertsEnabled);
    if (raw == null || raw.trim().isEmpty) return true;
    return raw.trim().toLowerCase() != 'false';
  }

  Future<void> setEnabled(bool enabled) async {
    await _db.setConfig(
      AppConfigKeys.transactionAlertsEnabled,
      enabled ? 'true' : 'false',
    );
    if (enabled) {
      await dispatcher.requestPermissions();
    }
  }

  Future<void> ensurePermissionsIfEnabled() async {
    if (await isEnabled()) {
      await dispatcher.requestPermissions();
    }
  }

  /// Sends local OS notifications for newly captured transactions and returns
  /// the number of notifications dispatched (`0`, `1..3`, or `1` batch summary).
  Future<int> notifyCaptured(List<CapturedTransactionAlert> captured) async {
    if (captured.isEmpty) return 0;
    if (!await isEnabled()) return 0;

    final eligible = captured
        .where((item) => item.amount > 0 && item.isEligibleAutoCapture)
        .toList();
    if (eligible.isEmpty) return 0;

    if (eligible.length <= individualAlertLimit) {
      for (final tx in eligible) {
        final isExpense = tx.type == TransactionType.expense;
        final kindLabel = isExpense ? 'Expense' : 'Income';
        final signedAmount = IdrFormatter.formatSigned(
          tx.amount,
          isExpense: isExpense,
        );
        final title = '$kindLabel · $signedAmount';
        final merchant = tx.merchant.trim().isEmpty ? kindLabel : tx.merchant.trim();
        final source = tx.sourceApp.trim();
        final body = source.isNotEmpty &&
                source.toLowerCase() != 'unknown' &&
                source.toLowerCase() != merchant.toLowerCase()
            ? '$merchant · $source'
            : merchant;

        final notifId = ('tx:${tx.transactionId}'.hashCode & 0x7FFFFFFF);
        await dispatcher.show(
          id: notifId,
          title: title,
          body: body,
          payload: 'transaction:${tx.transactionId}',
          channel: NotificationChannelKind.transactionAlerts,
        );
      }
      return eligible.length;
    }

    var totalOut = 0;
    var totalIn = 0;
    for (final tx in eligible) {
      if (tx.type == TransactionType.expense) {
        totalOut += tx.amount;
      } else {
        totalIn += tx.amount;
      }
    }

    final title = '${eligible.length} new transactions captured';
    final String body;
    if (totalOut > 0 && totalIn > 0) {
      body =
          'Out ${IdrFormatter.formatSigned(totalOut, isExpense: true)} · In ${IdrFormatter.formatSigned(totalIn, isExpense: false)}';
    } else if (totalOut > 0) {
      body = 'Total spent ${IdrFormatter.formatSigned(totalOut, isExpense: true)}';
    } else {
      body = 'Total received ${IdrFormatter.formatSigned(totalIn, isExpense: false)}';
    }

    final batchId =
        ('tx_batch:${eligible.first.transactionId}:${eligible.length}'.hashCode &
            0x7FFFFFFF);
    await dispatcher.show(
      id: batchId,
      title: title,
      body: body,
      payload: 'transactions:batch',
      channel: NotificationChannelKind.transactionAlerts,
    );
    return 1;
  }
}

final transactionAlertServiceProvider = Provider<TransactionAlertService>((ref) {
  return TransactionAlertService(
    database: ref.watch(databaseProvider),
    dispatcher: ref.watch(localReminderDispatcherProvider),
  );
});
