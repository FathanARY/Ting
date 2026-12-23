import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/domain_enums.dart';
import '../../core/models/raw_input.dart';
import '../../core/services/ingestion_pipeline.dart';
import '../../core/services/transaction_alert_service.dart';
import 'share_ocr_ingestor.dart';

/// Queued item drained from iOS App Group `group.com.ting.app` (`pending_ios_inputs.json`).
class PendingIosInputRow {
  const PendingIosInputRow({
    required this.id,
    required this.sourceApp,
    required this.captureMethod,
    required this.createdAtMs,
    this.rawText,
    this.imagePath,
  });

  final String id;
  final String sourceApp;
  final String captureMethod;
  final int createdAtMs;
  final String? rawText;
  final String? imagePath;

  factory PendingIosInputRow.fromMap(Map<Object?, Object?> raw) {
    return PendingIosInputRow(
      id: (raw['id'] as String? ?? '').trim(),
      sourceApp: (raw['sourceApp'] as String? ?? 'Unknown').trim(),
      captureMethod: (raw['captureMethod'] as String? ?? 'ios_shortcut').trim(),
      createdAtMs: (raw['createdAtMs'] as num?)?.toInt() ??
          DateTime.now().toUtc().millisecondsSinceEpoch,
      rawText: (raw['rawText'] as String?)?.trim(),
      imagePath: (raw['imagePath'] as String?)?.trim(),
    );
  }
}

class IosShortcutsStatus {
  const IosShortcutsStatus({
    this.appIntentsAvailable = false,
    this.appGroupAvailable = false,
    this.pendingCount = 0,
  });

  final bool appIntentsAvailable;
  final bool appGroupAvailable;
  final int pendingCount;
}

class IosDrainSummary {
  const IosDrainSummary({
    this.processed = 0,
    this.parsed = 0,
    this.duplicates = 0,
    this.needsReview = 0,
    this.ignored = 0,
  });

  final int processed;
  final int parsed;
  final int duplicates;
  final int needsReview;
  final int ignored;
}

/// Thin platform channel interface so [IosShortcutBridge] stays 100% unit-testable.
abstract class IosShortcutChannel {
  bool get isSupported;
  void setOnIosInputQueued(VoidCallback? callback);
  Future<IosShortcutsStatus> getShortcutsStatus();
  Future<List<PendingIosInputRow>> drainPendingIosInputs();
  Future<int> acknowledgeIosInputs(List<String> ids);
  Future<bool> openShortcutsApp({String? customUrl});
}

class MethodChannelIosShortcut implements IosShortcutChannel {
  MethodChannelIosShortcut([MethodChannel? channel])
      : _channel = channel ?? const MethodChannel('com.ting.app/ios_shortcuts');

  final MethodChannel _channel;
  VoidCallback? _onQueued;

  @override
  bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  @override
  void setOnIosInputQueued(VoidCallback? callback) {
    _onQueued = callback;
    if (!isSupported) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onIosInputQueued') {
        _onQueued?.call();
      }
      return null;
    });
  }

  @override
  Future<IosShortcutsStatus> getShortcutsStatus() async {
    if (!isSupported) return const IosShortcutsStatus();
    try {
      final raw = await _channel
          .invokeMethod<Map<Object?, Object?>>('getShortcutsStatus');
      if (raw == null) return const IosShortcutsStatus();
      return IosShortcutsStatus(
        appIntentsAvailable: raw['appIntentsAvailable'] as bool? ?? false,
        appGroupAvailable: raw['appGroupAvailable'] as bool? ?? false,
        pendingCount: (raw['pendingCount'] as num?)?.toInt() ?? 0,
      );
    } on MissingPluginException {
      return const IosShortcutsStatus();
    }
  }

  @override
  Future<List<PendingIosInputRow>> drainPendingIosInputs() async {
    if (!isSupported) return const [];
    try {
      final rawList = await _channel
          .invokeMethod<List<Object?>>('drainPendingIosInputs');
      if (rawList == null || rawList.isEmpty) return const [];
      return rawList
          .whereType<Map<Object?, Object?>>()
          .map(PendingIosInputRow.fromMap)
          .where((r) => r.id.isNotEmpty)
          .toList();
    } on MissingPluginException {
      return const [];
    }
  }

  @override
  Future<int> acknowledgeIosInputs(List<String> ids) async {
    if (!isSupported || ids.isEmpty) return 0;
    try {
      return await _channel.invokeMethod<int>('acknowledgeIosInputs', {
            'ids': ids,
          }) ??
          0;
    } on MissingPluginException {
      return 0;
    }
  }

  @override
  Future<bool> openShortcutsApp({String? customUrl}) async {
    if (!isSupported) return false;
    try {
      return await _channel.invokeMethod<bool>('openShortcutsApp', {
            'url': customUrl ?? '',
          }) ??
          false;
    } on MissingPluginException {
      return false;
    }
  }
}

/// Shared Flutter bridge draining iOS App Groups (`group.com.ting.app`) inputs
/// from `AppIntents`, `ting://` deep links, and `ShareExtension` into Ting's
/// single `IngestionPipeline` / `ShareOcrIngestor` (PRD Section 4.3).
class IosShortcutBridge {
  IosShortcutBridge({
    required this.pipeline,
    required this.ocrIngestor,
    required this.channel,
    this.alertService,
  });

