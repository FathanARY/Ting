import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ting/core/database/default_seeds.dart';
import 'package:ting/core/database/ting_database.dart';
import 'package:ting/core/models/domain_enums.dart';
import 'package:ting/core/models/raw_input.dart';
import 'package:ting/core/services/ingestion_pipeline.dart';
import 'package:ting/core/services/sample_data_service.dart';

void main() {
  late TingDatabase db;
  late IngestionPipeline pipeline;

  setUp(() async {
    db = TingDatabase(NativeDatabase.memory());
    pipeline = IngestionPipeline(database: db);
    // Ensure schema creation & default seeding run cleanly.
    await db.getAllCategories();
  });

  tearDown(() async {
    await db.close();
  });

  test('seeds default Indonesian categories and keyword rules on create', () async {
    final categories = await db.getAllCategories();
    final rules = await db.getAllCategoryRules();

    expect(categories.length, 7);
    expect(
      categories.map((c) => c.id),
      containsAll([
        DefaultCategoryIds.foodDrink,
        DefaultCategoryIds.transport,
        DefaultCategoryIds.billsUtilities,
        DefaultCategoryIds.subscriptions,
        DefaultCategoryIds.shopping,
        DefaultCategoryIds.transferOther,
        DefaultCategoryIds.income,
      ]),
    );
    expect(rules.length, greaterThan(40));
  });

  test('ingests BCA QRIS notification, auto-categorizes, and writes parsed raw_log', () async {
    final result = await pipeline.ingest(
      RawInput(
        sourceApp: 'BCA',
        rawText:
            'myBCA: Pembayaran QRIS sebesar Rp 38.000 di FORE COFFEE SUDIRMAN berhasil.',
        timestamp: DateTime(2026, 12, 19, 14, 20),
        captureMethod: CaptureMethod.androidNotif,
      ),
    );

    expect(result.status, RawLogStatus.parsed);
    expect(result.transactionId, isNotNull);

    final tx = await db.getTransactionById(result.transactionId!);
    expect(tx, isNotNull);
    expect(tx!.amount, 38000);
    expect(tx.type, 'expense');
    expect(tx.merchant, 'Fore Coffee Sudirman');
    expect(tx.categoryId, DefaultCategoryIds.foodDrink);
    expect(tx.isAutoCategorized, isTrue);

    final log = await db.findRawLogForTransaction(tx.id);
    expect(log, isNotNull);
    expect(log!.status, 'parsed');
  });

  test('Tier-1 exact replay and Tier-2 ±5 min cross-channel merge prevent duplicates', () async {
    final t0 = DateTime(2026, 12, 19, 14, 20, 0);

    // 1. iOS OCR capture with generic source/merchant
    final first = await pipeline.ingest(
      RawInput(
        sourceApp: 'Unknown',
        rawText: 'STRUK QRIS TOTAL BAYAR Rp 38.000 berhasil',
        timestamp: t0,
        captureMethod: CaptureMethod.ocrShare,
      ),
    );
    expect(first.status, RawLogStatus.parsed);

    // 2. Exact replay (Tier-1)
    final replay = await pipeline.ingest(
      RawInput(
        sourceApp: 'Unknown',
        rawText: 'STRUK QRIS TOTAL BAYAR Rp 38.000 berhasil',
        timestamp: t0.add(const Duration(seconds: 20)),
        captureMethod: CaptureMethod.ocrShare,
      ),
    );
    expect(replay.status, RawLogStatus.duplicate);
    expect(replay.transactionId, first.transactionId);

    // 3. BCA Email arrives 3 minutes later (Tier-2 merge + enrich!)
    final email = await pipeline.ingest(
      RawInput(
        sourceApp: 'BCA',
        rawText:
            'myBCA Email: Pembayaran QRIS sebesar Rp 38.000 di FORE COFFEE SUDIRMAN berhasil.',
        timestamp: t0.add(const Duration(minutes: 3)),
        captureMethod: CaptureMethod.email,
      ),
    );
    expect(email.status, RawLogStatus.duplicate);
    expect(email.wasTier2Merged, isTrue);
    expect(email.transactionId, first.transactionId);

    // Verify only 1 transaction exists and was enriched with BCA + Fore Coffee Sudirman.
    final allTxs = await db.watchAllTransactions().first;
    expect(allTxs.length, 1);
    expect(allTxs.first.sourceApp, 'BCA');
    expect(allTxs.first.merchant, 'Fore Coffee Sudirman');
  });

  test('logs OTP as ignored and unparseable message as failed without creating transactions', () async {
    final otpRes = await pipeline.ingest(
      RawInput(
        sourceApp: 'BCA',
        rawText: 'Kode OTP Anda 991234. Jangan berikan kepada siapapun.',
        timestamp: DateTime(2026, 12, 19, 14, 25),
        captureMethod: CaptureMethod.androidNotif,
      ),
    );
    expect(otpRes.status, RawLogStatus.ignored);

    final failRes = await pipeline.ingest(
      RawInput(
        sourceApp: 'Bank Jago',
        rawText: 'Jago: Transaksi Kantong Jajan selesai. Cek aplikasi.',
        timestamp: DateTime(2026, 12, 19, 14, 30),
        captureMethod: CaptureMethod.androidNotif,
      ),
    );
    expect(failRes.status, RawLogStatus.failed);
    expect(failRes.errorReason, 'Amount not found');

    final txs = await db.watchAllTransactions().first;
    expect(txs, isEmpty);

    final failedCount = await db.watchFailedRawLogCount().first;
    expect(failedCount, 1);
  });

  test('SampleDataService loads realistic deduplicated data and clears cleanly', () async {
    final sampleService = SampleDataService(database: db, pipeline: pipeline);
    await sampleService.loadSampleData();

    final txs = await db.watchAllTransactions().first;
    final failedCount = await db.watchFailedRawLogCount().first;
    final allLogs = await db.watchRawLogs().first;

    expect(txs.length, greaterThanOrEqualTo(12));
    expect(failedCount, 2);
    expect(
      allLogs.any((l) => l.status == 'duplicate'),
      isTrue,
      reason: 'Sample data includes a cross-channel duplicate pair to exercise Tier-2 dedup',
    );

    await sampleService.clearAllData();
    expect(await db.watchAllTransactions().first, isEmpty);
    expect(await db.watchRawLogs().first, isEmpty);
    // Categories & rules remain intact!
    expect((await db.getAllCategories()).length, 7);
  });
}
