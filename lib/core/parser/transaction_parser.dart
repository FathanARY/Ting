import '../models/currency.dart';
import '../models/domain_enums.dart';
import '../models/raw_input.dart';
import '../utils/money_formatter.dart';
import 'custom_parser_rule.dart';
import 'owner_name_matcher.dart';

/// Pure-Dart deterministic parser for Indonesian and international bank,
/// digital bank, e-wallet, QRIS, and subscription transaction texts.
///
/// Architectural invariant (AGENTS.md):
/// - Zero Flutter UI, Drift, or platform imports.
/// - Zero floating-point math for monetary values (strictly integer minor units `int`).
class TransactionParser {
  const TransactionParser({
    this.ownerMatcher = const OwnerNameMatcher(),
  });

  final OwnerNameMatcher ownerMatcher;

  static const String selfTransferIgnoredReason =
      'Self-transfer between own accounts';
  static const String rdnWithdrawalIgnoredReason =
      'RDN fund withdrawal (internal transfer)';
  static const String defaultIncomingMerchant = 'Incoming Transfer';

  static final RegExp _otpRegex = RegExp(
    r'\b(otp|kode\s+verifikasi|verification\s+code|kode\s+rahasia|jangan\s+berikan|'
    r'jangan\s+bagikan|kode\s+keamanan|kode\s+akses|passcode|one[- ]?time\s+password|'
    r'pin\s+transaksi|kode\s+otentikasi|2fa|do\s+not\s+share\s+this\s+code)\b',
    caseSensitive: false,
  );

  static final RegExp _securityAlertRegex = RegExp(
    r'\b(new\s+sign[- ]?in|login\s+baru|aktivitas\s+login|perangkat\s+baru|'
    r'security\s+alert|peringatan\s+keamanan|password\s+changed|kata\s+sandi\s+diubah|'
    r'reset\s+password|atur\s+ulang\s+kata\s+sandi|confirm\s+your\s+email|'
    r'verifikasi\s+email|verifikasi\s+akun|aktivasi\s+perangkat)\b',
    caseSensitive: false,
  );

  /// Always-ignored news alerts, digests, market updates, and editorial emails
  /// (e.g. Google Alerts, financial news feeds, bank newsletters).
  static final RegExp _newsDigestRegex = RegExp(
    r'\b(google\s+alerts?|see\s+more\s+results|edit\s+this\s+alert|'
    r'flag\s+as\s+irrelevant|berita\s+hari\s+ini|berita\s+terbaru|berita\s+terkini|'
    r'breaking\s+news|ringkasan\s+berita|top\s+stories|baca\s+selengkapnya|'
    r'read\s+more|artikel\s+pilihan|tips\s+finansial|edukasi\s+finansial|'
    r'market\s+update|daily\s+digest|weekly\s+digest|weekly\s+roundup|'
    r'kurs\s+hari\s+ini|nilai\s+tukar|harga\s+emas|harga\s+bbm|ihsg|suku\s+bunga\s+bi|'
    r'kabar\s+terbaru|berita\s+ekonomi|berita\s+bisnis|newsletter)\b',
    caseSensitive: false,
  );

  /// Failed, declined, expired, or cancelled transactions (excluding conditional
  /// help footers like "jika transaksi gagal hubungi CS").
  static final RegExp _failedOrCancelledTxRegex = RegExp(
    r'(?<!\bjika\s)(?<!\bapabila\s)(?<!\bbila\s)(?<!\bif\s)'
    r'\b((?:pembayaran|transaksi|transfer|pesanan|order|payment|transaction)\b(?:[^\n.!?]|\.(?=\d)){0,45}?'
    r'\b(?:gagal|dibatalkan|ditolak|kedaluwarsa|kadaluarsa|'
    r'failed|declined|unsuccessful|cancell?ed|expired)|'
    r'saldo\s+tidak\s+cukup|insufficient\s+funds)\b',
    caseSensitive: false,
  );

  /// Unpaid checkout instructions, newly created Virtual Accounts, and bill
  /// due-date reminders where money has NOT moved yet.
  static final RegExp _unpaidPendingTxRegex = RegExp(
    r'\b(menunggu\s+pembayaran|belum\s+dibayar|selesaikan\s+pembayaran|'
    r'segera\s+bayar|segera\s+lakukan\s+pembayaran|bayar\s+sebelum|'
    r'batas\s+(?:waktu\s+)?pembayaran|waiting\s+for\s+payment|awaiting\s+payment|'
    r'payment\s+pending|unpaid\s+(?:invoice|bill|order)|'
    r'virtual\s+account\s+(?:berhasil\s+)?dibuat|kode\s+pembayaran\s+(?:berhasil\s+)?dibuat|'
    r'pengingat\s+tagihan|reminder\s+tagihan|bill\s+reminder|'
    r'(?:akan\s+)?jatuh\s+tempo(?:\s+dalam|\s+pada)?|payment\s+due\s+(?:on|in)|'
    r'invoice\s+due|upcoming\s+(?:payment|charge|billing)|'
    r'keranjang\s+belanja|lupa\s+checkout)\b',
    caseSensitive: false,
  );

  /// Future auto-renewal notices (only rejected when no past-tense paid receipt
  /// marker is present, since Apple/Netflix receipts often include next-renewal footers).
  static final RegExp _upcomingRenewalNoticeRegex = RegExp(
    r'\b(will\s+be\s+charged|will\s+(?:automatically\s+)?renew\s+on|'
    r'akan\s+diperpanjang\s+otomatis|akan\s+ditagih\s+pada)\b',
    caseSensitive: false,
  );

  /// Unambiguous completed-payment confirmation markers that override footer
  /// renewal/marketing boilerplate.
  static final RegExp _strongPaidReceiptRegex = RegExp(
    r'\b(pembayaran\s+(?:anda\s+)?(?:berhasil|sukses|diterima|lunas)|'
    r'transaksi\s+(?:anda\s+)?(?:berhasil|sukses)|'
    r'transfer\s+(?:anda\s+)?(?:berhasil|sukses)|'
    r'sudah\s+dibayar|telah\s+dibayar|berhasil\s+dibayar|'
    r'payment\s+successful|your\s+receipt|receipt\s+from|invoice\s+paid|'
    r'terima\s+kasih\s+atas\s+pembayaran|thank\s+you\s+for\s+your\s+payment|'
    r'bukti\s+(?:transaksi|transfer|pembayaran)|struk\s+(?:pembayaran|transaksi)|'
    r'terpotong|uang\s+keluar|uang\s+masuk)\b|'
    r'(?<!\bwill\s+be\s)(?<!\bto\s+be\s)\b(charged|billed|paid|debited|credited)\b',
    caseSensitive: false,
  );

  static final RegExp _promoRegex = RegExp(
    r'\b(diskon\s+hingga|diskon\s+s/?d|promo\s+spesial|penawaran\s+(?:spesial|eksklusif)|'
    r'klaim\s+voucher|kode\s+promo|kode\s+referral|flash\s+sale|gratis\s+ongkir|'
    r'cashback\s+hingga|cashback\s+s/?d|bunga\s+hingga|hadiah\s+hingga|hemat\s+hingga|'
    r'limit\s+hingga|pinjaman\s+hingga|cicilan\s+0%|menangkan|yuk\s+belanja|'
    r'jangan\s+lewatkan|buruan\s+serbu|spesial\s+untuk(?:mu)?|up\s+to\s+\d+%|'
    r'mulai\s+dari\s+rp|minimal\s+transaksi|syarat\s+(?:dan|&)\s+ketentuan|'
    r's&k\s+berlaku|berlaku\s+hingga|ajak\s+teman|webinar|'
    r'ajukan\s+sekarang|daftar\s+sekarang|klaim\s+sekarang|aktifkan\s+sekarang|'
    r'cek\s+sekarang|upgrade\s+ke)\b',
    caseSensitive: false,
  );

