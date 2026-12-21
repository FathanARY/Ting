import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ting/core/database/default_seeds.dart';
import 'package:ting/core/database/ting_database.dart';
import 'package:ting/core/models/domain_enums.dart';
import 'package:ting/core/models/raw_input.dart';
import 'package:ting/core/services/ingestion_pipeline.dart';
import 'package:ting/core/services/reminder_service.dart';

class _FakeReminderDispatcher implements LocalReminderDispatcher {
  final List<({int id, String title, String body})> sent = [];

  @override
  Future<void> initialize() async {}

  @override
  Future<void> requestPermissions() async {}

  @override
  Future<void> show({
    required int id,
    required String title,
    required String body,
    String? payload,
    NotificationChannelKind channel = NotificationChannelKind.billReminders,
  }) async {
    sent.add((id: id, title: title, body: body));
  }
}

void main() {
  late TingDatabase db;
  late _FakeReminderDispatcher dispatcher;
  late ReminderService reminders;
  late IngestionPipeline pipeline;

  setUp(() async {
    db = TingDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    dispatcher = _FakeReminderDispatcher();
    reminders = ReminderService(database: db, dispatcher: dispatcher);
    pipeline = IngestionPipeline(database: db);
    await db.getAllCategories();
  });

  tearDown(() async {
    await db.close();
  });

  test('fires H-3 and H-0 reminders once per day and skips paused bills',
      () async {
    final now = DateTime(2026, 12, 19, 9, 0);
    final nowMs = now.toUtc().millisecondsSinceEpoch;

    await db.upsertSubscription(
      SubscriptionsCompanion.insert(
        id: 'sub-today',
        name: 'Biznet Home',
        amount: 128000,
        billingCycle: 'monthly',
        nextBillingDate: DateTime(2026, 12, 19).toUtc().millisecondsSinceEpoch,
        createdAt: nowMs,
        updatedAt: nowMs,
      ),
    );
    await db.upsertSubscription(
      SubscriptionsCompanion.insert(
        id: 'sub-h3',
        name: 'Netflix Standard',
        amount: 120000,
        billingCycle: 'monthly',
        nextBillingDate: DateTime(2026, 12, 22).toUtc().millisecondsSinceEpoch,
        createdAt: nowMs,
        updatedAt: nowMs,
      ),
    );
    await db.upsertSubscription(
      SubscriptionsCompanion.insert(
        id: 'sub-paused',
        name: 'YouTube Premium',
        amount: 69000,
        billingCycle: 'monthly',
        nextBillingDate: DateTime(2026, 12, 19).toUtc().millisecondsSinceEpoch,
        isActive: const Value(false),
        createdAt: nowMs,
        updatedAt: nowMs,
      ),
    );

    final firstCount = await reminders.checkAndSendDueReminders(now: now);
    expect(firstCount, 2);
    expect(dispatcher.sent.length, 2);
    expect(dispatcher.sent.any((n) => n.title.contains('due today')), isTrue);
    expect(dispatcher.sent.any((n) => n.title.contains('due in 3 days')), isTrue);

    // Running again later the same day sends 0 duplicates.
    final secondCount = await reminders.checkAndSendDueReminders(
      now: now.add(const Duration(hours: 3)),
    );
    expect(secondCount, 0);
    expect(dispatcher.sent.length, 2);
  });

  test(
      'auto-captured matching expense links to subscription and advances next_billing_date',
      () async {
    final dueDec22 = DateTime(2026, 12, 22);
    final nowMs = dueDec22.toUtc().millisecondsSinceEpoch;

    await db.upsertSubscription(
      SubscriptionsCompanion.insert(
        id: 'sub-spotify',
        name: 'Spotify Premium',
        amount: 55000,
        billingCycle: 'monthly',
        nextBillingDate: nowMs,
        matchKeyword: const Value('spotify'),
        categoryId: const Value(DefaultCategoryIds.subscriptions),
        createdAt: nowMs,
        updatedAt: nowMs,
      ),
    );

    final result = await pipeline.ingest(
      RawInput(
        sourceApp: 'OVO',
        rawText: 'OVO: Pembayaran sebesar Rp 55.000 di Spotify Premium berhasil.',
        timestamp: DateTime(2026, 12, 21, 10, 15),
        captureMethod: CaptureMethod.androidNotif,
      ),
    );

    expect(result.status, RawLogStatus.parsed);
    expect(result.linkedSubscriptionId, 'sub-spotify');

    final tx = await db.getTransactionById(result.transactionId!);
    expect(tx?.subscriptionId, 'sub-spotify');

    final updatedSub = await db.getSubscriptionById('sub-spotify');
    final nextDueLocal = DateTime.fromMillisecondsSinceEpoch(
      updatedSub!.nextBillingDate,
      isUtc: true,
    ).toLocal();
    expect(nextDueLocal, DateTime(2027, 1, 22));
  });
}
