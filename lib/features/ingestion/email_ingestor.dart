import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../core/database/database_provider.dart';
import '../../core/database/default_seeds.dart';
import '../../core/database/ting_database.dart';
import '../../core/models/domain_enums.dart';
import '../../core/models/raw_input.dart';
import '../../core/parser/email_html_cleaner.dart';
import '../../core/services/background_worker.dart';
import '../../core/services/ingestion_pipeline.dart';
import '../../core/services/reminder_service.dart';
import '../../core/services/transaction_alert_service.dart';
import 'email_clients.dart';
import 'email_credentials_store.dart';
import 'email_models.dart';

typedef EmailClientFactory = Future<EmailFetcherClient?> Function(
  EmailCredentialsStore store,
);

/// Cross-platform Option A Email Auto-Sync ingestor (PRD Section 4.2).
/// Supports Gmail REST API (`gmail.readonly` OAuth2 PKCE) and IMAP (`enough_mail`),
/// current-month initial lookback, incremental sync cursor, strict sender allowlist,
/// and 30-minute background periodic sync.
class EmailIngestor {
  EmailIngestor({
    required TingDatabase database,
    required this.pipeline,
    required this.credentialsStore,
    this.alertService,
    EmailClientFactory? clientFactory,
  })  : _db = database,
        _clientFactory = clientFactory ?? _defaultClientFactory;

  final TingDatabase _db;
  final IngestionPipeline pipeline;
  final EmailCredentialsStore credentialsStore;
  final TransactionAlertService? alertService;
  final EmailClientFactory _clientFactory;

  static const Duration foregroundThrottle = Duration(minutes: 5);
  static const int defaultSyncIntervalMinutes = 30;
  static const List<int> supportedSyncIntervalsMinutes = [15, 30, 60, 180, 0];
  bool _isSyncing = false;

  static int parseSyncIntervalMinutes(String? raw) {
    final parsed = int.tryParse((raw ?? '').trim());
    if (parsed == null) return defaultSyncIntervalMinutes;
    if (supportedSyncIntervalsMinutes.contains(parsed)) return parsed;
    return defaultSyncIntervalMinutes;
  }

  static String formatSyncIntervalLabel(int minutes) {
    if (minutes <= 0) return 'Manual only';
    if (minutes == 60) return 'Every 1 hour';
    if (minutes > 60 && minutes % 60 == 0) {
      return 'Every ${minutes ~/ 60} hours';
    }
    return 'Every $minutes min';
  }

  Future<int> readSyncIntervalMinutes() async {
    final raw = await _db.getConfig(AppConfigKeys.emailSyncIntervalMinutes);
    return parseSyncIntervalMinutes(raw);
  }

  Future<void> setSyncIntervalMinutes(int minutes) async {
    final normalized = supportedSyncIntervalsMinutes.contains(minutes)
        ? minutes
        : defaultSyncIntervalMinutes;
    await _db.setConfig(
      AppConfigKeys.emailSyncIntervalMinutes,
      '$normalized',
    );
    final provider = await credentialsStore.readProvider();
    await BackgroundWorker.scheduleEmailSync(
      enabled: provider != EmailProviderType.none && normalized > 0,
      intervalMinutes: normalized,
    );
  }

  static Future<EmailFetcherClient?> _defaultClientFactory(
    EmailCredentialsStore store,
  ) async {
    final provider = await store.readProvider();
    switch (provider) {
      case EmailProviderType.gmailOAuth:
        return GmailRestClient(credentialsStore: store);
      case EmailProviderType.imap:
        final creds = await store.readImapCredentials();
        if (creds == null) return null;
        return ImapMailClient(credentials: creds);
      case EmailProviderType.none:
        return null;
    }
  }

  /// Calculates the incremental sync start date:
  /// - First-time sync (no cursor): 1st day of the current month (`00:00` local).
  /// - Subsequent syncs: last synced timestamp minus a 10-minute safety overlap
  ///   (safe because Tier-1 `external_ref` + `raw_hash` dedup is idempotent).
  static DateTime resolveSyncSince({
    required int? lastSyncAtMs,
    DateTime? now,
  }) {
    final current = now ?? DateTime.now();
    if (lastSyncAtMs == null || lastSyncAtMs <= 0) {
      return DateTime(current.year, current.month, 1);
    }
    final last = DateTime.fromMillisecondsSinceEpoch(
      lastSyncAtMs,
      isUtc: true,
    ).toLocal();
    return last.subtract(const Duration(minutes: 10));
  }

