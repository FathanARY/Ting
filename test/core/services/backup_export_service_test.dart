import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show DatabaseConnection, Value;
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ting/core/database/default_seeds.dart';
import 'package:ting/core/database/ting_database.dart';
import 'package:ting/core/models/domain_enums.dart';
import 'package:ting/core/services/backup_export_service.dart';
import 'package:ting/core/services/xlsx_exporter.dart';

class _NoOpFileHelper implements BackupFilePlatformHelper {
  @override
  Future<String?> pickBackupFileText() async => null;

  @override
  Future<bool> saveExportFile({
    required Uint8List bytes,
    required String fileName,
    required String mimeType,
  }) async =>
      true;

  @override
  Future<bool> shareExportFile({
    required Uint8List bytes,
    required String fileName,
    required String mimeType,
  }) async =>
      true;
}

/// Minimal test ZIP reader verifying central directory + decompressing entries.
Map<String, String> _readZipUtf8Entries(Uint8List bytes) {
  final result = <String, String>{};
  final rawInflate = ZLibCodec(raw: true);
  var offset = 0;

  while (offset + 30 <= bytes.length) {
    final sig = bytes[offset] |
        (bytes[offset + 1] << 8) |
        (bytes[offset + 2] << 16) |
        (bytes[offset + 3] << 24);
    if (sig != 0x04034B50) break;

    final compressedSize = bytes[offset + 18] |
        (bytes[offset + 19] << 8) |
        (bytes[offset + 20] << 16) |
        (bytes[offset + 21] << 24);
    final nameLen = bytes[offset + 26] | (bytes[offset + 27] << 8);
    final extraLen = bytes[offset + 28] | (bytes[offset + 29] << 8);

    final nameStart = offset + 30;
    final dataStart = nameStart + nameLen + extraLen;
    final name = utf8.decode(bytes.sublist(nameStart, nameStart + nameLen));
    final compressed = bytes.sublist(dataStart, dataStart + compressedSize);
    result[name] = utf8.decode(rawInflate.decode(compressed));
    offset = dataStart + compressedSize;
  }
  return result;
}

