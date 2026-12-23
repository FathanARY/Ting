import 'package:drift/drift.dart';

/// Canonical Drift table definitions matching docs/PRD.md Section 7 (Schema v2).
/// All monetary values are integer minor units (`IntColumn`, zero floats).
/// All timestamps are UTC epoch milliseconds (`IntColumn`).

@TableIndex(name: 'idx_transactions_timestamp', columns: {#timestamp})
@TableIndex(
  name: 'idx_transactions_dedup_window',
  columns: {#amount, #type, #timestamp},
)
@TableIndex(
  name: 'idx_transactions_type_timestamp',
  columns: {#type, #timestamp},
)
@TableIndex(name: 'idx_transactions_raw_hash', columns: {#rawHash})
class Transactions extends Table {
  TextColumn get id => text()();
  IntColumn get amount => integer()();
  TextColumn get currency => text().withDefault(const Constant('IDR'))();
  IntColumn get settledAmount => integer().nullable()();
  TextColumn get settledCurrency => text().nullable()();
  TextColumn get type => text()(); // 'expense' | 'income'
  TextColumn get merchant => text()();
  TextColumn get note => text().nullable()();
  TextColumn get categoryId =>
      text().nullable().references(Categories, #id, onDelete: KeyAction.setNull)();
  TextColumn get subscriptionId => text()
      .nullable()
      .references(Subscriptions, #id, onDelete: KeyAction.setNull)();
  TextColumn get sourceApp => text()();
  TextColumn get captureMethod => text()();
  IntColumn get timestamp => integer()(); // UTC epoch ms
  TextColumn get rawHash => text().nullable()();
  BoolColumn get isAutoCategorized =>
      boolean().withDefault(const Constant(false))();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<String> get customConstraints => const ['CHECK (amount > 0)'];
}

class Subscriptions extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  IntColumn get amount => integer()();
  TextColumn get currency => text().withDefault(const Constant('IDR'))();
  TextColumn get billingCycle => text()(); // 'weekly' | 'monthly' | 'yearly'
  IntColumn get nextBillingDate => integer()();
  IntColumn get reminderDaysBefore =>
      integer().withDefault(const Constant(3))();
  TextColumn get matchKeyword => text().nullable()();
  TextColumn get categoryId =>
      text().nullable().references(Categories, #id, onDelete: KeyAction.setNull)();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  IntColumn get lastRemindedAt => integer().nullable()();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<String> get customConstraints => const ['CHECK (amount > 0)'];
}

@TableIndex(name: 'idx_raw_logs_raw_hash', columns: {#rawHash})
@TableIndex(name: 'idx_raw_logs_external_ref', columns: {#externalRef})
@TableIndex(name: 'idx_raw_logs_status', columns: {#status, #createdAt})
class RawLogs extends Table {
  TextColumn get id => text()();
  TextColumn get sourceApp => text()();
  TextColumn get captureMethod => text()();
  TextColumn get rawText => text()();
  TextColumn get externalRef => text().nullable()();
  TextColumn get rawHash => text()();
  TextColumn get status => text()(); // pending|parsed|failed|ignored|duplicate
  TextColumn get errorReason => text().nullable()();
  TextColumn get transactionId => text()
      .nullable()
      .references(Transactions, #id, onDelete: KeyAction.setNull)();
  IntColumn get createdAt => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

class Categories extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get type => text()(); // 'expense' | 'income'
  TextColumn get icon => text()();
  TextColumn get colorHex => text()();
  BoolColumn get isDefault => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

class CategoryRules extends Table {
  TextColumn get id => text()();
  TextColumn get categoryId =>
      text().references(Categories, #id, onDelete: KeyAction.cascade)();
  TextColumn get pattern => text()();
  BoolColumn get isRegex => boolean().withDefault(const Constant(false))();
  IntColumn get priority => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}

class AppConfigs extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column> get primaryKey => {key};
}
