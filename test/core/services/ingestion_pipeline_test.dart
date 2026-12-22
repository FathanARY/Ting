import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ting/core/database/default_seeds.dart';
import 'package:ting/core/database/ting_database.dart';
import 'package:ting/core/models/domain_enums.dart';
import 'package:ting/core/models/raw_input.dart';
import 'package:ting/core/parser/owner_name_matcher.dart';
import 'package:ting/core/parser/transaction_parser.dart';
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

  test('end-to-end Jago email with "pakai" footer lands in Transfer & Others, not Transport', () async {
    await db.setConfig(AppConfigKeys.ownerName, 'Raka Pratama Putra Wijaya');
    const jagoEmail = '''
Kamu telah membayar ke toko yuda putra, JTNNGR💸
Halo RAKA PRATAMA PUTRA WIJAYA,
Terima kasih sudah bertransaksi dengan Jago! Kamu baru saja mengirimkan uang, berikut rinciannya:
Ringkasan transaksi
Dari
100012345678
Ke
toko yuda putra, JTNNGR
9360091400000000001
Jumlah
Rp 53.000
Tanggal Transaksi
21 December 2026, 17:39 WIB
Status Transaksi
Berhasil
Nama Acquirer
GoPay
Lokasi Merchant
SUMEDANG
Enaknya pakai Jago, Atur Uang #SesuaiMaumu
''';

    final res = await pipeline.ingest(
      RawInput(
        sourceApp: 'Bank Jago',
        rawText: jagoEmail,
        timestamp: DateTime(2026, 12, 21, 17, 39),
        captureMethod: CaptureMethod.email,
      ),
    );

    expect(res.status, RawLogStatus.parsed);
    final tx = await db.getTransactionById(res.transactionId!);
    expect(tx, isNotNull);
    expect(tx!.amount, 53000);
    expect(tx.type, TransactionType.expense.dbValue);
    expect(tx.merchant, 'toko yuda putra');
    expect(tx.categoryId, DefaultCategoryIds.transferOther);
    expect(tx.isAutoCategorized, isFalse);
  });

  test('uses configured owner profile in pipeline for recipient income and self-transfer filtering', () async {
    await db.setConfig(AppConfigKeys.ownerName, 'Raka Pratama Putra Wijaya');
    await db.setConfig(
      AppConfigKeys.ownerNameAliases,
      OwnerProfile.encodeAliases(['Raka P W']),
    );

    // 1. OCR receipt from friend -> income categorized as Income (not hijacked by expense rules)
    final ocrRes = await pipeline.ingest(
      RawInput(
        sourceApp: 'Unknown',
        rawText:
            'Transfer Berhasil\nPengirim: BUDI SANTOSO\nPenerima: RAKA PRATAMA P\nNominal: Rp 250.000\nEnaknya pakai Jago',
        timestamp: DateTime(2026, 12, 21, 18, 0),
        captureMethod: CaptureMethod.ocrShare,
      ),
    );
    expect(ocrRes.status, RawLogStatus.parsed);
    final incomeTx = await db.getTransactionById(ocrRes.transactionId!);
    expect(incomeTx, isNotNull);
    expect(incomeTx!.type, TransactionType.income.dbValue);
    expect(incomeTx.merchant, 'Budi Santoso');
    expect(incomeTx.categoryId, DefaultCategoryIds.income);

    // 2. Outgoing self-transfer email/notif -> ignored in raw_logs
    final selfOut = await pipeline.ingest(
      RawInput(
        sourceApp: 'BCA',
        rawText:
            'BCA mobile: Transfer sebesar Rp 500.000 ke RAKA PRATAMA PUTRA WIJAYA berhasil.',
        timestamp: DateTime(2026, 12, 21, 18, 5),
        captureMethod: CaptureMethod.androidNotif,
      ),
    );
    expect(selfOut.status, RawLogStatus.ignored);
    expect(selfOut.transactionId, isNull);

    // 3. Incoming side of self-transfer -> also ignored in raw_logs
    final selfIn = await pipeline.ingest(
      RawInput(
        sourceApp: 'Bank Jago',
        rawText:
            'Jago: Uang masuk Rp 500.000 ke Kantong Utama dari RAKA P W.',
        timestamp: DateTime(2026, 12, 21, 18, 6),
        captureMethod: CaptureMethod.androidNotif,
      ),
    );
    expect(selfIn.status, RawLogStatus.ignored);
    expect(selfIn.transactionId, isNull);

    // Only the 1 genuine income transaction was created.
    final allTxs = await db.getAllTransactions();
    expect(allTxs, hasLength(1));
  });

  test('ignores Bank Jago Kantong RDN withdrawal email in pipeline and audits raw_logs', () async {
    const rdnEmail = '''
penarikan Penarikan dana dari Kantong RDN berhasil
Halo RAKA PRATAMA PUTRA WIJAYA,
Penarikan dana otomatis untuk pembelian saham di PT. Stockbit Sekuritas Digital dari Kantong RDN berhasil dilakukan dengan rincian berikut:
Ringkasan transaksi
Dari:
100012345678
Ke:
PT. Stockbit Sekuritas Digital
Jumlah:
Rp72.620
Tanggal Transaksi:
18 December 2026 00:08 WIB
Kamu bisa melihat riwayat transaksi di Rincian Kantong RDN melalui aplikasi Jago.
Gak perlu nunggu lama, karena penarikan uangnya instan dari Kantong RDN.
''';

    final res = await pipeline.ingest(
      RawInput(
        sourceApp: 'Bank Jago',
        rawText: rdnEmail,
        timestamp: DateTime(2026, 12, 18, 0, 8),
        captureMethod: CaptureMethod.email,
      ),
    );

    expect(res.status, RawLogStatus.ignored);
    expect(res.errorReason, TransactionParser.rdnWithdrawalIgnoredReason);
    expect(res.transactionId, isNull);
    expect(await db.getAllTransactions(), isEmpty);

    final logs = await db.getAllRawLogs();
    expect(logs, hasLength(1));
    expect(logs.first.status, RawLogStatus.ignored.dbValue);
    expect(logs.first.errorReason, TransactionParser.rdnWithdrawalIgnoredReason);
  });
}
