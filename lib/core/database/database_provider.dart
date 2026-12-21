import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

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

final monthlyBudgetIdrProvider = StreamProvider<int>((ref) {
  return ref
      .watch(databaseProvider)
      .watchConfig(AppConfigKeys.monthlyBudgetIdr)
      .map((val) => int.tryParse(val ?? '') ?? 0);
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
