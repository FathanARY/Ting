import 'package:drift/drift.dart';

import 'ting_database.dart';

/// Canonical default category IDs referenced across seeding, categorizer, and UI.
class DefaultCategoryIds {
  const DefaultCategoryIds._();

  static const String foodDrink = 'food_drink';
  static const String transport = 'transport';
  static const String billsUtilities = 'bills_utilities';
  static const String subscriptions = 'subscriptions';
  static const String shopping = 'shopping';
  static const String transferOther = 'transfer_other';
  static const String income = 'income';
}

/// Config keys stored in `app_configs`.
class AppConfigKeys {
  const AppConfigKeys._();

  static const String baseCurrency = 'base_currency'; // ISO-4217 e.g. 'IDR', 'USD'
  static const String monthlyBudgetAmount = 'monthly_budget_amount';
  static const String monthlyBudgetCurrency = 'monthly_budget_currency';
  static const String monthlyBudgetIdr = 'monthly_budget_idr'; // legacy v1 fallback
  static const String fxRatesJson = 'fx_rates_json';
  static const String fxManualOverridesJson = 'fx_manual_overrides_json';
  static const String fxAutoRefreshEnabled = 'fx_auto_refresh_enabled'; // 'true' | 'false'
  static const String fxLastSyncAt = 'fx_last_sync_at'; // UTC epoch ms
  static const String themeMode = 'theme_mode'; // 'dark' | 'light' | 'system'
  static const String reminderTime = 'reminder_time'; // e.g. '09:00'
  static const String transactionAlertsEnabled = 'transaction_alerts_enabled'; // 'true' | 'false'
  static const String androidPkgWhitelist = 'android_pkg_whitelist';
  static const String androidCustomApps = 'android_custom_apps';
  static const String emailSenderWhitelist = 'email_sender_whitelist';
  static const String emailLastSyncAt = 'email_last_sync_at';
  static const String emailLastSyncError = 'email_last_sync_error';
  static const String emailSyncIntervalMinutes = 'email_sync_interval_minutes';
  static const String customParserRules = 'custom_parser_rules';
  static const String ownerName = 'owner_name';
  static const String ownerNameAliases = 'owner_name_aliases';
  static const String ownerNamePrompted = 'owner_name_prompted';
}

/// Default Indonesian categories and keyword rules per docs/PRD.md Section 5.3.
class DefaultSeeds {
  const DefaultSeeds._();

  static List<CategoriesCompanion> categories() => [
        CategoriesCompanion.insert(
          id: DefaultCategoryIds.foodDrink,
          name: 'Food & Drink',
          type: 'expense',
          icon: 'coffee',
          colorHex: '#FB923C',
          isDefault: const Value(true),
        ),
        CategoriesCompanion.insert(
          id: DefaultCategoryIds.transport,
          name: 'Transport',
          type: 'expense',
          icon: 'car',
          colorHex: '#38BDF8',
          isDefault: const Value(true),
        ),
        CategoriesCompanion.insert(
          id: DefaultCategoryIds.billsUtilities,
          name: 'Bills & Utilities',
          type: 'expense',
          icon: 'zap',
          colorHex: '#FACC15',
          isDefault: const Value(true),
        ),
        CategoriesCompanion.insert(
          id: DefaultCategoryIds.subscriptions,
          name: 'Subscriptions',
          type: 'expense',
          icon: 'repeat',
          colorHex: '#A78BFA',
          isDefault: const Value(true),
        ),
        CategoriesCompanion.insert(
          id: DefaultCategoryIds.shopping,
          name: 'Shopping',
          type: 'expense',
          icon: 'shopping_bag',
          colorHex: '#F472B6',
          isDefault: const Value(true),
        ),
        CategoriesCompanion.insert(
          id: DefaultCategoryIds.transferOther,
          name: 'Transfer & Others',
          type: 'expense',
          icon: 'arrow_left_right',
          colorHex: '#94A3B8',
          isDefault: const Value(true),
        ),
        CategoriesCompanion.insert(
          id: DefaultCategoryIds.income,
          name: 'Income',
          type: 'income',
          icon: 'arrow_down_left',
          colorHex: '#34D399',
          isDefault: const Value(true),
        ),
      ];

