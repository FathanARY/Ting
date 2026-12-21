import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ting/core/database/ting_database.dart';
import 'package:ting/core/models/domain_enums.dart';
import 'package:ting/core/services/ingestion_pipeline.dart';
import 'package:ting/core/services/reminder_service.dart';
import 'package:ting/core/services/transaction_alert_service.dart';
import 'package:ting/features/ingestion/email_clients.dart';
import 'package:ting/features/ingestion/email_credentials_store.dart';
import 'package:ting/features/ingestion/email_ingestor.dart';
import 'package:ting/features/ingestion/email_models.dart';

class _RecordingDispatcher implements LocalReminderDispatcher {
  int permissionRequests = 0;
  final List<
      ({
        int id,
        String title,
        String body,
        String? payload,
        NotificationChannelKind channel,
      })> shown = [];

  @override
  Future<void> initialize() async {}

  @override
  Future<void> requestPermissions() async {
    permissionRequests++;
  }

  @override
  Future<void> show({
    required int id,
    required String title,
    required String body,
    String? payload,
    NotificationChannelKind channel = NotificationChannelKind.billReminders,
  }) async {
    shown.add((
      id: id,
      title: title,
      body: body,
      payload: payload,
      channel: channel,
    ));
  }
}

class _MemoryStore implements SecureKeyValueStore {
  final Map<String, String> _map = {};

  @override
  Future<void> delete(String key) async => _map.remove(key);

  @override
  Future<String?> read(String key) async => _map[key];

  @override
  Future<void> write(String key, String value) async => _map[key] = value;
}

class _FakeFetcher implements EmailFetcherClient {
  _FakeFetcher(this.messages);
  final List<FetchedEmailMessage> messages;

  @override
  Future<List<FetchedEmailMessage>> fetchMessages({
    required DateTime since,
    required Set<String> allowedSenders,
  }) async =>
      messages;
}

void main() {
  late TingDatabase db;
  late _RecordingDispatcher dispatcher;
  late TransactionAlertService alerts;

  setUp(() async {
    db = TingDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    dispatcher = _RecordingDispatcher();
    alerts = TransactionAlertService(database: db, dispatcher: dispatcher);
    await db.getAllCategories();
  });

  tearDown(() async {
    await db.close();
  });

  test('dispatches individual alerts for 1-3 auto-captured expenses and income',
      () async {
    final sent = await alerts.notifyCaptured(const [
      CapturedTransactionAlert(
        transactionId: 'tx-1',
        amount: 35000,
        type: TransactionType.expense,
        merchant: 'Fore Coffee',
        sourceApp: 'Bank Jago',
        captureMethod: CaptureMethod.email,
      ),
      CapturedTransactionAlert(
        transactionId: 'tx-2',
        amount: 2500000,
        type: TransactionType.income,
        merchant: 'PT Teknologi',
        sourceApp: 'BCA',
        captureMethod: CaptureMethod.androidNotif,
      ),
    ]);

    expect(sent, 2);
    expect(dispatcher.shown, hasLength(2));
    expect(dispatcher.shown[0].title, 'Expense · -Rp 35.000');
    expect(dispatcher.shown[0].body, 'Fore Coffee · Bank Jago');
    expect(
      dispatcher.shown[0].channel,
      NotificationChannelKind.transactionAlerts,
    );
    expect(dispatcher.shown[1].title, 'Income · +Rp 2.500.000');
    expect(dispatcher.shown[1].body, 'PT Teknologi · BCA');
  });

  test('collapses batches of >3 captured transactions into 1 summary alert',
      () async {
    final sent = await alerts.notifyCaptured(const [
      CapturedTransactionAlert(
        transactionId: 'tx-1',
        amount: 35000,
        type: TransactionType.expense,
        merchant: 'Fore Coffee',
        sourceApp: 'Bank Jago',
        captureMethod: CaptureMethod.email,
      ),
      CapturedTransactionAlert(
        transactionId: 'tx-2',
        amount: 55000,
        type: TransactionType.expense,
        merchant: 'Spotify',
        sourceApp: 'BCA',
        captureMethod: CaptureMethod.email,
      ),
      CapturedTransactionAlert(
        transactionId: 'tx-3',
        amount: 110000,
        type: TransactionType.expense,
        merchant: 'PLN',
        sourceApp: 'Mandiri',
        captureMethod: CaptureMethod.email,
      ),
      CapturedTransactionAlert(
        transactionId: 'tx-4',
        amount: 500000,
        type: TransactionType.income,
        merchant: 'Andi',
        sourceApp: 'BCA',
        captureMethod: CaptureMethod.email,
      ),
    ]);

    expect(sent, 1);
    expect(dispatcher.shown, hasLength(1));
    expect(dispatcher.shown.first.title, '4 new transactions captured');
    expect(
      dispatcher.shown.first.body,
      'Out -Rp 200.000 · In +Rp 500.000',
    );
  });

  test('skips manual entries, bulk statement imports, and respects disabled toggle',
      () async {
    final skippedChannels = await alerts.notifyCaptured(const [
      CapturedTransactionAlert(
        transactionId: 'tx-manual',
        amount: 20000,
        type: TransactionType.expense,
        merchant: 'Warteg',
        sourceApp: 'Cash',
        captureMethod: CaptureMethod.manual,
      ),
      CapturedTransactionAlert(
        transactionId: 'tx-stmt',
        amount: 150000,
        type: TransactionType.expense,
        merchant: 'Tokopedia',
        sourceApp: 'BCA',
        captureMethod: CaptureMethod.statementImport,
      ),
    ]);
    expect(skippedChannels, 0);
    expect(dispatcher.shown, isEmpty);

    await alerts.setEnabled(false);
    expect(await alerts.isEnabled(), isFalse);
    final whenDisabled = await alerts.notifyCaptured(const [
      CapturedTransactionAlert(
        transactionId: 'tx-email',
        amount: 45000,
        type: TransactionType.expense,
        merchant: 'Kopi Kenangan',
        sourceApp: 'Bank Jago',
        captureMethod: CaptureMethod.email,
      ),
    ]);
    expect(whenDisabled, 0);
    expect(dispatcher.shown, isEmpty);

    await alerts.setEnabled(true);
    expect(await alerts.isEnabled(), isTrue);
    expect(dispatcher.permissionRequests, 1);
  });

  test('EmailIngestor triggers TransactionAlertService on newly synced transactions',
      () async {
    final pipeline = IngestionPipeline(database: db);
    final credStore = EmailCredentialsStore(_MemoryStore());
    final fetcher = _FakeFetcher([
      FetchedEmailMessage(
        externalRef: 'gmail:tx-jago-1',
        sender: 'Bank Jago <tanya@jago.com>',
        subject: 'Transaksi Berhasil',
        receivedAt: DateTime(2026, 12, 21, 9, 44),
        plainBody: 'Jago: Kamu bayar Rp 35.000 ke FORE COFFEE pakai Kantong Jajan.',
      ),
    ]);

    final ingestor = EmailIngestor(
      database: db,
      pipeline: pipeline,
      credentialsStore: credStore,
      alertService: alerts,
      clientFactory: (_) async => fetcher,
    );

    final summary = await ingestor.syncNow(now: DateTime(2026, 12, 21, 10, 0));
    expect(summary.parsed, 1);
    expect(dispatcher.shown, hasLength(1));
    expect(dispatcher.shown.first.title, 'Expense · -Rp 35.000');
    expect(dispatcher.shown.first.body, 'Fore Coffee · Bank Jago');
  });
}
