import 'dart:convert';

import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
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
  TestWidgetsFlutterBinding.ensureInitialized();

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
      expect(
        EmailHtmlCleaner.inferSourceFromSender('googleplay-noreply@google.com'),
        'Google Play',
      );
    });

    test('default EmailSenderCatalog blocks Google Alerts, YouTube digests, and marketing domains',
        () {
      final active = EmailSenderCatalog.activePatterns(
        EmailSenderCatalog.defaults,
      );

      // Must reject noisy non-billing senders from root domains
      for (final noisy in const [
        'Google Alerts <googlealerts-noreply@google.com>',
        'Google Security <no-reply@accounts.google.com>',
        'YouTube <noreply@youtube.com>',
        'Apple News <news@insideapple.apple.com>',
        'BCA Promo <promo@marketing.bca.co.id>',
        'Bank Jago Newsletter <newsletter@jago.com>',
        'Shopee Promo <promo@mail.shopee.co.id>',
      ]) {
        expect(
          EmailHtmlCleaner.matchesSenderAllowlist(noisy, active),
          isFalse,
          reason: 'Noisy sender must NOT match default allowlist: $noisy',
        );
      }

      // Must accept genuine billing & transaction senders
      for (final genuine in const [
        'Bank BCA <bca@bca.co.id>',
        'Bank Jago <tanya@jago.com>',
        'Google Play <googleplay-noreply@google.com>',
        'Google Payments <payments-noreply@google.com>',
        'Apple <no_reply@email.apple.com>',
        'Netflix <info@account.netflix.com>',
        'Gojek <no-reply@gojek.com>',
      ]) {
        expect(
          EmailHtmlCleaner.matchesSenderAllowlist(genuine, active),
          isTrue,
          reason: 'Genuine billing sender MUST match default allowlist: $genuine',
        );
      }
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

    test('validates Google Client ID and derives reversed iOS URL scheme', () {
      expect(
        GmailRestClient.reversedClientIdScheme(
          ' 1234567890-abcDEF.apps.googleusercontent.com ',
        ),
        'com.googleusercontent.apps.1234567890-abcDEF',
      );
      expect(GmailRestClient.reversedClientIdScheme(''), isNull);
      expect(
        GmailRestClient.reversedClientIdScheme('.apps.googleusercontent.com'),
        isNull,
      );
      expect(
        GmailRestClient.reversedClientIdScheme('not-a-google-client-id'),
        isNull,
      );
      expect(
        GmailRestClient.reversedClientIdScheme(
          'com.googleusercontent.apps.123456-abc',
        ),
        isNull,
      );
      expect(
        GmailRestClient.reversedClientIdScheme(
          'bad id.apps.googleusercontent.com',
        ),
        isNull,
      );
    });

    test('persists optional Gmail clientSecret and wipes it on clearAll',
        () async {
      final credStore = EmailCredentialsStore(_MemorySecureStore());
      await credStore.saveGmailCredentials(
        GmailOAuthCredentials(
          email: 'user@gmail.com',
          clientId: '12345-desktop.apps.googleusercontent.com',
          clientSecret: 'GOCSPX-test-secret',
          accessToken: 'access-1',
          refreshToken: 'refresh-1',
          expiresAtMs: DateTime.now().millisecondsSinceEpoch + 3600000,
        ),
      );

      final loaded = await credStore.readGmailCredentials();
      expect(loaded, isNotNull);
      expect(loaded!.clientSecret, 'GOCSPX-test-secret');

      await credStore.clearAll();
      expect(await credStore.readSavedGmailClientSecret(), isEmpty);
      expect(await credStore.readGmailCredentials(), isNull);
    });

    test('iOS OAuth invokes ASWebAuthenticationSession with reversed scheme',
        () async {
      const channel = MethodChannel('com.ting.app/platform_test_ios');
      String? capturedMethod;
      Map<Object?, Object?>? capturedArgs;

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        capturedMethod = call.method;
        capturedArgs = call.arguments as Map<Object?, Object?>?;
        throw PlatformException(
          code: 'CANCELLED',
          message: 'Google sign-in cancelled',
        );
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      final client = GmailRestClient(
        credentialsStore: EmailCredentialsStore(_MemorySecureStore()),
        platformChannel: channel,
        useWebAuthSession: true,
      );

      await expectLater(
        () => client.signInWithPkce(
          clientId: '987654-iosclient.apps.googleusercontent.com',
        ),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            'Google sign-in cancelled',
          ),
        ),
      );

      expect(capturedMethod, 'startWebAuthSession');
      expect(
        capturedArgs?['callbackScheme'],
        'com.googleusercontent.apps.987654-iosclient',
      );
      final authUri = Uri.parse(capturedArgs?['url'] as String);
      expect(
        authUri.queryParameters['redirect_uri'],
        'com.googleusercontent.apps.987654-iosclient:/oauth2redirect',
      );
      expect(authUri.queryParameters['code_challenge_method'], 'S256');
      expect(
        authUri.queryParameters['scope'],
        contains('gmail.readonly'),
      );
    });

    test('iOS OAuth rejects mismatched state or denied callback cleanly',
        () async {
      const channel = MethodChannel('com.ting.app/platform_test_ios_state');
      String callbackToReturn =
          'com.googleusercontent.apps.123-abc:/oauth2redirect?code=abc&state=wrong';

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (_) async => callbackToReturn);
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      final client = GmailRestClient(
        credentialsStore: EmailCredentialsStore(_MemorySecureStore()),
        platformChannel: channel,
        useWebAuthSession: true,
      );

      await expectLater(
        () => client.signInWithPkce(
          clientId: '123-abc.apps.googleusercontent.com',
        ),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            'Invalid OAuth callback response',
          ),
        ),
      );

      callbackToReturn =
          'com.googleusercontent.apps.123-abc:/oauth2redirect?error=access_denied';
      await expectLater(
        () => client.signInWithPkce(
          clientId: '123-abc.apps.googleusercontent.com',
        ),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            'Google sign-in denied (access_denied)',
          ),
        ),
      );
    });

    test('loopback OAuth fails immediately when openExternalUrl returns false',
        () async {
      const channel = MethodChannel('com.ting.app/platform_test_android');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'openExternalUrl');
        return false;
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      final client = GmailRestClient(
        credentialsStore: EmailCredentialsStore(_MemorySecureStore()),
        platformChannel: channel,
        useWebAuthSession: false,
      );

      await expectLater(
        () => client.signInWithPkce(
          clientId: '123-desktop.apps.googleusercontent.com',
          timeout: const Duration(seconds: 10),
        ),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            'Unable to open browser for Google sign-in',
          ),
        ),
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

    test(
        'auto-upgrades legacy persisted sender allowlist while preserving ON/OFF toggles, user edits, and custom senders',
        () async {
      // Simulate legacy v1 persisted allowlist containing broad `google.com`,
      // `youtube.com`, `jago.com`, a disabled group (`bca`), and a custom group.
      final legacyJson = jsonEncode([
        {
          'id': 'bca',
          'title': 'BCA',
          'subtitle': 'bca@bca.co.id',
          'patterns': ['bca@bca.co.id', 'bca.co.id', 'klikbca.com'],
          'enabled': false,
          'isCustom': false,
        },
        {
          'id': 'subscriptions',
          'title': 'Subscriptions',
          'subtitle': 'apple.com, netflix.com, spotify.com',
          'patterns': ['apple.com', 'google.com', 'youtube.com', 'netflix.com'],
          'enabled': true,
          'isCustom': false,
        },
        {
          'id': 'custom_ocbc',
          'title': 'OCBC',
          'subtitle': 'noreply@ocbc.id',
          'patterns': ['noreply@ocbc.id'],
          'enabled': true,
          'isCustom': true,
        },
      ]);

      await db.setConfig('email_sender_whitelist', legacyJson);

      final ingestor = EmailIngestor(
        database: db,
        pipeline: pipeline,
        credentialsStore: credStore,
      );

      final upgraded = await ingestor.loadSenderGroups();
      final bca = upgraded.firstWhere((g) => g.id == 'bca');
      final subs = upgraded.firstWhere((g) => g.id == 'subscriptions');
      final custom = upgraded.firstWhere((g) => g.id == 'custom_ocbc');

      // Preserves user toggle state and custom senders
      expect(bca.enabled, isFalse);
      expect(bca.patterns, isNot(contains('bca.co.id')));
      expect(subs.enabled, isTrue);
      expect(subs.patterns, isNot(contains('google.com')));
      expect(subs.patterns, isNot(contains('youtube.com')));
      expect(subs.patterns, contains('googleplay-noreply@google.com'));
      expect(subs.patterns, contains('no_reply@email.apple.com'));
      expect(custom.patterns, ['noreply@ocbc.id']);

      // User manual edit on a built-in group must be preserved across reloads
      await ingestor.updateSenderGroup(
        id: 'jago',
        title: 'Bank Jago',
        patterns: ['tanya@jago.com', 'custom-jago@jago.com'],
      );
      final afterEdit = await ingestor.loadSenderGroups();
      final jago = afterEdit.firstWhere((g) => g.id == 'jago');
      expect(jago.isUserEdited, isTrue);
      expect(jago.patterns, ['tanya@jago.com', 'custom-jago@jago.com']);

      // Reset restores built-in defaults cleanly
      await ingestor.resetSenderGroupsToDefaults();
      final afterReset = await ingestor.loadSenderGroups();
      expect(afterReset.any((g) => g.id == 'custom_ocbc'), isFalse);
      expect(
        afterReset.firstWhere((g) => g.id == 'bca').enabled,
        isTrue,
      );
    });
  });
}