  /// Matches Indonesian and English RDN (Rekening Dana Nasabah / Kantong RDN)
  /// withdrawals, disbursements, and transfers originating from an RDN account.
  ///
  /// Intentionally excludes incoming RDN credits (e.g., dividends or RDN
  /// interest like `uang masuk ke Kantong RDN`) and regular ATM cash
  /// withdrawals (`tarik tunai`).
  static final RegExp _rdnWithdrawalRegex = RegExp(
    r'(?<!\bbisa\s)(?<!\bdapat\s)'
    r'\b(?:penarikan|pencairan|tarik|menarik|ditarik)\b'
    r'(?:[^\n.!?]|\.(?=\d)|(?<=\bpt)\.|(?<=\bcv)\.|(?<=\btbk)\.){0,140}?'
    r'\b(?:(?:kantong|rekening|akun|saldo)\s+)?'
    r'(?:rdn|rdi|rekening\s+dana\s+(?:nasabah|investor))\b|'
    r'\b(?:(?:kantong|rekening)\s+)?(?:rdn|rdi|rekening\s+dana\s+(?:nasabah|investor))'
    r'(?:\s+(?:pocket|fund|funds|account|balance|bca|mandiri|bri|bni|jago|permata|danamon|cimb|seabank))?'
    r'\s*[-–—:/]?\s*(?:penarikan|pencairan|tarik\s+dana|withdraw(?:al)?)\b|'
    r'(?<!\bcan\s)(?<!\bmay\s)'
    r'\bwithdraw(?:al|ing|n)?\b'
    r'(?:[^\n.!?]|\.(?=\d)|(?<=\bpt)\.|(?<=\bcv)\.|(?<=\btbk)\.){0,100}?'
    r'\b(?:(?:kantong|rekening|akun)\s+)?'
    r'(?:rdn|rdi|rekening\s+dana\s+(?:nasabah|investor))\b|'
    r'(?<!\bbisa\s)(?<!\bdapat\s)'
    r'\b(?:transfer(?:\s+(?:masuk|keluar|berhasil|sebesar))?|'
    r'trsf(?:\s+e-banking)?|trf|bi-?fast|pemindahbukuan|'
    r'uang\s+masuk|dana\s+masuk|diterima|menerima(?:\s+(?:transfer|dana|uang))?|'
    r'pindah(?:\s+dana)?|pemindahan(?:\s+dana)?|'
    r'mutasi(?:\s+(?:kredit|debit|debet))?)\b'
    r'(?:[^\n.!?]|\.(?=\d)|(?<=\bpt)\.|(?<=\bcv)\.|(?<=\btbk)\.){0,80}?'
    r'\bdari\s+(?:(?:kantong|rekening|akun|saldo)\s+)?'
    r'(?:rdn|rdi|rekening\s+dana\s+(?:nasabah|investor))\b|'
    r'(?:^|\n)\s*(?:dari|sumber\s+dana|rekening\s+asal|pengirim|from)'
    r'(?:\s*[:\-]\s*(?:\r?\n\s*)?|\s*\r?\n\s*)'
    r'(?:(?:kantong|rekening|akun)\s+)?'
    r'(?:rdn|rdi|rekening\s+dana\s+(?:nasabah|investor))\b',
    caseSensitive: false,
  );

  /// Returns true when [text] describes a withdrawal or internal transfer out
  /// of an Indonesian RDN (Rekening Dana Nasabah / Kantong RDN) account.
  static bool isRdnWithdrawal(String text) {
    if (text.trim().isEmpty) return false;
    return _rdnWithdrawalRegex.hasMatch(text);
  }

  /// Confirmed transaction verbs/markers required for Email and Notification
  /// channels so news/editorial mentions of `Rp ...` are ignored cleanly.
  static final RegExp _confirmedTxVerbRegex = RegExp(
    r'\b(berhasil|sukses|dibayar|terbayar|diterima|menerima|terpotong|'
    r'debit|autodebet|auto\s*debit|kredit|mutasi|charged|billed|paid|spent|'
    r'purchased|purchase\s+(?:of|at)|payment\s+(?:of|to|successful|received|confirmed)|'
    r'your\s+receipt|receipt\s+from|receipt|order\s+confirmed|'
    r'bukti\s+(?:transaksi|transfer|pembayaran)|struk\s+(?:pembayaran|transaksi)|'
    r'notifikasi\s+transaksi|rincian\s+transaksi|detail\s+transaksi|'
    r'transaksi\s+(?:sebesar|berhasil|qris|rp|idr|keluar|masuk)|'
    r'pembayaran\s+(?:sebesar|berhasil|qris|virtual\s+account|briva)|'
    r'pembelian\s+(?:sebesar|berhasil)|'
    r'uang\s+keluar|uang\s+masuk|dana\s+masuk|dana\s+keluar|'
    r'transfer\s+(?:masuk|keluar|sebesar|berhasil|ke|dari)|'
    r'kamu\s+(?:telah\s+|baru\s+saja\s+)?(?:bayar|membayar|kirim|mengirim(?:kan)?|menerima)|tarik\s+tunai|'
    r'top\s*up\s+.*(?:berhasil|sukses)|isi\s+saldo\s+.*(?:berhasil|sukses)|'
    r'cashback\s+(?:masuk|sebesar|berhasil)|refund|gaji|salary|payroll|'
    r'credited|debited|invoice\s+paid|thank\s+you\s+for\s+your\s+payment|'
    r'terima\s+kasih\s+atas\s+pembayaran|selesai)\b',
    caseSensitive: false,
  );

  /// Concise receipt keywords accepted for user-initiated OCR/Shortcut captures
  /// (where cropped physical/digital receipts may show `Total Rp ...` without `berhasil`).
  static final RegExp _ocrReceiptSignalRegex = RegExp(
    r'\b(total|subtotal|grand\s+total|total\s+bayar|jumlah|nominal|'
    r'tunai|cash|kembalian|qris|struk|receipt|invoice|merchant|bayar|'
    r'pembayaran|transfer|transaksi)\b',
    caseSensitive: false,
  );

  /// Word-boundary-safe financial token check (prevents `corp`, `android`,
  /// `akreditasi`, or `terima kasih` from matching as financial signals).
  static final RegExp _financialSignalRegex = RegExp(
    r'(?<![A-Za-z0-9])(?:rp\.?|idr|us\$|usd|s\$|sgd|a\$|aud|c\$|cad|hk\$|hkd|'
    r'nt\$|twd|nz\$|nzd|mx\$|mxn|cn¥|cny|rmb|rm|myr|eur|gbp|jpy|thb|krw|php|'
    r'vnd|chf|inr|aed|sar|try|brl|r\$|\$|€|£|¥|฿|₩|₱|₫|₹|₺)(?=\s*[0-9])|'
    r'\b(qris|berhasil|sukses|pembayaran|pembelian|transfer|debit|kredit|'
    r'terbayar|dibayar|diterima|menerima|bayar|tagihan|top\s*up|isi\s+saldo|'
    r'struk|total\s+bayar|receipt|charged|billed|paid|spent|purchase|purchased|'
    r'payment|debited|credited|transaksi|saldo|refund|'
    r'cashback|gaji|payroll|mutasi|autodebet|auto\s*debit|invoice)\b',
    caseSensitive: false,
  );

  static final RegExp _incomeSignalRegex = RegExp(
    r'\b(uang\s+masuk|dana\s+masuk|masuk\s+sebesar|masuk\s+ke|transfer\s+masuk|'
    r'transfer\s+dari|diterima\s+dari|kamu\s+menerima|menerima\s+transfer|'
    r'menerima\s+dana|menerima\s+uang|menerima\s+rp|menerima\s+idr|terima\s+uang|'
    r'kredit\s+rekening|mutasi\s+kredit|top\s*up\s+.*berhasil|top\s*up\s+ovo|'
    r'isi\s+saldo\s+.*berhasil|cashback\s+(masuk|sebesar|berhasil)|refund|'
    r'gaji|salary|payroll|bunga\s+tabungan|received\s+from|you\s+received|credited)\b',
    caseSensitive: false,
  );

  static final RegExp _expenseSignalRegex = RegExp(
    r'\b(pembayaran|bayar|membayar|dibayar|pembelian|debit|autodebet|auto\s*debit|'
    r'uang\s+keluar|dana\s+keluar|keluar\s+sebesar|transfer\s+ke|transfer\s+berhasil\s+ke|'
    r'berhasil\s+transfer\s+ke|kirim\s+uang|mengirim(?:kan)?\s+(?:uang|dana)|berhasil\s+kirim|'
    r'kamu\s+(?:telah\s+|baru\s+saja\s+)?(?:bayar|membayar|kirim|mengirim(?:kan)?)|'
    r'qris|tagihan|terpotong|tarik\s+tunai|charged|billed|paid|spent|purchase|purchased|'
    r'debited|payment|receipt|'
    r'transaksi\s+sebesar|transaksi\s+qris|transaksi\s+rp|transaksi\s+idr|biaya\s+admin)\b',
    caseSensitive: false,
  );