  final IngestionPipeline pipeline;
  final ShareOcrIngestor ocrIngestor;
  final IosShortcutChannel channel;
  final TransactionAlertService? alertService;

  /// Optional compile-time iCloud Shortcut link supplied via
  /// `--dart-define=IOS_SHORTCUT_URL=https://www.icloud.com/shortcuts/...`.
  static const String compileTimeShortcutUrl =
      String.fromEnvironment('IOS_SHORTCUT_URL');

  bool _initialized = false;
  bool _isDraining = false;
  bool _drainRequestedAgain = false;

  bool get isSupported => channel.isSupported;

  Future<IosDrainSummary> initialize() async {
    if (!_initialized) {
      _initialized = true;
      channel.setOnIosInputQueued(() {
        drainPendingInputs();
      });
    }
    if (!isSupported) return const IosDrainSummary();
    return drainPendingInputs();
  }

  void dispose() {
    channel.setOnIosInputQueued(null);
  }

  Future<IosShortcutsStatus> getStatus() => channel.getShortcutsStatus();

  Future<bool> openShortcutsTemplate() {
    return channel.openShortcutsApp(
      customUrl:
          compileTimeShortcutUrl.trim().isEmpty ? null : compileTimeShortcutUrl,
    );
  }

  /// Drains queued iOS inputs FIFO and acknowledges IDs ONLY AFTER Drift commit.
  Future<IosDrainSummary> drainPendingInputs() async {
    if (!isSupported) return const IosDrainSummary();
    if (_isDraining) {
      _drainRequestedAgain = true;
      return const IosDrainSummary();
    }

    _isDraining = true;
    var processed = 0;
    var parsed = 0;
    var duplicates = 0;
    var needsReview = 0;
    var ignored = 0;
    final newlyCaptured = <CapturedTransactionAlert>[];

    try {
      do {
        _drainRequestedAgain = false;
        final batch = await channel.drainPendingIosInputs();
        if (batch.isEmpty) break;

        final committedIds = <String>[];
        for (final row in batch) {
          final ts = DateTime.fromMillisecondsSinceEpoch(
            row.createdAtMs,
            isUtc: true,
          ).toLocal();

          if (row.imagePath != null && row.imagePath!.isNotEmpty) {
            final path = row.imagePath!;
            final outcome = path.toLowerCase().endsWith('.pdf')
                ? await ocrIngestor.processPdfFile(path, notifyAlert: false)
                : await ocrIngestor.processImageFile(
                    path,
                    timestamp: ts,
                    notifyAlert: false,
                  );
            committedIds.add(row.id);
            processed++;
            switch (outcome.kind) {
              case ShareOcrOutcomeKind.saved:
              case ShareOcrOutcomeKind.savedPartial:
                parsed++;
                if (outcome.transactionId != null && outcome.amount > 0) {
                  newlyCaptured.add(
                    CapturedTransactionAlert(
                      transactionId: outcome.transactionId!,
                      amount: outcome.amount,
                      currency: outcome.currency,
                      type: outcome.type,
                      merchant: outcome.merchant,
                      sourceApp: outcome.sourceApp,
                      captureMethod: CaptureMethod.iosShortcut,
                    ),
                  );
                }
              case ShareOcrOutcomeKind.duplicate:
                duplicates++;
              case ShareOcrOutcomeKind.needsReview:
                needsReview++;
              case ShareOcrOutcomeKind.ignored:
              case ShareOcrOutcomeKind.empty:
                ignored++;
            }
          } else if (row.rawText != null && row.rawText!.isNotEmpty) {
            final method = CaptureMethod.fromDb(row.captureMethod);
            final result = await pipeline.ingest(
              RawInput(
                sourceApp: row.sourceApp,
                rawText: row.rawText!,
                timestamp: ts,
                captureMethod: method,
                externalRef: 'ios:${row.id}',
              ),
            );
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
                      captureMethod: method,
                    ),
                  );
                }
              case RawLogStatus.duplicate:
                duplicates++;
              case RawLogStatus.ignored:
                ignored++;
              case RawLogStatus.failed:
              case RawLogStatus.pending:
                needsReview++;
            }
          } else {
            committedIds.add(row.id);
          }
        }

        if (committedIds.isNotEmpty) {
          await channel.acknowledgeIosInputs(committedIds);
        }
      } while (_drainRequestedAgain);

      if (newlyCaptured.isNotEmpty) {
        await alertService?.notifyCaptured(newlyCaptured);
      }
    } finally {
      _isDraining = false;
    }

    return IosDrainSummary(
      processed: processed,
      parsed: parsed,
      duplicates: duplicates,
      needsReview: needsReview,
      ignored: ignored,
    );
  }
}

final iosShortcutChannelProvider = Provider<IosShortcutChannel>((ref) {
  return MethodChannelIosShortcut();
});

final iosShortcutBridgeProvider = Provider<IosShortcutBridge>((ref) {
  final bridge = IosShortcutBridge(
    pipeline: ref.watch(ingestionPipelineProvider),
    ocrIngestor: ref.watch(shareOcrIngestorProvider),
    channel: ref.watch(iosShortcutChannelProvider),
    alertService: ref.watch(transactionAlertServiceProvider),
  );
  ref.onDispose(bridge.dispose);
  return bridge;
});

final iosShortcutsStatusProvider = FutureProvider<IosShortcutsStatus>((ref) {
  return ref.watch(iosShortcutBridgeProvider).getStatus();
});
