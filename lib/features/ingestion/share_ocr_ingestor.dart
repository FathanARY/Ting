import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';

import '../../core/database/database_provider.dart';
import '../../core/database/ting_database.dart';
import '../../core/models/currency.dart';
import '../../core/models/domain_enums.dart';
import '../../core/models/raw_input.dart';
import '../../core/parser/transaction_parser.dart';
import '../../core/services/ingestion_pipeline.dart';
import '../../core/services/transaction_alert_service.dart';

/// Thin OCR abstraction over `google_mlkit_text_recognition` for deterministic tests.
abstract class ReceiptTextRecognizer {
  Future<String> recognizeFromImagePath(String imagePath);
  Future<void> close();
}

class MlKitReceiptTextRecognizer implements ReceiptTextRecognizer {
  MlKitReceiptTextRecognizer()
      : _recognizer = TextRecognizer(script: TextRecognitionScript.latin);

  final TextRecognizer _recognizer;

  @override
  Future<String> recognizeFromImagePath(String imagePath) async {
    final inputImage = InputImage.fromFilePath(imagePath);
    final recognized = await _recognizer.processImage(inputImage);
    return recognized.text.trim();
  }

  @override
  Future<void> close() => _recognizer.close();
}

/// Thin platform helper channel for gallery pick, camera capture, and PDF rasterization.
abstract class ReceiptPlatformHelper {
  Future<String?> pickReceiptImage();
  Future<String?> captureReceiptPhoto();
  Future<String?> rasterizePdfFirstPage(String pdfPath);
}

class MethodChannelReceiptPlatformHelper implements ReceiptPlatformHelper {
  MethodChannelReceiptPlatformHelper([MethodChannel? channel])
      : _channel = channel ?? const MethodChannel('com.ting.app/platform');

  final MethodChannel _channel;

  bool get _isMobile =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  @override
  Future<String?> pickReceiptImage() async {
    if (!_isMobile) return null;
    try {
      return await _channel.invokeMethod<String>('pickReceiptImage');
    } on MissingPluginException {
      return null;
    }
  }

  @override
  Future<String?> captureReceiptPhoto() async {
    if (!_isMobile) return null;
    try {
      return await _channel.invokeMethod<String>('captureReceiptPhoto');
    } on MissingPluginException {
      return null;
    }
  }

  @override
  Future<String?> rasterizePdfFirstPage(String pdfPath) async {
    if (!_isMobile) return null;
    try {
      return await _channel.invokeMethod<String>(
        'rasterizePdfFirstPage',
        {'path': pdfPath},
      );
    } on MissingPluginException {
      return null;
    }
  }
}

enum ShareOcrOutcomeKind {
  saved,
  savedPartial,
  duplicate,
  needsReview,
  ignored,
  empty,
}

/// Result returned to UI after processing a shared receipt, PDF, text, or camera scan.
class ShareOcrOutcome {
  const ShareOcrOutcome({
    required this.kind,
    this.transactionId,
    this.rawLogId,
    this.amount = 0,
    this.currency = CurrencyRegistry.defaultCode,
    this.type = TransactionType.expense,
    this.merchant = '',
    this.sourceApp = 'Unknown',
    this.rawText = '',
    this.wasTier2Merged = false,
    this.message,
  });

  final ShareOcrOutcomeKind kind;
  final String? transactionId;
  final String? rawLogId;
  final int amount;
  final String currency;
  final TransactionType type;
  final String merchant;
  final String sourceApp;
  final String rawText;
  final bool wasTier2Merged;
  final String? message;
}

/// Cross-platform Option C Share Sheet & On-Device OCR ingestor (PRD Section 4.4).
/// Recognizes text on-device via `google_mlkit_text_recognition` (and native PDF
/// page-1 rasterization), emits `RawInput(captureMethod: CaptureMethod.ocrShare)`
/// into `IngestionPipeline`, and classifies confident auto-save vs partial review.
class ShareOcrIngestor {
  ShareOcrIngestor({
    required TingDatabase database,
    required this.pipeline,
    required this.recognizer,
    required this.platformHelper,
    this.alertService,
  }) : _db = database;

  final TingDatabase _db;
  final IngestionPipeline pipeline;
  final ReceiptTextRecognizer recognizer;
  final ReceiptPlatformHelper platformHelper;
  final TransactionAlertService? alertService;

  static const Set<String> _genericMerchants = {
    'transaction',
    'unknown',
    'qris',
    'bca',
    'mandiri',
    'bri',
    'bni',
    'gopay',
    'ovo',
    'dana',
    'shopeepay',
    'bank jago',
    'blu',
    'seabank',
    'jenius',
    'expense',
    'income',
  };

  Future<String?> pickImageFromGallery() => platformHelper.pickReceiptImage();
  Future<String?> capturePhotoFromCamera() =>
      platformHelper.captureReceiptPhoto();

  /// Processes a single [SharedMediaFile] received from the OS Share Sheet.
  Future<ShareOcrOutcome> processSharedMedia(SharedMediaFile media) async {
    switch (media.type) {
      case SharedMediaType.text:
      case SharedMediaType.url:
        return processRawText(media.path);
      case SharedMediaType.image:
        return processImageFile(media.path);
      case SharedMediaType.file:
        final lowerPath = media.path.toLowerCase();
        final lowerMime = (media.mimeType ?? '').toLowerCase();
        if (lowerPath.endsWith('.pdf') || lowerMime.contains('pdf')) {
          return processPdfFile(media.path);
        }
        return processImageFile(media.path);
      case SharedMediaType.video:
        return const ShareOcrOutcome(
          kind: ShareOcrOutcomeKind.empty,
          message: 'Unsupported shared media type',
        );
    }
  }

