import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

import 'default_seeds.dart';
import 'tables.dart';

part 'ting_database.g.dart';

/// Primary local-first SQLite database for Ting (Drift).
@DriftDatabase(
  tables: [
    Transactions,
    Subscriptions,
    RawLogs,
    Categories,
    CategoryRules,
    AppConfigs,
  ],
)
class TingDatabase extends _$TingDatabase {
  TingDatabase([QueryExecutor? executor])
      : super(executor ?? _openConnection());

  @override
  int get schemaVersion => 2;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) async {
          await m.createAll();
          await seedDefaults();
        },
        onUpgrade: (m, from, to) async {
          if (from < 2) {
            await m.addColumn(transactions, transactions.currency);
            await m.addColumn(transactions, transactions.settledAmount);
            await m.addColumn(transactions, transactions.settledCurrency);
            await m.addColumn(subscriptions, subscriptions.currency);
            await m.createIndex(idxTransactionsTypeTimestamp);

            final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
            final legacyBudget =
                (await getConfig(AppConfigKeys.monthlyBudgetIdr)) ?? '0';
            await batch((b) {
              b.insertAll(
                appConfigs,
                [
                  AppConfigsCompanion.insert(
                    key: AppConfigKeys.baseCurrency,
                    value: 'IDR',
                    updatedAt: nowMs,
                  ),
                  AppConfigsCompanion.insert(
                    key: AppConfigKeys.monthlyBudgetAmount,
                    value: legacyBudget,
                    updatedAt: nowMs,
                  ),
                  AppConfigsCompanion.insert(
                    key: AppConfigKeys.monthlyBudgetCurrency,
                    value: 'IDR',
                    updatedAt: nowMs,
                  ),
                  AppConfigsCompanion.insert(
                    key: AppConfigKeys.fxAutoRefreshEnabled,
                    value: 'false',
                    updatedAt: nowMs,
                  ),
                ],
                mode: InsertMode.insertOrIgnore,
              );
            });
          }
        },
        beforeOpen: (details) async {
          await customStatement('PRAGMA foreign_keys = ON');
        },
      );

  static QueryExecutor _openConnection() {
    return driftDatabase(name: 'ting_ledger');
  }

  /// Idempotently seeds Indonesian default categories, keyword rules, and base configs.
  Future<void> seedDefaults() async {
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    await batch((b) {
      b.insertAll(
        categories,
        DefaultSeeds.categories(),
        mode: InsertMode.insertOrIgnore,
      );
      b.insertAll(
        categoryRules,
        DefaultSeeds.categoryRules(),
        mode: InsertMode.insertOrIgnore,
      );
      b.insertAll(
        appConfigs,
        DefaultSeeds.configs(nowMs),
        mode: InsertMode.insertOrIgnore,
      );
    });
  }

  // ---------------------------------------------------------------------------
  // Transactions queries
  // ---------------------------------------------------------------------------

  Stream<List<Transaction>> watchTransactionsInRange(
    int startMs,
    int endMs,
  ) {
    return (select(transactions)
          ..where(
            (t) =>
                t.timestamp.isBiggerOrEqualValue(startMs) &
                t.timestamp.isSmallerThanValue(endMs),
          )
          ..orderBy([(t) => OrderingTerm.desc(t.timestamp)]))
        .watch();
  }

  Stream<List<Transaction>> watchAllTransactions() {
    return (select(transactions)
          ..orderBy([(t) => OrderingTerm.desc(t.timestamp)]))
        .watch();
  }

  Future<Transaction?> getTransactionById(String id) {
    return (select(transactions)..where((t) => t.id.equals(id)))
        .getSingleOrNull();
  }

  Future<List<Transaction>> findTransactionsInDedupWindow({
    required int amount,
    required String type,
    required int minTimestampMs,
    required int maxTimestampMs,
  }) {
    return (select(transactions)
          ..where(
            (t) =>
                t.amount.equals(amount) &
                t.type.equals(type) &
                t.timestamp.isBiggerOrEqualValue(minTimestampMs) &
                t.timestamp.isSmallerOrEqualValue(maxTimestampMs),
          )
          ..orderBy([(t) => OrderingTerm.asc(t.timestamp)]))
        .get();
  }

  /// Queries all transactions matching [type] within `[minTimestampMs, maxTimestampMs]`
  /// for both same-currency and cross-currency Tier-2 deduplication.
  Future<List<Transaction>> findTransactionsInTimeWindow({
    required String type,
    required int minTimestampMs,
    required int maxTimestampMs,
  }) {
    return (select(transactions)
          ..where(
            (t) =>
                t.type.equals(type) &
                t.timestamp.isBiggerOrEqualValue(minTimestampMs) &
                t.timestamp.isSmallerOrEqualValue(maxTimestampMs),
          )
          ..orderBy([(t) => OrderingTerm.asc(t.timestamp)]))
        .get();
  }

  Future<Transaction?> findTransactionByRawHash(String rawHash) {
    return (select(transactions)..where((t) => t.rawHash.equals(rawHash)))
        .getSingleOrNull();
  }

  Future<void> insertTransaction(TransactionsCompanion entry) {
    return into(transactions).insert(entry);
  }

  Future<int> updateTransactionFields(
    String id,
    TransactionsCompanion companion,
  ) {
    return (update(transactions)..where((t) => t.id.equals(id)))
        .write(companion);
  }

  Future<int> deleteTransactionById(String id) {
    return (delete(transactions)..where((t) => t.id.equals(id))).go();
  }

  Future<void> clearTransactionsAndLogs() async {
    await transaction(() async {
      await delete(rawLogs).go();
      await delete(transactions).go();
    });
  }

  // ---------------------------------------------------------------------------
  // RawLogs queries
  // ---------------------------------------------------------------------------

  Stream<List<RawLog>> watchRawLogs({String? status}) {
    final query = select(rawLogs)
      ..orderBy([(r) => OrderingTerm.desc(r.createdAt)]);
    if (status != null) {
      query.where((r) => r.status.equals(status));
    }
    return query.watch();
  }

  Stream<int> watchFailedRawLogCount() {
    final countExp = rawLogs.id.count();
    final query = selectOnly(rawLogs)
      ..addColumns([countExp])
      ..where(rawLogs.status.equals('failed'));
    return query.watchSingle().map((row) => row.read(countExp) ?? 0);
  }

  Future<RawLog?> findRawLogByHashOrExternalRef({
    required String rawHash,
    String? externalRef,
  }) async {
    if (externalRef != null && externalRef.isNotEmpty) {
      final byRef = await (select(rawLogs)
            ..where(
              (r) =>
                  r.externalRef.equals(externalRef) &
                  r.status.isIn(const ['parsed', 'duplicate']),
            )
            ..limit(1))
          .getSingleOrNull();
      if (byRef != null) return byRef;
    }
    return (select(rawLogs)
          ..where(
            (r) =>
                r.rawHash.equals(rawHash) &
                r.status.isIn(const ['parsed', 'duplicate']),
          )
          ..limit(1))
        .getSingleOrNull();
  }

  Future<RawLog?> findRawLogForTransaction(String transactionId) {
    return (select(rawLogs)
          ..where((r) => r.transactionId.equals(transactionId))
          ..orderBy([(r) => OrderingTerm.asc(r.createdAt)])
          ..limit(1))
        .getSingleOrNull();
  }

  Future<List<RawLog>> getFailedRawLogs() {
    return (select(rawLogs)
          ..where((r) => r.status.equals('failed'))
          ..orderBy([(r) => OrderingTerm.asc(r.createdAt)]))
        .get();
  }

  Future<void> insertRawLog(RawLogsCompanion entry) {
    return into(rawLogs).insert(entry);
  }

  Future<int> updateRawLog(String id, RawLogsCompanion companion) {
    return (update(rawLogs)..where((r) => r.id.equals(id))).write(companion);
  }

  // ---------------------------------------------------------------------------
  // Categories & Rules queries
  // ---------------------------------------------------------------------------

  Stream<List<Category>> watchCategories() {
    return (select(categories)
          ..orderBy([
            (c) => OrderingTerm.desc(c.isDefault),
            (c) => OrderingTerm.asc(c.name),
          ]))
        .watch();
  }

  Future<List<Category>> getAllCategories() {
    return select(categories).get();
  }

  Future<void> upsertCategory(CategoriesCompanion entry) {
    return into(categories).insertOnConflictUpdate(entry);
  }

  Future<int> deleteCategoryById(String id) {
    return (delete(categories)
          ..where((c) => c.id.equals(id) & c.isDefault.equals(false)))
        .go();
  }

  Stream<List<CategoryRule>> watchCategoryRules() {
    return (select(categoryRules)
          ..orderBy([
            (r) => OrderingTerm.desc(r.priority),
            (r) => OrderingTerm.asc(r.pattern),
          ]))
        .watch();
  }

  Future<List<CategoryRule>> getAllCategoryRules() {
    return (select(categoryRules)
          ..orderBy([
            (r) => OrderingTerm.desc(r.priority),
            (r) => OrderingTerm.asc(r.pattern),
          ]))
        .get();
  }

  Future<void> upsertCategoryRule(CategoryRulesCompanion entry) {
    return into(categoryRules).insertOnConflictUpdate(entry);
  }

  Future<int> deleteCategoryRuleById(String id) {
    return (delete(categoryRules)..where((r) => r.id.equals(id))).go();
  }

  // ---------------------------------------------------------------------------
  // Subscriptions queries
  // ---------------------------------------------------------------------------

  Stream<List<Subscription>> watchAllSubscriptions() {
    return (select(subscriptions)
          ..orderBy([
            (s) => OrderingTerm.desc(s.isActive),
            (s) => OrderingTerm.asc(s.nextBillingDate),
          ]))
        .watch();
  }

  Future<List<Subscription>> getActiveSubscriptions() {
    return (select(subscriptions)
          ..where((s) => s.isActive.equals(true))
          ..orderBy([(s) => OrderingTerm.asc(s.nextBillingDate)]))
        .get();
  }

  Future<Subscription?> getSubscriptionById(String id) {
    return (select(subscriptions)..where((s) => s.id.equals(id)))
        .getSingleOrNull();
  }

  Future<void> upsertSubscription(SubscriptionsCompanion entry) {
    return into(subscriptions).insertOnConflictUpdate(entry);
  }

  Future<int> updateSubscriptionFields(
    String id,
    SubscriptionsCompanion companion,
  ) {
    return (update(subscriptions)..where((s) => s.id.equals(id)))
        .write(companion);
  }

  Future<int> deleteSubscriptionById(String id) async {
    return transaction(() async {
      await (update(transactions)..where((t) => t.subscriptionId.equals(id)))
          .write(const TransactionsCompanion(subscriptionId: Value(null)));
      return (delete(subscriptions)..where((s) => s.id.equals(id))).go();
    });
  }

  Future<List<Transaction>> getAllTransactions() {
    return (select(transactions)
          ..orderBy([(t) => OrderingTerm.desc(t.timestamp)]))
        .get();
  }

  Future<List<Subscription>> getAllSubscriptions() {
    return (select(subscriptions)
          ..orderBy([(s) => OrderingTerm.asc(s.nextBillingDate)]))
        .get();
  }

  Future<List<RawLog>> getAllRawLogs() {
    return (select(rawLogs)..orderBy([(r) => OrderingTerm.desc(r.createdAt)]))
        .get();
  }

  Future<List<AppConfig>> getAllConfigs() {
    return select(appConfigs).get();
  }

  Future<void> clearAllUserDataForRestore() async {
    await delete(rawLogs).go();
    await delete(transactions).go();
    await delete(subscriptions).go();
    await delete(categoryRules).go();
    await delete(categories).go();
  }

  // ---------------------------------------------------------------------------
  // App Configs queries
  // ---------------------------------------------------------------------------

  Stream<String?> watchConfig(String key) {
    return (select(appConfigs)..where((c) => c.key.equals(key)))
        .watchSingleOrNull()
        .map((row) => row?.value);
  }

  Future<String?> getConfig(String key) async {
    final row = await (select(appConfigs)..where((c) => c.key.equals(key)))
        .getSingleOrNull();
    return row?.value;
  }

  Future<void> setConfig(String key, String value) {
    return into(appConfigs).insertOnConflictUpdate(
      AppConfigsCompanion.insert(
        key: key,
        value: value,
        updatedAt: DateTime.now().toUtc().millisecondsSinceEpoch,
      ),
    );
  }
}
