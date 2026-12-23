import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../database/database_provider.dart';
import '../database/default_seeds.dart';
import '../database/ting_database.dart';
import '../models/currency.dart';
import '../models/domain_enums.dart';
import '../parser/subscription_matcher.dart';
import 'fx_rate_service.dart';
import 'xlsx_exporter.dart';

enum BackupRestoreMode { replace, merge }

/// Preview metadata parsed from a local Ting backup file before committing restore.
class BackupPreview {
  const BackupPreview({
    required this.schemaVersion,
    required this.exportedAt,
    required this.transactionCount,
    required this.subscriptionCount,
    required this.categoryCount,
    required this.ruleCount,
    required this.rawLogCount,
  });

  final int schemaVersion;
  final String exportedAt;
  final int transactionCount;
  final int subscriptionCount;
  final int categoryCount;
  final int ruleCount;
  final int rawLogCount;
}

/// Summary returned after restoring a backup into Drift SQLite.
class BackupRestoreSummary {
  const BackupRestoreSummary({
    required this.mode,
    required this.transactions,
    required this.subscriptions,
    required this.categories,
    required this.rules,
    required this.rawLogs,
  });

  final BackupRestoreMode mode;
  final int transactions;
  final int subscriptions;
  final int categories;
  final int rules;
  final int rawLogs;
}

/// Thin platform file save/share/open bridge (Android SAF/FileProvider & iOS DocumentPicker/Share).
abstract class BackupFilePlatformHelper {
  Future<bool> saveExportFile({
    required Uint8List bytes,
    required String fileName,
    required String mimeType,
  });

  Future<bool> shareExportFile({
    required Uint8List bytes,
    required String fileName,
    required String mimeType,
  });

  Future<String?> pickBackupFileText();
}

class MethodChannelBackupFileHelper implements BackupFilePlatformHelper {
  MethodChannelBackupFileHelper([MethodChannel? channel])
      : _channel = channel ?? const MethodChannel('com.ting.app/platform');

  final MethodChannel _channel;