  static List<CategoryRulesCompanion> categoryRules() {
    final result = <CategoryRulesCompanion>[];
    var idx = 0;

    void addAll(String categoryId, List<String> keywords, int priority) {
      for (final kw in keywords) {
        idx++;
        result.add(
          CategoryRulesCompanion.insert(
            id: 'seed_rule_$idx',
            categoryId: categoryId,
            pattern: kw,
            isRegex: const Value(false),
            priority: Value(priority),
          ),
        );
      }
    }

    // Subscriptions evaluated highest so Spotify/Netflix/iCloud beat generic keywords.
    addAll(DefaultCategoryIds.subscriptions, [
      'netflix',
      'spotify',
      'youtube',
      'icloud',
      'apple.com/bill',
      'google play',
      'chatgpt',
      'openai',
      'claude',
      'disney',
      'vidio',
      'canva',
      'github',
    ], 100);

    addAll(DefaultCategoryIds.billsUtilities, [
      'pln',
      'listrik',
      'pdam',
      'telkomsel',
      'indosat',
      'xl',
      'by.u',
      'indihome',
      'biznet',
      'firstmedia',
      'bpjs',
    ], 90);

    addAll(DefaultCategoryIds.foodDrink, [
      'kopi',
      'coffee',
      'starbucks',
      'fore',
      'kenangan',
      'gofood',
      'grabfood',
      'shopeefood',
      'warteg',
      'resto',
      'cafe',
      'hokben',
      'mcd',
      'kfc',
      'indomaret',
      'alfamart',
    ], 80);

    addAll(DefaultCategoryIds.transport, [
      'goride',
      'gocar',
      'grab',
      'bluebird',
      'mrt',
      'krl',
      'kai',
      'whoosh',
      'pertamina',
      'shell',
      'parkir',
      'tol',
    ], 70);

    addAll(DefaultCategoryIds.shopping, [
      'tokopedia',
      'shopee',
      'lazada',
      'blibli',
      'uniqlo',
      'zalora',
    ], 60);

    addAll(DefaultCategoryIds.income, [
      'gaji',
      'salary',
      'payroll',
      'cashback',
      'refund',
    ], 50);

    return result;
  }

  static List<AppConfigsCompanion> configs(int nowMs) => [
        AppConfigsCompanion.insert(
          key: AppConfigKeys.baseCurrency,
          value: 'IDR',
          updatedAt: nowMs,
        ),
        AppConfigsCompanion.insert(
          key: AppConfigKeys.monthlyBudgetAmount,
          value: '0',
          updatedAt: nowMs,
        ),
        AppConfigsCompanion.insert(
          key: AppConfigKeys.monthlyBudgetCurrency,
          value: 'IDR',
          updatedAt: nowMs,
        ),
        AppConfigsCompanion.insert(
          key: AppConfigKeys.monthlyBudgetIdr,
          value: '0',
          updatedAt: nowMs,
        ),
        AppConfigsCompanion.insert(
          key: AppConfigKeys.fxAutoRefreshEnabled,
          value: 'false',
          updatedAt: nowMs,
        ),
        AppConfigsCompanion.insert(
          key: AppConfigKeys.themeMode,
          value: 'dark',
          updatedAt: nowMs,
        ),
        AppConfigsCompanion.insert(
          key: AppConfigKeys.reminderTime,
          value: '09:00',
          updatedAt: nowMs,
        ),
        AppConfigsCompanion.insert(
          key: AppConfigKeys.transactionAlertsEnabled,
          value: 'true',
          updatedAt: nowMs,
        ),
      ];
}
