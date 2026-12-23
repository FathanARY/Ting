import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/database_provider.dart';
import '../../core/database/default_seeds.dart';
import '../../core/database/ting_database.dart';
import '../../core/models/domain_enums.dart';
import '../../core/models/raw_input.dart';
import '../../core/services/ingestion_pipeline.dart';
import '../../core/services/transaction_alert_service.dart';
import 'android_notif_catalog.dart';

/// Raw pending notification row drained from Android's `ting_native_queue.db`.
class NativeQueuedNotification {
  const NativeQueuedNotification({
    required this.id,
    required this.packageName,
    required this.title,
    required this.body,
    required this.postedAtMs,
    required this.notifKey,
  });

  final int id;
  final String packageName;
  final String title;
  final String body;
  final int postedAtMs;
  final String notifKey;

  factory NativeQueuedNotification.fromMap(Map<Object?, Object?> raw) {
    return NativeQueuedNotification(
      id: (raw['id'] as num?)?.toInt() ?? 0,
      packageName: (raw['packageName'] as String? ?? '').trim(),
      title: (raw['title'] as String? ?? '').trim(),
      body: (raw['body'] as String? ?? '').trim(),
      postedAtMs: (raw['postedAt'] as num?)?.toInt() ??
          DateTime.now().toUtc().millisecondsSinceEpoch,
      notifKey: (raw['notifKey'] as String? ?? '').trim(),
    );
  }
}

/// Summary returned after draining `ting_native_queue.db` through [IngestionPipeline].
class NotifDrainSummary {
  const NotifDrainSummary({
    this.processed = 0,
    this.parsed = 0,
    this.duplicates = 0,
    this.ignored = 0,
    this.failed = 0,
  });

  final int processed;
  final int parsed;
  final int duplicates;
  final int ignored;
  final int failed;
}

/// Result of posting a real Android test notification from Notification Capture settings.
enum TestNotificationStatus {
  sent,
  listenerDisabled,
  postPermissionDenied,
  unsupported,
}

/// Thin platform channel interface so [AndroidNotifBridge] stays 100% unit-testable.
abstract class AndroidNotifChannel {
  bool get isSupported;
  void setOnNotificationQueued(VoidCallback? callback);
  Future<bool> isNotificationAccessEnabled();
  Future<void> openNotificationAccessSettings();
  Future<void> syncAllowedPackages(List<String> packages);
  Future<List<NativeQueuedNotification>> drainPendingNotifications();
  Future<int> acknowledgeNotifications(List<int> ids);
  Future<List<CustomNotifApp>> getInstalledApps();
  Future<TestNotificationStatus> postTestNotification({
    required String title,
    required String body,
  });
}

class MethodChannelAndroidNotif implements AndroidNotifChannel {
  MethodChannelAndroidNotif([MethodChannel? channel])
      : _channel = channel ?? const MethodChannel('com.ting.app/notifications');

  final MethodChannel _channel;
  VoidCallback? _onQueued;

  @override
  bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @override
  void setOnNotificationQueued(VoidCallback? callback) {
    _onQueued = callback;
    if (!isSupported) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onNotificationQueued') {
        _onQueued?.call();
      }
      return null;
    });
  }

  @override
  Future<bool> isNotificationAccessEnabled() async {
    if (!isSupported) return false;
    try {
      return await _channel.invokeMethod<bool>('isNotificationAccessEnabled') ??
          false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<void> openNotificationAccessSettings() async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod<bool>('openNotificationAccessSettings');
    } on MissingPluginException {
      // No-op outside Android runtime.
    }
  }

  @override
  Future<void> syncAllowedPackages(List<String> packages) async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod<bool>('syncAllowedPackages', {
        'packages': packages,
      });
    } on MissingPluginException {
      // No-op outside Android runtime.
    }
  }

  @override
  Future<List<NativeQueuedNotification>> drainPendingNotifications() async {
    if (!isSupported) return const [];
    try {
      final rawList = await _channel
          .invokeMethod<List<Object?>>('drainPendingNotifications');
      if (rawList == null || rawList.isEmpty) return const [];
      return rawList
          .whereType<Map<Object?, Object?>>()
          .map(NativeQueuedNotification.fromMap)
          .toList();
    } on MissingPluginException {
      return const [];
    }
  }

  @override
  Future<int> acknowledgeNotifications(List<int> ids) async {
    if (!isSupported || ids.isEmpty) return 0;
    try {
      return await _channel.invokeMethod<int>('acknowledgeNotifications', {
            'ids': ids,
          }) ??
          0;
    } on MissingPluginException {
      return 0;
    }
  }

  @override
  Future<List<CustomNotifApp>> getInstalledApps() async {
    if (!isSupported) return const [];
    try {
      final rawList =
          await _channel.invokeMethod<List<Object?>>('getInstalledApps');
      if (rawList == null || rawList.isEmpty) return const [];
      return rawList
          .whereType<Map<Object?, Object?>>()
          .map(
            (m) => CustomNotifApp(
              packageName: (m['packageName'] as String? ?? '').trim(),
              appName: (m['appName'] as String? ?? '').trim(),
            ),
          )
          .where((a) => a.packageName.isNotEmpty && a.appName.isNotEmpty)
          .toList();
    } on MissingPluginException {
      return const [];
    }
  }

  @override
  Future<TestNotificationStatus> postTestNotification({
    required String title,
    required String body,
  }) async {
    if (!isSupported) return TestNotificationStatus.unsupported;
    try {
      final status = await _channel.invokeMethod<String>(
        'postTestNotification',
        {'title': title, 'body': body},
      );
      return switch (status) {
        'sent' => TestNotificationStatus.sent,
        'listener_disabled' => TestNotificationStatus.listenerDisabled,
        'post_permission_denied' => TestNotificationStatus.postPermissionDenied,
        _ => TestNotificationStatus.unsupported,
      };
    } on MissingPluginException {
      return TestNotificationStatus.unsupported;
    }
  }
}