  /// Outgoing transfer/payment markers used to distinguish an outgoing self-transfer
  /// on the user's own Email / Android Notification channel from an incoming alert.
  static final RegExp _outgoingSelfAccountRegex = RegExp(
    r'\b(pembayaran|bayar|membayar|dibayar|pembelian|debit|autodebet|auto\s*debit|'
    r'uang\s+keluar|dana\s+keluar|keluar\s+sebesar|transfer\s+ke|transfer\s+berhasil\s+ke|'
    r'berhasil\s+transfer\s+ke|transfer\s+sebesar|kirim\s+uang|mengirim(?:kan)?\s+(?:uang|dana)|'
    r'berhasil\s+kirim|kamu\s+(?:telah\s+|baru\s+saja\s+)?(?:bayar|membayar|kirim|mengirim(?:kan)?|transfer)|'
    r'terpotong|tarik\s+tunai|charged|billed|paid|payment)\b',
    caseSensitive: false,
  );

  static final RegExp _greetingLineRegex = RegExp(
    r'^\s*(?:halo|hai|hello|hi|dear|yth\.?|selamat\s+(?:pagi|siang|sore|malam))\b.*$',
    caseSensitive: false,
    multiLine: true,
  );

  static final RegExp _recipientHeaderOnlyRegex = RegExp(
    r'^\s*(?:nama\s+penerima|penerima|nama\s+tujuan|tujuan\s+transfer|rekening\s+tujuan|'
    r'tujuan|ke|to|recipient(?:\s+name)?|beneficiary(?:\s+name)?)\s*[:\-]?\s*$',
    caseSensitive: false,
  );

  static final RegExp _recipientInlineRegex = RegExp(
    r'^\s*(?:(?:nama\s+penerima|penerima|nama\s+tujuan|tujuan\s+transfer|rekening\s+tujuan|'
    r'tujuan|ke|to|recipient(?:\s+name)?|beneficiary(?:\s+name)?)\s*[:\-]\s*(.+?)|'
    r'(?:nama\s+penerima|penerima|nama\s+tujuan|tujuan\s+transfer|rekening\s+tujuan|'
    r'recipient\s+name|beneficiary\s+name)\s+(.+?)|'
    r'(?:ke|to)\s+((?:[A-Za-z0-9.]+(?:\s+[A-Za-z0-9.]+){0,2}\s*[-–—|/]\s*)?[\d\s\-.*•xX/#]+))\s*$',
    caseSensitive: false,
  );

  static final RegExp _senderHeaderOnlyRegex = RegExp(
    r'^\s*(?:nama\s+pengirim|pengirim|sumber\s+dana|rekening\s+asal|dari|from|sender(?:\s+name)?)\s*[:\-]?\s*$',
    caseSensitive: false,
  );

  static final RegExp _senderInlineRegex = RegExp(
    r'^\s*(?:(?:nama\s+pengirim|pengirim|sumber\s+dana|rekening\s+asal|dari|from|sender(?:\s+name)?)\s*[:\-]\s*(.+?)|'
    r'(?:nama\s+pengirim|pengirim|sumber\s+dana|rekening\s+asal|sender\s+name)\s+(.+?)|'
    r'(?:dari|from)\s+((?:[A-Za-z0-9.]+(?:\s+[A-Za-z0-9.]+){0,2}\s*[-–—|/]\s*)?[\d\s\-.*•xX/#]+))\s*$',
    caseSensitive: false,
  );

  static final RegExp _knownFieldHeaderRegex = RegExp(
    r'^\s*(?:dari|ke|penerima|nama\s+penerima|pengirim|nama\s+pengirim|tujuan|nama\s+tujuan|'
    r'sumber\s+dana|rekening\s+(?:asal|tujuan)|jumlah(?:\s+tip)?|nominal|total(?:\s+bayar|\s+transaksi)?|'
    r'biaya(?:\s+admin|\s+transaksi)?|tanggal(?:\s+transaksi)?|waktu(?:\s+transaksi)?|'
    r'status(?:\s+transaksi)?|nama\s+acquirer|lokasi\s+merchant|id\s+terminal|pan\s+nasabah|'
    r'no\.?\s*ref(?:erensi)?|referensi|catatan|berita|keterangan|metode|bank(?:\s+tujuan)?|'
    r'ringkasan\s+transaksi|rincian\s+transaksi|detail\s+transaksi)\b\s*[:\-]?\s*$',
    caseSensitive: false,
  );

  static final RegExp _accountOrNumericLineRegex = RegExp(
    r'^(?:[A-Za-z0-9.]+(?:\s+[A-Za-z0-9.]+){0,2}\s*[-–—|/]\s*)?[\d\s\-.*•xX/#]+$',
  );

  static const Set<String> _nonPersonCounterpartyTokens = {
    'kantong',
    'kantong utama',
    'kantong bayar',
    'kantong jajan',
    'kantong nabung',
    'rekening',
    'rekening utama',
    'rekening tabungan',
    'bluaccount',
    'saldo',
    'tabungan',
    'nabung',
    'qris',
    'virtual account',
    'bca',
    'mandiri',
    'bri',
    'bni',
    'jago',
    'bank jago',
    'gopay',
    'gojek',
    'ovo',
    'dana',
    'shopeepay',
    'seabank',
    'jenius',
    'blu',
  };

  /// Matches currency-prefixed IDR tokens at a clean non-alphanumeric boundary.
  static final RegExp _currencyAmountRegex = RegExp(
    r'(?<![A-Za-z0-9])(?:Rp\.?|IDR)\s*([0-9]{1,3}(?:[.,][0-9]{3})+(?:[.,][0-9]{2})?|[0-9]+(?:[.,][0-9]{2})?)',
    caseSensitive: false,
  );

  /// Prefix-form multi-currency matcher (longer disambiguated symbols before bare `$`/`¥`).
  static final RegExp _multiCurrencyPrefixRegex = RegExp(
    r'(?<![A-Za-z0-9])'
    r'(Rp\.?|IDR|US\$|USD|S\$|SGD|A\$|AUD|C\$|CAD|HK\$|HKD|NT\$|TWD|NZ\$|NZD|'
    r'MX\$|MXN|CN¥|CNY|RMB|RM|MYR|EUR|GBP|JPY|THB|KRW|PHP|VND|CHF|INR|AED|SAR|'
    r'TRY|BRL|R\$|\$|€|£|¥|฿|₩|₱|₫|₹|₺)\s*'
    r'([0-9]{1,3}(?:[.,][0-9]{3})+(?:[.,][0-9]{1,2})?|[0-9]+(?:[.,][0-9]{1,2})?)',
    caseSensitive: false,
  );

  /// Suffix-form multi-currency matcher (e.g. `20.00 USD`, `15,50 EUR`, `1,500 JPY`, `9.99€`).
  static final RegExp _multiCurrencySuffixRegex = RegExp(
    r'(?<![A-Za-z0-9.])'
    r'([0-9]{1,3}(?:[.,][0-9]{3})+(?:[.,][0-9]{1,2})?|[0-9]+(?:[.,][0-9]{1,2})?)\s*'
    r'(IDR|USD|SGD|MYR|EUR|GBP|JPY|AUD|THB|KRW|CNY|RMB|HKD|TWD|PHP|VND|CAD|CHF|'
    r'NZD|INR|AED|SAR|TRY|BRL|€|£|¥|₩|₫)(?![A-Za-z0-9])',
    caseSensitive: false,
  );

  static const Set<String> _indonesianBankSources = {
    'BCA',
    'blu',
    'Bank Jago',
    'SeaBank',
    'Jenius',
    'GoPay',
    'OVO',
    'DANA',
    'ShopeePay',
    'Mandiri',
    'BRI',
    'BNI',
    'QRIS',
  };

  static final RegExp _balanceContextRegex = RegExp(
    r'(sisa\s+saldo|saldo\s+akhir|saldo\s+tersedia|saldo\s+anda|saldo\s*:|balance\s*:|available\s+balance\s*:?)\s*$',
    caseSensitive: false,
  );

  /// Preceding promo/editorial qualifiers indicating an illustrative figure
  /// rather than an executed transaction amount (e.g. "minimal Rp 100.000",
  /// "harga emas Rp 1.500.000").
  static final RegExp _nonTxAmountPrefixRegex = RegExp(
    r'(?:minimal(?:\s+transaksi|\s+belanja|\s+saldo)?|min\.?\s+spend|minimum\s+spend|'
    r'mulai\s+dari|hingga|s/?d|up\s+to|harga\s+(?:emas|saham|bbm|minyak|beras)|kurs|'
    r'1\s+(?:usd|sgd|eur|gbp|aud|myr|jpy)\s*=)\s*$',
    caseSensitive: false,
  );

