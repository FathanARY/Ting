import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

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

final monthlyBudgetIdrProvider = StreamProvider<int>((ref) {
  return ref
      .watch(databaseProvider)
      .watchConfig(AppConfigKeys.monthlyBudgetIdr)
      .map((val) => int.tryParse(val ?? '') ?? 0);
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
