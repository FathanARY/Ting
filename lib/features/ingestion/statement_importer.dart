import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../core/database/database_provider.dart';
import '../../core/database/default_seeds.dart';
import '../../core/database/ting_database.dart';
import '../../core/models/currency.dart';
import '../../core/models/domain_enums.dart';
import '../../core/models/raw_input.dart';
import '../../core/parser/auto_categorizer.dart';
import '../../core/parser/deduplicator.dart';
import '../../core/parser/owner_name_matcher.dart';
import '../../core/parser/statement_parser.dart';
import '../../core/parser/subscription_matcher.dart';
import '../../core/parser/transaction_parser.dart';
import '../../core/services/fx_rate_service.dart';
import 'share_ocr_ingestor.dart';

/// Descriptor returned by the native OS file picker for bank statements.
class PickedStatementFile {
  const PickedStatementFile({
    required this.path,
    required this.fileName,
    required this.extension,
  });

  final String path;
  final String fileName;
  final String extension;
}

enum PdfExtractStatus {
  ok,
  passwordRequired,
  wrongPassword,
  emptyScanned,
  error,
}

class PdfExtractResult {
  const PdfExtractResult({
    required this.status,
    this.pages = const [],
    this.pageCount = 0,
  });

  final PdfExtractStatus status;
  final List<String> pages;
  final int pageCount;
}

/// Interactive preview row displayed before committing a bulk statement import.
class StatementImportCandidate {
  const StatementImportCandidate({
    required this.id,
    required this.timestamp,
    required this.amount,
    required this.type,
    required this.merchant,
    required this.sourceApp,
    required this.rawLine,
    required this.rawHash,
    this.currency = CurrencyRegistry.defaultCode,
    this.note,
    this.isDuplicate = false,
    this.isSelfTransfer = false,
    this.duplicateReason,
    this.matchedTransactionId,
    required this.selected,
  });

  final String id;
  final DateTime timestamp;
  final int amount;
  final String currency;
  final TransactionType type;
  final String merchant;
  final String sourceApp;
  final String rawLine;
  final String rawHash;
  final String? note;
  final bool isDuplicate;
  final bool isSelfTransfer;
  final String? duplicateReason;
  final String? matchedTransactionId;
  final bool selected;

  StatementImportCandidate copyWith({
    bool? selected,
    String? sourceApp,
    String? currency,
  }) {
    return StatementImportCandidate(
      id: id,
      timestamp: timestamp,
      amount: amount,
      currency: currency ?? this.currency,
      type: type,
      merchant: merchant,
      sourceApp: sourceApp ?? this.sourceApp,
      rawLine: rawLine,
      rawHash: rawHash,
      note: note,
      isDuplicate: isDuplicate,
      isSelfTransfer: isSelfTransfer,
      duplicateReason: duplicateReason,
      matchedTransactionId: matchedTransactionId,
      selected: selected ?? this.selected,
    );
  }
}

class StatementLoadOutcome {
  const StatementLoadOutcome({
    required this.file,
    required this.candidates,
    required this.detectedBank,
    this.detectedCurrency = CurrencyRegistry.defaultCode,
    this.headers = const [],
    this.table = const [],
    this.mapping,
    this.skippedRows = 0,
    this.needsPassword = false,
    this.wrongPassword = false,
    this.usedOcrFallback = false,
    this.errorMessage,
  });

  final PickedStatementFile file;
  final List<StatementImportCandidate> candidates;
  final String detectedBank;
  final String detectedCurrency;
  final List<String> headers;
  final List<List<String>> table;
  final StatementColumnMapping? mapping;
  final int skippedRows;
  final bool needsPassword;
  final bool wrongPassword;
  final bool usedOcrFallback;
  final String? errorMessage;

  bool get isTabular => table.isNotEmpty;
}

class StatementCommitSummary {
  const StatementCommitSummary({
    required this.importedCount,
    required this.skippedDuplicatesCount,
  });

  final int importedCount;
  final int skippedDuplicatesCount;
}

/// Thin platform interface for statement file picking and native PDF text/page extraction.
abstract class StatementPlatformBridge {
  Future<PickedStatementFile?> pickStatementFile();
  Future<PdfExtractResult> extractPdfText(String path, {String? password});
  Future<String?> rasterizePdfPage(
    String path, {
    required int pageIndex,
    String? password,
  });
}

class MethodChannelStatementPlatform implements StatementPlatformBridge {
  MethodChannelStatementPlatform([MethodChannel? channel])
      : _channel = channel ?? const MethodChannel('com.ting.app/platform');