  Future<EmailAccountState> readAccountState() async {
    final provider = await credentialsStore.readProvider();
    final email = await credentialsStore.readEmailAddress();
    final imap = provider == EmailProviderType.imap
        ? await credentialsStore.readImapCredentials()
        : null;
    final lastSyncRaw = await _db.getConfig(AppConfigKeys.emailLastSyncAt);
    final lastError = await _db.getConfig(AppConfigKeys.emailLastSyncError);
    return EmailAccountState(
      provider: provider,
      emailAddress: email,
      imapHost: imap?.host ?? '',
      lastSyncAtMs: int.tryParse(lastSyncRaw ?? ''),
      lastSyncError: (lastError ?? '').trim().isEmpty ? null : lastError,
    );
  }

  Future<List<EmailSenderGroup>> loadSenderGroups() async {
    final raw = await _db.getConfig(AppConfigKeys.emailSenderWhitelist);
    final result = EmailSenderCatalog.decodeWithMigration(raw);
    if (result.migrated) {
      await saveSenderGroups(result.groups);
    }
    return result.groups;
  }

  Future<void> saveSenderGroups(List<EmailSenderGroup> groups) async {
    await _db.setConfig(
      AppConfigKeys.emailSenderWhitelist,
      EmailSenderCatalog.encode(groups),
    );
  }

  Future<void> toggleSenderGroup(String id, {required bool enabled}) async {
    final current = await loadSenderGroups();
    final updated = current
        .map((g) => g.id == id ? g.copyWith(enabled: enabled) : g)
        .toList();
    await saveSenderGroups(updated);
  }

  Future<void> updateSenderGroup({
    required String id,
    required String title,
    required List<String> patterns,
  }) async {
    final normalized = EmailSenderCatalog.normalizePatterns(patterns);
    if (normalized.isEmpty) return;

    final current = await loadSenderGroups();
    final updated = current.map((g) {
      if (g.id != id) return g;
      final cleanTitle = title.trim().isEmpty ? g.title : title.trim();
      return g.copyWith(
        title: cleanTitle,
        subtitle: normalized.join(', '),
        patterns: normalized,
        isUserEdited: !g.isCustom ? true : g.isUserEdited,
      );
    }).toList();
    await saveSenderGroups(updated);
  }

  Future<void> resetSenderGroupsToDefaults() async {
    await saveSenderGroups(EmailSenderCatalog.defaults);
  }

  Future<void> addCustomSender({
    required String title,
    required String pattern,
  }) async {
    final normalized = EmailSenderCatalog.normalizePatterns([pattern]);
    if (normalized.isEmpty) return;
    final cleanTitle =
        title.trim().isEmpty ? normalized.first : title.trim();

    final current = await loadSenderGroups();
    final updated = [
      ...current,
      EmailSenderGroup(
        id: 'custom_${const Uuid().v4().substring(0, 8)}',
        title: cleanTitle,
        subtitle: normalized.join(', '),
        patterns: normalized,
        enabled: true,
        isCustom: true,
      ),
    ];
    await saveSenderGroups(updated);
  }

  Future<void> removeCustomSender(String id) async {
    final current = await loadSenderGroups();
    final updated = current.where((g) => !(g.isCustom && g.id == id)).toList();
    await saveSenderGroups(updated);
  }

  /// Connects Gmail via OAuth2 PKCE (`gmail.readonly`), schedules periodic
  /// background sync, and executes the initial current-month sync.
  Future<EmailSyncSummary> connectGmail({
    required String clientId,
    String clientSecret = '',
  }) async {
    final client = GmailRestClient(credentialsStore: credentialsStore);
    await client.signInWithPkce(
      clientId: clientId,
      clientSecret: clientSecret,
    );
    await _db.setConfig(AppConfigKeys.emailLastSyncAt, '');
    await _db.setConfig(AppConfigKeys.emailLastSyncError, '');
    final interval = await readSyncIntervalMinutes();
    await BackgroundWorker.scheduleEmailSync(
      enabled: interval > 0,
      intervalMinutes: interval,
    );
    return syncNow();
  }

