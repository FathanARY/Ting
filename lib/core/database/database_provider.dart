import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../models/currency.dart';
import '../parser/owner_name_matcher.dart';
import 'default_seeds.dart';
import 'ting_database.dart';

/// Root singleton Drift database provider. Overridable in tests with in-memory DB.
final databaseProvider = Provider<TingDatabase>((ref) {
  final db = TingDatabase();
  ref.onDispose(db.close);
  return db;
});

final categoriesStreamProvider = StreamProvider<List<Category>>((ref) {
  return ref.watch(databaseProvider).watchCategories();
});

final categoriesByIdProvider = Provider<Map<String, Category>>((ref) {
  final list = ref.watch(categoriesStreamProvider).valueOrNull ?? const [];
  return {for (final c in list) c.id: c};
});

final categoryRulesStreamProvider = StreamProvider<List<CategoryRule>>((ref) {
  return ref.watch(databaseProvider).watchCategoryRules();
});

final allTransactionsStreamProvider = StreamProvider<List<Transaction>>((ref) {
  return ref.watch(databaseProvider).watchAllTransactions();
});

final failedRawLogCountProvider = StreamProvider<int>((ref) {
  return ref.watch(databaseProvider).watchFailedRawLogCount();
});

final subscriptionsStreamProvider = StreamProvider<List<Subscription>>((ref) {
  return ref.watch(databaseProvider).watchAllSubscriptions();
});

final reminderTimeConfigProvider = StreamProvider<String>((ref) {
  return ref
      .watch(databaseProvider)
      .watchConfig(AppConfigKeys.reminderTime)
      .map((val) => (val == null || val.trim().isEmpty) ? '09:00' : val.trim());
});

final transactionAlertsEnabledProvider = StreamProvider<bool>((ref) {
  return ref
      .watch(databaseProvider)
      .watchConfig(AppConfigKeys.transactionAlertsEnabled)
      .map((val) => val == null || val.trim().isEmpty || val.trim() != 'false');
});

final baseCurrencyStreamProvider = StreamProvider<String>((ref) {
  return ref
      .watch(databaseProvider)
      .watchConfig(AppConfigKeys.baseCurrency)
      .map(CurrencyRegistry.normalizeCode);
});

/// Active Base Currency ISO code (defaults synchronously to `'IDR'`).
final baseCurrencyProvider = Provider<String>((ref) {
  return ref.watch(baseCurrencyStreamProvider).valueOrNull ??
      CurrencyRegistry.defaultCode;
});

final _fxMarketRatesStreamProvider =
    StreamProvider<Map<String, double>>((ref) {
  return ref
      .watch(databaseProvider)
      .watchConfig(AppConfigKeys.fxRatesJson)
      .map(FxRateTable.decodeRateMap);
});

final _fxManualOverridesStreamProvider =
    StreamProvider<Map<String, double>>((ref) {
  return ref
      .watch(databaseProvider)
      .watchConfig(AppConfigKeys.fxManualOverridesJson)
      .map(FxRateTable.decodeRateMap);
});

final fxLastSyncAtProvider = StreamProvider<int?>((ref) {
  return ref
      .watch(databaseProvider)
      .watchConfig(AppConfigKeys.fxLastSyncAt)
      .map((val) => int.tryParse(val ?? ''));
});

final fxAutoRefreshEnabledProvider = StreamProvider<bool>((ref) {
  return ref
      .watch(databaseProvider)
      .watchConfig(AppConfigKeys.fxAutoRefreshEnabled)
      .map((val) => val?.trim() == 'true');
});

/// Live reactive FX rate table combining bundled offline defaults, cached market
/// rates, and protected manual overrides.
final fxRateTableProvider = Provider<FxRateTable>((ref) {
  final market = ref.watch(_fxMarketRatesStreamProvider).valueOrNull ?? const {};
  final manual =
      ref.watch(_fxManualOverridesStreamProvider).valueOrNull ?? const {};
  final lastSync = ref.watch(fxLastSyncAtProvider).valueOrNull;
  return FxRateTable(
    marketRatesPerUsd: market,
    manualOverridesPerUsd: manual,
    lastSyncedAtMs: lastSync,
  );
});