  /// Rasterizes page 1 of a PDF receipt on-device and runs ML Kit OCR on it.
  Future<ShareOcrOutcome> processPdfFile(
    String pdfPath, {
    bool notifyAlert = true,
  }) async {
    final rasterizedPng = await platformHelper.rasterizePdfFirstPage(pdfPath);
    if (rasterizedPng == null || rasterizedPng.isEmpty) {
      return const ShareOcrOutcome(
        kind: ShareOcrOutcomeKind.needsReview,
        message: 'Could not read PDF receipt — enter details manually',
      );
    }
    return processImageFile(rasterizedPng, notifyAlert: notifyAlert);
  }

  /// Runs on-device ML Kit text recognition on an image file and passes the
  /// extracted text through `IngestionPipeline`.
  Future<ShareOcrOutcome> processImageFile(
    String imagePath, {
    DateTime? timestamp,
    bool notifyAlert = true,
  }) async {
    final recognizedText = await recognizer.recognizeFromImagePath(imagePath);
    if (recognizedText.trim().isEmpty) {
      return const ShareOcrOutcome(
        kind: ShareOcrOutcomeKind.needsReview,
        message: 'No readable text found on receipt',
      );
    }
    return processRawText(
      recognizedText,
      timestamp: timestamp,
      notifyAlert: notifyAlert,
    );
  }

  /// Feeds OCR or shared plain text into `IngestionPipeline` and determines
  /// smart auto-save vs partial review outcome (Q4).
  Future<ShareOcrOutcome> processRawText(
    String rawText, {
    DateTime? timestamp,
    bool notifyAlert = true,
  }) async {
    final cleaned = rawText.trim();
    if (cleaned.isEmpty) {
      return const ShareOcrOutcome(kind: ShareOcrOutcomeKind.empty);
    }

    final input = RawInput(
      sourceApp: 'Unknown',
      rawText: cleaned,
      timestamp: timestamp ?? DateTime.now(),
      captureMethod: CaptureMethod.ocrShare,
    );

    final result = await pipeline.ingest(input);
    switch (result.status) {
      case RawLogStatus.parsed:
        final tx = result.transactionId != null
            ? await _db.getTransactionById(result.transactionId!)
            : null;
        final merchant = tx?.merchant ?? 'Transaction';
        final amount = tx?.amount ?? 0;
        final currency = tx?.currency ?? CurrencyRegistry.defaultCode;
        final sourceApp = tx?.sourceApp ?? 'Unknown';
        final type = tx != null
            ? TransactionType.fromDb(tx.type)
            : TransactionType.expense;
        final isConfident =
            amount > 0 && !_genericMerchants.contains(merchant.toLowerCase());
        if (notifyAlert && amount > 0 && result.transactionId != null) {
          await alertService?.notifyCaptured([
            CapturedTransactionAlert(
              transactionId: result.transactionId!,
              amount: amount,
              currency: currency,
              type: type,
              merchant: merchant,
              sourceApp: sourceApp,
              captureMethod: CaptureMethod.ocrShare,
            ),
          ]);
        }
        return ShareOcrOutcome(
          kind: isConfident
              ? ShareOcrOutcomeKind.saved
              : ShareOcrOutcomeKind.savedPartial,
          transactionId: result.transactionId,
          rawLogId: result.rawLogId,
          amount: amount,
          currency: currency,
          type: type,
          merchant: merchant,
          sourceApp: sourceApp,
          rawText: cleaned,
        );

      case RawLogStatus.duplicate:
        return ShareOcrOutcome(
          kind: ShareOcrOutcomeKind.duplicate,
          transactionId: result.transactionId,
          rawLogId: result.rawLogId,
          wasTier2Merged: result.wasTier2Merged,
          rawText: cleaned,
          message: result.wasTier2Merged
              ? 'Receipt matched & merged with existing transaction'
              : 'Receipt already captured',
        );

      case RawLogStatus.ignored:
        return ShareOcrOutcome(
          kind: ShareOcrOutcomeKind.ignored,
          rawLogId: result.rawLogId,
          rawText: cleaned,
          message: 'Ignored non-financial text',
        );

      case RawLogStatus.failed:
      case RawLogStatus.pending:
        final baseCurrency = CurrencyRegistry.normalizeCode(
          await _db.getConfig('base_currency'),
        );
        final guessedSource =
            TransactionParser.normalizeSourceApp('Unknown', cleaned);
        final guessed = const TransactionParser().extractAmountWithCurrency(
          cleaned,
          defaultCurrency: baseCurrency,
          sourceApp: guessedSource,
        );
        return ShareOcrOutcome(
          kind: ShareOcrOutcomeKind.needsReview,
          rawLogId: result.rawLogId,
          amount: guessed?.amount ?? 0,
          currency: guessed?.currency ?? baseCurrency,
          sourceApp: guessedSource == 'Unknown' ? 'QRIS' : guessedSource,
          rawText: cleaned,
          message: 'Review extracted receipt details',
        );
    }
  }
}

final receiptTextRecognizerProvider = Provider<ReceiptTextRecognizer>((ref) {
  final rec = MlKitReceiptTextRecognizer();
  ref.onDispose(rec.close);
  return rec;
});

final receiptPlatformHelperProvider = Provider<ReceiptPlatformHelper>((ref) {
  return MethodChannelReceiptPlatformHelper();
});

final shareOcrIngestorProvider = Provider<ShareOcrIngestor>((ref) {
  return ShareOcrIngestor(
    database: ref.watch(databaseProvider),
    pipeline: ref.watch(ingestionPipelineProvider),
    recognizer: ref.watch(receiptTextRecognizerProvider),
    platformHelper: ref.watch(receiptPlatformHelperProvider),
    alertService: ref.watch(transactionAlertServiceProvider),
  );
});