  final MethodChannel _channel;

  bool get _isMobile =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  @override
  Future<PickedStatementFile?> pickStatementFile() async {
    if (!_isMobile) return null;
    try {
      final raw = await _channel
          .invokeMethod<Map<Object?, Object?>>('pickStatementFile');
      if (raw == null) return null;
      final path = (raw['path'] as String? ?? '').trim();
      if (path.isEmpty) return null;
      final fileName = (raw['fileName'] as String? ?? 'statement').trim();
      final ext = (raw['extension'] as String? ?? 'csv').trim().toLowerCase();
      return PickedStatementFile(
        path: path,
        fileName: fileName,
        extension: ext,
      );
    } on MissingPluginException {
      return null;
    }
  }

  @override
  Future<PdfExtractResult> extractPdfText(
    String path, {
    String? password,
  }) async {
    if (!_isMobile) {
      return const PdfExtractResult(status: PdfExtractStatus.error);
    }
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
        'extractPdfText',
        {
          'path': path,
          'password': password,
        },
      );
      if (raw == null) {
        return const PdfExtractResult(status: PdfExtractStatus.error);
      }
      final statusStr = (raw['status'] as String? ?? 'error').trim();
      final status = switch (statusStr) {
        'ok' => PdfExtractStatus.ok,
        'password_required' => PdfExtractStatus.passwordRequired,
        'wrong_password' => PdfExtractStatus.wrongPassword,
        'empty_scanned' => PdfExtractStatus.emptyScanned,
        _ => PdfExtractStatus.error,
      };
      final rawPages = raw['pages'] as List<Object?>? ?? const [];
      final pages = rawPages.whereType<String>().toList();
      final pageCount = (raw['pageCount'] as num?)?.toInt() ?? pages.length;
      return PdfExtractResult(
        status: status,
        pages: pages,
        pageCount: pageCount,
      );
    } on MissingPluginException {
      return const PdfExtractResult(status: PdfExtractStatus.error);
    }
  }

  @override
  Future<String?> rasterizePdfPage(
    String path, {
    required int pageIndex,
    String? password,
  }) async {
    if (!_isMobile) return null;
    try {
      return await _channel.invokeMethod<String>('rasterizePdfPage', {
        'path': path,
        'pageIndex': pageIndex,
        'password': password,
      });
    } on MissingPluginException {
      return null;
    }
  }
}

/// Option D Bulk e-Statement Importer orchestrating CSV, XLSX, and PDF parsing
/// (with password retry & ML Kit OCR fallback), same-day smart deduplication,
/// and audited `raw_logs` + `transactions` persistence.
class StatementImporter {
  StatementImporter({
    required TingDatabase database,
    StatementPlatformBridge? platform,
    ReceiptTextRecognizer? ocrRecognizer,
    this.statementParser = const StatementParser(),
    this.categorizer = const AutoCategorizer(),
    this.subscriptionMatcher = const SubscriptionMatcher(),
    this.ownerMatcher = const OwnerNameMatcher(),
    Uuid? uuid,
  })  : _db = database,
        platform = platform ?? MethodChannelStatementPlatform(),
        _ocr = ocrRecognizer ?? MlKitReceiptTextRecognizer(),
        _uuid = uuid ?? const Uuid();

  final TingDatabase _db;
  final StatementPlatformBridge platform;
  final ReceiptTextRecognizer _ocr;
  final StatementParser statementParser;
  final AutoCategorizer categorizer;
  final SubscriptionMatcher subscriptionMatcher;
  final OwnerNameMatcher ownerMatcher;
  final Uuid _uuid;

