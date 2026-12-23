import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../database/database_provider.dart';
import '../database/default_seeds.dart';
import '../database/ting_database.dart';
import '../models/currency.dart';
import '../models/domain_enums.dart';
import '../models/raw_input.dart';
import '../parser/auto_categorizer.dart';
import '../parser/custom_parser_rule.dart';
import '../parser/deduplicator.dart';
import '../parser/owner_name_matcher.dart';
import '../parser/subscription_matcher.dart';
import '../parser/transaction_parser.dart';
import 'fx_rate_service.dart';

/// Outcome returned after executing `IngestionPipeline.ingest`.
class IngestionResult {
  const IngestionResult({
    required this.rawLogId,
    required this.status,
    this.transactionId,
    this.transaction,
    this.linkedSubscriptionId,
    this.errorReason,
    this.wasTier2Merged = false,
  });

  final String rawLogId;
  final RawLogStatus status;
  final String? transactionId;
  final ParsedTransaction? transaction;
  final String? linkedSubscriptionId;
  final String? errorReason;
  final bool wasTier2Merged;
}

/// Shared single-brain ingestion orchestrator (AGENTS.md Section 3).
/// Every non-manual capture channel hands a [RawInput] here; every attempt is
/// recorded in `raw_logs` and flows through Parser -> Deduplicator -> AutoCategorizer.
class IngestionPipeline {
  IngestionPipeline({
    required TingDatabase database,
    this.parser = const TransactionParser(),
    this.deduplicator = const Deduplicator(),
    this.categorizer = const AutoCategorizer(),
    this.subscriptionMatcher = const SubscriptionMatcher(),
    Uuid? uuid,
  })  : _db = database,
        _uuid = uuid ?? const Uuid();

  final TingDatabase _db;
  final TransactionParser parser;
  final Deduplicator deduplicator;
  final AutoCategorizer categorizer;
  final SubscriptionMatcher subscriptionMatcher;
  final Uuid _uuid;

  /// Processes a single [RawInput] end-to-end with mandatory `raw_logs` auditability.
  Future<IngestionResult> ingest(RawInput input) async {
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    final rawLogId = _uuid.v4();
    final normalizedSource = TransactionParser.normalizeSourceApp(
      input.sourceApp,
      input.rawText,
    );
    final rawHash = Deduplicator.computeRawHash(
      sourceApp: normalizedSource,
      rawText: input.rawText,
      timestamp: input.timestamp,
    );

    // 1. Always insert pending audit log first so no event is silently lost.
    await _db.insertRawLog(
      RawLogsCompanion.insert(
        id: rawLogId,
        sourceApp: normalizedSource,
        captureMethod: input.captureMethod.dbValue,
        rawText: input.rawText,
        externalRef: Value(input.externalRef),
        rawHash: rawHash,
        status: RawLogStatus.pending.dbValue,
        createdAt: nowMs,
      ),
    );

    return _processExistingRawLog(
      rawLogId: rawLogId,
      input: input,
      normalizedSource: normalizedSource,
      rawHash: rawHash,
      nowMs: nowMs,
    );
  }

  /// Re-runs the parser/dedup/categorizer pipeline on an existing failed [RawLog].
  Future<IngestionResult> reparseRawLog(RawLog log) async {
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    final input = RawInput(
      sourceApp: log.sourceApp,
      rawText: log.rawText,
      timestamp: DateTime.fromMillisecondsSinceEpoch(log.createdAt, isUtc: true)
          .toLocal(),
      captureMethod: CaptureMethod.fromDb(log.captureMethod),
      externalRef: log.externalRef,
    );
    return _processExistingRawLog(
      rawLogId: log.id,
      input: input,
      normalizedSource: log.sourceApp,
      rawHash: log.rawHash,
      nowMs: nowMs,
    );
  }

  /// Re-runs all currently `failed` logs and returns how many newly parsed.
  Future<int> reparseAllFailed() async {
    final failedLogs = await _db.getFailedRawLogs();
    var newlyParsed = 0;
    for (final log in failedLogs) {
      final result = await reparseRawLog(log);
      if (result.status == RawLogStatus.parsed) {
        newlyParsed++;
      }
    }
    return newlyParsed;
  }

