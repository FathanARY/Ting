import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ting/core/database/default_seeds.dart';
import 'package:ting/core/database/ting_database.dart';
import 'package:ting/core/models/domain_enums.dart';
import 'package:ting/core/models/raw_input.dart';
import 'package:ting/core/services/ingestion_pipeline.dart';
import 'package:ting/features/ingestion/share_ocr_ingestor.dart';
import 'package:ting/features/ingestion/statement_importer.dart';

class _FakeStatementPlatform implements StatementPlatformBridge {
  _FakeStatementPlatform({
    this.pdfHandler,
    this.rasterizeHandler,
  });

  final PdfExtractResult Function(String path, String? password)? pdfHandler;
  final String? Function(String path, int pageIndex, String? password)?
      rasterizeHandler;

  @override
  Future<PickedStatementFile?> pickStatementFile() async => null;

  @override
  Future<PdfExtractResult> extractPdfText(
    String path, {
    String? password,
  }) async {
    return pdfHandler?.call(path, password) ??
        const PdfExtractResult(status: PdfExtractStatus.error);
  }

  @override
  Future<String?> rasterizePdfPage(
    String path, {
    required int pageIndex,
    String? password,
  }) async {
    return rasterizeHandler?.call(path, pageIndex, password);
  }
}

class _FakeOcr implements ReceiptTextRecognizer {
  _FakeOcr(this.textByPath);
  final Map<String, String> textByPath;

  @override
  Future<String> recognizeFromImagePath(String imagePath) async {
    return textByPath[imagePath] ?? '';
  }

  @override
  Future<void> close() async {}
}