  /// Loads, extracts, parses, and deduplicates a statement file for preview.
  Future<StatementLoadOutcome> loadFile(
    PickedStatementFile file, {
    String? password,
    String? sourceBankOverride,
    String? currencyOverride,
    int maxOcrPages = 10,
  }) async {
    final ext = file.extension.toLowerCase();
    final baseCurrency = CurrencyRegistry.normalizeCode(
      await _db.getConfig(AppConfigKeys.baseCurrency),
    );

    if (ext == 'csv' || ext == 'txt') {
      final raw = await File(file.path).readAsString();
      final table = StatementParser.parseCsvTable(raw);
      return buildPreviewFromTable(
        file: file,
        table: table,
        sourceBankOverride: sourceBankOverride,
        currencyOverride: currencyOverride,
      );
    }

    if (ext == 'xlsx') {
      final bytes = await File(file.path).readAsBytes();
      final table = StatementParser.parseXlsxTable(bytes);
      return buildPreviewFromTable(
        file: file,
        table: table,
        sourceBankOverride: sourceBankOverride,
        currencyOverride: currencyOverride,
      );
    }

    if (ext == 'pdf') {
      final extracted = await platform.extractPdfText(
        file.path,
        password: password,
      );
      if (extracted.status == PdfExtractStatus.passwordRequired) {
        return StatementLoadOutcome(
          file: file,
          candidates: const [],
          detectedBank: 'Unknown',
          needsPassword: true,
        );
      }
      if (extracted.status == PdfExtractStatus.wrongPassword) {
        return StatementLoadOutcome(
          file: file,
          candidates: const [],
          detectedBank: 'Unknown',
          needsPassword: true,
          wrongPassword: true,
        );
      }
      if (extracted.status == PdfExtractStatus.error) {
        return StatementLoadOutcome(
          file: file,
          candidates: const [],
          detectedBank: 'Unknown',
          errorMessage: 'Could not read PDF statement file',
        );
      }

      var pages = extracted.pages;
      var usedOcr = false;

      // Automatic on-device ML Kit OCR fallback for scanned image-only PDFs.
      if (extracted.status == PdfExtractStatus.emptyScanned) {
        usedOcr = true;
        final ocrPages = <String>[];
        final pageLimit = extracted.pageCount.clamp(1, maxOcrPages);
        for (var i = 0; i < pageLimit; i++) {
          final pngPath = await platform.rasterizePdfPage(
            file.path,
            pageIndex: i,
            password: password,
          );
          if (pngPath == null) continue;
          final recognized = await _ocr.recognizeFromImagePath(pngPath);
          if (recognized.trim().isNotEmpty) {
            ocrPages.add(recognized);
          }
        }
        pages = ocrPages;
      }

      final parsed = statementParser.parsePdfPages(
        pages,
        sourceBankOverride: sourceBankOverride,
        currencyOverride: currencyOverride,
        defaultCurrency: baseCurrency,
      );
      final candidates = await flagDuplicates(parsed.rows);
      return StatementLoadOutcome(
        file: file,
        candidates: candidates,
        detectedBank: parsed.detectedBank,
        detectedCurrency: parsed.detectedCurrency,
        skippedRows: parsed.skippedRows,
        usedOcrFallback: usedOcr,
      );
    }

    return StatementLoadOutcome(
      file: file,
      candidates: const [],
      detectedBank: 'Unknown',
      errorMessage: 'Unsupported file format (use PDF, CSV, or XLSX)',
    );
  }

  /// Re-evaluates a parsed CSV/XLSX table with an overridden column mapping or bank label.
  Future<StatementLoadOutcome> buildPreviewFromTable({
    required PickedStatementFile file,
    required List<List<String>> table,
    StatementColumnMapping? overrideMapping,
    String? sourceBankOverride,
    String? currencyOverride,
  }) async {
    final baseCurrency = CurrencyRegistry.normalizeCode(
      await _db.getConfig(AppConfigKeys.baseCurrency),
    );
    final parsed = statementParser.parseTabular(
      table,
      overrideMapping: overrideMapping,
      sourceBankOverride: sourceBankOverride,
      currencyOverride: currencyOverride,
      defaultCurrency: baseCurrency,
    );
    final candidates = await flagDuplicates(parsed.rows);
    return StatementLoadOutcome(
      file: file,
      candidates: candidates,
      detectedBank: parsed.detectedBank,
      detectedCurrency: parsed.detectedCurrency,
      headers: parsed.headers,
      table: parsed.table,
      mapping: parsed.mapping,
      skippedRows: parsed.skippedRows,
    );
  }