  /// Tests and saves IMAP credentials in `flutter_secure_storage`, schedules
  /// periodic background sync, and executes the initial current-month sync.
  Future<EmailSyncSummary> connectImap(ImapCredentials credentials) async {
    final client = ImapMailClient(credentials: credentials);
    await client.testConnection();
    await credentialsStore.saveImapCredentials(credentials);
    await _db.setConfig(AppConfigKeys.emailLastSyncAt, '');
    await _db.setConfig(AppConfigKeys.emailLastSyncError, '');
    final interval = await readSyncIntervalMinutes();
    await BackgroundWorker.scheduleEmailSync(
      enabled: interval > 0,
      intervalMinutes: interval,
    );
    return syncNow();
  }

  Future<void> disconnect() async {
    await credentialsStore.clearAll();
    await _db.setConfig(AppConfigKeys.emailLastSyncAt, '');
    await _db.setConfig(AppConfigKeys.emailLastSyncError, '');
    await BackgroundWorker.scheduleEmailSync(enabled: false);
  }

  /// Foreground sync throttled to once per [foregroundThrottle] window.
  Future<EmailSyncSummary> syncIfStale({DateTime? now}) async {
    final state = await readAccountState();
    if (!state.isConnected) return const EmailSyncSummary(skippedThrottled: true);
    final current = now ?? DateTime.now();
    if (state.lastSyncAtMs != null && state.lastSyncAtMs! > 0) {
      final elapsed = current.toUtc().millisecondsSinceEpoch - state.lastSyncAtMs!;
      if (elapsed < foregroundThrottle.inMilliseconds) {
        return const EmailSyncSummary(skippedThrottled: true);
      }
    }
    return syncNow(now: current);
  }

  /// Executes an incremental sync from the connected email provider and feeds
  /// all allowed messages as `RawInput(captureMethod: CaptureMethod.email)` into
  /// `IngestionPipeline`.
  Future<EmailSyncSummary> syncNow({DateTime? now}) async {
    if (_isSyncing) {
      return const EmailSyncSummary(skippedThrottled: true);
    }
    _isSyncing = true;

    try {
      final client = await _clientFactory(credentialsStore);
      if (client == null) {
        return const EmailSyncSummary();
      }

      final groups = await loadSenderGroups();
      final allowedPatterns = EmailSenderCatalog.activePatterns(groups);
      if (allowedPatterns.isEmpty) {
        return const EmailSyncSummary();
      }

      final current = now ?? DateTime.now();
      final lastSyncRaw = await _db.getConfig(AppConfigKeys.emailLastSyncAt);
      final since = resolveSyncSince(
        lastSyncAtMs: int.tryParse(lastSyncRaw ?? ''),
        now: current,
      );

      final fetched = await client.fetchMessages(
        since: since,
        allowedSenders: allowedPatterns,
      );

      var parsed = 0;
      var duplicates = 0;
      var ignored = 0;
      var failed = 0;
      final newlyCaptured = <CapturedTransactionAlert>[];

      // Ingest oldest -> newest for deterministic Tier-2 enrichment order.
      final ordered = List<FetchedEmailMessage>.from(fetched)
        ..sort((a, b) => a.receivedAt.compareTo(b.receivedAt));

      for (final msg in ordered) {
        if (!EmailHtmlCleaner.matchesSenderAllowlist(
          msg.sender,
          allowedPatterns,
        )) {
          continue;
        }
        final rawText = EmailHtmlCleaner.buildRawText(
          subject: msg.subject,
          plainBody: msg.plainBody,
          htmlBody: msg.htmlBody,
        );
        if (rawText.trim().isEmpty) continue;

        final input = RawInput(
          sourceApp: EmailHtmlCleaner.inferSourceFromSender(msg.sender),
          rawText: rawText,
          timestamp: msg.receivedAt,
          captureMethod: CaptureMethod.email,
          externalRef: msg.externalRef,
        );

        final res = await pipeline.ingest(input);
        switch (res.status) {
          case RawLogStatus.parsed:
            parsed++;
            final tx = res.transaction;
            if (tx != null && res.transactionId != null) {
              newlyCaptured.add(
                CapturedTransactionAlert(
                  transactionId: res.transactionId!,
                  amount: tx.amount,
                  currency: tx.currency,
                  type: tx.type,
                  merchant: tx.merchant,
                  sourceApp: tx.sourceApp,
                  captureMethod: CaptureMethod.email,
                ),
              );
            }
          case RawLogStatus.duplicate:
            duplicates++;
          case RawLogStatus.ignored:
            ignored++;
          case RawLogStatus.failed:
          case RawLogStatus.pending:
            failed++;
        }
      }

      if (newlyCaptured.isNotEmpty) {
        await alertService?.notifyCaptured(newlyCaptured);
      }

      await _db.setConfig(
        AppConfigKeys.emailLastSyncAt,
        '${current.toUtc().millisecondsSinceEpoch}',
      );
      await _db.setConfig(AppConfigKeys.emailLastSyncError, '');

      return EmailSyncSummary(
        fetched: ordered.length,
        parsed: parsed,
        duplicates: duplicates,
        ignored: ignored,
        failed: failed,
      );
    } catch (err) {
      final cleanError = _sanitizeError(err);
      await _db.setConfig(AppConfigKeys.emailLastSyncError, cleanError);
      return EmailSyncSummary(errorMessage: cleanError);
    } finally {
      _isSyncing = false;
    }
  }