  bool get _isMobile =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  @override
  Future<bool> saveExportFile({
    required Uint8List bytes,
    required String fileName,
    required String mimeType,
  }) async {
    if (!_isMobile) return false;
    try {
      return await _channel.invokeMethod<bool>('saveExportFile', {
            'bytes': bytes,
            'fileName': fileName,
            'mimeType': mimeType,
          }) ??
          false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<bool> shareExportFile({
    required Uint8List bytes,
    required String fileName,
    required String mimeType,
  }) async {
    if (!_isMobile) return false;
    try {
      return await _channel.invokeMethod<bool>('shareExportFile', {
            'bytes': bytes,
            'fileName': fileName,
            'mimeType': mimeType,
          }) ??
          false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<String?> pickBackupFileText() async {
    if (!_isMobile) return null;
    try {
      return await _channel.invokeMethod<String>('pickBackupFile');
    } on MissingPluginException {
      return null;
    }
  }
}

/// Local-first lossless backup/restore and Excel (`.xlsx`) export service (PRD F6).
/// Explicitly excludes OAuth tokens & IMAP passwords (stored only in `flutter_secure_storage`).
class BackupExportService {
  BackupExportService({
    required TingDatabase database,
    required this.fileHelper,
  }) : _db = database;

  final TingDatabase _db;
  final BackupFilePlatformHelper fileHelper;

  static const int currentBackupSchemaVersion = 2;
  static const String xlsxMimeType =
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
  static const String backupMimeType = 'application/json';

  /// Only non-secret app preferences & allowlists are included in local backups.
  static const Set<String> safeExportableConfigKeys = {
    AppConfigKeys.baseCurrency,
    AppConfigKeys.monthlyBudgetAmount,
    AppConfigKeys.monthlyBudgetCurrency,
    AppConfigKeys.monthlyBudgetIdr,
    AppConfigKeys.fxRatesJson,
    AppConfigKeys.fxManualOverridesJson,
    AppConfigKeys.fxAutoRefreshEnabled,
    AppConfigKeys.fxLastSyncAt,
    AppConfigKeys.themeMode,
    AppConfigKeys.reminderTime,
    AppConfigKeys.transactionAlertsEnabled,
    AppConfigKeys.androidPkgWhitelist,
    AppConfigKeys.androidCustomApps,
    AppConfigKeys.emailSenderWhitelist,
    AppConfigKeys.emailSyncIntervalMinutes,
    AppConfigKeys.customParserRules,
    AppConfigKeys.ownerName,
    AppConfigKeys.ownerNameAliases,
    AppConfigKeys.ownerNamePrompted,
  };

  /// Builds an Excel `.xlsx` workbook for either all transactions or a specific month.
  Future<({Uint8List bytes, String fileName, int rowCount})>
      buildTransactionsExcel({DateTime? month}) async {
    final allTxs = await _db.getAllTransactions();
    final categories = await _db.getAllCategories();
    final subs = await _db.getActiveSubscriptions();
    final baseCurrency = CurrencyRegistry.normalizeCode(
      await _db.getConfig(AppConfigKeys.baseCurrency),
    );
    final fxRates = await FxRateService(database: _db).loadRateTable();
    final catsById = {for (final c in categories) c.id: c.name};

    final filtered = month == null
        ? allTxs
        : allTxs.where((tx) {
            final local = DateTime.fromMillisecondsSinceEpoch(
              tx.timestamp,
              isUtc: true,
            ).toLocal();
            return local.year == month.year && local.month == month.month;
          }).toList();

    var totalExpense = 0;
    var totalIncome = 0;
    final xlsxRows = <XlsxTransactionRow>[];

    for (final tx in filtered) {
      final local = DateTime.fromMillisecondsSinceEpoch(
        tx.timestamp,
        isUtc: true,
      ).toLocal();
      final isExpense = tx.type == TransactionType.expense.dbValue;
      final baseMinor = fxRates.effectiveAmountIn(
        amountMinor: tx.amount,
        currency: tx.currency,
        targetCurrency: baseCurrency,
        settledAmount: tx.settledAmount,
        settledCurrency: tx.settledCurrency,
      );
      if (isExpense) {
        totalExpense += baseMinor;
      } else {
        totalIncome += baseMinor;
      }
      final method = CaptureMethod.fromDb(tx.captureMethod);
      xlsxRows.add(
        XlsxTransactionRow(
          dateLabel: DateFormat('yyyy-MM-dd').format(local),
          timeLabel: DateFormat('HH:mm').format(local),
          typeLabel: isExpense ? 'Expense' : 'Income',
          merchant: tx.merchant,
          amountMinor: tx.amount,
          currency: CurrencyRegistry.normalizeCode(tx.currency),
          amountBaseMinor: baseMinor,
          isExpense: isExpense,
          categoryName: catsById[tx.categoryId] ?? 'Uncategorized',
          sourceApp: tx.sourceApp,
          captureLabel: method.label,
          note: tx.note ?? '',
        ),
      );
    }

    final monthlySubs = SubscriptionMatcher.totalMonthlyFixedCostInCurrency(
      subs.map(
        (s) => SubscriptionSpec(
          id: s.id,
          name: s.name,
          amount: s.amount,
          currency: s.currency,
          billingCycle: BillingCycle.fromDb(s.billingCycle),
          nextBillingDateMs: s.nextBillingDate,
          reminderDaysBefore: s.reminderDaysBefore,
          isActive: s.isActive,
        ),
      ),
      targetCurrency: baseCurrency,
      fxRates: fxRates,
    );

    final now = DateTime.now();
    final periodLabel = month == null
        ? 'All Transactions'
        : DateFormat('MMMM yyyy').format(month);
    final suffix = month == null
        ? DateFormat('yyyy-MM-dd').format(now)
        : DateFormat('yyyy-MM').format(month);

    final bytes = XlsxExporter.buildTransactionsWorkbook(
      rows: xlsxRows,
      periodLabel: periodLabel,
      totalExpenseBaseMinor: totalExpense,
      totalIncomeBaseMinor: totalIncome,
      monthlySubscriptionsBaseMinor: monthlySubs,
      exportedAtLabel: DateFormat('yyyy-MM-dd HH:mm').format(now),
      baseCurrency: baseCurrency,
    );

    return (
      bytes: bytes,
      fileName: 'ting_transactions_$suffix.xlsx',
      rowCount: xlsxRows.length,
    );
  }

  /// Serializes the full local SQLite ledger (excluding any secrets) into a
  /// versioned lossless backup snapshot.
  Future<({Uint8List bytes, String fileName, BackupPreview preview})>
      buildFullBackup() async {
    final categories = await _db.getAllCategories();
    final rules = await _db.getAllCategoryRules();
    final subs = await _db.getAllSubscriptions();
    final txs = await _db.getAllTransactions();
    final logs = await _db.getAllRawLogs();
    final configs = (await _db.getAllConfigs())
        .where((c) => safeExportableConfigKeys.contains(c.key))
        .toList();

    final now = DateTime.now();
    final exportedAt = now.toUtc().toIso8601String();

    final payload = <String, dynamic>{
      'app': 'Ting',
      'schemaVersion': currentBackupSchemaVersion,
      'exportedAt': exportedAt,
      'categories': categories
          .map(
            (c) => {
              'id': c.id,
              'name': c.name,
              'type': c.type,
              'icon': c.icon,
              'colorHex': c.colorHex,
              'isDefault': c.isDefault,
            },
          )
          .toList(),
      'categoryRules': rules
          .map(
            (r) => {
              'id': r.id,
              'categoryId': r.categoryId,
              'pattern': r.pattern,
              'isRegex': r.isRegex,
              'priority': r.priority,
            },
          )
          .toList(),
      'subscriptions': subs
          .map(
            (s) => {
              'id': s.id,
              'name': s.name,
              'amount': s.amount,
              'currency': s.currency,
              'billingCycle': s.billingCycle,
              'nextBillingDate': s.nextBillingDate,
              'reminderDaysBefore': s.reminderDaysBefore,
              'matchKeyword': s.matchKeyword,
              'categoryId': s.categoryId,
              'isActive': s.isActive,
              'lastRemindedAt': s.lastRemindedAt,
              'createdAt': s.createdAt,
              'updatedAt': s.updatedAt,
            },
          )
          .toList(),
      'transactions': txs
          .map(
            (t) => {
              'id': t.id,
              'amount': t.amount,
              'currency': t.currency,
              'settledAmount': t.settledAmount,
              'settledCurrency': t.settledCurrency,
              'type': t.type,
              'merchant': t.merchant,
              'note': t.note,
              'categoryId': t.categoryId,
              'subscriptionId': t.subscriptionId,
              'sourceApp': t.sourceApp,
              'captureMethod': t.captureMethod,
              'timestamp': t.timestamp,
              'rawHash': t.rawHash,
              'isAutoCategorized': t.isAutoCategorized,
              'createdAt': t.createdAt,
              'updatedAt': t.updatedAt,
            },
          )
          .toList(),
      'rawLogs': logs
          .map(
            (l) => {
              'id': l.id,
              'sourceApp': l.sourceApp,
              'captureMethod': l.captureMethod,
              'rawText': l.rawText,
              'externalRef': l.externalRef,
              'rawHash': l.rawHash,
              'status': l.status,
              'errorReason': l.errorReason,
              'transactionId': l.transactionId,
              'createdAt': l.createdAt,
            },
          )
          .toList(),
      'configs': configs
          .map(
            (cfg) => {
              'key': cfg.key,
              'value': cfg.value,
              'updatedAt': cfg.updatedAt,
            },
          )
          .toList(),
    };

    final encoded = const JsonEncoder.withIndent('  ').convert(payload);
    final bytes = Uint8List.fromList(utf8.encode(encoded));
    final stamp = DateFormat('yyyy-MM-dd').format(now);
    return (
      bytes: bytes,
      fileName: 'ting_backup_$stamp.json',
      preview: BackupPreview(
        schemaVersion: currentBackupSchemaVersion,
        exportedAt: exportedAt,
        transactionCount: txs.length,
        subscriptionCount: subs.length,
        categoryCount: categories.length,
        ruleCount: rules.length,
        rawLogCount: logs.length,
      ),
    );
  }

  /// Validates and summarizes a backup file without touching the local database.
  BackupPreview inspectBackupJson(String rawContent) {
    final map = _decodeAndValidateRoot(rawContent);
    return BackupPreview(
      schemaVersion: (map['schemaVersion'] as num).toInt(),
      exportedAt: (map['exportedAt'] as String? ?? '').trim(),
      transactionCount: (map['transactions'] as List).length,
      subscriptionCount: (map['subscriptions'] as List).length,
      categoryCount: (map['categories'] as List).length,
      ruleCount: (map['categoryRules'] as List).length,
      rawLogCount: (map['rawLogs'] as List? ?? const []).length,
    );
  }

  /// Atomically restores a validated Ting backup in either [BackupRestoreMode.replace]
  /// or [BackupRestoreMode.merge] mode.
  Future<BackupRestoreSummary> restoreBackupJson(
    String rawContent, {
    required BackupRestoreMode mode,
  }) async {
    final map = _decodeAndValidateRoot(rawContent);
    final rawCategories = (map['categories'] as List).cast<Map<String, dynamic>>();
    final rawRules = (map['categoryRules'] as List).cast<Map<String, dynamic>>();
    final rawSubs = (map['subscriptions'] as List).cast<Map<String, dynamic>>();
    final rawTxs = (map['transactions'] as List).cast<Map<String, dynamic>>();
    final rawLogs =
        (map['rawLogs'] as List? ?? const []).cast<Map<String, dynamic>>();
    final rawConfigs =
        (map['configs'] as List? ?? const []).cast<Map<String, dynamic>>();

    final insertMode = mode == BackupRestoreMode.replace
        ? InsertMode.insertOrReplace
        : InsertMode.insertOrIgnore;

    await _db.transaction(() async {
      if (mode == BackupRestoreMode.replace) {
        await _db.clearAllUserDataForRestore();
      }

      // 1. Categories (plus seed core defaults if backup missed any fallback ID)
      final catIds = <String>{};
      for (final c in rawCategories) {
        final id = _reqString(c, 'id');
        catIds.add(id);
        await _db.into(_db.categories).insert(
              CategoriesCompanion.insert(
                id: id,
                name: _reqString(c, 'name'),
                type: _reqString(c, 'type'),
                icon: (c['icon'] as String? ?? 'tag').trim(),
                colorHex: (c['colorHex'] as String? ?? '#94A3B8').trim(),
                isDefault: Value(c['isDefault'] as bool? ?? false),
              ),
              mode: insertMode,
            );
      }
      await _db.seedDefaults();
      for (final c in await _db.getAllCategories()) {
        catIds.add(c.id);
      }

      // 2. Category Rules
      for (final r in rawRules) {
        final catId = _reqString(r, 'categoryId');
        if (!catIds.contains(catId)) continue;
        await _db.into(_db.categoryRules).insert(
              CategoryRulesCompanion.insert(
                id: _reqString(r, 'id'),
                categoryId: catId,
                pattern: _reqString(r, 'pattern'),
                isRegex: Value(r['isRegex'] as bool? ?? false),
                priority: Value((r['priority'] as num?)?.toInt() ?? 0),
              ),
              mode: insertMode,
            );
      }

      // 3. Subscriptions (v1 backups auto-default missing currency to IDR)
      final subIds = <String>{};
      for (final s in rawSubs) {
        final id = _reqString(s, 'id');
        final amount = _reqPositiveInt(s, 'amount');
        final currency = CurrencyRegistry.normalizeCode(s['currency'] as String?);
        final catId = s['categoryId'] as String?;
        subIds.add(id);
        await _db.into(_db.subscriptions).insert(
              SubscriptionsCompanion.insert(
                id: id,
                name: _reqString(s, 'name'),
                amount: amount,
                currency: Value(currency),
                billingCycle: _reqString(s, 'billingCycle'),
                nextBillingDate: _reqInt(s, 'nextBillingDate'),
                reminderDaysBefore:
                    Value((s['reminderDaysBefore'] as num?)?.toInt() ?? 3),
                matchKeyword: Value(s['matchKeyword'] as String?),
                categoryId: Value(
                  catId != null && catIds.contains(catId) ? catId : null,
                ),
                isActive: Value(s['isActive'] as bool? ?? true),
                lastRemindedAt: Value((s['lastRemindedAt'] as num?)?.toInt()),
                createdAt: _reqInt(s, 'createdAt'),
                updatedAt: _reqInt(s, 'updatedAt'),
              ),
              mode: insertMode,
            );
      }
      for (final s in await _db.getAllSubscriptions()) {
        subIds.add(s.id);
      }

      // 4. Transactions (v1 backups auto-default missing currency to IDR)
      final txIds = <String>{};
      for (final t in rawTxs) {
        final id = _reqString(t, 'id');
        final amount = _reqPositiveInt(t, 'amount');
        final currency = CurrencyRegistry.normalizeCode(t['currency'] as String?);
        final rawSettledAmt = (t['settledAmount'] as num?)?.toInt();
        final rawSettledCurr = t['settledCurrency'] as String?;
        final settledAmount =
            (rawSettledAmt != null && rawSettledAmt > 0) ? rawSettledAmt : null;
        final settledCurrency = settledAmount != null &&
                rawSettledCurr != null &&
                rawSettledCurr.trim().isNotEmpty
            ? CurrencyRegistry.normalizeCode(rawSettledCurr)
            : null;
        final catId = t['categoryId'] as String?;
        final subId = t['subscriptionId'] as String?;
        txIds.add(id);
        await _db.into(_db.transactions).insert(
              TransactionsCompanion.insert(
                id: id,
                amount: amount,
                currency: Value(currency),
                settledAmount: Value(settledAmount),
                settledCurrency: Value(settledCurrency),
                type: _reqString(t, 'type'),
                merchant: _reqString(t, 'merchant'),
                note: Value(t['note'] as String?),
                categoryId: Value(
                  catId != null && catIds.contains(catId) ? catId : null,
                ),
                subscriptionId: Value(
                  subId != null && subIds.contains(subId) ? subId : null,
                ),
                sourceApp: _reqString(t, 'sourceApp'),
                captureMethod: _reqString(t, 'captureMethod'),
                timestamp: _reqInt(t, 'timestamp'),
                rawHash: Value(t['rawHash'] as String?),
                isAutoCategorized: Value(t['isAutoCategorized'] as bool? ?? false),
                createdAt: _reqInt(t, 'createdAt'),
                updatedAt: _reqInt(t, 'updatedAt'),
              ),
              mode: insertMode,
            );
      }
      for (final t in await _db.getAllTransactions()) {
        txIds.add(t.id);
      }

      // 5. Raw Logs
      for (final l in rawLogs) {
        final txId = l['transactionId'] as String?;
        await _db.into(_db.rawLogs).insert(
              RawLogsCompanion.insert(
                id: _reqString(l, 'id'),
                sourceApp: _reqString(l, 'sourceApp'),
                captureMethod: _reqString(l, 'captureMethod'),
                rawText: _reqString(l, 'rawText'),
                externalRef: Value(l['externalRef'] as String?),
                rawHash: _reqString(l, 'rawHash'),
                status: _reqString(l, 'status'),
                errorReason: Value(l['errorReason'] as String?),
                transactionId: Value(
                  txId != null && txIds.contains(txId) ? txId : null,
                ),
                createdAt: _reqInt(l, 'createdAt'),
              ),
              mode: insertMode,
            );
      }

      // 6. Safe App Configs (only non-secret keys, updated on replace or if missing on merge)
      final restoredKeys = <String>{};
      for (final cfg in rawConfigs) {
        final key = (cfg['key'] as String? ?? '').trim();
        if (!safeExportableConfigKeys.contains(key)) continue;
        final value = cfg['value'] as String? ?? '';
        restoredKeys.add(key);
        if (mode == BackupRestoreMode.replace) {
          await _db.setConfig(key, value);
        } else {
          final existing = await _db.getConfig(key);
          if (existing == null || existing.isEmpty) {
            await _db.setConfig(key, value);
          }
        }
      }

      // Migrate legacy v1 `monthly_budget_idr` cleanly into multi-currency budget keys.
      if (restoredKeys.contains(AppConfigKeys.monthlyBudgetIdr) &&
          !restoredKeys.contains(AppConfigKeys.monthlyBudgetAmount)) {
        final legacyVal =
            await _db.getConfig(AppConfigKeys.monthlyBudgetIdr) ?? '0';
        await _db.setConfig(AppConfigKeys.monthlyBudgetAmount, legacyVal);
        await _db.setConfig(AppConfigKeys.monthlyBudgetCurrency, 'IDR');
      }
    });

    return BackupRestoreSummary(
      mode: mode,
      transactions: rawTxs.length,
      subscriptions: rawSubs.length,
      categories: rawCategories.length,
      rules: rawRules.length,
      rawLogs: rawLogs.length,
    );
  }

  Map<String, dynamic> _decodeAndValidateRoot(String rawContent) {
    final dynamic decoded;
    try {
      decoded = jsonDecode(rawContent);
    } catch (_) {
      throw const FormatException('This file is not a valid Ting! backup.');
    }
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('This file is not a valid Ting! backup.');
    }
    if (decoded['app'] != 'Ting' && decoded['app'] != 'Ting!') {
      throw const FormatException('Unsupported backup file format.');
    }
    final version = (decoded['schemaVersion'] as num?)?.toInt();
    if (version == null || version < 1 || version > currentBackupSchemaVersion) {
      throw const FormatException('Unsupported backup version.');
    }
    for (final key in const [
      'categories',
      'categoryRules',
      'subscriptions',
      'transactions',
    ]) {
      if (decoded[key] is! List) {
        throw FormatException('Backup file is missing $key data.');
      }
    }
    return decoded;
  }

  String _reqString(Map<String, dynamic> m, String key) {
    final v = m[key];
    if (v is! String || v.trim().isEmpty) {
      throw FormatException('Invalid backup field: $key');
    }
    return v;
  }

  int _reqInt(Map<String, dynamic> m, String key) {
    final v = m[key];
    if (v is! num) {
      throw FormatException('Invalid backup number: $key');
    }
    return v.toInt();
  }

  int _reqPositiveInt(Map<String, dynamic> m, String key) {
    final val = _reqInt(m, key);
    if (val <= 0) {
      throw FormatException('Backup amount must be positive: $key');
    }
    return val;
  }
}

final backupFileHelperProvider = Provider<BackupFilePlatformHelper>((ref) {
  return MethodChannelBackupFileHelper();
});

final backupExportServiceProvider = Provider<BackupExportService>((ref) {
  return BackupExportService(
    database: ref.watch(databaseProvider),
    fileHelper: ref.watch(backupFileHelperProvider),
  );
});