  /// Same-day smart deduplication against existing ledger transactions & `raw_logs`:
  ///  - Exact `raw_hash` match -> marked `Already imported` (unchecked by default)
  ///  - Same `(amount, type, local YYYY-MM-DD)` match -> marked `Already recorded`
  ///    (unchecked by default, while counting multi-occurrence identical purchases accurately)
  Future<List<StatementImportCandidate>> flagDuplicates(
    List<StatementDraftRow> drafts,
  ) async {
    if (drafts.isEmpty) return const [];

    final existingTxs = await _db.getAllTransactions();
    final existingLogs = await _db.getAllRawLogs();
    final ownerName = (await _db.getConfig(AppConfigKeys.ownerName) ?? '').trim();
    final ownerAliases = OwnerProfile.decodeAliases(
      await _db.getConfig(AppConfigKeys.ownerNameAliases),
    );
    final ownerProfile = OwnerProfile(
      primaryName: ownerName,
      aliases: ownerAliases,
    );

    final existingHashes = <String, String?>{};
    for (final tx in existingTxs) {
      if (tx.rawHash != null && tx.rawHash!.isNotEmpty) {
        existingHashes[tx.rawHash!] = tx.id;
      }
    }
    for (final log in existingLogs) {
      if (log.status == RawLogStatus.parsed.dbValue && log.rawHash.isNotEmpty) {
        existingHashes.putIfAbsent(log.rawHash, () => log.transactionId);
      }
    }

    // Track remaining existing transactions per `(localDayKey|type|currency|amount)` bucket
    // so genuine repeat purchases on the same day aren't over-flagged.
    final sameDayBuckets = <String, List<String>>{};
    for (final tx in existingTxs) {
      final local = DateTime.fromMillisecondsSinceEpoch(
        tx.timestamp,
        isUtc: true,
      ).toLocal();
      final key = _sameDayBucketKey(local, tx.type, tx.currency, tx.amount);
      sameDayBuckets.putIfAbsent(key, () => []).add(tx.id);
    }

    final candidates = <StatementImportCandidate>[];
    for (var i = 0; i < drafts.length; i++) {
      final draft = drafts[i];
      final rawHash = Deduplicator.computeRawHash(
        sourceApp: draft.sourceApp,
        rawText: draft.rawLine,
        timestamp: draft.timestamp,
      );

      var isDup = false;
      String? reason;
      String? matchedTxId;

      if (existingHashes.containsKey(rawHash)) {
        isDup = true;
        reason = 'Already imported';
        matchedTxId = existingHashes[rawHash];
      } else {
        final key = _sameDayBucketKey(
          draft.timestamp,
          draft.type.dbValue,
          draft.currency,
          draft.amount,
        );
        final bucket = sameDayBuckets[key];
        if (bucket != null && bucket.isNotEmpty) {
          isDup = true;
          reason = 'Already recorded on same day';
          matchedTxId = bucket.removeAt(0);
        }
      }

      final isSelfTransfer = (ownerProfile.isConfigured &&
              (ownerMatcher.containsOwnerInStatement(
                    draft.merchant,
                    ownerProfile,
                  ) ||
                  ownerMatcher.containsOwnerInStatement(
                    draft.rawLine,
                    ownerProfile,
                  ))) ||
          TransactionParser.isRdnWithdrawal(draft.merchant) ||
          TransactionParser.isRdnWithdrawal(draft.rawLine);

      candidates.add(
        StatementImportCandidate(
          id: 'stmt_cand_$i',
          timestamp: draft.timestamp,
          amount: draft.amount,
          currency: draft.currency,
          type: draft.type,
          merchant: draft.merchant,
          sourceApp: draft.sourceApp,
          rawLine: draft.rawLine,
          rawHash: rawHash,
          note: draft.note,
          isDuplicate: isDup,
          isSelfTransfer: isSelfTransfer,
          duplicateReason: reason,
          matchedTransactionId: matchedTxId,
          selected: !isDup && !isSelfTransfer,
        ),
      );
    }

    return candidates;
  }

