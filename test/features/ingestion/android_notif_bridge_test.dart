import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ting/core/database/ting_database.dart';
import 'package:ting/core/models/domain_enums.dart';
import 'package:ting/core/models/raw_input.dart';
import 'package:ting/core/services/ingestion_pipeline.dart';
import 'package:ting/features/ingestion/android_notif_bridge.dart';
import 'package:ting/features/ingestion/android_notif_catalog.dart';

class _FakeAndroidNotifChannel implements AndroidNotifChannel {
  bool accessEnabled = true;
  final List<NativeQueuedNotification> queue = [];
  final List<List<int>> ackHistory = [];
  List<String> syncedPackages = [];
  VoidCallback? _onQueued;

  @override
  bool get isSupported => true;

  @override
  void setOnNotificationQueued(VoidCallback? callback) {
    _onQueued = callback;
  }

  void emitLivePing() {
    _onQueued?.call();
  }

  @override
  Future<bool> isNotificationAccessEnabled() async => accessEnabled;

  @override
  Future<void> openNotificationAccessSettings() async {}

  @override
  Future<void> syncAllowedPackages(List<String> packages) async {
    syncedPackages = List<String>.from(packages);
  }

  @override
  Future<List<NativeQueuedNotification>> drainPendingNotifications() async {
    return List<NativeQueuedNotification>.from(queue);
  }

  @override
  Future<int> acknowledgeNotifications(List<int> ids) async {
    ackHistory.add(List<int>.from(ids));
    final before = queue.length;
    queue.removeWhere((row) => ids.contains(row.id));
    return before - queue.length;
  }

  @override
  Future<List<CustomNotifApp>> getInstalledApps() async => const [
        CustomNotifApp(packageName: 'id.flip.app', appName: 'Flip'),
      ];

  @override
  Future<TestNotificationStatus> postTestNotification({
    required String title,
    required String body,
  }) async {
    return accessEnabled
        ? TestNotificationStatus.sent
        : TestNotificationStatus.listenerDisabled;
  }
}