final monthlyBudgetIdrProvider = StreamProvider<int>((ref) {
  return ref
      .watch(databaseProvider)
      .watchConfig(AppConfigKeys.monthlyBudgetIdr)
      .map((val) => int.tryParse(val ?? '') ?? 0);
});

final _monthlyBudgetAmountStreamProvider = StreamProvider<int?>((ref) {
  return ref
      .watch(databaseProvider)
      .watchConfig(AppConfigKeys.monthlyBudgetAmount)
      .map((val) => val == null ? null : int.tryParse(val));
});

final _monthlyBudgetCurrencyStreamProvider = StreamProvider<String?>((ref) {
  return ref
      .watch(databaseProvider)
      .watchConfig(AppConfigKeys.monthlyBudgetCurrency)
      .map((val) => val == null || val.trim().isEmpty
          ? null
          : CurrencyRegistry.normalizeCode(val));
});

/// Stored monthly budget target and its currency (falls back to legacy `monthly_budget_idr`).
final monthlyBudgetConfigProvider = Provider<BudgetConfig>((ref) {
  final explicitAmount =
      ref.watch(_monthlyBudgetAmountStreamProvider).valueOrNull;
  final explicitCurrency =
      ref.watch(_monthlyBudgetCurrencyStreamProvider).valueOrNull;
  final legacyIdr = ref.watch(monthlyBudgetIdrProvider).valueOrNull ?? 0;

  if (explicitAmount != null && explicitCurrency != null) {
    if (explicitAmount == 0 && explicitCurrency == 'IDR' && legacyIdr > 0) {
      return BudgetConfig(amountMinor: legacyIdr, currency: 'IDR');
    }
    return BudgetConfig(
      amountMinor: explicitAmount,
      currency: explicitCurrency,
    );
  }
  return BudgetConfig(amountMinor: legacyIdr, currency: 'IDR');
});

/// Monthly budget converted dynamically into the active Base Currency (integer minor units).
final monthlyBudgetInBaseCurrencyProvider = Provider<int>((ref) {
  final budget = ref.watch(monthlyBudgetConfigProvider);
  final baseCurrency = ref.watch(baseCurrencyProvider);
  final fxRates = ref.watch(fxRateTableProvider);
  return budget.inCurrency(baseCurrency, fxRates);
});

final ownerNameConfigProvider = StreamProvider<String>((ref) {
  return ref
      .watch(databaseProvider)
      .watchConfig(AppConfigKeys.ownerName)
      .map((val) => (val ?? '').trim());
});

final ownerNameAliasesConfigProvider = StreamProvider<List<String>>((ref) {
  return ref
      .watch(databaseProvider)
      .watchConfig(AppConfigKeys.ownerNameAliases)
      .map(OwnerProfile.decodeAliases);
});

final ownerProfileProvider = Provider<OwnerProfile>((ref) {
  final primary = ref.watch(ownerNameConfigProvider).valueOrNull ?? '';
  final aliases =
      ref.watch(ownerNameAliasesConfigProvider).valueOrNull ?? const [];
  return OwnerProfile(primaryName: primary, aliases: aliases);
});

final ownerNamePromptedProvider = StreamProvider<bool>((ref) {
  return ref
      .watch(databaseProvider)
      .watchConfig(AppConfigKeys.ownerNamePrompted)
      .map((val) => val?.trim() == 'true');
});

final themeModeConfigProvider = StreamProvider<ThemeMode>((ref) {
  return ref
      .watch(databaseProvider)
      .watchConfig(AppConfigKeys.themeMode)
      .map((val) {
    switch (val) {
      case 'light':
        return ThemeMode.light;
      case 'system':
        return ThemeMode.system;
      case 'dark':
      default:
        return ThemeMode.dark;
    }
  });
});