  /// Commits user-selected preview candidates atomically through AutoCategorizer,
  /// SubscriptionMatcher, `raw_logs`, and `transactions`.
  Future<StatementCommitSummary> commitCandidates(
    List<StatementImportCandidate> candidates, {
    String? sourceAppOverride,
  }) async {
    final selectedRows = candidates.where((c) => c.selected).toList();
    final skippedDups =
        candidates.where((c) => !c.selected && c.isDuplicate).length;
    if (selectedRows.isEmpty) {
      return StatementCommitSummary(
        importedCount: 0,
        skippedDuplicatesCount: skippedDups,
      );
    }

    final ruleRows = await _db.getAllCategoryRules();
    final categoryRows = await _db.getAllCategories();
    final fxRates = await FxRateService(database: _db).loadRateTable();
    final categoryTypesById = {
      for (final c in categoryRows) c.id: c.type,
    };
    final specs = ruleRows
        .map(
          (r) => CategoryRuleSpec(
            id: r.id,
            categoryId: r.categoryId,
            pattern: r.pattern,
            isRegex: r.isRegex,
            priority: r.priority,
          ),
        )
        .toList();

    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    var imported = 0;

    await _db.transaction(() async {
      for (final item in selectedRows) {
        final sourceApp = (sourceAppOverride != null &&
                sourceAppOverride.trim().isNotEmpty &&
                sourceAppOverride != 'Auto')
            ? sourceAppOverride.trim()
            : item.sourceApp;

        final catMatch = categorizer.match(
          merchant: item.merchant,
          rawText: item.rawLine,
          rules: specs,
          transactionType: item.type,
          categoryTypesById: categoryTypesById,
        );
        final fallbackCategory = item.type == TransactionType.income
            ? DefaultCategoryIds.income
            : DefaultCategoryIds.transferOther;
        var resolvedCategoryId = catMatch?.categoryId ?? fallbackCategory;

        SubscriptionSpec? matchedSub;
        if (item.type == TransactionType.expense) {
          final activeSubRows = await _db.getActiveSubscriptions();
          final subSpecs = activeSubRows
              .map(
                (s) => SubscriptionSpec(
                  id: s.id,
                  name: s.name,
                  amount: s.amount,
                  currency: s.currency,
                  billingCycle: BillingCycle.fromDb(s.billingCycle),
                  nextBillingDateMs: s.nextBillingDate,
                  reminderDaysBefore: s.reminderDaysBefore,
                  matchKeyword: s.matchKeyword,
                  categoryId: s.categoryId,
                  isActive: s.isActive,
                  lastRemindedAtMs: s.lastRemindedAt,
                ),
              )
              .toList();
          matchedSub = subscriptionMatcher.findMatch(
            amount: item.amount,
            currency: item.currency,
            fxRates: fxRates,
            type: item.type,
            merchant: item.merchant,
            rawText: item.rawLine,
            timestamp: item.timestamp,
            activeSubscriptions: subSpecs,
          );
          if (matchedSub != null &&
              catMatch == null &&
              matchedSub.categoryId != null) {
            resolvedCategoryId = matchedSub.categoryId!;
          }
        }

        final txId = _uuid.v4();
        final logId = _uuid.v4();
        final txMs = item.timestamp.toUtc().millisecondsSinceEpoch;

        await _db.insertTransaction(
          TransactionsCompanion.insert(
            id: txId,
            amount: item.amount,
            currency: Value(item.currency),
            type: item.type.dbValue,
            merchant: item.merchant,
            note: Value(item.note),
            categoryId: Value(resolvedCategoryId),
            subscriptionId: Value(matchedSub?.id),
            sourceApp: sourceApp,
            captureMethod: CaptureMethod.statementImport.dbValue,
            timestamp: txMs,
            rawHash: Value(item.rawHash),
            isAutoCategorized: Value(catMatch != null || matchedSub != null),
            createdAt: nowMs,
            updatedAt: nowMs,
          ),
        );

        await _db.insertRawLog(
          RawLogsCompanion.insert(
            id: logId,
            sourceApp: sourceApp,
            captureMethod: CaptureMethod.statementImport.dbValue,
            rawText: item.rawLine,
            rawHash: item.rawHash,
            status: RawLogStatus.parsed.dbValue,
            transactionId: Value(txId),
            createdAt: nowMs,
          ),
        );

        if (matchedSub != null) {
          final currentDue = DateTime.fromMillisecondsSinceEpoch(
            matchedSub.nextBillingDateMs,
            isUtc: true,
          ).toLocal();
          final advanced = SubscriptionMatcher.advanceBillingDate(
            currentDue,
            matchedSub.billingCycle,
          );
          await _db.updateSubscriptionFields(
            matchedSub.id,
            SubscriptionsCompanion(
              nextBillingDate: Value(advanced.toUtc().millisecondsSinceEpoch),
              updatedAt: Value(nowMs),
            ),
          );
        }

        imported++;
      }
    });

    return StatementCommitSummary(
      importedCount: imported,
      skippedDuplicatesCount: skippedDups,
    );
  }

  static String _sameDayBucketKey(
    DateTime local,
    String type,
    String currency,
    int amount,
  ) {
    final y = local.year.toString().padLeft(4, '0');
    final m = local.month.toString().padLeft(2, '0');
    final d = local.day.toString().padLeft(2, '0');
    return '$y-$m-$d|$type|${CurrencyRegistry.normalizeCode(currency)}|$amount';
  }
}

final statementImporterProvider = Provider<StatementImporter>((ref) {
  return StatementImporter(database: ref.watch(databaseProvider));
});