void main() {
  late TingDatabase db;
  late IngestionPipeline pipeline;
  late _FakeAndroidNotifChannel channel;
  late AndroidNotifBridge bridge;

  setUp(() async {
    db = TingDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    pipeline = IngestionPipeline(database: db);
    channel = _FakeAndroidNotifChannel();
    bridge = AndroidNotifBridge(
      database: db,
      pipeline: pipeline,
      channel: channel,
    );
    await db.getAllCategories();
  });

  tearDown(() async {
    bridge.dispose();
    await db.close();
  });

  test('drains queued notifications FIFO, commits to Drift, and acknowledges IDs',
      () async {
    final t1 = DateTime(2026, 12, 19, 10, 0).toUtc().millisecondsSinceEpoch;
    final t2 = DateTime(2026, 12, 19, 10, 5).toUtc().millisecondsSinceEpoch;

    channel.queue.addAll([
      NativeQueuedNotification(
        id: 101,
        packageName: 'com.bca.mybca.omni.android',
        title: 'myBCA',
        body: 'Pembayaran QRIS sebesar Rp 42.000 di KOPI KENANGAN berhasil.',
        postedAtMs: t1,
        notifKey: '0|com.bca.mybca.omni.android|1|null|1000',
      ),
      NativeQueuedNotification(
        id: 102,
        packageName: 'com.jago.digitalBanking',
        title: 'Jago',
        body: 'Kamu bayar Rp 35.000 ke FORE COFFEE pakai Kantong Jajan.',
        postedAtMs: t2,
        notifKey: '0|com.jago.digitalBanking|2|null|1000',
      ),
    ]);

    final summary = await bridge.initialize();
    expect(summary.processed, 2);
    expect(summary.parsed, 2);
    expect(channel.queue, isEmpty);
    expect(channel.ackHistory, [
      [101, 102],
    ]);

    final txs = await db.watchAllTransactions().first;
    expect(txs.length, 2);
    expect(txs.any((t) => t.sourceApp == 'BCA' && t.amount == 42000), isTrue);
    expect(
      txs.any((t) => t.sourceApp == 'Bank Jago' && t.amount == 35000),
      isTrue,
    );
    expect(
      txs.every((t) => t.captureMethod == CaptureMethod.androidNotif.dbValue),
      isTrue,
    );
  });

  test('deduplicates replayed notification and merges nearby Email confirmation',
      () async {
    final ts = DateTime(2026, 12, 19, 12, 30);
    channel.queue.add(
      NativeQueuedNotification(
        id: 201,
        packageName: 'com.bca.mybca.omni.android',
        title: 'myBCA',
        body: 'Pembayaran QRIS sebesar Rp 65.000 di STARBUCKS berhasil.',
        postedAtMs: ts.toUtc().millisecondsSinceEpoch,
        notifKey: 'notif-starbucks-1',
      ),
    );

    final firstDrain = await bridge.drainPendingQueue();
    expect(firstDrain.parsed, 1);

    // Simulate OS re-delivering the same alert.
    channel.queue.add(
      NativeQueuedNotification(
        id: 202,
        packageName: 'com.bca.mybca.omni.android',
        title: 'myBCA',
        body: 'Pembayaran QRIS sebesar Rp 65.000 di STARBUCKS berhasil.',
        postedAtMs: ts.toUtc().millisecondsSinceEpoch,
        notifKey: 'notif-starbucks-1',
      ),
    );
    final replayDrain = await bridge.drainPendingQueue();
    expect(replayDrain.duplicates, 1);

    // Simulate BCA confirmation email arriving 2 minutes later for the same payment.
    final emailResult = await pipeline.ingest(
      RawInput(
        sourceApp: 'BCA',
        rawText:
            'BCA: Transaksi QRIS sebesar IDR 65,000.00 di STARBUCKS GRAND INDONESIA berhasil.',
        timestamp: ts.add(const Duration(minutes: 2)),
        captureMethod: CaptureMethod.email,
        externalRef: 'gmail-msg-starbucks',
      ),
    );
    expect(emailResult.status, RawLogStatus.duplicate);
    expect(emailResult.wasTier2Merged, isTrue);

    final txs = await db.watchAllTransactions().first;
    expect(txs.length, 1);
  });

  test('syncs curated toggles and custom installed apps to Kotlin whitelist',
      () async {
    await bridge.initialize();
    expect(
      channel.syncedPackages,
      containsAll(['com.bca.mybca.omni.android', 'com.jago.digitalBanking']),
    );

    final dana =
        AndroidNotifCatalog.curatedApps.firstWhere((a) => a.id == 'dana');
    await bridge.setCuratedAppEnabled(dana, enabled: false);
    expect(channel.syncedPackages, isNot(contains('id.dana')));

    await bridge.addCustomApp(
      const CustomNotifApp(packageName: 'id.flip.app', appName: 'Flip'),
    );
    expect(channel.syncedPackages, contains('id.flip.app'));

    final customApps = await bridge.loadCustomApps();
    expect(customApps.length, 1);
    expect(
      AndroidNotifCatalog.resolveSourceApp('id.flip.app', customApps: customApps),
      'Flip',
    );

    await bridge.removeCustomApp('id.flip.app');
    expect(channel.syncedPackages, isNot(contains('id.flip.app')));
  });

  test('combineTitleAndBody avoids duplicate title prefix', () {
    expect(
      AndroidNotifBridge.combineTitleAndBody(
        'myBCA',
        'myBCA: Pembayaran QRIS Rp 25.000 berhasil.',
      ),
      'myBCA: Pembayaran QRIS Rp 25.000 berhasil.',
    );
    expect(
      AndroidNotifBridge.combineTitleAndBody(
        'myBCA',
        'Pembayaran QRIS Rp 25.000 berhasil.',
      ),
      'myBCA: Pembayaran QRIS Rp 25.000 berhasil.',
    );
  });
}
