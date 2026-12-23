import 'package:flutter_test/flutter_test.dart';
import 'package:ting/core/models/currency.dart';
import 'package:ting/core/utils/money_formatter.dart';

void main() {
  group('CurrencyRegistry', () {
    test('supports 24 curated currencies including IDR, USD, SGD, EUR, JPY', () {
      expect(CurrencyRegistry.supported.length, 24);
      for (final code in const ['IDR', 'USD', 'SGD', 'MYR', 'EUR', 'GBP', 'JPY']) {
        expect(CurrencyRegistry.isSupported(code), isTrue);
        expect(CurrencyRegistry.bundledRatesPerUsd.containsKey(code), isTrue);
      }
      expect(CurrencyRegistry.of('IDR').decimalDigits, 0);
      expect(CurrencyRegistry.of('JPY').decimalDigits, 0);
      expect(CurrencyRegistry.of('KRW').decimalDigits, 0);
      expect(CurrencyRegistry.of('VND').decimalDigits, 0);
      expect(CurrencyRegistry.of('USD').decimalDigits, 2);
      expect(CurrencyRegistry.of('SGD').decimalDigits, 2);
      expect(CurrencyRegistry.of('EUR').decimalDigits, 2);
    });

    test('normalizes unknown codes safely', () {
      expect(CurrencyRegistry.normalizeCode(null), 'IDR');
      expect(CurrencyRegistry.normalizeCode('  usd '), 'USD');
      expect(CurrencyRegistry.normalizeCode('bad!'), 'IDR');
      expect(CurrencyRegistry.of('ZAR').code, 'ZAR');
      expect(CurrencyRegistry.of('ZAR').decimalDigits, 2);
    });
  });

  group('FxRateTable', () {
    const table = FxRateTable(
      marketRatesPerUsd: {
        'USD': 1.0,
        'IDR': 16000.0,
        'SGD': 1.35,
        'JPY': 150.0,
      },
      manualOverridesPerUsd: {
        'SGD': 1.25,
      },
    );

    test('manual override takes precedence over market rate', () {
      expect(table.ratePerUsd('SGD'), 1.25);
      expect(table.marketRatePerUsd('SGD'), 1.35);
      expect(table.isManualOverride('SGD'), isTrue);
      expect(table.isManualOverride('IDR'), isFalse);
    });

    test('converts integer minor units across decimal and zero-decimal currencies', () {
      // $20.00 USD (2000 cents) -> IDR (16,000/USD) = Rp 320.000
      expect(
        table.convertMinor(
          amountMinor: 2000,
          fromCurrency: 'USD',
          toCurrency: 'IDR',
        ),
        320000,
      );
      // Rp 320.000 -> USD = 2000 cents ($20.00)
      expect(
        table.convertMinor(
          amountMinor: 320000,
          fromCurrency: 'IDR',
          toCurrency: 'USD',
        ),
        2000,
      );
      // ¥1,500 JPY -> USD (150/USD) = $10.00 (1000 cents)
      expect(
        table.convertMinor(
          amountMinor: 1500,
          fromCurrency: 'JPY',
          toCurrency: 'USD',
        ),
        1000,
      );
      // Identity conversion is lossless
      expect(
        table.convertMinor(
          amountMinor: 1999,
          fromCurrency: 'USD',
          toCurrency: 'USD',
        ),
        1999,
      );
    });

    test('effectiveAmountIn prefers exact settled amount when matching target', () {
      // $20.00 USD billed by bank as Rp 328.450 IDR
      expect(
        table.effectiveAmountIn(
          amountMinor: 2000,
          currency: 'USD',
          targetCurrency: 'IDR',
          settledAmount: 328450,
          settledCurrency: 'IDR',
        ),
        328450,
      );
      expect(
        table.isExactIn(
          currency: 'USD',
          targetCurrency: 'IDR',
          settledAmount: 328450,
          settledCurrency: 'IDR',
        ),
        isTrue,
      );
      // When switching Base Currency to USD, original exact $20.00 is used
      expect(
        table.effectiveAmountIn(
          amountMinor: 2000,
          currency: 'USD',
          targetCurrency: 'USD',
          settledAmount: 328450,
          settledCurrency: 'IDR',
        ),
        2000,
      );
      // When switching Base Currency to JPY, dynamic FX converts from USD
      expect(
        table.isExactIn(
          currency: 'USD',
          targetCurrency: 'JPY',
          settledAmount: 328450,
          settledCurrency: 'IDR',
        ),
        isFalse,
      );
    });

    test('withManualRateInBase edits single currency pair cleanly', () {
      final updated = table.withManualRateInBase(
        currency: 'JPY',
        baseCurrency: 'IDR',
        rateInBase: 110.0, // 1 JPY = 110 IDR
      );
      final next = FxRateTable(
        marketRatesPerUsd: table.marketRatesPerUsd,
        manualOverridesPerUsd: updated,
      );
      expect(
        next.exchangeRate(fromCurrency: 'JPY', toCurrency: 'IDR'),
        closeTo(110.0, 0.0001),
      );
      // Other currencies unaffected
      expect(next.ratePerUsd('IDR'), 16000.0);
    });
  });

  group('MoneyFormatter', () {
    test('formats natural per-currency numbers and signs', () {
      expect(MoneyFormatter.format(1250000, 'IDR'), 'Rp 1.250.000');
      expect(MoneyFormatter.formatSigned(45000, 'IDR', isExpense: true), '-Rp 45.000');
      expect(MoneyFormatter.formatSigned(2000, 'USD', isExpense: true), r'-$20.00');
      expect(MoneyFormatter.formatSigned(1999, 'USD', isExpense: false), r'+$19.99');
      expect(MoneyFormatter.format(1550, 'SGD'), r'S$15.50');
      expect(MoneyFormatter.format(4500, 'MYR'), 'RM 45.00');
      expect(MoneyFormatter.format(125050, 'EUR'), '€1.250,50');
      expect(MoneyFormatter.format(1500, 'JPY'), '¥1,500');
    });

    test('formats compact chart axes per currency style', () {
      expect(MoneyFormatter.formatCompactAxis(500000, 'IDR'), '500 rb');
      expect(MoneyFormatter.formatCompactAxis(1200000, 'IDR'), '1,2 jt');
      expect(MoneyFormatter.formatCompactAxis(150000, 'USD'), '1.5K');
      expect(MoneyFormatter.formatCompactAxis(25000, 'USD'), '250');
      expect(MoneyFormatter.formatCompactAxis(120000000, 'USD'), '1.2M');
    });

    test('parses user decimal and grouped inputs into integer minor units', () {
      expect(MoneyFormatter.parseInputToMinor('50.000', 'IDR'), 50000);
      expect(MoneyFormatter.parseInputToMinor('50000,00', 'IDR'), 50000);
      expect(MoneyFormatter.parseInputToMinor('19.99', 'USD'), 1999);
      expect(MoneyFormatter.parseInputToMinor('1,250.50', 'USD'), 125050);
      expect(MoneyFormatter.parseInputToMinor('1.250,50', 'EUR'), 125050);
      expect(MoneyFormatter.parseInputToMinor('20', 'USD'), 2000);
      expect(MoneyFormatter.parseInputToMinor('19.5', 'USD'), 1950);
      expect(MoneyFormatter.parseInputToMinor('1,500', 'JPY'), 1500);
    });

    test('computes sensible chart axis ceilings for any currency magnitude', () {
      expect(MoneyFormatter.computeNiceAxisMax(420000, 'IDR'), 500000);
      expect(MoneyFormatter.computeNiceAxisMax(4200, 'USD'), 5000); // $42 -> $50
      expect(MoneyFormatter.computeNiceAxisMax(350, 'USD'), 500); // $3.50 -> $5
      expect(MoneyFormatter.computeNiceAxisMax(0, 'USD'), 10000); // $100 default
      expect(MoneyFormatter.computeNiceAxisMax(0, 'IDR'), 500000);
    });
  });
}
