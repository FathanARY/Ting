import 'package:flutter_test/flutter_test.dart';

import 'package:ting/core/models/domain_enums.dart';
import 'package:ting/core/parser/statement_parser.dart';
import 'package:ting/core/services/xlsx_exporter.dart';

void main() {
  const parser = StatementParser();

  group('StatementParser — CSV & XLSX', () {
    test('parses BCA KlikBCA CSV with banner header, DD/MM dates, DB/CR, and skips balances', () {
      const bcaCsv = '''
No. Rekening,1234567890
Nama,BUDI SANTOSO
Periode,DESEMBER 2026
Kode Mata Uang,IDR

Tanggal,Keterangan,Cabang,Jumlah,Saldo
PEND,SALDO AWAL,0000,0.00,10000000.00
18/12,QRIS MPM FORE COFFEE SENOPATI,0000,"45,000.00 DB","9,955,000.00"
18/12,TRSF E-BANKING CR PT KARYA DIGITAL GAJI,0000,"8,500,000.00 CR","18,455,000.00"
19/12,TRANSAKSI DEBIT NETFLIX.COM,0000,"186,000.00 DB","18,269,000.00"
,SALDO AKHIR,,"18,269,000.00",
''';

      final table = StatementParser.parseCsvTable(bcaCsv);
      final result = parser.parseTabular(table);

      expect(result.detectedBank, 'BCA');
      expect(result.rows, hasLength(3));

      expect(result.rows[0].timestamp.year, 2026);
      expect(result.rows[0].timestamp.month, 12);
      expect(result.rows[0].timestamp.day, 18);
      expect(result.rows[0].amount, 45000);
      expect(result.rows[0].type, TransactionType.expense);
      expect(result.rows[0].merchant, 'Fore Coffee Senopati');

      expect(result.rows[1].amount, 8500000);
      expect(result.rows[1].type, TransactionType.income);

      expect(result.rows[2].amount, 186000);
      expect(result.rows[2].type, TransactionType.expense);
      expect(result.rows[2].merchant, 'Netflix.com');
    });

    test('parses semicolon-delimited Mandiri CSV with separate Debit and Kredit columns', () {
      const mandiriCsv = '''
Bank Mandiri - Rekening Tabungan
Tanggal;Keterangan;Debit;Kredit;Saldo
15/12/2026;QRIS STARBUCKS GRAND INDONESIA;65.000;0;5.000.000
16/12/2026;TRANSFER DARI ANDI WIJAYA;0;500.000;5.500.000
16/12/2026;TOTAL DEBIT;65.000;500.000;
''';

      final table = StatementParser.parseCsvTable(mandiriCsv);
      final result = parser.parseTabular(table);

      expect(result.detectedBank, 'Mandiri');
      expect(result.rows, hasLength(2));
      expect(result.rows[0].amount, 65000);
      expect(result.rows[0].type, TransactionType.expense);
      expect(result.rows[0].sourceApp, 'Mandiri');
      expect(result.rows[1].amount, 500000);
      expect(result.rows[1].type, TransactionType.income);
    });

    test('pure-Dart XLSX reader round-trips Ting exported Excel workbook', () {
      final xlsxBytes = XlsxExporter.buildTransactionsWorkbook(
        rows: const [
          XlsxTransactionRow(
            dateLabel: '2026-12-18',
            timeLabel: '14:20',
            typeLabel: 'Expense',
            merchant: 'Fore Coffee',
            amountMinor: 45000,
            currency: 'IDR',
            amountBaseMinor: 45000,
            isExpense: true,
            categoryName: 'Food & Drink',
            sourceApp: 'BCA',
            captureLabel: 'Notification',
            note: 'Iced latte',
          ),
          XlsxTransactionRow(
            dateLabel: '2026-12-19',
            timeLabel: '09:00',
            typeLabel: 'Income',
            merchant: 'PT Karya Digital',
            amountMinor: 8500000,
            currency: 'IDR',
            amountBaseMinor: 8500000,
            isExpense: false,
            categoryName: 'Income',
            sourceApp: 'Bank Jago',
            captureLabel: 'Email',
            note: 'Salary',
          ),
        ],
        periodLabel: 'December 2026',
        totalExpenseBaseMinor: 45000,
        totalIncomeBaseMinor: 8500000,
        monthlySubscriptionsBaseMinor: 0,
        exportedAtLabel: '2026-12-19 19:00',
      );

      final table = StatementParser.parseXlsxTable(xlsxBytes);
      expect(table.length, 3); // header + 2 rows

      final parsed = parser.parseTabular(table);
      expect(parsed.rows, hasLength(2));
      expect(parsed.rows[0].merchant, 'Fore Coffee');
      expect(parsed.rows[0].amount, 45000);
      expect(parsed.rows[0].type, TransactionType.expense);
      expect(parsed.rows[0].sourceApp, 'BCA');
      expect(parsed.rows[0].note, 'Iced latte');

      expect(parsed.rows[1].merchant, 'PT Karya Digital');
      expect(parsed.rows[1].amount, 8500000);
      expect(parsed.rows[1].type, TransactionType.income);
      expect(parsed.rows[1].sourceApp, 'Bank Jago');
    });
  });

  group('StatementParser — PDF e-Statement Text', () {
    test('parses multi-line BCA e-Statement PDF text and ignores running balance & footers', () {
      const page1 = '''
PT BANK CENTRAL ASIA TBK
REKENING TAHAPAN
PERIODE : DESEMBER 2026
TANGGAL KETERANGAN CBG MUTASI SALDO
01/12 SALDO AWAL 12,500,000.00
05/12 QRIS MPM KOPI KENANGAN
      GRAND INDONESIA 38,000.00 DB 12,462,000.00
10/12 TRSF E-BANKING CR
      PT NUSANTARA TECH 7,500,000.00 CR 19,962,000.00
12/12 TRANSAKSI DEBIT SPOTIFY AB 54,990.00 DB 19,907,010.00
Halaman 1 dari 1
SALDO AKHIR : 19,907,010.00
''';

      final result = parser.parsePdfPages(const [page1]);
      expect(result.detectedBank, 'BCA');
      expect(result.rows, hasLength(3));

      expect(result.rows[0].timestamp, DateTime(2026, 12, 5, 12, 0));
      expect(result.rows[0].amount, 38000);
      expect(result.rows[0].type, TransactionType.expense);
      expect(result.rows[0].merchant, contains('Kopi Kenangan'));

      expect(result.rows[1].timestamp, DateTime(2026, 12, 10, 12, 0));
      expect(result.rows[1].amount, 7500000);
      expect(result.rows[1].type, TransactionType.income);

      expect(result.rows[2].amount, 54990);
      expect(result.rows[2].type, TransactionType.expense);
      expect(result.rows[2].merchant, contains('Spotify'));
    });
  });
}