  /// Trailing magnitude words or commodity/FX rate suffixes used in news
  /// articles and promos (e.g. `Rp 1,5 juta`, `Rp 271 triliun`, `Rp 16.200/USD`,
  /// `Rp 1.500.000 per gram`). Subscription `/bulan`, `/month`, `/yr` stay allowed.
  static final RegExp _newsScaleOrRateSuffixRegex = RegExp(
    r'^(?:[.,][0-9]+)?\s*(?:ribu|rb|juta|jt|miliar|milyar|triliun|million|billion|trillion)\b|'
    r'^\s*(?:/|per\s+)(?:usd|idr|eur|sgd|jpy|gbp|aud|myr|dolar|dollar|gram|gr|kg|liter|ltr|lembar|saham|km|m2|unit|pcs|orang|pax)\b|'
    r'^[.,][0-9]',
    caseSensitive: false,
  );

  /// Evaluates a [RawInput] into [ParseSuccess], [ParseIgnored], or [ParseFailed].
  ParseOutcome parse(
    RawInput input, {
    List<CustomParserRule> customRules = const [],
    OwnerProfile ownerProfile = OwnerProfile.empty,
    String defaultCurrency = CurrencyRegistry.defaultCode,
  }) {
    final text = input.rawText.trim();
    if (text.isEmpty) {
      return const ParseIgnored('Empty message');
    }

    // 1. Strict OTP / security / login alert rejection.
    if (_otpRegex.hasMatch(text) || _securityAlertRegex.hasMatch(text)) {
      return const ParseIgnored('OTP or verification message');
    }

    // 1b. News alerts, digests, market/editorial articles (e.g. Google Alerts).
    if (_newsDigestRegex.hasMatch(text)) {
      return const ParseIgnored('News or digest message');
    }

    // 1c. Failed, cancelled, or expired transactions (never count as money moved).
    if (_failedOrCancelledTxRegex.hasMatch(text)) {
      return const ParseIgnored('Failed or cancelled transaction');
    }

    // 1d. Pending / unpaid instructions, bill due reminders, and future renewal notices.
    final hasStrongPaidConfirmation = _strongPaidReceiptRegex.hasMatch(text);
    if (_unpaidPendingTxRegex.hasMatch(text) && !hasStrongPaidConfirmation) {
      return const ParseIgnored('Pending or unpaid bill');
    }
    if (_upcomingRenewalNoticeRegex.hasMatch(text) &&
        !hasStrongPaidConfirmation) {
      return const ParseIgnored('Upcoming billing notice');
    }

    // 2. Promo / marketing filter (unless explicitly confirmed transaction).
    if (_promoRegex.hasMatch(text) && !hasStrongPaidConfirmation) {
      return const ParseIgnored('Promotional message');
    }

    // 2a. Internal RDN (Rekening Dana Nasabah) fund withdrawals / transfers out.
    if (isRdnWithdrawal(text)) {
      return const ParseIgnored(rdnWithdrawalIgnoredReason);
    }

    // 2b. User-defined custom parser rules (highest priority first).
    if (customRules.isNotEmpty) {
      final customOutcome = _tryCustomRules(
        input,
        text,
        customRules,
        defaultCurrency: defaultCurrency,
      );
      if (customOutcome != null) {
        return _applyOwnerRules(
          outcome: customOutcome,
          input: input,
          text: text,
          ownerProfile: ownerProfile,
        );
      }
    }

    // 3. Non-financial chatter filter (no currency/financial tokens at all).
    if (!_financialSignalRegex.hasMatch(text)) {
      return const ParseIgnored('Not a financial message');
    }

    // 3b. Channel-aware confirmed-transaction gate:
    // - Email & Notification MUST contain a confirmed transaction verb/marker
    //   so random mentions of `Rp ...` or `$ ...` in articles or notices are ignored.
    // - OCR / Shortcuts accept concise receipt markers (`Total`, `Subtotal`, `QRIS`, etc.).
    final isReceiptCapture =
        input.captureMethod == CaptureMethod.ocrShare ||
        input.captureMethod == CaptureMethod.iosShortcut;
    final hasTxConfirmation = _confirmedTxVerbRegex.hasMatch(text) ||
        (isReceiptCapture && _ocrReceiptSignalRegex.hasMatch(text));
    if (!hasTxConfirmation) {
      return const ParseIgnored('Not a confirmed transaction');
    }

    final normalizedSource = normalizeSourceApp(input.sourceApp, text);
    final extracted = extractAmountWithCurrency(
      text,
      defaultCurrency: defaultCurrency,
      sourceApp: normalizedSource,
    );
    if (extracted == null || extracted.amount <= 0) {
      final reason = input.captureMethod == CaptureMethod.ocrShare
          ? "Couldn't read amount"
          : 'Amount not found';
      return ParseFailed(reason);
    }

    final type = detectType(text);
    final templateMatch = _extractMerchantByTemplate(
      sourceApp: normalizedSource,
      text: text,
      type: type,
    );

    final counterparties = extractCounterparties(text);
    final structuredFallbackMerchant = type == TransactionType.income
        ? (counterparties.sender ?? counterparties.recipient)
        : counterparties.recipient;

    final merchant = _cleanMerchant(
      templateMatch.merchant ??
          structuredFallbackMerchant ??
          _extractGenericMerchant(text, type) ??
          normalizedSource,
      fallback: normalizedSource,
    );

    final baseOutcome = ParseSuccess(
      ParsedTransaction(
        amount: extracted.amount,
        currency: extracted.currency,
        type: type,
        merchant: merchant,
        sourceApp: normalizedSource,
        timestamp: input.timestamp,
        confidence: templateMatch.templateName != null ? 0.95 : 0.78,
        matchedTemplate: templateMatch.templateName ??
            (extracted.currency == 'IDR'
                ? 'generic_idr'
                : 'generic_${extracted.currency.toLowerCase()}'),
      ),
    );

    return _applyOwnerRules(
      outcome: baseOutcome,
      input: input,
      text: text,
      ownerProfile: ownerProfile,
      preExtractedCounterparties: counterparties,
    );
  }

  /// Evaluates extracted Sender/Recipient fields against [ownerProfile] to:
  /// 1. Ignore self-transfers between the user's own accounts.
  /// 2. Flip incoming recipient receipts/transfers to `TransactionType.income`
  ///    with the sender name (or `Incoming Transfer`) as `merchant`.
  ParseOutcome _applyOwnerRules({
    required ParseSuccess outcome,
    required RawInput input,
    required String text,
    required OwnerProfile ownerProfile,
    ({String? sender, String? recipient})? preExtractedCounterparties,
  }) {
    if (ownerProfile.isEmpty) return outcome;

    final counterparties =
        preExtractedCounterparties ?? extractCounterparties(text);
    final sender = counterparties.sender;
    final recipient = counterparties.recipient;

    final senderMatchesOwner =
        sender != null && ownerMatcher.matchesCounterparty(sender, ownerProfile);
    if (senderMatchesOwner) {
      return const ParseIgnored(selfTransferIgnoredReason);
    }

    final recipientMatchesOwner = recipient != null &&
        ownerMatcher.matchesCounterparty(recipient, ownerProfile);
    if (!recipientMatchesOwner) {
      return outcome;
    }

    final namedSender = _isNamedPersonCounterparty(sender) ? sender!.trim() : null;
    final hasIncomeSignal = _incomeSignalRegex.hasMatch(text);
    final hasOutgoingSignal = _outgoingSelfAccountRegex.hasMatch(text);
    final isOwnAccountChannel =
        input.captureMethod == CaptureMethod.androidNotif ||
        input.captureMethod == CaptureMethod.email;

    // On the user's own Notification/Email channel, an outgoing alert with no
    // non-owner sender (e.g. "BCA mobile: Transfer Rp 500.000 ke FATHAN berhasil"
    // or Jago email "Kamu baru saja mengirimkan uang ... Ke: FATHAN") is a
    // self-transfer to one of the user's own accounts -> ignore.
    if (isOwnAccountChannel &&
        namedSender == null &&
        !hasIncomeSignal &&
        hasOutgoingSignal) {
      return const ParseIgnored(selfTransferIgnoredReason);
    }

    // Otherwise, someone else transferred money to the device owner -> income.
    final resolvedMerchant = namedSender != null
        ? _cleanMerchant(namedSender, fallback: defaultIncomingMerchant)
        : defaultIncomingMerchant;
    final tx = outcome.transaction;
    return ParseSuccess(
      ParsedTransaction(
        amount: tx.amount,
        currency: tx.currency,
        type: TransactionType.income,
        merchant: resolvedMerchant,
        sourceApp: tx.sourceApp,
        timestamp: tx.timestamp,
        confidence: tx.confidence,
        matchedTemplate: tx.matchedTemplate,
      ),
    );
  }

