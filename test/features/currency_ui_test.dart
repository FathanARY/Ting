import 'package:drift/drift.dart' show DatabaseConnection, Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ting/app/theme/ting_theme.dart';
import 'package:ting/core/database/database_provider.dart';
import 'package:ting/core/database/default_seeds.dart';
import 'package:ting/core/database/ting_database.dart';
import 'package:ting/features/dashboard/dashboard_screen.dart';
import 'package:ting/features/settings/currency_settings_screen.dart';
import 'package:ting/features/transactions/transactions_screen.dart';

void main() {
  late TingDatabase db;

  setUp(() async {
    db = TingDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    await db.seedDefaults();
  });

  tearDown(() async {
    await db.close();
  });

  Widget wrap(Widget child) {
    return ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db)],
      child: MaterialApp(
        theme: TingTheme.dark(),
        home: Scaffold(body: child),
      ),
    );
  }

  testWidgets('Dashboard quick-switches Base Currency by tapping hero prefix',
      (tester) async {
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    await db.setConfig(
      AppConfigKeys.fxRatesJson,
      '{"USD":1.0,"IDR":16000.0}',
    );
    await db.insertTransaction(
      TransactionsCompanion.insert(
        id: 'tx-1',
        amount: 2000, // $20.00 USD
        currency: const Value('USD'),
        type: 'expense',
        merchant: 'OpenAI ChatGPT',
        categoryId: const Value(DefaultCategoryIds.subscriptions),
        sourceApp: 'OpenAI',
        captureMethod: 'email',
        timestamp: nowMs,
        createdAt: nowMs,
        updatedAt: nowMs,
      ),
    );

    await tester.pumpWidget(
      wrap(
        DashboardScreen(
          onOpenRawLogs: () {},
          onOpenQuickEntry: () {},
          onOpenSubscriptions: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Base IDR converts $20.00 -> Rp 320.000
    expect(find.text('Rp'), findsOneWidget);
    expect(find.text('320.000'), findsOneWidget);

    // Tap muted Rp prefix -> Base Currency picker opens -> switch to USD
    await tester.tap(find.text('Rp'));
    await tester.pumpAndSettle();
    expect(find.text('Base Currency'), findsOneWidget);

    await tester.tap(find.text('US Dollar'));
    await tester.pumpAndSettle();

    expect(find.text(r'$'), findsOneWidget);
    expect(find.text('20.00'), findsOneWidget);
  });

  testWidgets('Transactions row renders dual-line original + converted for foreign tx',
      (tester) async {
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    await db.setConfig(AppConfigKeys.baseCurrency, 'IDR');
    await db.setConfig(
      AppConfigKeys.fxRatesJson,
      '{"USD":1.0,"IDR":16000.0}',
    );
    await db.insertTransaction(
      TransactionsCompanion.insert(
        id: 'tx-foreign',
        amount: 2000, // $20.00 USD
        currency: const Value('USD'),
        type: 'expense',
        merchant: 'OpenAI ChatGPT',
        categoryId: const Value(DefaultCategoryIds.subscriptions),
        sourceApp: 'OpenAI',
        captureMethod: 'email',
        timestamp: nowMs,
        createdAt: nowMs,
        updatedAt: nowMs,
      ),
    );

    await tester.pumpWidget(
      wrap(TransactionsScreen(onOpenRawLogs: () {})),
    );
    await tester.pumpAndSettle();

    expect(find.text(r'-$20.00'), findsOneWidget);
    expect(find.text('≈ -Rp 320.000'), findsOneWidget);
  });

  testWidgets('CurrencySettingsScreen renders Base Currency, Refresh, and opt-in Auto-refresh OFF',
      (tester) async {
    await tester.pumpWidget(wrap(const CurrencySettingsScreen()));
    await tester.pumpAndSettle();

    expect(find.text('Currency & Rates'), findsOneWidget);
    expect(find.text('Indonesian Rupiah'), findsOneWidget);
    expect(find.text('Auto-refresh daily'), findsOneWidget);
    final switchWidget = tester.widget<Switch>(find.byType(Switch));
    expect(switchWidget.value, isFalse);
  });
}