/// Shared Flutter bridge for Android native notification capture (PRD Section 4.1).
/// Strictly follows "One Brain, Multiple Ingestion Channels":
/// drains raw notifications from Kotlin `ting_native_queue.db`, builds `RawInput`,
/// hands off to `IngestionPipeline`, and acknowledges native rows ONLY after commit.
class AndroidNotifBridge {
  AndroidNotifBridge({
    required TingDatabase database,
    required this.pipeline,
    required this.channel,
    this.alertService,
  }) : _db = database;

  final TingDatabase _db;
  final IngestionPipeline pipeline;
  final AndroidNotifChannel channel;
  final TransactionAlertService? alertService;

  bool _initialized = false;
  bool _isDraining = false;
  bool _drainRequestedAgain = false;

  bool get isSupported => channel.isSupported;

  /// Registers live ping listener, syncs whitelist to Kotlin, and drains backlog.
  Future<NotifDrainSummary> initialize() async {
    if (!_initialized) {
      _initialized = true;
      channel.setOnNotificationQueued(() {
        drainPendingQueue();
      });
    }
    if (!isSupported) return const NotifDrainSummary();

    final allowed = await loadAllowedPackages();
    await channel.syncAllowedPackages(allowed.toList()..sort());
    return drainPendingQueue();
  }

  void dispose() {
    channel.setOnNotificationQueued(null);
  }

  Future<bool> isAccessEnabled() => channel.isNotificationAccessEnabled();

  Future<void> openAccessSettings() =>
      channel.openNotificationAccessSettings();