void main() {
  group('StatementImporter — Same-Day Dedup, Password PDF & OCR Fallback', () {
    test('flags same-day existing transaction as duplicate while keeping 2nd identical purchase new', () async {
      final db = TingDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      // Existing live Android notification captured at 14:20 on 18 Dec 2026.
      final pipeline = IngestionPipeline(database: db);
      await pipeline.ingest(
        RawInput(
          sourceApp: 'BCA',
          rawText: 'Pembayaran QRIS sebesar Rp 45.000 di FORE COFFEE berhasil.',
          timestamp: DateTime(2026, 12, 18, 14, 20),
          captureMethod: CaptureMethod.androidNotif,
        ),
      );

      final tmpDir = await Directory.systemTemp.createTemp('ting_stmt_test_');
      addTearDown(() => tmpDir.delete(recursive: true));
      final csvFile = File('${tmpDir.path}/bca_dec.csv');
      await csvFile.writeAsString('''
Periode,DESEMBER 2026
Tanggal,Keterangan,Jumlah
18/12,QRIS MPM FORE COFFEE,"45,000.00 DB"
18/12,QRIS MPM KOPI KENANGAN,"45,000.00 DB"
19/12,QRIS MPM INDOSAT,"100,000.00 DB"
''');

      final importer = StatementImporter(
        database: db,
        platform: _FakeStatementPlatform(),
        ocrRecognizer: _FakeOcr(const {}),
      );

      final loaded = await importer.loadFile(
        PickedStatementFile(
          path: csvFile.path,
          fileName: 'bca_dec.csv',
          extension: 'csv',
        ),
      );

      expect(loaded.candidates, hasLength(3));
      // 1st Rp 45.000 on Dec 18 matches existing live notification -> flagged duplicate & unchecked
      expect(loaded.candidates[0].isDuplicate, isTrue);
      expect(loaded.candidates[0].selected, isFalse);
      // 2nd Rp 45.000 on Dec 18 is a genuine 2nd coffee -> remains New & checked
      expect(loaded.candidates[1].isDuplicate, isFalse);
      expect(loaded.candidates[1].selected, isTrue);
      // Dec 19 Rp 100.000 -> New & checked
      expect(loaded.candidates[2].isDuplicate, isFalse);
      expect(loaded.candidates[2].selected, isTrue);

      final summary = await importer.commitCandidates(loaded.candidates);
      expect(summary.importedCount, 2);
      expect(summary.skippedDuplicatesCount, 1);

      final allTxs = await db.getAllTransactions();
      expect(allTxs, hasLength(3)); // 1 original + 2 imported
      final importedIndosat =
          allTxs.firstWhere((t) => t.amount == 100000);
      expect(importedIndosat.captureMethod, CaptureMethod.statementImport.dbValue);
      expect(importedIndosat.categoryId, DefaultCategoryIds.billsUtilities);

      // Re-importing the exact same CSV now flags all 3 rows as duplicates!
      final reloaded = await importer.loadFile(
        PickedStatementFile(
          path: csvFile.path,
          fileName: 'bca_dec.csv',
          extension: 'csv',
        ),
      );
      expect(reloaded.candidates.every((c) => c.isDuplicate && !c.selected), isTrue);
    });

    test('handles password-protected PDF lifecycle cleanly', () async {
      final db = TingDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      final fakePlatform = _FakeStatementPlatform(
        pdfHandler: (path, password) {
          if (password == null || password.isEmpty) {
            return const PdfExtractResult(
              status: PdfExtractStatus.passwordRequired,
            );
          }
          if (password != '19121995') {
            return const PdfExtractResult(
              status: PdfExtractStatus.wrongPassword,
            );
          }
          return const PdfExtractResult(
            status: PdfExtractStatus.ok,
            pageCount: 1,
            pages: [
              'PT BANK CENTRAL ASIA TBK\nPERIODE : DESEMBER 2026\n19/12 QRIS MPM STARBUCKS 62,000.00 DB 1,000,000.00\n',
            ],
          );
        },
      );

      final importer = StatementImporter(
        database: db,
        platform: fakePlatform,
        ocrRecognizer: _FakeOcr(const {}),
      );
      const file = PickedStatementFile(
        path: '/tmp/bca_locked.pdf',
        fileName: 'bca_locked.pdf',
        extension: 'pdf',
      );

      final step1 = await importer.loadFile(file);
      expect(step1.needsPassword, isTrue);
      expect(step1.wrongPassword, isFalse);

      final step2 = await importer.loadFile(file, password: 'wrong');
      expect(step2.needsPassword, isTrue);
      expect(step2.wrongPassword, isTrue);

      final step3 = await importer.loadFile(file, password: '19121995');
      expect(step3.needsPassword, isFalse);
      expect(step3.candidates, hasLength(1));
      expect(step3.candidates.first.amount, 62000);
      expect(step3.candidates.first.sourceApp, 'BCA');
    });

    test('falls back to on-device ML Kit OCR for scanned image-only PDFs', () async {
      final db = TingDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      final importer = StatementImporter(
        database: db,
        platform: _FakeStatementPlatform(
          pdfHandler: (_, _) => const PdfExtractResult(
            status: PdfExtractStatus.emptyScanned,
            pageCount: 1,
          ),
          rasterizeHandler: (_, pageIndex, _) => '/tmp/scan_p$pageIndex.png',
        ),
        ocrRecognizer: _FakeOcr(const {
          '/tmp/scan_p0.png':
              'BANK JAGO\nPeriode Desember 2026\n17/12/2026 QRIS WARTEG BAHARI -28.000\n',
        }),
      );

      final loaded = await importer.loadFile(
        const PickedStatementFile(
          path: '/tmp/scanned_jago.pdf',
          fileName: 'scanned_jago.pdf',
          extension: 'pdf',
        ),
      );

      expect(loaded.usedOcrFallback, isTrue);
      expect(loaded.detectedBank, 'Bank Jago');
      expect(loaded.candidates, hasLength(1));
      expect(loaded.candidates.first.amount, 28000);
      expect(loaded.candidates.first.type, TransactionType.expense);
    });

    test('flags statement rows matching configured owner name as unchecked Self-transfer', () async {
      final db = TingDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await db.setConfig(AppConfigKeys.ownerName, 'Raka Pratama Putra Wijaya');

      final tmpDir = await Directory.systemTemp.createTemp('ting_stmt_self_');
      addTearDown(() => tmpDir.delete(recursive: true));
      final csvFile = File('${tmpDir.path}/bca_self.csv');
      await csvFile.writeAsString('''
Periode,DESEMBER 2026
Tanggal,Keterangan,Jumlah
20/12,TRSF E-BANKING DB 20/12 RAKA PRATAMA PUTRA WIJAYA,"500,000.00 DB"
20/12,TRSF E-BANKING CR 20/12 RAKA PRATAMA P,"500,000.00 CR"
20/12,QRIS TOKO YUDA PUTRA JTNNGR,"53,000.00 DB"
21/12,TRSF E-BANKING CR 21/12 BUDI SANTOSO,"250,000.00 CR"
''');

      final importer = StatementImporter(
        database: db,
        platform: _FakeStatementPlatform(),
        ocrRecognizer: _FakeOcr(const {}),
      );

      final loaded = await importer.loadFile(
        PickedStatementFile(
          path: csvFile.path,
          fileName: 'bca_self.csv',
          extension: 'csv',
        ),
      );

      expect(loaded.candidates, hasLength(4));
      expect(loaded.candidates[0].isSelfTransfer, isTrue);
      expect(loaded.candidates[0].selected, isFalse);
      expect(loaded.candidates[1].isSelfTransfer, isTrue);
      expect(loaded.candidates[1].selected, isFalse);
      expect(loaded.candidates[2].isSelfTransfer, isFalse);
      expect(loaded.candidates[2].selected, isTrue);
      expect(loaded.candidates[3].isSelfTransfer, isFalse);
      expect(loaded.candidates[3].selected, isTrue);

      final summary = await importer.commitCandidates(loaded.candidates);
      expect(summary.importedCount, 2);

      final allTxs = await db.getAllTransactions();
      expect(allTxs, hasLength(2));
      expect(
        allTxs.firstWhere((t) => t.amount == 53000).categoryId,
        DefaultCategoryIds.transferOther,
      );
      expect(
        allTxs.firstWhere((t) => t.amount == 250000).categoryId,
        DefaultCategoryIds.income,
      );
    });

    test('flags RDN withdrawal statement rows as unchecked Self-transfer even without owner name', () async {
      final db = TingDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      final tmpDir = await Directory.systemTemp.createTemp('ting_stmt_rdn_');
      addTearDown(() => tmpDir.delete(recursive: true));
      final csvFile = File('${tmpDir.path}/jago_rdn.csv');
      await csvFile.writeAsString('''
Periode,DESEMBER 2026
Tanggal,Keterangan,Jumlah
18/12,Penarikan dana dari Kantong RDN,"72,620.00 DB"
18/12,TRSF E-BANKING CR DARI RDN BCA,"1,000,000.00 CR"
19/12,QRIS FORE COFFEE,"38,000.00 DB"
''');

      final importer = StatementImporter(
        database: db,
        platform: _FakeStatementPlatform(),
        ocrRecognizer: _FakeOcr(const {}),
      );

      final loaded = await importer.loadFile(
        PickedStatementFile(
          path: csvFile.path,
          fileName: 'jago_rdn.csv',
          extension: 'csv',
        ),
      );

      expect(loaded.candidates, hasLength(3));
      expect(loaded.candidates[0].isSelfTransfer, isTrue);
      expect(loaded.candidates[0].selected, isFalse);
      expect(loaded.candidates[1].isSelfTransfer, isTrue);
      expect(loaded.candidates[1].selected, isFalse);
      expect(loaded.candidates[2].isSelfTransfer, isFalse);
      expect(loaded.candidates[2].selected, isTrue);
    });
  });
}
