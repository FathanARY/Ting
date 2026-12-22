import 'package:flutter_test/flutter_test.dart';
import 'package:ting/core/models/domain_enums.dart';
import 'package:ting/core/models/raw_input.dart';
import 'package:ting/core/parser/owner_name_matcher.dart';
import 'package:ting/core/parser/transaction_parser.dart';

void main() {
  const parser = TransactionParser();
  final ts = DateTime(2026, 12, 19, 14, 20);

  group('TransactionParser.normalizeIdrAmount', () {
    test('normalizes Indonesian and international IDR strings to int', () {
      expect(TransactionParser.normalizeIdrAmount('50.000'), 50000);
      expect(TransactionParser.normalizeIdrAmount('50.000,00'), 50000);
      expect(TransactionParser.normalizeIdrAmount('150,000.00'), 150000);
      expect(TransactionParser.normalizeIdrAmount('1.250.000'), 1250000);
      expect(TransactionParser.normalizeIdrAmount('1.250.000,00'), 1250000);
      expect(TransactionParser.normalizeIdrAmount('45,000'), 45000);
      expect(TransactionParser.normalizeIdrAmount('38000'), 38000);
      expect(TransactionParser.normalizeIdrAmount('8.500.000'), 8500000);
    });

    test('ignores trailing balance figure when both tx amount and saldo exist', () {
      const msg =
          'myBCA: Pembayaran QRIS sebesar Rp 38.000 di FORE COFFEE SUDIRMAN berhasil. Sisa saldo Rp 4.120.000.';
      expect(parser.extractAmountIdr(msg), 38000);
    });

    test('enforces word boundaries and rejects news scale/FX rate figures', () {
      expect(parser.extractAmountIdr('Tech Corp 2026 Annual Report'), isNull);
      expect(parser.extractAmountIdr('Order ref grp12345 shipped'), isNull);
      expect(parser.extractAmountIdr('Android 15 update available'), isNull);
      expect(parser.extractAmountIdr('Korupsi Rp 271 triliun di sektor tambang'), isNull);
      expect(parser.extractAmountIdr('Subsidi Rp 1,5 juta untuk pekerja'), isNull);
      expect(parser.extractAmountIdr('Kurs hari ini Rp 16.250/USD'), isNull);
      expect(parser.extractAmountIdr('Harga emas Rp 1.540.000 per gram'), isNull);
      expect(parser.extractAmountIdr('Belanja minimal Rp 100.000 dapat kupon'), isNull);
      // Real subscription receipt with `/bulan` must still extract cleanly
      expect(
        parser.extractAmountIdr(
          'Spotify Premium — Pembayaran Rp 54.990/bulan berhasil.',
        ),
        54990,
      );
    });
  });

  group('Priority Banks: BCA / myBCA & blu by BCA Digital', () {
    test('parses myBCA QRIS payment', () {
      final outcome = parser.parse(
        RawInput(
          sourceApp: 'BCA',
          rawText:
              'myBCA: Pembayaran QRIS sebesar Rp 38.000 di FORE COFFEE SUDIRMAN berhasil. 19/12 14:20',
          timestamp: ts,
          captureMethod: CaptureMethod.androidNotif,
        ),
      );

      expect(outcome, isA<ParseSuccess>());
      final tx = (outcome as ParseSuccess).transaction;
      expect(tx.amount, 38000);
      expect(tx.type, TransactionType.expense);
      expect(tx.sourceApp, 'BCA');
      expect(tx.merchant, 'Fore Coffee Sudirman');
    });

    test('parses BCA mobile transfer out and VA payment', () {
      final transferOut = parser.parse(
        RawInput(
          sourceApp: 'BCA mobile',
          rawText: 'BCA mobile: Transfer sebesar Rp 150.000 ke ANDI WIJAYA berhasil.',
          timestamp: ts,
          captureMethod: CaptureMethod.androidNotif,
        ),
      ) as ParseSuccess;
      expect(transferOut.transaction.amount, 150000);
      expect(transferOut.transaction.type, TransactionType.expense);
      expect(transferOut.transaction.merchant, 'Andi Wijaya');

      final vaPayment = parser.parse(
        RawInput(
          sourceApp: 'BCA',
          rawText: 'Pembayaran Virtual Account TOKOPEDIA sebesar Rp249.000,00 berhasil.',
          timestamp: ts,
          captureMethod: CaptureMethod.email,
        ),
      ) as ParseSuccess;
      expect(vaPayment.transaction.amount, 249000);
      expect(vaPayment.transaction.type, TransactionType.expense);
      expect(vaPayment.transaction.merchant, 'Tokopedia');
    });

    test('parses BCA incoming transfer / salary including parenthetical notes', () {
      final outcome = parser.parse(
        RawInput(
          sourceApp: 'BCA',
          rawText:
              'BCA: Transfer masuk Rp 8.500.000 dari PT TEKNOLOGI NUSANTARA (Monthly Salary).',
          timestamp: ts,
          captureMethod: CaptureMethod.email,
        ),
      ) as ParseSuccess;
      expect(outcome.transaction.amount, 8500000);
      expect(outcome.transaction.type, TransactionType.income);
      expect(outcome.transaction.merchant, 'PT Teknologi Nusantara');
    });

    test('parses OCR receipt text with // field separators', () {
      final outcome = parser.parse(
        RawInput(
          sourceApp: 'QRIS',
          rawText:
              'STRUK PEMBAYARAN QRIS // Merchant: Uniqlo Grand Indonesia // Total: Rp 249.000 berhasil',
          timestamp: ts,
          captureMethod: CaptureMethod.ocrShare,
        ),
      ) as ParseSuccess;
      expect(outcome.transaction.amount, 249000);
      expect(outcome.transaction.type, TransactionType.expense);
      expect(outcome.transaction.merchant, 'Uniqlo Grand Indonesia');
    });

    test('parses blu by BCA Digital QRIS and transfer', () {
      final qris = parser.parse(
        RawInput(
          sourceApp: 'blu',
          rawText:
              'blu: Pembayaran QRIS Rp 42.000 di KOPI KENANGAN berhasil dari bluAccount',
          timestamp: ts,
          captureMethod: CaptureMethod.androidNotif,
        ),
      ) as ParseSuccess;
      expect(qris.transaction.amount, 42000);
      expect(qris.transaction.sourceApp, 'blu');
      expect(qris.transaction.type, TransactionType.expense);
      expect(qris.transaction.merchant, 'Kopi Kenangan');

      final incoming = parser.parse(
        RawInput(
          sourceApp: 'blu by BCA Digital',
          rawText: 'blu: Uang masuk Rp 500.000 dari REKENING UTAMA berhasil.',
          timestamp: ts,
          captureMethod: CaptureMethod.androidNotif,
        ),
      ) as ParseSuccess;
      expect(incoming.transaction.amount, 500000);
      expect(incoming.transaction.type, TransactionType.income);
      expect(incoming.transaction.sourceApp, 'blu');
    });
  });

  group('Priority Digital Banks: Bank Jago, SeaBank, Jenius', () {
    test('parses Bank Jago Kantong payment and incoming transfer', () {
      final out = parser.parse(
        RawInput(
          sourceApp: 'Jago',
          rawText: 'Jago: Kamu bayar Rp 35.000 ke FORE COFFEE pakai Kantong Jajan.',
          timestamp: ts,
          captureMethod: CaptureMethod.androidNotif,
        ),
      ) as ParseSuccess;
      expect(out.transaction.amount, 35000);
      expect(out.transaction.sourceApp, 'Bank Jago');
      expect(out.transaction.type, TransactionType.expense);
      expect(out.transaction.merchant, 'Fore Coffee');

      final incoming = parser.parse(
        RawInput(
          sourceApp: 'Bank Jago',
          rawText: 'Jago: Uang masuk Rp 1.000.000 ke Kantong Utama dari ANDI.',
          timestamp: ts,
          captureMethod: CaptureMethod.androidNotif,
        ),
      ) as ParseSuccess;
      expect(incoming.transaction.amount, 1000000);
      expect(incoming.transaction.type, TransactionType.income);
    });

    test('parses SeaBank QRIS and incoming transfer', () {
      final qris = parser.parse(
        RawInput(
          sourceApp: 'SeaBank',
          rawText: 'SeaBank: Transaksi QRIS sebesar Rp 28.000 di ALFAMART berhasil.',
          timestamp: ts,
          captureMethod: CaptureMethod.androidNotif,
        ),
      ) as ParseSuccess;
      expect(qris.transaction.amount, 28000);
      expect(qris.transaction.sourceApp, 'SeaBank');
      expect(qris.transaction.merchant, 'Alfamart');

      final incoming = parser.parse(
        RawInput(
          sourceApp: 'SeaBank',
          rawText: 'SeaBank: Kamu menerima transfer sebesar Rp 300.000 dari BUDI.',
          timestamp: ts,
          captureMethod: CaptureMethod.androidNotif,
        ),
      ) as ParseSuccess;
      expect(incoming.transaction.amount, 300000);
      expect(incoming.transaction.type, TransactionType.income);
    });

    test('parses Jenius m-Card and transfer', () {
      final card = parser.parse(
        RawInput(
          sourceApp: 'Jenius',
          rawText: 'Jenius: Transaksi Rp 120.000 di NETFLIX berhasil dengan m-Card.',
          timestamp: ts,
          captureMethod: CaptureMethod.androidNotif,
        ),
      ) as ParseSuccess;
      expect(card.transaction.amount, 120000);
      expect(card.transaction.sourceApp, 'Jenius');
      expect(card.transaction.type, TransactionType.expense);
      expect(card.transaction.merchant.toLowerCase(), contains('netflix'));
    });
  });

  group('Priority E-Wallets: GoPay, OVO, DANA, ShopeePay', () {
    test('parses GoPay payment and Top Up', () {
      final ride = parser.parse(
        RawInput(
          sourceApp: 'GoPay',
          rawText: 'GoPay: Pembayaran Rp 27.000 ke GoRide - Sudirman berhasil.',
          timestamp: ts,
          captureMethod: CaptureMethod.androidNotif,
        ),
      ) as ParseSuccess;
      expect(ride.transaction.amount, 27000);
      expect(ride.transaction.type, TransactionType.expense);
      expect(ride.transaction.merchant, 'GoRide - Sudirman');

      final topUp = parser.parse(
        RawInput(
          sourceApp: 'GoPay',
          rawText: 'GoPay: Top up Rp 200.000 dari BCA berhasil.',
          timestamp: ts,
          captureMethod: CaptureMethod.androidNotif,
        ),
      ) as ParseSuccess;
      expect(topUp.transaction.amount, 200000);
      expect(topUp.transaction.type, TransactionType.income);
    });

    test('parses OVO, DANA, and ShopeePay', () {
      final ovo = parser.parse(
        RawInput(
          sourceApp: 'OVO',
          rawText: 'OVO: Pembayaran sebesar Rp 32.000 di GrabFood berhasil.',
          timestamp: ts,
          captureMethod: CaptureMethod.androidNotif,
        ),
      ) as ParseSuccess;
      expect(ovo.transaction.amount, 32000);
      expect(ovo.transaction.merchant, 'GrabFood');

      final dana = parser.parse(
        RawInput(
          sourceApp: 'DANA',
          rawText: 'DANA: Pembayaran ke QRIS HOKBEN sebesar Rp 54.000 berhasil.',
          timestamp: ts,
          captureMethod: CaptureMethod.androidNotif,
        ),
      ) as ParseSuccess;
      expect(dana.transaction.amount, 54000);
      expect(dana.transaction.merchant, 'Hokben');

      final spay = parser.parse(
        RawInput(
          sourceApp: 'ShopeePay',
          rawText: 'ShopeePay: Pembayaran sebesar Rp 89.000 di ShopeeFood berhasil.',
          timestamp: ts,
          captureMethod: CaptureMethod.androidNotif,
        ),
      ) as ParseSuccess;
      expect(spay.transaction.amount, 89000);
      expect(spay.transaction.merchant, 'ShopeeFood');
    });
  });

  group('State Banks & Subscription Emails', () {
    test('parses Livin Mandiri, BRImo, and international IDR receipt', () {
      final mandiri = parser.parse(
        RawInput(
          sourceApp: 'Mandiri',
          rawText: "Livin' Mandiri: Pembelian PLN Prepaid Rp 120.000 berhasil.",
          timestamp: ts,
          captureMethod: CaptureMethod.email,
        ),
      ) as ParseSuccess;
      expect(mandiri.transaction.amount, 120000);
      expect(mandiri.transaction.merchant, 'PLN Prepaid');

      final brimo = parser.parse(
        RawInput(
          sourceApp: 'BRImo',
          rawText: 'BRImo: Pembayaran BRIVA Rp 95.000 ke TELKOMSEL berhasil.',
          timestamp: ts,
          captureMethod: CaptureMethod.androidNotif,
        ),
      ) as ParseSuccess;
      expect(brimo.transaction.amount, 95000);
      expect(brimo.transaction.sourceApp, 'BRI');

      final apple = parser.parse(
        RawInput(
          sourceApp: 'Apple',
          rawText: 'Your receipt from Apple: iCloud+ 200GB — IDR 45,000.00 billed.',
          timestamp: ts,
          captureMethod: CaptureMethod.email,
        ),
      ) as ParseSuccess;
      expect(apple.transaction.amount, 45000);
      expect(apple.transaction.type, TransactionType.expense);
      expect(apple.transaction.merchant, 'iCloud+ 200GB');
    });
  });

  group('Negative & Failure Fixtures', () {
    test('ignores OTP and verification alerts', () {
      final otpFixtures = [
        'BCA: Kode OTP Anda adalah 482910. JANGAN BERIKAN kode ini kepada siapapun.',
        'GoPay: Kode verifikasi login Anda 123456. Berlaku 2 menit.',
        'DANA: Verification code 991022 for transaction Rp 500.000. Do not share this code.',
        'Mandiri: PIN transaksi rahasia 551234.',
      ];

      for (final msg in otpFixtures) {
        final outcome = parser.parse(
          RawInput(
            sourceApp: 'BCA',
            rawText: msg,
            timestamp: ts,
            captureMethod: CaptureMethod.androidNotif,
          ),
        );
        expect(outcome, isA<ParseIgnored>(), reason: 'OTP must be ignored: $msg');
      }
    });

    test('ignores promotional pushes and casual chat messages', () {
      final nonFinancial = [
        'GoPay: Diskon hingga 50% pakai kode promo NGOPIYU hari ini!',
        'ShopeePay: Klaim voucher cashback s/d Rp 25.000 yuk belanja sekarang!',
        'Halo bro, nanti jadi ketemu jam 7 di kantor?',
        '   ',
      ];

      for (final msg in nonFinancial) {
        final outcome = parser.parse(
          RawInput(
            sourceApp: 'GoPay',
            rawText: msg,
            timestamp: ts,
            captureMethod: CaptureMethod.androidNotif,
          ),
        );
        expect(outcome, isA<ParseIgnored>(), reason: 'Should ignore: $msg');
      }
    });

    test('ignores Google Alerts, news digests, newsletters, security alerts, and unconfirmed Rp mentions',
        () {
      final nonTxEmails = [
        'Google Alert - Ekonomi Indonesia\nHarga emas Antam hari ini naik Rp 1.540.000 per gram. See more results | Edit this alert',
        'Google Alerts: Pembayaran subsidi Rp 500.000 berhasil dicairkan pemerintah. Read more',
        'Berita Hari Ini: IHSG menguat, rupiah di Rp 16.200/USD. Baca selengkapnya di situs kami.',
        'Tips Finansial Bank Jago: Cara menyisihkan Rp 500.000 per bulan untuk dana darurat.',
        'Security alert: New sign-in on iPhone 16 Pro. If this was not you, reset password.',
        'Apple Corp 2026 Developer Newsletter — Terima kasih sudah bergabung!',
        'Info harga menu baru Fore Coffee Rp 39.000 mulai besok di seluruh outlet.',
        'Penawaran spesial: Bunga hingga 7% dengan saldo minimal Rp 100.000. Syarat dan ketentuan berlaku.',
      ];

      for (final msg in nonTxEmails) {
        final outcome = parser.parse(
          RawInput(
            sourceApp: 'Google',
            rawText: msg,
            timestamp: ts,
            captureMethod: CaptureMethod.email,
          ),
        );
        expect(
          outcome,
          isA<ParseIgnored>(),
          reason: 'News/non-tx email must be ignored: $msg',
        );
      }
    });

    test('ignores pending unpaid bills, due reminders, and failed/cancelled transactions',
        () {
      final pendingOrFailed = [
        'Tokopedia: Menunggu pembayaran sebesar Rp 249.000. Selesaikan pembayaran sebelum 23:59.',
        'BCA: Virtual Account berhasil dibuat untuk pembayaran Rp 150.000. Bayar sebelum besok.',
        'Biznet: Pengingat tagihan Rp 375.000 akan jatuh tempo dalam 3 hari.',
        'Spotify: Your subscription will be charged IDR 54,990 on 25 Dec 2026.',
        'BCA: Pembayaran QRIS sebesar Rp 45.000 gagal karena saldo tidak cukup.',
        'ShopeePay: Transaksi sebesar Rp 89.000 dibatalkan oleh sistem.',
        'Netflix: Payment failed for IDR 120,000. Please update your payment method.',
      ];

      for (final msg in pendingOrFailed) {
        final outcome = parser.parse(
          RawInput(
            sourceApp: 'Tokopedia',
            rawText: msg,
            timestamp: ts,
            captureMethod: CaptureMethod.email,
          ),
        );
        expect(
          outcome,
          isA<ParseIgnored>(),
          reason: 'Pending/failed tx must be ignored: $msg',
        );
      }
    });

    test('preserves genuine paid receipts with renewal/help footers and concise OCR receipts',
        () {
      // Paid receipt with future renewal footer
      final appleReceipt = parser.parse(
        RawInput(
          sourceApp: 'Apple',
          rawText:
              'Your receipt from Apple: iCloud+ 200GB — IDR 45,000.00 billed. Your subscription will automatically renew on 21 Jan 2027.',
          timestamp: ts,
          captureMethod: CaptureMethod.email,
        ),
      );
      expect(appleReceipt, isA<ParseSuccess>());
      expect((appleReceipt as ParseSuccess).transaction.amount, 45000);

      // Paid bank email with conditional "jika transaksi gagal" support footer
      final jagoReceipt = parser.parse(
        RawInput(
          sourceApp: 'Bank Jago',
          rawText:
              'Transaksi berhasil! Kamu bayar Rp 35.000 ke FORE COFFEE pakai Kantong Jajan. Jika transaksi gagal atau tidak dikenali, hubungi Tanya Jago.',
          timestamp: ts,
          captureMethod: CaptureMethod.email,
        ),
      );
      expect(jagoReceipt, isA<ParseSuccess>());
      expect((jagoReceipt as ParseSuccess).transaction.amount, 35000);

      // Concise cropped OCR receipt without explicit `berhasil` verb
      final conciseOcr = parser.parse(
        RawInput(
          sourceApp: 'Unknown',
          rawText: 'Merchant: Kopi Kenangan\nTotal: Rp 35.000',
          timestamp: ts,
          captureMethod: CaptureMethod.ocrShare,
        ),
      );
      expect(conciseOcr, isA<ParseSuccess>());
      expect((conciseOcr as ParseSuccess).transaction.amount, 35000);
      expect(conciseOcr.transaction.merchant, 'Kopi Kenangan');
    });

    test('marks financial message missing amount as ParseFailed', () {
      final missingAmount = parser.parse(
        RawInput(
          sourceApp: 'Bank Jago',
          rawText:
              'Jago: Transaksi Kantong Jajan selesai. Cek riwayat aplikasi untuk detail nominal.',
          timestamp: ts,
          captureMethod: CaptureMethod.androidNotif,
        ),
      );
      expect(missingAmount, isA<ParseFailed>());
      expect((missingAmount as ParseFailed).reason, 'Amount not found');

      final blurryOcr = parser.parse(
        RawInput(
          sourceApp: 'Receipt Scan',
          rawText: 'STRUK PEMBAYARAN QRIS // TOTAL BAYAR: Rp -- (blurry capture)',
          timestamp: ts,
          captureMethod: CaptureMethod.ocrShare,
        ),
      );
      expect(blurryOcr, isA<ParseFailed>());
      expect((blurryOcr as ParseFailed).reason, "Couldn't read amount");
    });
  });

  group('Owner-Aware Recipient Income & Self-Transfer Detection', () {
    const owner = OwnerProfile(
      primaryName: 'Raka Pratama Putra Wijaya',
      aliases: ['Raka P W'],
    );

    test('parses Bank Jago payment email to merchant as expense despite owner greeting', () {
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
Jumlah Tip
Rp 0
Enaknya pakai Jago, Atur Uang #SesuaiMaumu
''';

      final outcome = parser.parse(
        RawInput(
          sourceApp: 'Bank Jago',
          rawText: jagoEmail,
          timestamp: ts,
          captureMethod: CaptureMethod.email,
        ),
        ownerProfile: owner,
      );

      expect(outcome, isA<ParseSuccess>());
      final tx = (outcome as ParseSuccess).transaction;
      expect(tx.amount, 53000);
      expect(tx.type, TransactionType.expense);
      expect(tx.sourceApp, 'Bank Jago');
      expect(tx.merchant, 'toko yuda putra');
    });

    test('flips OCR/Share transfer receipt to income when recipient matches owner and uses sender as merchant', () {
      const receiptWithSender = '''
Transfer Berhasil
Pengirim: BUDI SANTOSO
Penerima: RAKA PRATAMA PUTRA WIJAYA
Nominal: Rp 250.000
''';

      final outcome = parser.parse(
        RawInput(
          sourceApp: 'Unknown',
          rawText: receiptWithSender,
          timestamp: ts,
          captureMethod: CaptureMethod.ocrShare,
        ),
        ownerProfile: owner,
      );

      expect(outcome, isA<ParseSuccess>());
      final tx = (outcome as ParseSuccess).transaction;
      expect(tx.amount, 250000);
      expect(tx.type, TransactionType.income);
      expect(tx.merchant, 'Budi Santoso');
    });

    test('flips BCA m-Transfer OCR screenshot without sender name to income with Incoming Transfer fallback', () {
      const bcaOcrReceipt = '''
m-Transfer
BERHASIL
21/12 17:40:12
Ke 100012345678
RAKA PRATAMA P
Rp 175.000,00
''';

      final outcome = parser.parse(
        RawInput(
          sourceApp: 'Unknown',
          rawText: bcaOcrReceipt,
          timestamp: ts,
          captureMethod: CaptureMethod.ocrShare,
        ),
        ownerProfile: owner,
      );

      expect(outcome, isA<ParseSuccess>());
      final tx = (outcome as ParseSuccess).transaction;
      expect(tx.amount, 175000);
      expect(tx.type, TransactionType.income);
      expect(tx.merchant, TransactionParser.defaultIncomingMerchant);
    });

    test('flips email/notif with explicit non-owner sender and owner recipient to income', () {
      final outcome = parser.parse(
        RawInput(
          sourceApp: 'BCA',
          rawText:
              'BCA: Transfer berhasil sebesar Rp 300.000 dari SITI RAHMA ke RAKA PRATAMA PUTRA WIJAYA.',
          timestamp: ts,
          captureMethod: CaptureMethod.email,
        ),
        ownerProfile: owner,
      );

      expect(outcome, isA<ParseSuccess>());
      final tx = (outcome as ParseSuccess).transaction;
      expect(tx.amount, 300000);
      expect(tx.type, TransactionType.income);
      expect(tx.merchant, 'Siti Rahma');
    });

    test('ignores outgoing self-transfer on Email and Android Notification channels', () {
      final bcaOutNotif = parser.parse(
        RawInput(
          sourceApp: 'BCA mobile',
          rawText:
              'BCA mobile: Transfer sebesar Rp 500.000 ke RAKA PRATAMA PUTRA WIJAYA berhasil.',
          timestamp: ts,
          captureMethod: CaptureMethod.androidNotif,
        ),
        ownerProfile: owner,
      );
      expect(bcaOutNotif, isA<ParseIgnored>());
      expect(
        (bcaOutNotif as ParseIgnored).reason,
        TransactionParser.selfTransferIgnoredReason,
      );

      const jagoOutEmail = '''
Kamu telah mengirim uang ke RAKA PRATAMA P
Halo RAKA PRATAMA PUTRA WIJAYA,
Ringkasan transaksi
Dari
100012345678
Ke
RAKA PRATAMA P
014 - 1234567890
Jumlah
Rp 500.000
Status Transaksi
Berhasil
''';
      final jagoSelfOut = parser.parse(
        RawInput(
          sourceApp: 'Bank Jago',
          rawText: jagoOutEmail,
          timestamp: ts,
          captureMethod: CaptureMethod.email,
        ),
        ownerProfile: owner,
      );
      expect(jagoSelfOut, isA<ParseIgnored>());
      expect(
        (jagoSelfOut as ParseIgnored).reason,
        TransactionParser.selfTransferIgnoredReason,
      );
    });

    test('ignores incoming side of self-transfer when sender matches owner (all channels)', () {
      final jagoInNotif = parser.parse(
        RawInput(
          sourceApp: 'Bank Jago',
          rawText:
              'Jago: Uang masuk Rp 500.000 ke Kantong Utama dari RAKA PRATAMA PUTRA WIJAYA.',
          timestamp: ts,
          captureMethod: CaptureMethod.androidNotif,
        ),
        ownerProfile: owner,
      );
      expect(jagoInNotif, isA<ParseIgnored>());
      expect(
        (jagoInNotif as ParseIgnored).reason,
        TransactionParser.selfTransferIgnoredReason,
      );

      const ocrSelfBoth = '''
Transfer Berhasil
Pengirim: RAKA P W
Penerima: RAKA PRATAMA PUTRA WIJAYA
Nominal Rp 500.000
''';
      final ocrSelf = parser.parse(
        RawInput(
          sourceApp: 'Unknown',
          rawText: ocrSelfBoth,
          timestamp: ts,
          captureMethod: CaptureMethod.ocrShare,
        ),
        ownerProfile: owner,
      );
      expect(ocrSelf, isA<ParseIgnored>());
      expect(
        (ocrSelf as ParseIgnored).reason,
        TransactionParser.selfTransferIgnoredReason,
      );
    });
  });

  group('RDN Fund Withdrawal Filtering', () {
    test('ignores Bank Jago Kantong RDN auto-withdrawal email for sekuritas', () {
      const jagoRdnEmail = '''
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
Dari nabung, transaksi, hingga investasi, lakukan dengan caramu sendiri.
Enaknya pakai Jago, Atur Uang #SesuaiMaumu
Butuh bantuan?
Silakan Tanya Jago di 1500 746 atau melalui tanya@jago.com .
PT Bank Jago Tbk berizin dan diawasi oleh Otoritas Jasa Keuangan (OJK), serta merupakan peserta penjaminan LPS.
''';

      // Must be ignored both with empty OwnerProfile and configured OwnerProfile.
      final withoutOwner = parser.parse(
        RawInput(
          sourceApp: 'Bank Jago',
          rawText: jagoRdnEmail,
          timestamp: ts,
          captureMethod: CaptureMethod.email,
        ),
      );
      expect(withoutOwner, isA<ParseIgnored>());
      expect(
        (withoutOwner as ParseIgnored).reason,
        TransactionParser.rdnWithdrawalIgnoredReason,
      );

      const owner = OwnerProfile(primaryName: 'Raka Pratama Putra Wijaya');
      final withOwner = parser.parse(
        RawInput(
          sourceApp: 'Bank Jago',
          rawText: jagoRdnEmail,
          timestamp: ts,
          captureMethod: CaptureMethod.email,
        ),
        ownerProfile: owner,
      );
      expect(withOwner, isA<ParseIgnored>());
      expect(
        (withOwner as ParseIgnored).reason,
        TransactionParser.rdnWithdrawalIgnoredReason,
      );
    });

    test('ignores RDN withdrawals and transfers from RDN across banks and channels', () {
      final rdnWithdrawals = [
        'Jago: Penarikan dana dari Kantong RDN sebesar Rp 500.000 berhasil.',
        'Jago: Uang masuk Rp 1.000.000 ke Kantong Utama dari Kantong RDN.',
        'Jago: Kamu menarik dana Rp 250.000 dari Kantong RDN.',
        'BCA: Penarikan dana RDN sebesar Rp 2.000.000 berhasil.',
        'BCA: Transfer masuk Rp 2.000.000 dari RDN BCA berhasil.',
        'Mandiri: Penarikan dana dari Rekening Dana Nasabah sebesar Rp 1.500.000 berhasil.',
        'Stockbit: Pencairan dana RDN sebesar Rp 500.000 berhasil.',
        'Ajaib: Tarik dana RDN Rp 750.000 berhasil.',
        'Bibit: Penarikan saldo RDN sebesar Rp 1.000.000 ke BCA berhasil.',
        'RDN withdrawal of IDR 500,000 successful.',
        'Withdrawal from RDN account Rp 500.000 completed.',
        'Transfer Berhasil\nDari:\nKantong RDN\nKe:\nKantong Utama\nJumlah:\nRp 500.000',
      ];

      for (final msg in rdnWithdrawals) {
        final outcome = parser.parse(
          RawInput(
            sourceApp: 'Bank Jago',
            rawText: msg,
            timestamp: ts,
            captureMethod: CaptureMethod.email,
          ),
        );
        expect(
          outcome,
          isA<ParseIgnored>(),
          reason: 'RDN withdrawal must be ignored: $msg',
        );
        expect(
          (outcome as ParseIgnored).reason,
          TransactionParser.rdnWithdrawalIgnoredReason,
          reason: 'Expected RDN withdrawal ignore reason for: $msg',
        );
      }
    });

    test('preserves RDN dividends/interest, ATM cash withdrawals, and non-RDN Kantong payments', () {
      final dividend = parser.parse(
        RawInput(
          sourceApp: 'Bank Jago',
          rawText:
              'Jago: Uang masuk Rp 25.000 ke Kantong RDN dari PT Kustodian Sentral Efek Indonesia.',
          timestamp: ts,
          captureMethod: CaptureMethod.email,
        ),
      );
      expect(dividend, isA<ParseSuccess>());
      expect((dividend as ParseSuccess).transaction.type, TransactionType.income);
      expect(dividend.transaction.amount, 25000);

      final dividendWithFooter = parser.parse(
        RawInput(
          sourceApp: 'Bank Jago',
          rawText:
              'Jago: Uang masuk Rp 50.000 ke Kantong RDN dari PT KSEI. Kamu bisa tarik dana dari Kantong RDN kapan saja.',
          timestamp: ts,
          captureMethod: CaptureMethod.email,
        ),
      );
      expect(dividendWithFooter, isA<ParseSuccess>());
      expect(
        (dividendWithFooter as ParseSuccess).transaction.type,
        TransactionType.income,
      );
      expect(dividendWithFooter.transaction.amount, 50000);

      final atmCash = parser.parse(
        RawInput(
          sourceApp: 'BCA',
          rawText: 'BCA: Tarik tunai sebesar Rp 500.000 berhasil.',
          timestamp: ts,
          captureMethod: CaptureMethod.androidNotif,
        ),
      );
      expect(atmCash, isA<ParseSuccess>());
      expect((atmCash as ParseSuccess).transaction.type, TransactionType.expense);
      expect(atmCash.transaction.amount, 500000);

      final atmWithPromoSentence = parser.parse(
        RawInput(
          sourceApp: 'Mandiri',
          rawText:
              'Mandiri: Penarikan tunai ATM Rp 300.000 berhasil. Buka Kantong RDN sekarang!',
          timestamp: ts,
          captureMethod: CaptureMethod.email,
        ),
      );
      expect(atmWithPromoSentence, isA<ParseSuccess>());
      expect((atmWithPromoSentence as ParseSuccess).transaction.amount, 300000);

      final wordBoundarySafe = parser.parse(
        RawInput(
          sourceApp: 'BCA',
          rawText:
              'BCA: Pembayaran QRIS sebesar Rp 45.000 di JORDAN BAKERY berhasil.',
          timestamp: ts,
          captureMethod: CaptureMethod.androidNotif,
        ),
      );
      expect(wordBoundarySafe, isA<ParseSuccess>());
      expect((wordBoundarySafe as ParseSuccess).transaction.amount, 45000);
    });
  });
}
