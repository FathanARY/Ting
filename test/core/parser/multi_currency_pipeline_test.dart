import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ting/core/database/default_seeds.dart';
import 'package:ting/core/database/ting_database.dart';
import 'package:ting/core/models/currency.dart';
import 'package:ting/core/models/domain_enums.dart';
import 'package:ting/core/models/raw_input.dart';
import 'package:ting/core/parser/custom_parser_rule.dart';
import 'package:ting/core/parser/deduplicator.dart';
import 'package:ting/core/parser/statement_parser.dart';
import 'package:ting/core/parser/subscription_matcher.dart';
import 'package:ting/core/parser/transaction_parser.dart';
import 'package:ting/core/services/ingestion_pipeline.dart';

void main() {
  const parser = TransactionParser();
  const dedup = Deduplicator();
  const subMatcher = SubscriptionMatcher();
  const stmtParser = StatementParser();
  final ts = DateTime(2026, 12, 23, 10, 0);

  group('Multi-Currency TransactionParser', () {
    test('parses USD, SGD, EUR, GBP, JPY, MYR, and suffix currency formats into minor units', () {
      final usd = parser.parse(
        RawInput(
          sourceApp: 'OpenAI',
          rawText: 'Your receipt from OpenAI: You paid \$20.00 for ChatGPT Plus.',
          timestamp: ts,
          captureMethod: CaptureMethod.email,
        ),
      ) as ParseSuccess;
      expect(usd.transaction.amount, 2000);
      expect(usd.transaction.currency, 'USD');
      expect(usd.transaction.merchant, 'ChatGPT Plus');
      expect(usd.transaction.type, TransactionType.expense);

      final sgd = parser.parse(
        RawInput(
          sourceApp: 'DBS',
          rawText: 'DBS: You spent S\$15.50 at Starbucks Singapore.',
          timestamp: ts,
          captureMethod: CaptureMethod.androidNotif,
        ),
      ) as ParseSuccess;
      expect(sgd.transaction.amount, 1550);
      expect(sgd.transaction.currency, 'SGD');
      expect(sgd.transaction.merchant, 'Starbucks Singapore');

      final eur = parser.parse(
        RawInput(
          sourceApp: 'Email',
          rawText: 'Receipt from Hetzner: Invoice paid €9,99.',
          timestamp: ts,
          captureMethod: CaptureMethod.email,
        ),
      ) as ParseSuccess;
      expect(eur.transaction.amount, 999);
      expect(eur.transaction.currency, 'EUR');

      final jpy = parser.parse(
        RawInput(
          sourceApp: 'Suica',
          rawText: 'Payment of ¥1,500 at 7-Eleven Tokyo confirmed.',
          timestamp: ts,
          captureMethod: CaptureMethod.androidNotif,
        ),
      ) as ParseSuccess;
      expect(jpy.transaction.amount, 1500);
      expect(jpy.transaction.currency, 'JPY');

      final myr = parser.parse(
        RawInput(
          sourceApp: 'Maybank',
          rawText: 'Maybank: Payment of RM 45.20 at Grab Malaysia successful.',
          timestamp: ts,
          captureMethod: CaptureMethod.androidNotif,
        ),
      ) as ParseSuccess;
      expect(myr.transaction.amount, 4520);
      expect(myr.transaction.currency, 'MYR');

      final suffixUsd = parser.parse(
        RawInput(
          sourceApp: 'Apple',
          rawText: 'Receipt from Apple: Charged 14.99 USD for iCloud+ 2TB.',
          timestamp: ts,
          captureMethod: CaptureMethod.email,
        ),
      ) as ParseSuccess;
      expect(suffixUsd.transaction.amount, 1499);
      expect(suffixUsd.transaction.currency, 'USD');
    });

    test('resolves ambiguous \$ and ¥ using Smart Context rules', () {
      // Bare $ defaults to USD when Base Currency is IDR
      final usdDefault = parser.parse(
        RawInput(
          sourceApp: 'Card',
          rawText: 'You paid \$12.50 at Coffee Shop.',
          timestamp: ts,
          captureMethod: CaptureMethod.androidNotif,
        ),
        defaultCurrency: 'IDR',
      ) as ParseSuccess;
      expect(usdDefault.transaction.currency, 'USD');
      expect(usdDefault.transaction.amount, 1250);

      // Bare $ resolves to SGD when Base Currency is SGD
      final sgdBase = parser.parse(
        RawInput(
          sourceApp: 'Card',
          rawText: 'You paid \$12.50 at Kopitiam.',
          timestamp: ts,
          captureMethod: CaptureMethod.androidNotif,
        ),
        defaultCurrency: 'SGD',
      ) as ParseSuccess;
      expect(sgdBase.transaction.currency, 'SGD');
      expect(sgdBase.transaction.amount, 1250);

      // Bare $ resolves to SGD when source hints DBS / Singapore even if Base is IDR
      final sgdHint = parser.parse(
        RawInput(
          sourceApp: 'DBS',
          rawText: 'DBS PayLah: Paid \$8.90 at Ya Kun Kaya Toast Singapore.',
          timestamp: ts,
          captureMethod: CaptureMethod.androidNotif,
        ),
        defaultCurrency: 'IDR',
      ) as ParseSuccess;
      expect(sgdHint.transaction.currency, 'SGD');

      // Bare ¥ defaults to JPY, resolves to CNY when Base Currency is CNY
      final jpyDefault = parser.parse(
        RawInput(
          sourceApp: 'Card',
          rawText: 'Paid ¥850 at Lawson.',
          timestamp: ts,
          captureMethod: CaptureMethod.androidNotif,
        ),
        defaultCurrency: 'IDR',
      ) as ParseSuccess;
      expect(jpyDefault.transaction.currency, 'JPY');
      expect(jpyDefault.transaction.amount, 850);

      final cnyBase = parser.parse(
        RawInput(
          sourceApp: 'Alipay',
          rawText: 'Paid ¥32.50 at Luckin Coffee.',
          timestamp: ts,
          captureMethod: CaptureMethod.androidNotif,
        ),
        defaultCurrency: 'CNY',
      ) as ParseSuccess;
      expect(cnyBase.transaction.currency, 'CNY');
      expect(cnyBase.transaction.amount, 3250);
    });

    test('rejects foreign OTP, promos, and FX news figures cleanly', () {
      expect(
        parser.parse(
          RawInput(
            sourceApp: 'Bank',
            rawText: 'Your verification code is 492011 for \$20.00 payment. Do not share.',
            timestamp: ts,
            captureMethod: CaptureMethod.androidNotif,
          ),
        ),
        isA<ParseIgnored>(),
      );
      expect(
        parser.parse(
          RawInput(
            sourceApp: 'Promo',
            rawText: 'Flash Sale! Up to 50% off, min. spend \$50 at our store.',
            timestamp: ts,
            captureMethod: CaptureMethod.email,
          ),
        ),
        isA<ParseIgnored>(),
      );
      expect(
        parser.parse(
          RawInput(
            sourceApp: 'News',
            rawText: 'Kurs hari ini 1 USD = Rp 16.250/USD di pasar spot.',
            timestamp: ts,
            captureMethod: CaptureMethod.email,
          ),
        ),
        isA<ParseIgnored>(),
      );
    });

    test('supports defaultCurrency on CustomParserRule', () {
      final rule = CustomParserRule(
        id: 'wise_usd',
        name: 'Wise USD',
        sourceApp: 'Wise',
        sourceContains: 'wise',
        defaultCurrency: 'USD',
        pattern: CustomParserRule.buildGuidedRegex(
          triggerKeyword: 'Wise',
          amountPrefix: 'spent',
          merchantPrefix: 'at',
        ),
      );

      final res = parser.parse(
        RawInput(
          sourceApp: 'Wise',
          rawText: 'Wise: You spent 18.75 at Figma.',
          timestamp: ts,
          captureMethod: CaptureMethod.androidNotif,
        ),
        customRules: [rule],
      ) as ParseSuccess;

      expect(res.transaction.amount, 1875);
      expect(res.transaction.currency, 'USD');
      expect(res.transaction.merchant, 'Figma');
    });
  });

  group('Cross-Currency Smart Deduplication', () {
    const rates = FxRateTable(
      marketRatesPerUsd: {'USD': 1.0, 'IDR': 16200.0, 'SGD': 1.34},
    );
    final t0 = DateTime.utc(2026, 12, 23, 3, 0);

    test('merges USD email + IDR bank charge within ±5% regardless of arrival order', () {
      // Order 1: Foreign receipt ($20.00 USD) arrives first, bank notif (Rp 328.450 ~ +1.4% markup) arrives second
      final existingForeign = DedupCandidate(
        id: 'tx-usd',
        amount: 2000,
        currency: 'USD',
        type: TransactionType.expense,
        merchant: 'OpenAI ChatGPT Plus',
        sourceApp: 'OpenAI',
        timestampMs: t0.millisecondsSinceEpoch,
      );
      final incomingBank = ParsedTransaction(
        amount: 328450,
        currency: 'IDR',
        type: TransactionType.expense,
        merchant: 'OPENAI',
        sourceApp: 'BCA',
        timestamp: t0.add(const Duration(minutes: 1)),
      );

      final merge1 = dedup.findTier2Match(
        incoming: incomingBank,
        windowCandidates: [existingForeign],
        fxRates: rates,
        baseCurrency: 'IDR',
      );
      expect(merge1, isNotNull);
      expect(merge1!.isCrossCurrencyMerge, isTrue);
      expect(merge1.enrichedAmount, isNull); // keeps existing USD 2000 primary
      expect(merge1.enrichedSettledAmount, 328450);
      expect(merge1.enrichedSettledCurrency, 'IDR');
      expect(merge1.enrichedSourceApp, 'BCA');

      // Order 2: Bank notif (Rp 328.450 IDR) arrives first, USD email arrives second
      final existingBank = DedupCandidate(
        id: 'tx-idr',
        amount: 328450,
        currency: 'IDR',
        type: TransactionType.expense,
        merchant: 'OPENAI',
        sourceApp: 'BCA',
        timestampMs: t0.millisecondsSinceEpoch,
      );
      final incomingForeign = ParsedTransaction(
        amount: 2000,
        currency: 'USD',
        type: TransactionType.expense,
        merchant: 'OpenAI ChatGPT Plus',
        sourceApp: 'OpenAI',
        timestamp: t0.add(const Duration(minutes: 2)),
      );

      final merge2 = dedup.findTier2Match(
        incoming: incomingForeign,
        windowCandidates: [existingBank],
        fxRates: rates,
        baseCurrency: 'IDR',
      );
      expect(merge2, isNotNull);
      expect(merge2!.isCrossCurrencyMerge, isTrue);
      expect(merge2.enrichedAmount, 2000);
      expect(merge2.enrichedCurrency, 'USD');
      expect(merge2.enrichedSettledAmount, 328450);
      expect(merge2.enrichedSettledCurrency, 'IDR');
    });

    test('does not false-merge unrelated merchants or FX drift > 5%', () {
      final existing = DedupCandidate(
        id: 'tx-1',
        amount: 324000,
        currency: 'IDR',
        type: TransactionType.expense,
        merchant: 'Uniqlo Grand Indonesia',
        sourceApp: 'BCA',
        timestampMs: t0.millisecondsSinceEpoch,
      );
      // Unrelated named merchant with same converted value
      expect(
        dedup.findTier2Match(
          incoming: ParsedTransaction(
            amount: 2000,
            currency: 'USD',
            type: TransactionType.expense,
            merchant: 'OpenAI ChatGPT',
            sourceApp: 'OpenAI',
            timestamp: t0.add(const Duration(minutes: 1)),
          ),
          windowCandidates: [existing],
          fxRates: rates,
          baseCurrency: 'IDR',
        ),
        isNull,
      );

      // Same merchant but > 5% price discrepancy ($25 USD vs Rp 324.000)
      final existingOpenAi = DedupCandidate(
        id: 'tx-2',
        amount: 324000,
        currency: 'IDR',
        type: TransactionType.expense,
        merchant: 'OpenAI',
        sourceApp: 'BCA',
        timestampMs: t0.millisecondsSinceEpoch,
      );
      expect(
        dedup.findTier2Match(
          incoming: ParsedTransaction(
            amount: 2500,
            currency: 'USD',
            type: TransactionType.expense,
            merchant: 'OpenAI',
            sourceApp: 'OpenAI',
            timestamp: t0.add(const Duration(minutes: 1)),
          ),
          windowCandidates: [existingOpenAi],
          fxRates: rates,
          baseCurrency: 'IDR',
        ),
        isNull,
      );
    });
  });

  group('Cross-Currency SubscriptionMatcher', () {
    const rates = FxRateTable(
      marketRatesPerUsd: {'USD': 1.0, 'IDR': 16200.0},
    );

    test('matches IDR bank charge against USD subscription within ±10%', () {
      final due = DateTime(2026, 12, 23).toUtc().millisecondsSinceEpoch;
      final sub = SubscriptionSpec(
        id: 'sub-gpt',
        name: 'ChatGPT Plus',
        amount: 2000, // $20.00
        currency: 'USD',
        billingCycle: BillingCycle.monthly,
        nextBillingDateMs: due,
        reminderDaysBefore: 3,
        matchKeyword: 'openai',
      );

      final matched = subMatcher.findMatch(
        amount: 332000, // ~ $20.49 (+2.5%)
        currency: 'IDR',
        fxRates: rates,
        type: TransactionType.expense,
        merchant: 'OPENAI *CHATGPT',
        rawText: 'BCA: Pembayaran Rp 332.000 di OPENAI *CHATGPT berhasil.',
        timestamp: DateTime(2026, 12, 23, 9, 0),
        activeSubscriptions: [sub],
      );
      expect(matched?.id, 'sub-gpt');
    });

    test('sums mixed-currency active subscriptions into target Base Currency', () {
      final subs = [
        SubscriptionSpec(
          id: '1',
          name: 'ChatGPT Plus',
          amount: 2000, // $20.00 -> Rp 324.000
          currency: 'USD',
          billingCycle: BillingCycle.monthly,
          nextBillingDateMs: 0,
          reminderDaysBefore: 3,
        ),
        SubscriptionSpec(
          id: '2',
          name: 'Spotify',
          amount: 55000, // Rp 55.000
          currency: 'IDR',
          billingCycle: BillingCycle.monthly,
          nextBillingDateMs: 0,
          reminderDaysBefore: 3,
        ),
      ];
      expect(
        SubscriptionMatcher.totalMonthlyFixedCostInCurrency(
          subs,
          targetCurrency: 'IDR',
          fxRates: rates,
        ),
        379000,
      );
    });
  });

  group('Multi-Currency StatementParser', () {
    test('parses multi-currency CSV with Currency column accurately', () {
      const csv = '''
Date,Time,Type,Merchant,Amount,Currency,Amount (IDR),Category,Source
2026-12-20,09:15,Expense,OpenAI ChatGPT,-20.00,USD,-324000,Subscriptions,BCA
2026-12-21,14:20,Expense,Fore Coffee,-38000,IDR,-38000,Food & Drink,BCA
''';
      final table = StatementParser.parseCsvTable(csv);
      final parsed = stmtParser.parseTabular(table);
      expect(parsed.rows.length, 2);
      expect(parsed.rows[0].amount, 2000);
      expect(parsed.rows[0].currency, 'USD');
      expect(parsed.rows[1].amount, 38000);
      expect(parsed.rows[1].currency, 'IDR');
    });

    test('parses USD PDF e-Statement including sub-\$10 amounts', () {
      const pdfPage = '''
Statement Period: December 2026
Account Currency: USD
20/12/2026 STARBUCKS COFFEE \$4.50 DB 1,245.50
21/12/2026 OPENAI CHATGPT PLUS \$20.00 DB 1,225.50
''';
      final parsed = stmtParser.parsePdfPages([pdfPage]);
      expect(parsed.detectedCurrency, 'USD');
      expect(parsed.rows.length, 2);
      expect(parsed.rows[0].amount, 450);
      expect(parsed.rows[0].currency, 'USD');
      expect(parsed.rows[1].amount, 2000);
      expect(parsed.rows[1].currency, 'USD');
    });
  });

  group('IngestionPipeline End-to-End Cross-Currency Merge', () {
    late TingDatabase db;
    late IngestionPipeline pipeline;

    setUp(() async {
      db = TingDatabase(NativeDatabase.memory());
      await db.seedDefaults();
      pipeline = IngestionPipeline(database: db);
    });

    tearDown(() async {
      await db.close();
    });

    test('persists merged USD original + IDR actual settled charge in SQLite', () async {
      await db.setConfig(AppConfigKeys.baseCurrency, 'IDR');

      final first = await pipeline.ingest(
        RawInput(
          sourceApp: 'OpenAI',
          rawText: 'Your receipt from OpenAI: You paid \$20.00 for ChatGPT Plus.',
          timestamp: ts,
          captureMethod: CaptureMethod.email,
        ),
      );
      expect(first.status, RawLogStatus.parsed);

      final second = await pipeline.ingest(
        RawInput(
          sourceApp: 'BCA',
          rawText: 'myBCA: Pembayaran sebesar Rp 328.450 di OPENAI berhasil.',
          timestamp: ts.add(const Duration(minutes: 1)),
          captureMethod: CaptureMethod.androidNotif,
        ),
      );
      expect(second.status, RawLogStatus.duplicate);
      expect(second.wasTier2Merged, isTrue);

      final txs = await db.getAllTransactions();
      expect(txs.length, 1);
      expect(txs.first.amount, 2000);
      expect(txs.first.currency, 'USD');
      expect(txs.first.settledAmount, 328450);
      expect(txs.first.settledCurrency, 'IDR');
      expect(txs.first.sourceApp, 'BCA');
      expect(txs.first.merchant, 'ChatGPT Plus');
    });
  });
}