void main() {
  late TingDatabase db;
  late BackupExportService service;

  setUp(() async {
    db = TingDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    service = BackupExportService(database: db, fileHelper: _NoOpFileHelper());
    await db.getAllCategories();
  });

  tearDown(() async {
    await db.close();
  });

  test('exports valid multi-sheet Excel (.xlsx) for all or selected month',
      () async {
    final dec19 = DateTime(2026, 12, 19, 14, 20).toUtc().millisecondsSinceEpoch;
    final nov10 = DateTime(2026, 11, 10, 9, 0).toUtc().millisecondsSinceEpoch;
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;

    await db.insertTransaction(
      TransactionsCompanion.insert(
        id: 'tx-dec',
        amount: 45000,
        type: TransactionType.expense.dbValue,
        merchant: 'Fore Coffee & Roastery',
        note: const Value('Iced <Aren> "Latte"'),
        categoryId: const Value(DefaultCategoryIds.foodDrink),
        sourceApp: 'BCA',
        captureMethod: CaptureMethod.androidNotif.dbValue,
        timestamp: dec19,
        createdAt: nowMs,
        updatedAt: nowMs,
      ),
    );
    await db.insertTransaction(
      TransactionsCompanion.insert(
        id: 'tx-nov',
        amount: 8500000,
        type: TransactionType.income.dbValue,
        merchant: 'PT Teknologi Nusantara',
        categoryId: const Value(DefaultCategoryIds.income),
        sourceApp: 'BCA',
        captureMethod: CaptureMethod.email.dbValue,
        timestamp: nov10,
        createdAt: nowMs,
        updatedAt: nowMs,
      ),
    );

    // Export all transactions
    final allExport = await service.buildTransactionsExcel();
    expect(allExport.rowCount, 2);
    expect(allExport.fileName, endsWith('.xlsx'));
    expect(allExport.bytes.sublist(0, 2), [0x50, 0x4B]); // PK ZIP header

    final allEntries = _readZipUtf8Entries(allExport.bytes);
    expect(
      allEntries.keys,
      containsAll([
        '[Content_Types].xml',
        '_rels/.rels',
        'xl/workbook.xml',
        'xl/styles.xml',
        'xl/worksheets/sheet1.xml',
        'xl/worksheets/sheet2.xml',
      ]),
    );
    final sheet1 = allEntries['xl/worksheets/sheet1.xml']!;
    expect(sheet1, contains('Fore Coffee &amp; Roastery'));
    expect(sheet1, contains('Iced &lt;Aren&gt; &quot;Latte&quot;'));
    expect(sheet1, contains('<v>-45000</v>'));
    expect(sheet1, contains('<v>8500000</v>'));

    // Export selected month only (Dec 2026)
    final decExport =
        await service.buildTransactionsExcel(month: DateTime(2026, 12));
    expect(decExport.rowCount, 1);
    expect(decExport.fileName, 'ting_transactions_2026-12.xlsx');
    final decSheet1 =
        _readZipUtf8Entries(decExport.bytes)['xl/worksheets/sheet1.xml']!;
    expect(decSheet1, contains('Fore Coffee'));
    expect(decSheet1, isNot(contains('PT Teknologi Nusantara')));
  });

  test('full backup excludes secret configs and round-trips Replace and Merge',
      () async {
    final nowMs = DateTime(2026, 12, 19, 10, 0).toUtc().millisecondsSinceEpoch;
    await db.setConfig(AppConfigKeys.monthlyBudgetIdr, '6000000');
    await db.setConfig(AppConfigKeys.ownerName, 'Raka Pratama Putra Wijaya');
    await db.setConfig(AppConfigKeys.ownerNameAliases, '["Raka P W"]');
    await db.setConfig('email_last_sync_at', '123456789'); // excluded non-pref
    await db.upsertSubscription(
      SubscriptionsCompanion.insert(
        id: 'sub-netflix',
        name: 'Netflix Standard',
        amount: 120000,
        billingCycle: 'monthly',
        nextBillingDate: nowMs,
        createdAt: nowMs,
        updatedAt: nowMs,
      ),
    );
    await db.insertTransaction(
      TransactionsCompanion.insert(
        id: 'tx-1',
        amount: 35000,
        type: 'expense',
        merchant: 'Kopi Kenangan',
        categoryId: const Value(DefaultCategoryIds.foodDrink),
        sourceApp: 'BCA',
        captureMethod: 'android_notif',
        timestamp: nowMs,
        createdAt: nowMs,
        updatedAt: nowMs,
      ),
    );

    final backup = await service.buildFullBackup();
    final backupText = utf8.decode(backup.bytes);
    expect(backupText, contains('Kopi Kenangan'));
    expect(backupText, contains('Netflix Standard'));
    expect(backupText, isNot(contains('email_last_sync_at')));

    final preview = service.inspectBackupJson(backupText);
    expect(preview.transactionCount, 1);
    expect(preview.subscriptionCount, 1);

    // Add a second local transaction, then test MERGE restore (keeps tx-local + tx-1)
    await db.clearTransactionsAndLogs();
    await db.insertTransaction(
      TransactionsCompanion.insert(
        id: 'tx-local',
        amount: 25000,
        type: 'expense',
        merchant: 'Warteg Bahari',
        categoryId: const Value(DefaultCategoryIds.foodDrink),
        sourceApp: 'Cash',
        captureMethod: 'manual',
        timestamp: nowMs,
        createdAt: nowMs,
        updatedAt: nowMs,
      ),
    );

    await service.restoreBackupJson(backupText, mode: BackupRestoreMode.merge);
    final mergedTxs = await db.getAllTransactions();
    expect(mergedTxs.length, 2);
    expect(mergedTxs.any((t) => t.id == 'tx-local'), isTrue);
    expect(mergedTxs.any((t) => t.id == 'tx-1'), isTrue);

    // Now test REPLACE restore (clean snapshot -> only tx-1 remains)
    await service.restoreBackupJson(
      backupText,
      mode: BackupRestoreMode.replace,
    );
    final replacedTxs = await db.getAllTransactions();
    expect(replacedTxs.length, 1);
    expect(replacedTxs.first.id, 'tx-1');
    expect(await db.getConfig(AppConfigKeys.monthlyBudgetIdr), '6000000');
    expect(
      await db.getConfig(AppConfigKeys.ownerName),
      'Raka Pratama Putra Wijaya',
    );
    expect(await db.getConfig(AppConfigKeys.ownerNameAliases), '["Raka P W"]');
  });

  test('rejects invalid or non-Ting backup files cleanly', () {
    expect(
      () => service.inspectBackupJson('not json at all'),
      throwsFormatException,
    );
    expect(
      () => service.inspectBackupJson('{"app":"Other","schemaVersion":1}'),
      throwsFormatException,
    );
    expect(
      XlsxExporter.xmlEscape('A & B < C > "D"'),
      'A &amp; B &lt; C &gt; &quot;D&quot;',
    );
  });

  test('exports multi-currency Excel with Amount, Currency, and Base Currency columns',
      () async {
    final nowMs = DateTime(2026, 12, 23, 10, 0).toUtc().millisecondsSinceEpoch;
    await db.setConfig(AppConfigKeys.baseCurrency, 'USD');
    await db.setConfig(
      AppConfigKeys.fxRatesJson,
      '{"USD":1.0,"IDR":16000.0}',
    );
    await db.insertTransaction(
      TransactionsCompanion.insert(
        id: 'tx-usd',
        amount: 2000, // $20.00
        currency: const Value('USD'),
        type: 'expense',
        merchant: 'OpenAI ChatGPT',
        categoryId: const Value(DefaultCategoryIds.subscriptions),
        sourceApp: 'OpenAI',
        captureMethod: 'email',
        timestamp: nowMs,
        createdAt: nowMs,
        updatedAt: nowMs,
      ),
    );
    await db.insertTransaction(
      TransactionsCompanion.insert(
        id: 'tx-idr',
        amount: 160000, // Rp 160.000 -> $10.00
        currency: const Value('IDR'),
        type: 'expense',
        merchant: 'Fore Coffee',
        categoryId: const Value(DefaultCategoryIds.foodDrink),
        sourceApp: 'BCA',
        captureMethod: 'android_notif',
        timestamp: nowMs,
        createdAt: nowMs,
        updatedAt: nowMs,
      ),
    );

    final export = await service.buildTransactionsExcel();
    final entries = _readZipUtf8Entries(export.bytes);
    final sheet1 = entries['xl/worksheets/sheet1.xml']!;
    final sheet2 = entries['xl/worksheets/sheet2.xml']!;

    expect(sheet1, contains('Amount (USD)'));
    expect(sheet1, contains('<t>USD</t>'));
    expect(sheet1, contains('<t>IDR</t>'));
    expect(sheet1, contains('<v>-20.00</v>'));
    expect(sheet1, contains('<v>-160000</v>'));
    expect(sheet1, contains('<v>-10.00</v>'));
    expect(sheet2, contains('Base Currency'));
    expect(sheet2, contains('Total Expense (USD)'));
    expect(sheet2, contains('<v>30.00</v>'));
  });

  test('restores legacy schema v1 backup defaulting currencies cleanly to IDR and round-trips v2',
      () async {
    final nowMs = DateTime(2026, 12, 23, 10, 0).toUtc().millisecondsSinceEpoch;
    final legacyV1 = jsonEncode({
      'app': 'Ting',
      'schemaVersion': 1,
      'exportedAt': '2026-12-20T00:00:00Z',
      'categories': const [],
      'categoryRules': const [],
      'subscriptions': [
        {
          'id': 'sub-legacy',
          'name': 'Spotify',
          'amount': 55000,
          'billingCycle': 'monthly',
          'nextBillingDate': nowMs,
          'reminderDaysBefore': 3,
          'isActive': true,
          'createdAt': nowMs,
          'updatedAt': nowMs,
        },
      ],
      'transactions': [
        {
          'id': 'tx-legacy',
          'amount': 45000,
          'type': 'expense',
          'merchant': 'Kopi Kenangan',
          'sourceApp': 'BCA',
          'captureMethod': 'android_notif',
          'timestamp': nowMs,
          'isAutoCategorized': true,
          'createdAt': nowMs,
          'updatedAt': nowMs,
        },
      ],
      'rawLogs': const [],
      'configs': [
        {'key': AppConfigKeys.monthlyBudgetIdr, 'value': '5000000', 'updatedAt': nowMs},
      ],
    });

    await service.restoreBackupJson(legacyV1, mode: BackupRestoreMode.replace);
    final txs = await db.getAllTransactions();
    final subs = await db.getAllSubscriptions();
    expect(txs.single.currency, 'IDR');
    expect(subs.single.currency, 'IDR');
    expect(await db.getConfig(AppConfigKeys.monthlyBudgetAmount), '5000000');
    expect(await db.getConfig(AppConfigKeys.monthlyBudgetCurrency), 'IDR');

    // Now test v2 round-trip preserving foreign currency + settled override + FX rates
    await db.setConfig(AppConfigKeys.baseCurrency, 'SGD');
    await db.setConfig(AppConfigKeys.fxManualOverridesJson, '{"SGD":1.30}');
    await db.insertTransaction(
      TransactionsCompanion.insert(
        id: 'tx-v2-usd',
        amount: 2000,
        currency: const Value('USD'),
        settledAmount: const Value(328450),
        settledCurrency: const Value('IDR'),
        type: 'expense',
        merchant: 'OpenAI',
        sourceApp: 'BCA',
        captureMethod: 'email',
        timestamp: nowMs,
        createdAt: nowMs,
        updatedAt: nowMs,
      ),
    );
    final v2Backup = await service.buildFullBackup();
    expect(v2Backup.preview.schemaVersion, 2);

    await service.restoreBackupJson(
      utf8.decode(v2Backup.bytes),
      mode: BackupRestoreMode.replace,
    );
    final restoredUsd = await db.getTransactionById('tx-v2-usd');
    expect(restoredUsd?.currency, 'USD');
    expect(restoredUsd?.settledAmount, 328450);
    expect(restoredUsd?.settledCurrency, 'IDR');
    expect(await db.getConfig(AppConfigKeys.baseCurrency), 'SGD');
    expect(await db.getConfig(AppConfigKeys.fxManualOverridesJson), '{"SGD":1.30}');
  });
}
