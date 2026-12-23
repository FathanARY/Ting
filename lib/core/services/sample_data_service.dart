import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../database/database_provider.dart';
import '../database/default_seeds.dart';
import '../database/ting_database.dart';
import '../models/domain_enums.dart';
import '../models/raw_input.dart';
import 'ingestion_pipeline.dart';

/// Phase-1 sample data & capture simulator service.
/// Feeds realistic Indonesian captures directly through [IngestionPipeline] so
/// users can immediately verify Dashboard charts, deduplication, and Raw Logs.
class SampleDataService {
  SampleDataService({
    required TingDatabase database,
    required this.pipeline,
  }) : _db = database;

  final TingDatabase _db;
  final IngestionPipeline pipeline;
  static const _uuid = Uuid();

  /// Loads realistic Indonesian sample transactions (across current + previous
  /// 2 months so the 3-month Dashboard slider can be tested immediately) plus
  /// 2 failed raw logs matching the Stitch preview, and sets a Rp 6.000.000 budget.
  Future<void> loadSampleData() async {
    final now = DateTime.now();
    await _db.setConfig(AppConfigKeys.monthlyBudgetIdr, '6000000');
    await _db.setConfig(AppConfigKeys.monthlyBudgetAmount, '6000000');
    await _db.setConfig(AppConfigKeys.monthlyBudgetCurrency, 'IDR');

    final today1420 = DateTime(now.year, now.month, now.day, 14, 20);
    final today1105 = DateTime(now.year, now.month, now.day, 11, 5);
    final today0912 = DateTime(now.year, now.month, now.day, 9, 12);
    final yesterday = now.subtract(const Duration(days: 1));
    final d3 = now.subtract(const Duration(days: 3));
    final d5 = now.subtract(const Duration(days: 5));
    final d8 = now.subtract(const Duration(days: 8));
    final d11 = now.subtract(const Duration(days: 11));
    final prevMonth = DateTime(now.year, now.month - 1, 15, 13, 10);
    final twoMonthsAgo = DateTime(now.year, now.month - 2, 12, 10, 30);

    final sampleInputs = <RawInput>[
      // Today
      RawInput(
        sourceApp: 'BCA',
        rawText:
            'myBCA: Pembayaran QRIS sebesar Rp 38.000 di FORE COFFEE SUDIRMAN berhasil.',
        timestamp: today1420,
        captureMethod: CaptureMethod.androidNotif,
      ),
      // Cross-channel duplicate 2 mins later (demonstrates Tier-2 merge!)
      RawInput(
        sourceApp: 'BCA',
        rawText:
            'Email BCA: Transaksi QRIS Rp 38.000 di FORE COFFEE SUDIRMAN berhasil.',
        timestamp: today1420.add(const Duration(minutes: 2)),
        captureMethod: CaptureMethod.email,
      ),
      RawInput(
        sourceApp: 'GoPay',
        rawText: 'GoPay: Pembayaran Rp 27.000 ke GoRide - Sudirman berhasil.',
        timestamp: today1105,
        captureMethod: CaptureMethod.androidNotif,
      ),
      RawInput(
        sourceApp: 'Mandiri',
        rawText: "Livin' Mandiri: Pembelian PLN Prepaid Rp 120.000 berhasil.",
        timestamp: today0912,
        captureMethod: CaptureMethod.email,
      ),
      // Yesterday
      RawInput(
        sourceApp: 'BCA',
        rawText:
            'BCA: Transfer masuk Rp 8.500.000 dari PT TEKNOLOGI NUSANTARA (Monthly Salary).',
        timestamp: DateTime(
          yesterday.year,
          yesterday.month,
          yesterday.day,
          18,
          0,
        ),
        captureMethod: CaptureMethod.email,
      ),
      RawInput(
        sourceApp: 'QRIS',
        rawText:
            'STRUK PEMBAYARAN QRIS // Merchant: Uniqlo Grand Indonesia // Total: Rp 249.000 berhasil',
        timestamp: DateTime(
          yesterday.year,
          yesterday.month,
          yesterday.day,
          16,
          42,
        ),
        captureMethod: CaptureMethod.ocrShare,
      ),
      // Earlier this month (spread across days for Daily Spending chart)
      RawInput(
        sourceApp: 'blu',
        rawText:
            'blu: Pembayaran QRIS Rp 185.000 di HOKBEN SENAYAN berhasil dari bluAccount.',
        timestamp: DateTime(d3.year, d3.month, d3.day, 12, 40),
        captureMethod: CaptureMethod.androidNotif,
      ),
      RawInput(
        sourceApp: 'Bank Jago',
        rawText:
            'Jago: Kamu bayar Rp 350.000 ke PERTAMINA SPBU pakai Kantong Utama.',
        timestamp: DateTime(d5.year, d5.month, d5.day, 8, 15),
        captureMethod: CaptureMethod.androidNotif,
      ),
      RawInput(
        sourceApp: 'Jenius',
        rawText:
            'Jenius: Transaksi Rp 120.000 di NETFLIX.COM berhasil dengan m-Card.',
        timestamp: DateTime(d8.year, d8.month, d8.day, 9, 0),
        captureMethod: CaptureMethod.email,
      ),
      RawInput(
        sourceApp: 'SeaBank',
        rawText:
            'SeaBank: Transaksi QRIS sebesar Rp 420.000 di TOKOPEDIA berhasil.',
        timestamp: DateTime(d11.year, d11.month, d11.day, 20, 15),
        captureMethod: CaptureMethod.androidNotif,
      ),
      RawInput(
        sourceApp: 'OVO',
        rawText: 'OVO: Pembayaran sebesar Rp 55.000 di Spotify Premium berhasil.',
        timestamp: DateTime(d11.year, d11.month, d11.day, 10, 5),
        captureMethod: CaptureMethod.email,
      ),
      // Previous month (for 3-month swipe slider testing)
      RawInput(
        sourceApp: 'BCA',
        rawText:
            'BCA: Transfer masuk Rp 8.500.000 dari PT TEKNOLOGI NUSANTARA (Monthly Salary).',
        timestamp: prevMonth,
        captureMethod: CaptureMethod.email,
      ),
      RawInput(
        sourceApp: 'BCA',
        rawText:
            'myBCA: Pembayaran QRIS sebesar Rp 1.450.000 di STARBUCKS RESERVE berhasil.',
        timestamp: prevMonth.add(const Duration(days: 2)),
        captureMethod: CaptureMethod.androidNotif,
      ),
      RawInput(
        sourceApp: 'Mandiri',
        rawText: "Livin' Mandiri: Pembayaran Biznet Home Rp 375.000 berhasil.",
        timestamp: prevMonth.add(const Duration(days: 4)),
        captureMethod: CaptureMethod.email,
      ),
      // Two months ago
      RawInput(
        sourceApp: 'BCA',
        rawText:
            'myBCA: Pembayaran QRIS sebesar Rp 920.000 di KOPI KENANGAN berhasil.',
        timestamp: twoMonthsAgo,
        captureMethod: CaptureMethod.androidNotif,
      ),
      // Two failed raw logs (so user can inspect Raw Logs & Re-parse / Convert)
      RawInput(
        sourceApp: 'Bank Jago',
        rawText:
            'Jago: Transaksi Kantong Jajan selesai. Cek riwayat aplikasi untuk detail nominal.',
        timestamp: today1420.subtract(const Duration(minutes: 35)),
        captureMethod: CaptureMethod.androidNotif,
      ),
      RawInput(
        sourceApp: 'Receipt Scan',
        rawText: 'STRUK PEMBAYARAN QRIS // TOTAL BAYAR: Rp -- (blurry capture)',
        timestamp: DateTime(
          yesterday.year,
          yesterday.month,
          yesterday.day,
          20,
          14,
        ),
        captureMethod: CaptureMethod.ocrShare,
      ),
    ];

    for (final raw in sampleInputs) {
      await pipeline.ingest(raw);
    }

    // Add 1 manual cash entry ("Warteg Bahari") matching Stitch Transactions screen.
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    final cashTs = DateTime(
      yesterday.year,
      yesterday.month,
      yesterday.day,
      12,
      30,
    ).toUtc().millisecondsSinceEpoch;
    await _db.insertTransaction(
      TransactionsCompanion.insert(
        id: _uuid.v4(),
        amount: 63000,
        type: TransactionType.expense.dbValue,
        merchant: 'Warteg Bahari',
        categoryId: const Value(DefaultCategoryIds.foodDrink),
        sourceApp: 'Cash',
        captureMethod: CaptureMethod.manual.dbValue,
        timestamp: cashTs,
        isAutoCategorized: const Value(false),
        createdAt: nowMs,
        updatedAt: nowMs,
      ),
    );

    // Seed sample recurring bills matching Stitch Subscriptions screen.
    final todayBoundary = DateTime(now.year, now.month, now.day);
    final sampleSubs = [
      (
        id: 'sample_sub_biznet',
        name: 'Biznet Home Internet',
        amount: 128000,
        due: todayBoundary,
        keyword: 'biznet',
        categoryId: DefaultCategoryIds.billsUtilities,
        active: true,
      ),
      (
        id: 'sample_sub_spotify',
        name: 'Spotify Premium',
        amount: 55000,
        due: todayBoundary.add(const Duration(days: 2)),
        keyword: 'spotify',
        categoryId: DefaultCategoryIds.subscriptions,
        active: true,
      ),
      (
        id: 'sample_sub_netflix',
        name: 'Netflix Standard',
        amount: 120000,
        due: todayBoundary.add(const Duration(days: 3)),
        keyword: 'netflix',
        categoryId: DefaultCategoryIds.subscriptions,
        active: true,
      ),
      (
        id: 'sample_sub_icloud',
        name: 'iCloud+ 200GB',
        amount: 45000,
        due: todayBoundary.add(const Duration(days: 9)),
        keyword: 'icloud',
        categoryId: DefaultCategoryIds.subscriptions,
        active: true,
      ),
      (
        id: 'sample_sub_youtube',
        name: 'YouTube Premium',
        amount: 69000,
        due: todayBoundary.add(const Duration(days: 15)),
        keyword: 'youtube',
        categoryId: DefaultCategoryIds.subscriptions,
        active: false,
      ),
    ];

    for (final s in sampleSubs) {
      await _db.upsertSubscription(
        SubscriptionsCompanion(
          id: Value(s.id),
          name: Value(s.name),
          amount: Value(s.amount),
          billingCycle: Value(BillingCycle.monthly.dbValue),
          nextBillingDate: Value(s.due.toUtc().millisecondsSinceEpoch),
          reminderDaysBefore: const Value(3),
          matchKeyword: Value(s.keyword),
          categoryId: Value(s.categoryId),
          isActive: Value(s.active),
          createdAt: Value(nowMs),
          updatedAt: Value(nowMs),
        ),
      );
    }
  }

  /// Clears all transactions and raw logs while keeping categories, rules, and theme.
  Future<void> clearAllData() async {
    await _db.clearTransactionsAndLogs();
  }
}

final sampleDataServiceProvider = Provider<SampleDataService>((ref) {
  return SampleDataService(
    database: ref.watch(databaseProvider),
    pipeline: ref.watch(ingestionPipelineProvider),
  );
});
