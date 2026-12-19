import 'dart:convert';

import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ting/core/database/ting_database.dart';
import 'package:ting/core/models/domain_enums.dart';
import 'package:ting/core/models/raw_input.dart';
import 'package:ting/core/parser/email_html_cleaner.dart';
import 'package:ting/core/services/ingestion_pipeline.dart';
import 'package:ting/features/ingestion/email_clients.dart';
import 'package:ting/features/ingestion/email_credentials_store.dart';
import 'package:ting/features/ingestion/email_ingestor.dart';
import 'package:ting/features/ingestion/email_models.dart';

class _MemorySecureStore implements SecureKeyValueStore {
  final Map<String, String> _map = {};

  @override
  Future<void> delete(String key) async => _map.remove(key);

  @override
  Future<String?> read(String key) async => _map[key];

  @override
  Future<void> write(String key, String value) async => _map[key] = value;
}

class _FakeEmailFetcher implements EmailFetcherClient {
  _FakeEmailFetcher(this.messages);

  final List<FetchedEmailMessage> messages;
  DateTime? lastRequestedSince;
  Set<String>? lastAllowedSenders;

  @override
  Future<List<FetchedEmailMessage>> fetchMessages({
    required DateTime since,
    required Set<String> allowedSenders,
  }) async {
    lastRequestedSince = since;
    lastAllowedSenders = allowedSenders;
    return messages;
  }
}