  /// Drains pending rows FIFO from `ting_native_queue.db`, ingests through
  /// `IngestionPipeline`, and deletes ONLY committed IDs from the native queue.
  Future<NotifDrainSummary> drainPendingQueue() async {
    if (!isSupported) return const NotifDrainSummary();
    if (_isDraining) {
      _drainRequestedAgain = true;
      return const NotifDrainSummary();
    }

    _isDraining = true;
    var processed = 0;
    var parsed = 0;
    var duplicates = 0;
    var ignored = 0;
    var failed = 0;
    final newlyCaptured = <CapturedTransactionAlert>[];

    try {
      final customApps = await loadCustomApps();
      do {
        _drainRequestedAgain = false;
        final batch = await channel.drainPendingNotifications();
        if (batch.isEmpty) break;

        final committedIds = <int>[];
        for (final row in batch) {
          final rawText = combineTitleAndBody(row.title, row.body);
          if (rawText.isEmpty) {
            committedIds.add(row.id);
            continue;
          }

          final sourceApp = AndroidNotifCatalog.resolveSourceApp(
            row.packageName,
            customApps: customApps,
          );
          final input = RawInput(
            sourceApp: sourceApp,
            rawText: rawText,
            timestamp: DateTime.fromMillisecondsSinceEpoch(
              row.postedAtMs,
              isUtc: true,
            ).toLocal(),
            captureMethod: CaptureMethod.androidNotif,
            externalRef: row.notifKey.isEmpty ? null : row.notifKey,
          );

          final result = await pipeline.ingest(input);
          committedIds.add(row.id);
          processed++;
          switch (result.status) {
            case RawLogStatus.parsed:
              parsed++;
              final tx = result.transaction;
              if (tx != null && result.transactionId != null) {
                newlyCaptured.add(
                  CapturedTransactionAlert(
                    transactionId: result.transactionId!,
                    amount: tx.amount,
                    currency: tx.currency,
                    type: tx.type,
                    merchant: tx.merchant,
                    sourceApp: tx.sourceApp,
                    captureMethod: CaptureMethod.androidNotif,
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

        if (committedIds.isNotEmpty) {
          await channel.acknowledgeNotifications(committedIds);
        }
      } while (_drainRequestedAgain);

      if (newlyCaptured.isNotEmpty) {
        await alertService?.notifyCaptured(newlyCaptured);
      }
    } finally {
      _isDraining = false;
    }

    return NotifDrainSummary(
      processed: processed,
      parsed: parsed,
      duplicates: duplicates,
      ignored: ignored,
      failed: failed,
    );
  }

  /// Combines notification title and body cleanly without duplicating a prefix.
  static String combineTitleAndBody(String title, String body) {
    final t = title.trim();
    final b = body.trim();
    if (t.isEmpty) return b;
    if (b.isEmpty) return t;
    if (b.toLowerCase().startsWith(t.toLowerCase())) {
      return b;
    }
    return '$t: $b';
  }

  Future<Set<String>> loadAllowedPackages() async {
    final raw = await _db.getConfig(AppConfigKeys.androidPkgWhitelist);
    return decodeAllowedPackages(raw);
  }

  static Set<String> decodeAllowedPackages(String? rawJson) {
    if (rawJson == null || rawJson.trim().isEmpty) {
      return AndroidNotifCatalog.defaultAllowedPackages;
    }
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is List) {
        return decoded
            .whereType<String>()
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toSet();
      }
    } catch (_) {
      // Fall back to curated defaults if config is corrupted.
    }
    return AndroidNotifCatalog.defaultAllowedPackages;
  }

  Future<void> saveAllowedPackages(Set<String> packages) async {
    final sorted = packages.map((p) => p.trim()).where((p) => p.isNotEmpty).toList()
      ..sort();
    await _db.setConfig(AppConfigKeys.androidPkgWhitelist, jsonEncode(sorted));
    await channel.syncAllowedPackages(sorted);
  }

  Future<void> setCuratedAppEnabled(
    CuratedNotifApp app, {
    required bool enabled,
  }) async {
    final current = await loadAllowedPackages();
    if (enabled) {
      current.addAll(app.packageIds);
    } else {
      current.removeAll(app.packageIds);
    }
    await saveAllowedPackages(current);
  }

  Future<List<CustomNotifApp>> loadCustomApps() async {
    final raw = await _db.getConfig(AppConfigKeys.androidCustomApps);
    return decodeCustomApps(raw);
  }

  static List<CustomNotifApp> decodeCustomApps(String? rawJson) {
    if (rawJson == null || rawJson.trim().isEmpty) return const [];
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is List) {
        return decoded
            .whereType<Map<String, dynamic>>()
            .map(CustomNotifApp.fromJson)
            .where((a) => a.packageName.isNotEmpty && a.appName.isNotEmpty)
            .toList();
      }
    } catch (_) {
      return const [];
    }
    return const [];
  }

  Future<void> addCustomApp(CustomNotifApp app) async {
    final existing = await loadCustomApps();
    final updated = [
      ...existing.where((e) => e.packageName != app.packageName),
      app,
    ]..sort((a, b) => a.appName.toLowerCase().compareTo(b.appName.toLowerCase()));
    await _db.setConfig(
      AppConfigKeys.androidCustomApps,
      jsonEncode(updated.map((e) => e.toJson()).toList()),
    );

    final allowed = await loadAllowedPackages();
    allowed.add(app.packageName);
    await saveAllowedPackages(allowed);
  }

  Future<void> setCustomAppEnabled(
    CustomNotifApp app, {
    required bool enabled,
  }) async {
    final allowed = await loadAllowedPackages();
    if (enabled) {
      allowed.add(app.packageName);
    } else {
      allowed.remove(app.packageName);
    }
    await saveAllowedPackages(allowed);
  }

  Future<void> removeCustomApp(String packageName) async {
    final existing = await loadCustomApps();
    final updated =
        existing.where((e) => e.packageName != packageName).toList();
    await _db.setConfig(
      AppConfigKeys.androidCustomApps,
      jsonEncode(updated.map((e) => e.toJson()).toList()),
    );

    final allowed = await loadAllowedPackages();
    allowed.remove(packageName);
    await saveAllowedPackages(allowed);
  }

  Future<List<CustomNotifApp>> getInstalledApps() => channel.getInstalledApps();

  Future<TestNotificationStatus> sendTestNotification() {
    return channel.postTestNotification(
      title: 'myBCA',
      body: 'Pembayaran QRIS sebesar Rp 35.000 di FORE COFFEE berhasil.',
    );
  }
}

final androidNotifChannelProvider = Provider<AndroidNotifChannel>((ref) {
  return MethodChannelAndroidNotif();
});

final androidNotifBridgeProvider = Provider<AndroidNotifBridge>((ref) {
  final bridge = AndroidNotifBridge(
    database: ref.watch(databaseProvider),
    pipeline: ref.watch(ingestionPipelineProvider),
    channel: ref.watch(androidNotifChannelProvider),
    alertService: ref.watch(transactionAlertServiceProvider),
  );
  ref.onDispose(bridge.dispose);
  return bridge;
});

final androidNotifAccessProvider = FutureProvider<bool>((ref) {
  return ref.watch(androidNotifBridgeProvider).isAccessEnabled();
});

final allowedPackagesStreamProvider = StreamProvider<Set<String>>((ref) {
  return ref
      .watch(databaseProvider)
      .watchConfig(AppConfigKeys.androidPkgWhitelist)
      .map(AndroidNotifBridge.decodeAllowedPackages);
});

final customNotifAppsStreamProvider = StreamProvider<List<CustomNotifApp>>((ref) {
  return ref
      .watch(databaseProvider)
      .watchConfig(AppConfigKeys.androidCustomApps)
      .map(AndroidNotifBridge.decodeCustomApps);
});