  Future<IngestionResult> _processExistingRawLog({
    required String rawLogId,
    required RawInput input,
    required String normalizedSource,
    required String rawHash,
    required int nowMs,
  }) async {
    // 2. Tier-1 exact replay check (raw_hash or external_ref).
    final priorLog = await _db.findRawLogByHashOrExternalRef(
      rawHash: rawHash,
      externalRef: input.externalRef,
    );
    if (priorLog != null && priorLog.id != rawLogId) {
      await _db.updateRawLog(
        rawLogId,
        RawLogsCompanion(
          status: Value(RawLogStatus.duplicate.dbValue),
          transactionId: Value(priorLog.transactionId),
          errorReason: const Value('Exact duplicate replay'),
        ),
      );
      return IngestionResult(
        rawLogId: rawLogId,
        status: RawLogStatus.duplicate,
        transactionId: priorLog.transactionId,
      );
    }

    // 3. Deterministic pure-Dart parsing (including enabled user custom rules,
    //    active Base Currency context, and locally configured Account Owner profile).
    final customRulesRaw = await _db.getConfig(AppConfigKeys.customParserRules);
    final customRules = CustomParserRule.decodeList(customRulesRaw);
    final ownerName = (await _db.getConfig(AppConfigKeys.ownerName) ?? '').trim();
    final ownerAliases = OwnerProfile.decodeAliases(
      await _db.getConfig(AppConfigKeys.ownerNameAliases),
    );
    final ownerProfile = OwnerProfile(
      primaryName: ownerName,
      aliases: ownerAliases,
    );
    final baseCurrency = CurrencyRegistry.normalizeCode(
      await _db.getConfig(AppConfigKeys.baseCurrency),
    );
    final fxRates = await FxRateService(database: _db).loadRateTable();

    final outcome = parser.parse(
      input,
      customRules: customRules,
      ownerProfile: ownerProfile,
      defaultCurrency: baseCurrency,
    );
    switch (outcome) {
      case ParseIgnored(:final reason):
        await _db.updateRawLog(
          rawLogId,
          RawLogsCompanion(
            status: Value(RawLogStatus.ignored.dbValue),
            errorReason: Value(reason),
          ),
        );
        return IngestionResult(
          rawLogId: rawLogId,
          status: RawLogStatus.ignored,
          errorReason: reason,
        );

      case ParseFailed(:final reason):
        await _db.updateRawLog(
          rawLogId,
          RawLogsCompanion(
            status: Value(RawLogStatus.failed.dbValue),
            errorReason: Value(reason),
          ),
        );
        return IngestionResult(
          rawLogId: rawLogId,
          status: RawLogStatus.failed,
          errorReason: reason,
        );

      case ParseSuccess(:final transaction):
        // 4. Tier-2 cross-channel & cross-currency ±5 min deduplication.
        final txMs = transaction.timestamp.toUtc().millisecondsSinceEpoch;
        final windowMs = Deduplicator.crossChannelWindow.inMilliseconds;
        final nearbyRows = await _db.findTransactionsInTimeWindow(
          type: transaction.type.dbValue,
          minTimestampMs: txMs - windowMs,
          maxTimestampMs: txMs + windowMs,
        );
        final candidates = nearbyRows
            .map(
              (r) => DedupCandidate(
                id: r.id,
                amount: r.amount,
                currency: r.currency,
                settledAmount: r.settledAmount,
                settledCurrency: r.settledCurrency,
                type: TransactionType.fromDb(r.type),
                merchant: r.merchant,
                sourceApp: r.sourceApp,
                timestampMs: r.timestamp,
                rawHash: r.rawHash,
              ),
            )
            .toList();

        final tier2 = deduplicator.findTier2Match(
          incoming: transaction,
          windowCandidates: candidates,
          fxRates: fxRates,
          baseCurrency: baseCurrency,
        );

        if (tier2 != null) {
          if (tier2.hasEnrichment) {
            await _db.updateTransactionFields(
              tier2.existingTransactionId,
              TransactionsCompanion(
                sourceApp: tier2.enrichedSourceApp != null
                    ? Value(tier2.enrichedSourceApp!)
                    : const Value.absent(),
                merchant: tier2.enrichedMerchant != null
                    ? Value(tier2.enrichedMerchant!)
                    : const Value.absent(),
                amount: tier2.enrichedAmount != null
                    ? Value(tier2.enrichedAmount!)
                    : const Value.absent(),
                currency: tier2.enrichedCurrency != null
                    ? Value(tier2.enrichedCurrency!)
                    : const Value.absent(),
                settledAmount: tier2.enrichedSettledAmount != null
                    ? Value(tier2.enrichedSettledAmount!)
                    : const Value.absent(),
                settledCurrency: tier2.enrichedSettledCurrency != null
                    ? Value(tier2.enrichedSettledCurrency!)
                    : const Value.absent(),
                updatedAt: Value(nowMs),
              ),
            );
          }

          await _db.updateRawLog(
            rawLogId,
            RawLogsCompanion(
              status: Value(RawLogStatus.duplicate.dbValue),
              transactionId: Value(tier2.existingTransactionId),
              errorReason: Value(
                tier2.isCrossCurrencyMerge
                    ? 'Merged cross-currency duplicate'
                    : 'Merged with nearby transaction',
              ),
            ),
          );
          return IngestionResult(
            rawLogId: rawLogId,
            status: RawLogStatus.duplicate,
            transactionId: tier2.existingTransactionId,
            wasTier2Merged: true,
          );
        }

        // 5. Auto-categorization against user/default keyword rules (type-aware).
        final ruleRows = await _db.getAllCategoryRules();
        final categoryRows = await _db.getAllCategories();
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

        final match = categorizer.match(
          merchant: transaction.merchant,
          rawText: input.rawText,
          rules: specs,
          transactionType: transaction.type,
          categoryTypesById: categoryTypesById,
        );

        final fallbackCategoryId = transaction.type == TransactionType.income
            ? DefaultCategoryIds.income
            : DefaultCategoryIds.transferOther;
        var resolvedCategoryId = match?.categoryId ?? fallbackCategoryId;

        // 5b. Auto-match active subscriptions (±10% amount, ±5d due window)
        // and auto-advance `next_billing_date` by one billing cycle (PRD 5.4).
        SubscriptionSpec? matchedSub;
        if (transaction.type == TransactionType.expense) {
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
            amount: transaction.amount,
            currency: transaction.currency,
            fxRates: fxRates,
            type: transaction.type,
            merchant: transaction.merchant,
            rawText: input.rawText,
            timestamp: transaction.timestamp,
            activeSubscriptions: subSpecs,
          );
          if (matchedSub != null &&
              match == null &&
              matchedSub.categoryId != null) {
            resolvedCategoryId = matchedSub.categoryId!;
          }
        }

        // 6. Insert transaction, advance matched subscription, and mark raw_log parsed atomically.
        final txId = _uuid.v4();
        await _db.transaction(() async {
          await _db.insertTransaction(
            TransactionsCompanion.insert(
              id: txId,
              amount: transaction.amount,
              currency: Value(transaction.currency),
              type: transaction.type.dbValue,
              merchant: transaction.merchant,
              categoryId: Value(resolvedCategoryId),
              subscriptionId: Value(matchedSub?.id),
              sourceApp: transaction.sourceApp,
              captureMethod: input.captureMethod.dbValue,
              timestamp: txMs,
              rawHash: Value(rawHash),
              isAutoCategorized: Value(match != null || matchedSub != null),
              createdAt: nowMs,
              updatedAt: nowMs,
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
          await _db.updateRawLog(
            rawLogId,
            RawLogsCompanion(
              status: Value(RawLogStatus.parsed.dbValue),
              transactionId: Value(txId),
              errorReason: const Value(null),
            ),
          );
        });

        return IngestionResult(
          rawLogId: rawLogId,
          status: RawLogStatus.parsed,
          transactionId: txId,
          transaction: transaction,
          linkedSubscriptionId: matchedSub?.id,
        );
    }
  }
}

final ingestionPipelineProvider = Provider<IngestionPipeline>((ref) {
  return IngestionPipeline(database: ref.watch(databaseProvider));
});