  /// Isolate-safe entrypoint invoked directly by `tingWorkmanagerDispatcher`.
  static Future<void> runBackgroundSync() async {
    final db = TingDatabase();
    try {
      final alertService = TransactionAlertService(
        database: db,
        dispatcher: FlutterLocalReminderDispatcher(),
      );
      final ingestor = EmailIngestor(
        database: db,
        pipeline: IngestionPipeline(database: db),
        credentialsStore: EmailCredentialsStore(),
        alertService: alertService,
      );
      await ingestor.syncNow();
    } finally {
      await db.close();
    }
  }

  static String _sanitizeError(Object err) {
    final raw = err.toString().replaceFirst('Bad state: ', '').trim();
    if (raw.length > 140) return '${raw.substring(0, 140)}...';
    return raw.isEmpty ? 'Unable to sync email right now' : raw;
  }
}

final emailCredentialsStoreProvider = Provider<EmailCredentialsStore>((ref) {
  return EmailCredentialsStore();
});

final emailIngestorProvider = Provider<EmailIngestor>((ref) {
  return EmailIngestor(
    database: ref.watch(databaseProvider),
    pipeline: ref.watch(ingestionPipelineProvider),
    credentialsStore: ref.watch(emailCredentialsStoreProvider),
    alertService: ref.watch(transactionAlertServiceProvider),
  );
});

final emailSenderGroupsStreamProvider =
    StreamProvider<List<EmailSenderGroup>>((ref) {
  return ref
      .watch(databaseProvider)
      .watchConfig(AppConfigKeys.emailSenderWhitelist)
      .map(EmailSenderCatalog.decode);
});

final emailAccountStateProvider = FutureProvider<EmailAccountState>((ref) {
  // Re-evaluate automatically whenever last sync cursor updates.
  ref.watch(
    databaseProvider.select(
      (db) => db,
    ),
  );
  ref.watch(emailLastSyncConfigStreamProvider);
  return ref.watch(emailIngestorProvider).readAccountState();
});

final emailLastSyncConfigStreamProvider = StreamProvider<String?>((ref) {
  return ref
      .watch(databaseProvider)
      .watchConfig(AppConfigKeys.emailLastSyncAt);
});

final emailSyncIntervalStreamProvider = StreamProvider<int>((ref) {
  return ref
      .watch(databaseProvider)
      .watchConfig(AppConfigKeys.emailSyncIntervalMinutes)
      .map(EmailIngestor.parseSyncIntervalMinutes);
});