  /// Extracts structured Sender (`Dari`/`Pengirim`/`From`) and Recipient
  /// (`Ke`/`Penerima`/`Tujuan`/`To`) fields while ignoring greeting lines
  /// (`Halo ...`, `Hai ...`, `Yth. ...`).
  ({String? sender, String? recipient}) extractCounterparties(String text) {
    final withoutGreetings = text.replaceAll(_greetingLineRegex, '').trim();
    if (withoutGreetings.isEmpty) {
      return (sender: null, recipient: null);
    }

    final lines = withoutGreetings
        .split(RegExp(r'\r?\n'))
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();

    String? sender;
    String? recipient;

    // Pass 1: Structured line-by-line & multiline fields (Jago, BCA, Mandiri, BRI, DANA OCR).
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];

      if (recipient == null) {
        if (_recipientHeaderOnlyRegex.hasMatch(line)) {
          recipient = _pickFollowingCounterpartyLine(lines, i + 1);
        } else {
          final m = _recipientInlineRegex.firstMatch(line);
          if (m != null) {
            final rawVal = m.group(1) ?? m.group(2) ?? m.group(3) ?? '';
            final candidate = _cleanCounterpartyField(rawVal);
            if (_isUsableCounterpartyCandidate(candidate)) {
              recipient = candidate;
            } else if (_looksLikeAccountOnly(rawVal)) {
              // e.g. BCA m-Transfer screenshot: `Ke 108223723991\nFATHAN ARIIQ RASBI YALIS`
              recipient = _pickFollowingCounterpartyLine(lines, i + 1);
            }
          }
        }
      }