void main() {
  group('EmailHtmlCleaner', () {
    test('strips style/script/HTML tags and decodes entities cleanly', () {
      const html = '''
        <html><head><style>.a{color:red}</style></head>
        <body>
          <div>Transaksi <b>QRIS</b> sebesar Rp&nbsp;58.000</div>
          <p>di FORE COFFEE &amp; ROASTERY berhasil.</p>
          <script>alert("ignore")</script>
        </body></html>
      ''';
      final plain = EmailHtmlCleaner.htmlToPlainText(html);
      expect(plain, contains('Transaksi QRIS sebesar Rp 58.000'));
      expect(plain, contains('FORE COFFEE & ROASTERY berhasil.'));
      expect(plain, isNot(contains('color:red')));
      expect(plain, isNot(contains('alert')));
    });

    test('matches exact email and domain suffixes and infers Indonesian sources',
        () {
      const allowed = ['bca@bca.co.id', 'jago.com', 'netflix.com'];
      expect(
        EmailHtmlCleaner.matchesSenderAllowlist('Bank BCA <bca@bca.co.id>', allowed),
        isTrue,
      );
      expect(
        EmailHtmlCleaner.matchesSenderAllowlist('noreply@mail.jago.com', allowed),
        isTrue,
      );
      expect(
        EmailHtmlCleaner.matchesSenderAllowlist('promo@randomspam.id', allowed),
        isFalse,
      );
      expect(EmailHtmlCleaner.inferSourceFromSender('bca@bca.co.id'), 'BCA');
      expect(EmailHtmlCleaner.inferSourceFromSender('tanya@jago.com'), 'Bank Jago');
      expect(EmailHtmlCleaner.inferSourceFromSender('info@account.netflix.com'), 'Netflix');
    });
  });

  group('GmailRestClient & ImapMailClient pure helpers', () {
    test('parses Gmail REST format=full multipart message JSON', () {
      final htmlBytes = utf8.encode(
        '<div>Pembayaran QRIS sebesar Rp 45.000 di STARBUCKS berhasil.</div>',
      );
      final b64 = base64Url.encode(htmlBytes).replaceAll('=', '');

      final msg = GmailRestClient.parseGmailMessageJson({
        'id': '193a12bc',
        'internalDate': '1797663600000',
        'payload': {
          'headers': [
            {'name': 'From', 'value': 'Bank BCA <bca@bca.co.id>'},
            {'name': 'Subject', 'value': 'Notifikasi Transaksi myBCA'},
          ],
          'parts': [
            {
              'mimeType': 'text/html',
              'body': {'data': b64},
            },
          ],
        },
      });

      expect(msg, isNotNull);
      expect(msg!.externalRef, 'gmail:193a12bc');
      expect(msg.sender, 'Bank BCA <bca@bca.co.id>');
      expect(msg.htmlBody, contains('Rp 45.000'));
    });

    test('formats RFC 3501 IMAP SINCE date', () {
      expect(
        ImapMailClient.formatImapDate(DateTime(2026, 12, 1)),
        '01-Dec-2026',
      );
    });
  });

  group('EmailIngestor end-to-end & cross-channel deduplication', () {
    late TingDatabase db;
    late IngestionPipeline pipeline;
    late EmailCredentialsStore credStore;

    setUp(() async {
      db = TingDatabase(
        DatabaseConnection(
          NativeDatabase.memory(),
          closeStreamsSynchronously: true,
        ),
      );
      pipeline = IngestionPipeline(database: db);
      credStore = EmailCredentialsStore(_MemorySecureStore());
      await db.getAllCategories();
    });

    tearDown(() async {
      await db.close();
    });

    test(
        'first sync looks back to day 1 of current month, filters senders, and merges with Android Notif',
        () async {
      final now = DateTime(2026, 12, 19, 14, 30);
      final txTime = DateTime(2026, 12, 19, 14, 20);

      // 1. Existing transaction captured 2 minutes earlier via Android Notification
      await pipeline.ingest(
        RawInput(
          sourceApp: 'BCA',
          rawText: 'myBCA: Pembayaran QRIS sebesar Rp 38.000 di FORE COFFEE berhasil.',
          timestamp: txTime,
          captureMethod: CaptureMethod.androidNotif,
        ),
      );

      final fakeFetcher = _FakeEmailFetcher([
        // Same transaction arriving via BCA confirmation email 2 minutes later -> MUST MERGE!
        FetchedEmailMessage(
          externalRef: 'gmail:msg-bca-1',
          sender: 'Bank BCA <bca@bca.co.id>',
          subject: 'Transaksi QRIS Berhasil',
          receivedAt: txTime.add(const Duration(minutes: 2)),
          htmlBody:
              '<p>Pembayaran QRIS sebesar Rp 38.000 di FORE COFFEE SUDIRMAN berhasil.</p>',
        ),
        // Separate subscription billing email -> MUST CREATE 2nd transaction
        FetchedEmailMessage(
          externalRef: 'gmail:msg-netflix-2',
          sender: 'Netflix <info@account.netflix.com>',
          subject: 'Your Netflix receipt',
          receivedAt: DateTime(2026, 12, 18, 9, 0),
          plainBody: 'Payment of IDR 120,000.00 to NETFLIX.COM paid successfully.',
        ),
        // Non-whitelisted sender -> MUST BE DROPPED
        FetchedEmailMessage(
          externalRef: 'gmail:msg-spam-3',
          sender: 'Random Promo <promo@unknownspam.example>',
          subject: 'Bayar Rp 99.000 sekarang',
          receivedAt: DateTime(2026, 12, 19, 12, 0),
          plainBody: 'Pembayaran Rp 99.000 di RANDOM STORE berhasil.',
        ),
      ]);

      final ingestor = EmailIngestor(
        database: db,
        pipeline: pipeline,
        credentialsStore: credStore,
        clientFactory: (_) async => fakeFetcher,
      );

      final firstSync = await ingestor.syncNow(now: now);
      // Initial lookback must be day 1 of current month (Q3).
      expect(fakeFetcher.lastRequestedSince, DateTime(2026, 12, 1));
      expect(firstSync.hasError, isFalse);
      expect(firstSync.parsed, 1); // Only Netflix created
      expect(firstSync.duplicates, 1); // BCA email merged cleanly with Android Notif!

      final txs = await db.watchAllTransactions().first;
      expect(txs.length, 2);
      expect(txs.where((t) => t.amount == 38000).length, 1);
      expect(txs.any((t) => t.amount == 120000), isTrue);

      // Subsequent sync within 5 minutes is throttled cleanly.
      await credStore.saveImapCredentials(
        const ImapCredentials(
          email: 'user@gmail.com',
          password: 'app-password',
          host: 'imap.gmail.com',
          port: 993,
          isSecure: true,
        ),
      );
      final throttled = await ingestor.syncIfStale(
        now: now.add(const Duration(minutes: 2)),
      );
      expect(throttled.skippedThrottled, isTrue);

      // Re-running syncNow skips already-ingested externalRefs with 0 duplicates.
      final secondSync = await ingestor.syncNow(
        now: now.add(const Duration(minutes: 30)),
      );
      expect(secondSync.parsed, 0);
      expect(secondSync.duplicates, 2);
      expect((await db.watchAllTransactions().first).length, 2);
    });
  });
}
