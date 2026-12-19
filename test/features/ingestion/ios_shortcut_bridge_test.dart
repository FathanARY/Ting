import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ting/core/database/ting_database.dart';
import 'package:ting/core/models/domain_enums.dart';
import 'package:ting/core/models/raw_input.dart';
import 'package:ting/core/services/ingestion_pipeline.dart';
import 'package:ting/features/ingestion/ios_shortcut_bridge.dart';
import 'package:ting/features/ingestion/share_ocr_ingestor.dart';

class _FakeIosShortcutChannel implements IosShortcutChannel {
  final List<PendingIosInputRow> queue = [];
  final List<List<String>> ackHistory = [];
  VoidCallback? _onQueued;

  @override
  bool get isSupported => true;

  @override
  void setOnIosInputQueued(VoidCallback? callback) => _onQueued = callback;

  void emitPing() => _onQueued?.call();

  @override
  Future<IosShortcutsStatus> getShortcutsStatus() async => IosShortcutsStatus(
        appIntentsAvailable: true,
        appGroupAvailable: true,
        pendingCount: queue.length,
      );

  @override
  Future<List<PendingIosInputRow>> drainPendingIosInputs() async =>
      List<PendingIosInputRow>.from(queue);

  @override
  Future<int> acknowledgeIosInputs(List<String> ids) async {
    ackHistory.add(List<String>.from(ids));
    final before = queue.length;
    queue.removeWhere((row) => ids.contains(row.id));
    return before - queue.length;
  }

  @override
  Future<bool> openShortcutsApp({String? customUrl}) async => true;
}

class _FakeReceiptRecognizer implements ReceiptTextRecognizer {
  _FakeReceiptRecognizer(this.texts);
  final Map<String, String> texts;

  @override
  Future<String> recognizeFromImagePath(String imagePath) async =>
      texts[imagePath] ?? '';

  @override
  Future<void> close() async {}
}

class _FakePlatformHelper implements ReceiptPlatformHelper {
  @override
  Future<String?> captureReceiptPhoto() async => null;

  @override
  Future<String?> pickReceiptImage() async => null;

  @override
  Future<String?> rasterizePdfFirstPage(String pdfPath) async =>
      '/group/pdf_p0.png';
}

void main() {
  late TingDatabase db;
  late IngestionPipeline pipeline;
  late ShareOcrIngestor ocr;
  late _FakeIosShortcutChannel channel;
  late IosShortcutBridge bridge;

  setUp(() async {
    db = TingDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    pipeline = IngestionPipeline(database: db);
    ocr = ShareOcrIngestor(
      database: db,
      pipeline: pipeline,
      recognizer: _FakeReceiptRecognizer({
        '/group/shot_fore.jpg':
            'STRUK QRIS // Merchant: Fore Coffee SCBD // Total: Rp 42.000 berhasil',
        '/group/pdf_p0.png':
            'BCA Bukti Transfer Berhasil // Transfer ke TOKOPEDIA // Nominal Rp 175.000',
      }),
      platformHelper: _FakePlatformHelper(),
    );
    channel = _FakeIosShortcutChannel();
    bridge = IosShortcutBridge(
      pipeline: pipeline,
      ocrIngestor: ocr,
      channel: channel,
    );
    await db.getAllCategories();
  });

  tearDown(() async {
    bridge.dispose();
    await db.close();
  });

  test(
      'drains iOS Back Tap screenshot, PDF share, and Shortcut text, and deduplicates with Email',
      () async {
    final ts = DateTime(2026, 12, 19, 15, 10);
    final tsMs = ts.toUtc().millisecondsSinceEpoch;

    channel.queue.addAll([
      PendingIosInputRow(
        id: 'ios-shot-1',
        sourceApp: 'Unknown',
        captureMethod: 'ios_shortcut',
        imagePath: '/group/shot_fore.jpg',
        createdAtMs: tsMs,
      ),
      PendingIosInputRow(
        id: 'ios-pdf-2',
        sourceApp: 'Unknown',
        captureMethod: 'ocr_share',
        imagePath: '/group/receipt.pdf',
        createdAtMs: tsMs + 1000,
      ),
      PendingIosInputRow(
        id: 'ios-text-3',
        sourceApp: 'Cash',
        captureMethod: 'ios_shortcut',
        rawText: 'Cash: Pembayaran sebesar Rp 28000 di Warteg Bahari berhasil.',
        createdAtMs: tsMs + 2000,
      ),
    ]);

    final summary = await bridge.initialize();
    expect(summary.processed, 3);
    expect(summary.parsed, 3);
    expect(channel.queue, isEmpty);
    expect(channel.ackHistory, [
      ['ios-shot-1', 'ios-pdf-2', 'ios-text-3'],
    ]);

    // BCA Email arrives 3 minutes later for the exact Back Tap Fore Coffee screenshot -> MUST MERGE!
    final emailMerge = await pipeline.ingest(
      RawInput(
        sourceApp: 'BCA',
        rawText:
            'BCA: Pembayaran QRIS sebesar Rp 42.000 di FORE COFFEE SCBD berhasil.',
        timestamp: ts.add(const Duration(minutes: 3)),
        captureMethod: CaptureMethod.email,
      ),
    );
    expect(emailMerge.status, RawLogStatus.duplicate);
    expect(emailMerge.wasTier2Merged, isTrue);

    final txs = await db.watchAllTransactions().first;
    expect(txs.length, 3);
    // Fore Coffee transaction was enriched with sourceApp = 'BCA' from Email!
    final foreTx = txs.firstWhere((t) => t.amount == 42000);
    expect(foreTx.sourceApp, 'BCA');
  });
}