      if (sender == null) {
        if (_senderHeaderOnlyRegex.hasMatch(line)) {
          sender = _pickFollowingCounterpartyLine(lines, i + 1);
        } else {
          final m = _senderInlineRegex.firstMatch(line);
          if (m != null) {
            final rawVal = m.group(1) ?? m.group(2) ?? m.group(3) ?? '';
            final candidate = _cleanCounterpartyField(rawVal);
            if (_isUsableCounterpartyCandidate(candidate)) {
              sender = candidate;
            } else if (_looksLikeAccountOnly(rawVal)) {
              sender = _pickFollowingCounterpartyLine(lines, i + 1);
            }
          }
        }
      }
    }

    // Pass 2: Sentence-level extraction fallback for single-line notifications & SMS/emails.
    recipient ??= _firstGroup(withoutGreetings, [
      RegExp(
        r'(?:membayar|bayar|mengirim(?:kan)?(?:\s+uang|\s+dana)?|kirim(?:\s+uang|\s+dana)?|'
        r'transfer(?:\s+berhasil|\s+uang|\s+dana|\s+sebesar)?|pembayaran)(?:[^.\n]|\.(?=\d))*?\bke\s+'
        r'(?:qris\s+|rekening\s+)?([A-Za-z0-9 &\-/.]+?)(?=\s+(?:pakai|dari|berhasil|sukses|dengan|sebesar|rp|idr|via|melalui)\b|[.,\n(]|$)',
        caseSensitive: false,
      ),
      RegExp(
        r'\b(?:penerima|tujuan|recipient|beneficiary)\s*[:\-]\s*([A-Za-z0-9 &\-.]+?)(?=\s*//|[,\n|(]|$)',
        caseSensitive: false,
      ),
    ]);

    sender ??= _firstGroup(withoutGreetings, [
      RegExp(
        r'\b(?:pengirim|sender)\s*[:\-]\s*([A-Za-z0-9 &\-.]+?)(?=\s*//|[,\n|(]|$)',
        caseSensitive: false,
      ),
      RegExp(
        r'(?:uang\s+masuk|dana\s+masuk|transfer\s+masuk|transfer(?:\s+berhasil|\s+sebesar|\s+rp|\s+idr)?|'
        r'diterima|menerima(?:\s+transfer|\s+dana|\s+uang)?|masuk(?:\s+sebesar|\s+ke\s+(?:[^.\n]|\.(?=\d))+?)?)(?:[^.\n]|\.(?=\d))*?\bdari\s+'
        r'(?:rekening\s+)?([A-Za-z0-9 &\-/.]+?)(?=\s+(?:ke|berhasil|sukses|sebesar|rp|idr|via|melalui)\b|\s*\(|[.,\n]|$)',
        caseSensitive: false,
      ),
    ]);

    final cleanedSender =
        sender != null ? _cleanCounterpartyField(sender) : null;
    final cleanedRecipient =
        recipient != null ? _cleanCounterpartyField(recipient) : null;

    return (
      sender: _isUsableCounterpartyCandidate(cleanedSender) ? cleanedSender : null,
      recipient: _isUsableCounterpartyCandidate(cleanedRecipient)
          ? cleanedRecipient
          : null,
    );
  }

  String? _pickFollowingCounterpartyLine(List<String> lines, int startIndex) {
    for (var offset = 0; offset < 2; offset++) {
      final idx = startIndex + offset;
      if (idx >= lines.length) return null;
      final candidateLine = lines[idx];
      if (_knownFieldHeaderRegex.hasMatch(candidateLine)) return null;
      if (_currencyAmountRegex.hasMatch(candidateLine)) return null;
      if (_looksLikeAccountOnly(candidateLine)) {
        // Account number line (e.g. `108223723991` or `BCA - 123456789`):
        // check the next line in case the person's name follows it.
        continue;
      }
      final cleaned = _cleanCounterpartyField(candidateLine);
      if (_isUsableCounterpartyCandidate(cleaned)) {
        return cleaned;
      }
      return null;
    }
    return null;
  }

  static String _cleanCounterpartyField(String raw) {
    var out = raw.trim();
    // Strip trailing inline currency/status clauses if present on the same line.
    out = out.replaceFirst(
      RegExp(
        r'\s+(?:sebesar|berhasil|sukses|nominal|jumlah|rp\.?|idr)\b.*$',
        caseSensitive: false,
      ),
      '',
    );
    // Strip emoji and surrounding punctuation.
    out = out
        .replaceAll(RegExp(r'[^\x20-\x7E]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll(RegExp(r'^[\-:•/,\s]+|[\-:•/,\s]+$'), '')
        .trim();
    return out;
  }

  static bool _looksLikeAccountOnly(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return false;
    return _accountOrNumericLineRegex.hasMatch(trimmed) &&
        RegExp(r'(?:\D*\d){4,}').hasMatch(trimmed);
  }

  static bool _isUsableCounterpartyCandidate(String? candidate) {
    if (candidate == null) return false;
    final trimmed = candidate.trim();
    if (trimmed.length < 2) return false;
    if (_knownFieldHeaderRegex.hasMatch(trimmed)) return false;
    if (_looksLikeAccountOnly(trimmed)) return false;
    if (_currencyAmountRegex.hasMatch(trimmed)) return false;
    if (!RegExp(r'[A-Za-z]{2,}').hasMatch(trimmed)) return false;
    final lower = trimmed.toLowerCase();
    if (_nonPersonCounterpartyTokens.contains(lower)) return false;
    return true;
  }

  static bool _isNamedPersonCounterparty(String? candidate) {
    if (!_isUsableCounterpartyCandidate(candidate)) return false;
    final lower = candidate!.trim().toLowerCase();
    if (_nonPersonCounterpartyTokens.contains(lower)) return false;
    // Reject obvious marketing/clause fragments with too many words.
    final words = lower.split(RegExp(r'\s+'));
    if (words.length > 6) return false;
    return true;
  }

  ParseSuccess? _tryCustomRules(
    RawInput input,
    String text,
    List<CustomParserRule> customRules, {
    String defaultCurrency = CurrencyRegistry.defaultCode,
  }) {
    final ordered = customRules.where((r) => r.enabled).toList()
      ..sort((a, b) => b.priority.compareTo(a.priority));

    final haystack = '${input.sourceApp} $text'.toLowerCase();

    for (final rule in ordered) {
      final needle = rule.sourceContains.trim().toLowerCase();
      if (needle.isNotEmpty && !haystack.contains(needle)) {
        continue;
      }

      RegExpMatch? match;
      try {
        final regex = RegExp(
          rule.pattern,
          caseSensitive: false,
          multiLine: true,
        );
        match = regex.firstMatch(text);
      } on FormatException {
        continue;
      }
      if (match == null) continue;

      String? amountRaw;
      if (match.groupNames.contains('amount')) {
        amountRaw = match.namedGroup('amount');
      } else if (match.groupCount >= 1) {
        amountRaw = match.group(1);
      }

      final resolvedSource = rule.sourceApp.trim().isNotEmpty
          ? rule.sourceApp.trim()
          : normalizeSourceApp(input.sourceApp, text);
      final ruleDefaultCurr = rule.defaultCurrency ??
          (_indonesianBankSources.contains(resolvedSource)
              ? 'IDR'
              : defaultCurrency);

      int? amount;
      String currency = CurrencyRegistry.normalizeCode(ruleDefaultCurr);
      if (amountRaw != null && amountRaw.trim().isNotEmpty) {
        final fromToken = extractAmountWithCurrency(
          amountRaw,
          defaultCurrency: currency,
          sourceApp: resolvedSource,
          fullContextText: text,
        );
        if (fromToken != null) {
          amount = fromToken.amount;
          currency = fromToken.currency;
        } else {
          amount = normalizeAmount(amountRaw, currency);
        }
      } else {
        final extracted = extractAmountWithCurrency(
          text,
          defaultCurrency: currency,
          sourceApp: resolvedSource,
        );
        if (extracted != null) {
          amount = extracted.amount;
          currency = extracted.currency;
        }
      }
      if (amount == null || amount <= 0) continue;

      final type = rule.forcedType ?? detectType(text);

      String? merchantRaw;
      if (match.groupNames.contains('merchant')) {
        merchantRaw = match.namedGroup('merchant');
      } else if (match.groupCount >= 2 && !match.groupNames.contains('amount')) {
        merchantRaw = match.group(2);
      }

      final merchant = _cleanMerchant(
        merchantRaw ?? _extractGenericMerchant(text, type) ?? resolvedSource,
        fallback: resolvedSource,
      );

      return ParseSuccess(
        ParsedTransaction(
          amount: amount,
          currency: currency,
          type: type,
          merchant: merchant,
          sourceApp: resolvedSource,
          timestamp: input.timestamp,
          confidence: 0.96,
          matchedTemplate: 'custom:${rule.id}',
        ),
      );
    }
    return null;
  }

  /// Extracts the primary integer minor-unit amount and resolved ISO-4217 currency
  /// from [text], supporting Indonesian Rupiah and international currencies while
  /// rejecting balance figures, promo qualifiers, and FX-rate/scale mentions.
  ({int amount, String currency})? extractAmountWithCurrency(
    String text, {
    String defaultCurrency = CurrencyRegistry.defaultCode,
    String sourceApp = '',
    String? fullContextText,
  }) {
    final contextText = fullContextText ?? text;
    final candidates = <({
      int start,
      int end,
      String symbolToken,
      String rawNumber,
    })>[];

    for (final m in _multiCurrencyPrefixRegex.allMatches(text)) {
      candidates.add((
        start: m.start,
        end: m.end,
        symbolToken: m.group(1)!,
        rawNumber: m.group(2)!,
      ));
    }
    for (final m in _multiCurrencySuffixRegex.allMatches(text)) {
      // Skip if this numeric span overlaps an already-matched prefix form (e.g. `Rp 50.000 IDR`).
      final overlapsPrefix = candidates.any(
        (c) => m.start < c.end && m.end > c.start,
      );
      if (overlapsPrefix) continue;
      candidates.add((
        start: m.start,
        end: m.end,
        symbolToken: m.group(2)!,
        rawNumber: m.group(1)!,
      ));
    }

    if (candidates.isEmpty) return null;
    candidates.sort((a, b) => a.start.compareTo(b.start));

    for (final cand in candidates) {
      final beforeStart = (cand.start - 36).clamp(0, cand.start);
      final preceding = text.substring(beforeStart, cand.start);
      if (_balanceContextRegex.hasMatch(preceding) ||
          _nonTxAmountPrefixRegex.hasMatch(preceding)) {
        continue;
      }
      final afterEnd = (cand.end + 28).clamp(cand.end, text.length);
      final following = text.substring(cand.end, afterEnd);
      if (_newsScaleOrRateSuffixRegex.hasMatch(following)) {
        continue;
      }

      final currency = resolveCurrencyToken(
        cand.symbolToken,
        contextText: contextText,
        defaultCurrency: defaultCurrency,
        sourceApp: sourceApp,
      );
      final parsed = normalizeAmount(cand.rawNumber, currency);
      if (parsed != null && parsed > 0) {
        return (amount: parsed, currency: currency);
      }
    }

    return null;
  }

  /// Resolves a currency symbol or ISO code using Smart Context rules:
  /// - Explicit codes/symbols (`Rp`, `IDR`, `US$`, `S$`, `RM`, `€`, `£`, `A$`, etc.) map directly.
  /// - Unqualified `$` checks explicit dollar ISO hints in text/source, then active Base Currency
  ///   when it is a dollar currency (`SGD`/`AUD`/`CAD`/`HKD`/`TWD`/`NZD`/`MXN`), else defaults `USD`.
  /// - Unqualified `¥` checks `CNY`/`RMB` hints or active Base Currency `CNY`, else defaults `JPY`.
  static String resolveCurrencyToken(
    String rawToken, {
    String contextText = '',
    String defaultCurrency = CurrencyRegistry.defaultCode,
    String sourceApp = '',
  }) {
    final token = rawToken.trim().toUpperCase().replaceAll('.', '');
    switch (token) {
      case 'RP':
      case 'IDR':
        return 'IDR';
      case r'US$':
      case 'USD':
        return 'USD';
      case r'S$':
      case 'SGD':
        return 'SGD';
      case 'RM':
      case 'MYR':
        return 'MYR';
      case '€':
      case 'EUR':
        return 'EUR';
      case '£':
      case 'GBP':
        return 'GBP';
      case 'JPY':
        return 'JPY';
      case r'A$':
      case 'AUD':
        return 'AUD';
      case '฿':
      case 'THB':
        return 'THB';
      case '₩':
      case 'KRW':
        return 'KRW';
      case 'CN¥':
      case 'CNY':
      case 'RMB':
        return 'CNY';
      case r'HK$':
      case 'HKD':
        return 'HKD';
      case r'NT$':
      case 'TWD':
        return 'TWD';
      case '₱':
      case 'PHP':
        return 'PHP';
      case '₫':
      case 'VND':
        return 'VND';
      case r'C$':
      case 'CAD':
        return 'CAD';
      case 'CHF':
        return 'CHF';
      case r'NZ$':
      case 'NZD':
        return 'NZD';
      case '₹':
      case 'INR':
        return 'INR';
      case 'AED':
        return 'AED';
      case 'SAR':
        return 'SAR';
      case '₺':
      case 'TRY':
        return 'TRY';
      case r'R$':
      case 'BRL':
        return 'BRL';
      case r'MX$':
      case 'MXN':
        return 'MXN';
      case r'$':
        final combined = '$sourceApp $contextText';
        final explicitDollar = RegExp(
          r'\b(SGD|AUD|CAD|HKD|TWD|NZD|MXN|USD)\b',
          caseSensitive: false,
        ).firstMatch(combined);
        if (explicitDollar != null) {
          return explicitDollar.group(1)!.toUpperCase();
        }
        final lower = combined.toLowerCase();
        if (lower.contains('singapore') ||
            RegExp(r'\b(dbs|ocbc|uob|paynow|nets)\b').hasMatch(lower)) {
          return 'SGD';
        }
        final baseSpec = CurrencyRegistry.of(defaultCurrency);
        if (baseSpec.isDollarCurrency) {
          return baseSpec.code;
        }
        return 'USD';
      case '¥':
        final combined = '$sourceApp $contextText';
        if (RegExp(r'\b(CNY|RMB|ALIPAY|WECHAT\s*PAY)\b', caseSensitive: false)
            .hasMatch(combined)) {
          return 'CNY';
        }
        if (CurrencyRegistry.normalizeCode(defaultCurrency) == 'CNY') {
          return 'CNY';
        }
        return 'JPY';
      default:
        return CurrencyRegistry.normalizeCode(defaultCurrency);
    }
  }

  /// Normalizes a formatted amount string into integer minor units for [currencyCode].
  static int? normalizeAmount(String rawNumber, String currencyCode) {
    final norm = CurrencyRegistry.normalizeCode(currencyCode);
    if (norm == 'IDR') {
      return normalizeIdrAmount(rawNumber);
    }
    return MoneyFormatter.parseInputToMinor(rawNumber, norm);
  }

  /// Extracts the primary integer IDR amount from [text], ignoring trailing
  /// account balance figures, promo qualifiers, and news scale/FX rate mentions.
  int? extractAmountIdr(String text) {
    final matches = _currencyAmountRegex.allMatches(text).toList();
    if (matches.isEmpty) return null;

    for (final match in matches) {
      final beforeStart = (match.start - 32).clamp(0, match.start);
      final preceding = text.substring(beforeStart, match.start);
      if (_balanceContextRegex.hasMatch(preceding) ||
          _nonTxAmountPrefixRegex.hasMatch(preceding)) {
        continue;
      }
      final afterEnd = (match.end + 28).clamp(match.end, text.length);
      final following = text.substring(match.end, afterEnd);
      if (_newsScaleOrRateSuffixRegex.hasMatch(following)) {
        continue;
      }
      final parsed = normalizeIdrAmount(match.group(1)!);
      if (parsed != null && parsed > 0) {
        return parsed;
      }
    }

    // Fallback: if all matches followed a balance/news qualifier, reject rather than corrupt.
    return null;
  }

  /// Normalizes an Indonesian or international formatted amount token into whole
  /// Rupiah `int` without using floating-point arithmetic.
  ///
  /// Examples:
  /// - `50.000` -> `50000`
  /// - `50.000,00` -> `50000`
  /// - `150,000.00` -> `150000`
  /// - `1.250.000` -> `1250000`
  /// - `45,000` -> `45000`
  /// - `38000` -> `38000`
  static int? normalizeIdrAmount(String rawNumber) {
    var s = rawNumber.trim().replaceAll(' ', '');
    if (s.isEmpty) return null;

    final hasDot = s.contains('.');
    final hasComma = s.contains(',');

    if (hasDot && hasComma) {
      final lastDot = s.lastIndexOf('.');
      final lastComma = s.lastIndexOf(',');
      if (lastComma > lastDot) {
        // Indonesian style: 1.250.000,00 -> drop decimal `,00`
        s = s.substring(0, lastComma).replaceAll('.', '');
      } else {
        // International style: 1,250,000.00 -> drop decimal `.00`
        s = s.substring(0, lastDot).replaceAll(',', '');
      }
    } else if (hasComma) {
      final parts = s.split(',');
      if (parts.length == 2 && parts[1].length == 2) {
        // Decimal cents: `50000,00`
        s = parts[0];
      } else {
        // Thousands separator: `150,000` or `1,250,000`
        s = s.replaceAll(',', '');
      }
    } else if (hasDot) {
      final parts = s.split('.');
      if (parts.length == 2 && parts[1].length == 2) {
        // Decimal cents: `50000.00`
        s = parts[0];
      } else {
        // Indonesian thousands separator: `50.000` or `1.250.000`
        s = s.replaceAll('.', '');
      }
    }

    final digitsOnly = s.replaceAll(RegExp(r'[^0-9]'), '');
    if (digitsOnly.isEmpty) return null;
    return int.tryParse(digitsOnly);
  }

  /// Detects whether the text represents an expense or income.
  TransactionType detectType(String text) {
    final hasIncome = _incomeSignalRegex.hasMatch(text);
    final hasExpense = _expenseSignalRegex.hasMatch(text);

    if (hasIncome && !hasExpense) return TransactionType.income;
    if (hasExpense && !hasIncome) return TransactionType.expense;
    if (hasIncome && hasExpense) {
      // Disambiguate phrases like "Transfer berhasil masuk dari ..." or "Top up ... berhasil"
      final strongIncome = RegExp(
        r'\b(uang\s+masuk|dana\s+masuk|transfer\s+masuk|kamu\s+menerima|menerima\s+transfer|'
        r'top\s*up\s+.*berhasil|isi\s+saldo\s+.*berhasil|gaji|salary|payroll|refund|cashback\s+masuk)\b',
        caseSensitive: false,
      );
      if (strongIncome.hasMatch(text)) return TransactionType.income;
    }
    return TransactionType.expense;
  }

  /// Normalizes source app names across package labels, notification headers, and emails.
  static String normalizeSourceApp(String providedSource, String rawText) {
    final combined = '${providedSource.trim()} $rawText'.toLowerCase();
    final trimmed = providedSource.trim();

    if (combined.contains('blu ') ||
        combined.contains('blu:') ||
        combined.contains('bluaccount') ||
        combined.contains('bca digital') ||
        trimmed.toLowerCase() == 'blu') {
      return 'blu';
    }
    if (combined.contains('mybca') ||
        combined.contains('bca mobile') ||
        combined.contains('m-bca') ||
        combined.contains('bca:') ||
        trimmed.toLowerCase() == 'bca') {
      return 'BCA';
    }
    if (combined.contains('jago') || combined.contains('kantong ')) {
      return 'Bank Jago';
    }
    if (combined.contains('seabank')) return 'SeaBank';
    if (combined.contains('jenius') || combined.contains('m-card')) {
      return 'Jenius';
    }
    if (combined.contains('gopay') || combined.contains('gojek')) {
      return 'GoPay';
    }
    if (RegExp(r'\bovo\b').hasMatch(combined)) return 'OVO';
    if (RegExp(r'\bdana\b').hasMatch(combined) &&
        !combined.contains('dana masuk') &&
        !combined.contains('dana keluar')) {
      return 'DANA';
    }
    if (trimmed.toLowerCase() == 'dana') return 'DANA';
    if (combined.contains('shopeepay')) return 'ShopeePay';
    if (combined.contains('mandiri') || combined.contains("livin'")) {
      return 'Mandiri';
    }
    if (combined.contains('brimo') ||
        combined.contains('briva') ||
        RegExp(r'\bbri\b').hasMatch(combined)) {
      return 'BRI';
    }
    if (combined.contains('wondr') || RegExp(r'\bbni\b').hasMatch(combined)) {
      return 'BNI';
    }
    if (combined.contains('apple.com/bill') ||
        combined.contains('receipt from apple')) {
      return 'Apple';
    }
    if (combined.contains('google play')) return 'Google Play';

    if (trimmed.isNotEmpty) return trimmed;
    if (combined.contains('qris')) return 'QRIS';
    return 'Unknown';
  }

  ({String? merchant, String? templateName}) _extractMerchantByTemplate({
    required String sourceApp,
    required String text,
    required TransactionType type,
  }) {
    // 1. Subscription receipts (Spotify, Netflix, Apple/iCloud, Google Play, ChatGPT, Biznet)
    final subMatch = _matchSubscriptionEmail(text);
    if (subMatch != null) {
      return (merchant: subMatch, templateName: 'subscription_receipt');
    }

    // 2. BCA / myBCA / blu by BCA Digital
    if (sourceApp == 'BCA' || sourceApp == 'blu') {
      final bcaMerchant = _firstGroup(text, [
        // QRIS: "Pembayaran QRIS sebesar Rp 38.000 di FORE COFFEE SUDIRMAN berhasil"
        RegExp(
          r'(?:qris|pembayaran|transaksi)[^.\n]*?\bdi\s+([A-Za-z0-9 &\-/.]+?)(?=\s+(?:berhasil|sukses|dari|pakai|sebesar|rp|idr)\b|[.,\n]|$)',
          caseSensitive: false,
        ),
        // VA / Bill: "Pembayaran Virtual Account TOKOPEDIA sebesar Rp 249.000"
        RegExp(
          r'virtual\s+account\s+([A-Za-z0-9 &\-/.]+?)(?=\s+(?:sebesar|rp|idr|berhasil|sukses)\b|[.,\n]|$)',
          caseSensitive: false,
        ),
        // Transfer in: "Transfer masuk Rp 8.500.000 dari PT TEKNOLOGI NUSANTARA (Monthly Salary)"
        if (type == TransactionType.income)
          RegExp(
            r'\bdari\s+([A-Za-z0-9 &\-/.]+?)(?=\s+(?:berhasil|sukses|ke|sebesar|rp|idr)\b|\s*\(|[.,\n]|$)',
            caseSensitive: false,
          ),
        // Transfer out: "Transfer sebesar Rp 150.000 ke ANDI WIJAYA berhasil"
        RegExp(
          r'\bke\s+([A-Za-z0-9 &\-/.]+?)(?=\s+(?:berhasil|sukses|sebesar|rp|idr|dari|pakai)\b|[.,\n]|$)',
          caseSensitive: false,
        ),
      ]);
      if (bcaMerchant != null) {
        return (
          merchant: bcaMerchant,
          templateName: sourceApp == 'blu' ? 'blu_bca_digital' : 'bca_mobile',
        );
      }
    }

    // 3. Digital Banks: Bank Jago, SeaBank, Jenius
    if (sourceApp == 'Bank Jago' ||
        sourceApp == 'SeaBank' ||
        sourceApp == 'Jenius') {
      final digiMerchant = _firstGroup(text, [
        // Jago: "Kamu bayar Rp 35.000 ke FORE COFFEE pakai Kantong Jajan"
        RegExp(
          r'(?:bayar|kirim|transfer|pembayaran|transaksi)[^.\n]*?\b(?:ke|di|untuk)\s+(?:qris\s+)?([A-Za-z0-9 &\-/.]+?)(?=\s+(?:pakai|dari|berhasil|sukses|dengan|sebesar|rp|idr)\b|[.,\n]|$)',
          caseSensitive: false,
        ),
        if (type == TransactionType.income)
          RegExp(
            r'\bdari\s+([A-Za-z0-9 &\-/.]+?)(?=\s+(?:berhasil|sukses|ke|rp|idr)\b|[.,\n]|$)',
            caseSensitive: false,
          ),
      ]);
      if (digiMerchant != null) {
        return (
          merchant: digiMerchant,
          templateName: sourceApp.toLowerCase().replaceAll(' ', '_'),
        );
      }
    }

    // 4. E-Wallets: GoPay, OVO, DANA, ShopeePay
    if (sourceApp == 'GoPay' ||
        sourceApp == 'OVO' ||
        sourceApp == 'DANA' ||
        sourceApp == 'ShopeePay') {
      if (type == TransactionType.income &&
          RegExp(r'\b(top\s*up|isi\s+saldo)\b', caseSensitive: false)
              .hasMatch(text)) {
        final fromMatch = _firstGroup(text, [
          RegExp(
            r'\bdari\s+([A-Za-z0-9 &\-/.]+?)(?=\s+(?:berhasil|sukses|sebesar|rp|idr)\b|[.,\n]|$)',
            caseSensitive: false,
          ),
        ]);
        return (
          merchant: fromMatch != null
              ? 'Top Up $sourceApp ($fromMatch)'
              : 'Top Up $sourceApp',
          templateName: '${sourceApp.toLowerCase()}_topup',
        );
      }

      final walletMerchant = _firstGroup(text, [
        RegExp(
          r'\b(?:ke|di)\s+(?:qris\s+)?([A-Za-z0-9 &\-/.]+?)(?=\s+(?:via|sebesar|berhasil|sukses|rp|idr|dari)\b|[.,\n]|$)',
          caseSensitive: false,
        ),
        if (type == TransactionType.income)
          RegExp(
            r'\bdari\s+([A-Za-z0-9 &\-/.]+?)(?=\s+(?:berhasil|sukses|sebesar|rp|idr)\b|[.,\n]|$)',
            caseSensitive: false,
          ),
      ]);
      if (walletMerchant != null) {
        return (
          merchant: walletMerchant,
          templateName: '${sourceApp.toLowerCase()}_wallet',
        );
      }
    }

    // 5. State Banks: Mandiri (Livin'), BRI (BRImo), BNI (wondr)
    if (sourceApp == 'Mandiri' || sourceApp == 'BRI' || sourceApp == 'BNI') {
      final stateBankMerchant = _firstGroup(text, [
        RegExp(
          r'pembelian\s+([A-Za-z0-9 &\-/.]+?)(?=\s+(?:sebesar|rp|idr|berhasil|sukses)\b|[.,\n]|$)',
          caseSensitive: false,
        ),
        RegExp(
          r'\b(?:di|ke)\s+(?:qris\s+)?([A-Za-z0-9 &\-/.]+?)(?=\s+(?:sebesar|berhasil|sukses|rp|idr)\b|[.,\n]|$)',
          caseSensitive: false,
        ),
        if (type == TransactionType.income)
          RegExp(
            r'\bdari\s+([A-Za-z0-9 &\-/.]+?)(?=\s+(?:sebesar|berhasil|sukses|rp|idr)\b|[.,\n]|$)',
            caseSensitive: false,
          ),
      ]);
      if (stateBankMerchant != null) {
        return (
          merchant: stateBankMerchant,
          templateName: '${sourceApp.toLowerCase()}_bank',
        );
      }
    }

    return (merchant: null, templateName: null);
  }

  String? _matchSubscriptionEmail(String text) {
    final knownServices = <String, RegExp>{
      'Spotify Premium': RegExp(r'\bspotify(\s+premium)?\b', caseSensitive: false),
      'Netflix': RegExp(r'\bnetflix(\s+\w+)?\b', caseSensitive: false),
      'iCloud+': RegExp(r'\bicloud\+?(?:\s+\d+\s*[gt]b)?\b', caseSensitive: false),
      'YouTube Premium': RegExp(r'\byoutube\s+premium\b', caseSensitive: false),
      'ChatGPT Plus': RegExp(r'\b(chatgpt|openai)\b', caseSensitive: false),
      'Claude Pro': RegExp(r'\bclaude(\s+pro)?\b', caseSensitive: false),
      'Disney+ Hotstar': RegExp(r'\bdisney\+?\b', caseSensitive: false),
      'Biznet Home': RegExp(r'\bbiznet\b', caseSensitive: false),
      'IndiHome': RegExp(r'\bindihome\b', caseSensitive: false),
    };

    for (final entry in knownServices.entries) {
      final m = entry.value.firstMatch(text);
      if (m != null) {
        final matched = m.group(0)!.trim();
        if (entry.key == 'iCloud+' || entry.key == 'Netflix') {
          return matched;
        }
        return entry.key;
      }
    }
    return null;
  }

  String? _extractGenericMerchant(String text, TransactionType type) {
    final patterns = <RegExp>[
      RegExp(
        r'(?:merchant|toko|penerima|tujuan)\s*[:\-]\s*([A-Za-z0-9 &\-.]+?)(?=\s*//|[,\n|(]|$)',
        caseSensitive: false,
      ),
      RegExp(
        r'\breceipt\s+from\s+([A-Za-z0-9 &\-.]+?)(?=\s+(?:for|on|total|amount|usd|sgd|eur|gbp|jpy|myr|rp|idr)\b|[,\n(|:]|$)',
        caseSensitive: false,
      ),
      if (type == TransactionType.income)
        RegExp(
          r'\b(?:dari|from)\s+([A-Za-z0-9 &\-/.]+?)(?=\s+(?:sebesar|rp|idr|usd|sgd|eur|gbp|jpy|myr|berhasil|sukses|for|on)\b|\s*\(|[.,\n]|$)',
          caseSensitive: false,
        ),
      RegExp(
        r'\b(?:di|ke|at|to)\s+(?:qris\s+)?([A-Za-z0-9 &\-/.]+?)(?=\s+(?:sebesar|via|pakai|berhasil|sukses|rp|idr|usd|sgd|eur|gbp|jpy|myr|using|with|on)\b|\s*//|[.,\n($€£¥]|$)',
        caseSensitive: false,
      ),
    ];
    return _firstGroup(text, patterns);
  }

  String? _firstGroup(String text, List<RegExp> patterns) {
    for (final rx in patterns) {
      final m = rx.firstMatch(text);
      if (m != null && m.groupCount >= 1) {
        final value = m.group(1)?.trim();
        if (value != null && value.length >= 2) {
          return value;
        }
      }
    }
    return null;
  }

  String _cleanMerchant(String raw, {required String fallback}) {
    var cleaned = raw
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll(RegExp(r'^[\-:•/]+|[\-:•/]+$'), '')
        .trim();

    if (cleaned.isEmpty ||
        cleaned.toLowerCase() == 'qris' ||
        cleaned.toLowerCase() == 'rekening') {
      return fallback;
    }

    // Convert ALL-CAPS bank merchant strings (e.g., "FORE COFFEE SUDIRMAN") to clean Title Case,
    // while preserving short acronyms like PLN, MRT, KFC, BCA, PT.
    final isAllUpper =
        cleaned == cleaned.toUpperCase() && cleaned != cleaned.toLowerCase();
    if (isAllUpper) {
      const keepUpper = {
        'PT',
        'CV',
        'PLN',
        'PDAM',
        'BPJS',
        'MRT',
        'KRL',
        'KAI',
        'KFC',
        'MCD',
        'BCA',
        'BRI',
        'BNI',
        'OVO',
        'DANA',
        'QRIS',
        'VA',
        'ID',
      };
      cleaned = cleaned.split(' ').map((word) {
        if (word.isEmpty) return word;
        if (keepUpper.contains(word)) return word;
        return word[0].toUpperCase() + word.substring(1).toLowerCase();
      }).join(' ');
    }

    return cleaned;
  }
}
