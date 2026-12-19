import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';
import 'package:ting/core/database/ting_database.dart';
import 'package:ting/core/models/domain_enums.dart';
import 'package:ting/core/models/raw_input.dart';
import 'package:ting/core/services/ingestion_pipeline.dart';
import 'package:ting/features/ingestion/share_ocr_ingestor.dart';

class _FakeReceiptRecognizer implements ReceiptTextRecognizer {
  _FakeReceiptRecognizer(this.textByPath);

  final Map<String, String> textByPath;

  @override
  Future<String> recognizeFromImagePath(String imagePath) async {
    return textByPath[imagePath] ?? '';
  }

  @override
  Future<void> close() async {}
}

class _FakeReceiptPlatformHelper implements ReceiptPlatformHelper {
  _FakeReceiptPlatformHelper({this.rasterizedPdfPath});

  final String? rasterizedPdfPath;

  @override
  Future<String?> captureReceiptPhoto() async => null;

  @override
  Future<String?> pickReceiptImage() async => null;

  @override
  Future<String?> rasterizePdfFirstPage(String pdfPath) async =>
      rasterizedPdfPath;
}

void main() {
  late TingDatabase db;
  late IngestionPipeline pipeline;

  setUp(() async {
    db = TingDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    pipeline = IngestionPipeline(database: db);
    await db.getAllCategories();
  });

  tearDown(() async {
    await db.close();
  });

  test('confident OCR receipt auto-saves and merges with Email within ±5 min',
      () async {
    final ts = DateTime(2026, 12, 19, 16, 40);
    final ocr = ShareOcrIngestor(
      database: db,
      pipeline: pipeline,
      recognizer: _FakeReceiptRecognizer({
        '/tmp/qris_uniqlo.jpg':
            'STRUK PEMBAYARAN QRIS // Merchant: Uniqlo Grand Indonesia // Total: Rp 249.000 berhasil',
      }),
      platformHelper: _FakeReceiptPlatformHelper(),
    );

    final outcome = await ocr.processImageFile(
      '/tmp/qris_uniqlo.jpg',
      timestamp: ts,
    );
    expect(outcome.kind, ShareOcrOutcomeKind.saved);
    expect(outcome.amount, 249000);
    expect(outcome.merchant, 'Uniqlo Grand Indonesia');

    // BCA Email arrives 3 minutes later -> Tier-2 dedup must merge & enrich sourceApp!
    final emailMerge = await pipeline.ingest(
      RawInput(
        sourceApp: 'BCA',
        rawText:
            'BCA: Pembayaran QRIS sebesar Rp 249.000 di UNIQLO GRAND INDONESIA berhasil.',
        timestamp: ts.add(const Duration(minutes: 3)),
        captureMethod: CaptureMethod.email,
      ),
    );
    expect(emailMerge.status, RawLogStatus.duplicate);
    expect(emailMerge.wasTier2Merged, isTrue);

    final txs = await db.watchAllTransactions().first;
    expect(txs.length, 1);
    expect(txs.first.captureMethod, CaptureMethod.ocrShare.dbValue);
  });

  test('shared PDF receipt rasterizes page 1 and parses via OCR', () async {
    final ocr = ShareOcrIngestor(
      database: db,
      pipeline: pipeline,
      recognizer: _FakeReceiptRecognizer({
        '/tmp/pdf_p0.png':
            'BCA Bukti Transfer Berhasil // Transfer ke KOPI KENANGAN // Nominal Rp 44.000',
      }),
      platformHelper: _FakeReceiptPlatformHelper(
        rasterizedPdfPath: '/tmp/pdf_p0.png',
      ),
    );

    final outcome = await ocr.processSharedMedia(
      SharedMediaFile(
        path: '/tmp/receipt.pdf',
        type: SharedMediaType.file,
        mimeType: 'application/pdf',
      ),
    );

    expect(outcome.kind, ShareOcrOutcomeKind.saved);
    expect(outcome.amount, 44000);
    expect(outcome.merchant, 'Kopi Kenangan');
  });

  test('blurry receipt missing amount logs failed raw_log and returns needsReview',
      () async {
    final ocr = ShareOcrIngestor(
      database: db,
      pipeline: pipeline,
      recognizer: _FakeReceiptRecognizer({
        '/tmp/blurry.jpg': 'STRUK PEMBAYARAN QRIS // TOTAL BAYAR: Rp --',
      }),
      platformHelper: _FakeReceiptPlatformHelper(),
    );

    final outcome = await ocr.processImageFile('/tmp/blurry.jpg');
    expect(outcome.kind, ShareOcrOutcomeKind.needsReview);
    expect(outcome.rawLogId, isNotNull);

    final failedLogs = await db.getFailedRawLogs();
    expect(failedLogs.length, 1);
    expect(failedLogs.first.id, outcome.rawLogId);
  });
}
