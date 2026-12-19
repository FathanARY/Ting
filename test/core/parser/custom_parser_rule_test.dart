import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ting/core/database/ting_database.dart';
import 'package:ting/core/models/domain_enums.dart';
import 'package:ting/core/models/raw_input.dart';
import 'package:ting/core/parser/custom_parser_rule.dart';
import 'package:ting/core/parser/transaction_parser.dart';
import 'package:ting/core/services/custom_parser_service.dart';
import 'package:ting/core/services/ingestion_pipeline.dart';

void main() {
  const parser = TransactionParser();
  final now = DateTime(2026, 12, 19, 14, 30);

  group('CustomParserRule & TransactionParser integration', () {
    test('Guided Builder regex parses amount and merchant regardless of order', () {
      final regex = CustomParserRule.buildGuidedRegex(
        triggerKeyword: 'Allo',
        amountPrefix: 'sebesar',
        merchantPrefix: 'di',
      );
      expect(CustomParserRule.validateRegex(regex), isNull);

      final rule = CustomParserRule(
        id: 'cp_allo',
        name: 'Allo Bank QRIS',
        sourceApp: 'Allo Bank',
        sourceContains: 'Allo',
        pattern: regex,
        typeMode: CustomParserTypeMode.expense,
      );

      // Merchant before amount
      final res1 = parser.parse(
        RawInput(
          sourceApp: 'Allo Bank',
          rawText: 'Allo Pay di Kopi Tuku sebesar Rp 35.000 berhasil',
          timestamp: now,
          captureMethod: CaptureMethod.androidNotif,
        ),
        customRules: [rule],
      );
      expect(res1, isA<ParseSuccess>());
      final tx1 = (res1 as ParseSuccess).transaction;
      expect(tx1.amount, 35000);
      expect(tx1.merchant, 'Kopi Tuku');
      expect(tx1.sourceApp, 'Allo Bank');
      expect(tx1.type, TransactionType.expense);
      expect(tx1.matchedTemplate, 'custom:cp_allo');

      // Multi-line: Amount before merchant
      final multiLineRule = CustomParserRule(
        id: 'cp_mega',
        name: 'Bank Mega Slip',
        sourceApp: 'Bank Mega',
        pattern: CustomParserRule.buildGuidedRegex(
          amountPrefix: 'Nominal',
          merchantPrefix: 'Merchant',
        ),
      );
      final res2 = parser.parse(
        RawInput(
          sourceApp: 'Unknown',
          rawText: 'Nominal: Rp 120.000\nMerchant: Warung Tekko\nStatus: Sukses',
          timestamp: now,
          captureMethod: CaptureMethod.ocrShare,
        ),
        customRules: [multiLineRule],
      );
      expect(res2, isA<ParseSuccess>());
      final tx2 = (res2 as ParseSuccess).transaction;
      expect(tx2.amount, 120000);
      expect(tx2.merchant, 'Warung Tekko');
      expect(tx2.sourceApp, 'Bank Mega');
    });

    test('Advanced named-group regex supports non-Rp bespoke phrasing & forced income', () {
      const rule = CustomParserRule(
        id: 'cp_bjb',
        name: 'Bank BJB Custom',
        sourceApp: 'Bank BJB',
        sourceContains: 'BJB',
        pattern: r'BJB\s+CR\s+(?<amount>[0-9.,]+)\s+FROM\s+(?<merchant>[A-Z0-9 ]+)',
        typeMode: CustomParserTypeMode.income,
        isGuided: false,
      );

      final outcome = parser.parse(
        RawInput(
          sourceApp: 'Bank BJB',
          rawText: 'BJB CR 2.500.000 FROM PT KARYA NUSANTARA',
          timestamp: now,
          captureMethod: CaptureMethod.androidNotif,
        ),
        customRules: const [rule],
      );
      expect(outcome, isA<ParseSuccess>());
      final tx = (outcome as ParseSuccess).transaction;
      expect(tx.amount, 2500000);
      expect(tx.type, TransactionType.income);
      expect(tx.merchant, 'PT Karya Nusantara');
      expect(tx.sourceApp, 'Bank BJB');
    });

    test('OTP rejection always takes precedence over custom rules', () {
      const overlyBroadRule = CustomParserRule(
        id: 'cp_broad',
        name: 'Broad rule',
        sourceApp: 'MyBank',
        pattern: r'(?<amount>[0-9]{4,})',
      );

      final otpOutcome = parser.parse(
        RawInput(
          sourceApp: 'MyBank',
          rawText: 'Kode OTP transaksi Anda adalah 849201. Jangan berikan kepada siapapun.',
          timestamp: now,
          captureMethod: CaptureMethod.androidNotif,
        ),
        customRules: const [overlyBroadRule],
      );
      expect(otpOutcome, isA<ParseIgnored>());
    });

    test('malformed regex and disabled rules are skipped safely', () {
      const badRule = CustomParserRule(
        id: 'cp_bad',
        name: 'Broken',
        sourceApp: 'Broken',
        pattern: '(?<amount>[0-9+',
      );
      const disabledRule = CustomParserRule(
        id: 'cp_off',
        name: 'Disabled',
        sourceApp: 'CustomX',
        pattern: r'XAMT\s+(?<amount>[0-9.]+)',
        enabled: false,
      );

      expect(CustomParserRule.validateRegex(badRule.pattern), isNotNull);

      final outcome = parser.parse(
        RawInput(
          sourceApp: 'CustomX',
          rawText: 'XAMT 45.000',
          timestamp: now,
          captureMethod: CaptureMethod.androidNotif,
        ),
        customRules: const [badRule, disabledRule],
      );
      expect(outcome, isA<ParseIgnored>());
    });

    test('IngestionPipeline loads saved CustomParserRule and re-parses failed logs', () async {
      final db = TingDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      final pipeline = IngestionPipeline(database: db);
      final customParsers = CustomParserService(database: db);

      // Initially fails because amount has no Rp/IDR prefix (only financial signal 'Transfer').
      final initial = await pipeline.ingest(
        RawInput(
          sourceApp: 'Bank Nano',
          rawText: 'Transfer NanoPay ke Bakmi GM senilai 64.000 selesai',
          timestamp: now,
          captureMethod: CaptureMethod.androidNotif,
        ),
      );
      expect(initial.status, RawLogStatus.failed);

      // User adds a custom parser rule via CustomParserService.
      await customParsers.saveRule(
        CustomParserRule(
          id: '',
          name: 'Bank Nano',
          sourceApp: 'Bank Nano',
          sourceContains: 'NanoPay',
          pattern: CustomParserRule.buildGuidedRegex(
            triggerKeyword: 'NanoPay',
            amountPrefix: 'senilai',
            merchantPrefix: 'ke',
          ),
          typeMode: CustomParserTypeMode.expense,
        ),
      );

      // Re-parse failed logs -> succeeds cleanly!
      final reparsedCount = await pipeline.reparseAllFailed();
      expect(reparsedCount, 1);

      final txs = await db.getAllTransactions();
      expect(txs, hasLength(1));
      expect(txs.first.amount, 64000);
      expect(txs.first.merchant, 'Bakmi GM');
      expect(txs.first.sourceApp, 'Bank Nano');
    });
  });
}
