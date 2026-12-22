import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ting/app/app.dart';
import 'package:ting/core/database/database_provider.dart';
import 'package:ting/core/database/default_seeds.dart';
import 'package:ting/core/database/ting_database.dart';
import 'package:ting/core/parser/owner_name_matcher.dart';
import 'package:ting/core/utils/idr_formatter.dart';

void main() {
  test('IdrFormatter formats whole-integer IDR without decimals', () {
    expect(IdrFormatter.format(0), 'Rp 0');
    expect(IdrFormatter.format(50000), 'Rp 50.000');
    expect(IdrFormatter.format(4285000), 'Rp 4.285.000');
    expect(IdrFormatter.formatSigned(38000, isExpense: true), '-Rp 38.000');
    expect(
      IdrFormatter.formatSigned(8500000, isExpense: false),
      '+Rp 8.500.000',
    );
    expect(IdrFormatter.formatCompactAxis(500000), '500 rb');
    expect(IdrFormatter.formatCompactAxis(1000000), '1 jt');
    expect(IdrFormatter.formatCompactAxis(1200000), '1,2 jt');
  });

  testWidgets(
    'TingApp renders clean empty Dashboard, adds transaction via Quick Entry, and updates totals',
    (tester) async {
      final db = TingDatabase(
        DatabaseConnection(
          NativeDatabase.memory(),
          closeStreamsSynchronously: true,
        ),
      );
      addTearDown(db.close);
      await db.setConfig(AppConfigKeys.ownerNamePrompted, 'true');

      // Use realistic 390x844 mobile viewport matching docs/DESIGN.md.
      tester.view.physicalSize = const Size(390 * 2, 844 * 2);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db)],
          child: const TingApp(),
        ),
      );
      await tester.pumpAndSettle();

      // Clean first-launch empty state
      expect(find.text('Total Spent'), findsOneWidget);
      expect(find.text('No spending yet this month'), findsOneWidget);

      // Open Quick Entry via center + dock button
      await tester.tap(find.bySemanticsLabel('New transaction'));
      await tester.pumpAndSettle();
      expect(find.text('New Transaction'), findsOneWidget);

      // Enter 45.000 via custom IDR keypad (4, 5, 000)
      await tester.tap(find.text('4'));
      await tester.tap(find.text('5'));
      await tester.tap(find.text('000'));
      await tester.pump();
      expect(find.text('45.000'), findsOneWidget);

      // Type merchant -> live Auto-matched Food & Drink
      await tester.enterText(
        find.byType(TextField).first,
        'Fore Coffee',
      );
      await tester.pump();
      expect(find.text('Auto-matched'), findsOneWidget);

      // Save transaction
      await tester.tap(find.text('Save Transaction'));
      await tester.pumpAndSettle();

      // Dashboard hero total now reflects 45.000 and charts appear
      expect(find.text('45.000'), findsWidgets);
      expect(find.text('Daily Spending'), findsOneWidget);
      expect(find.text('Spending by Category'), findsOneWidget);

      // Navigate to Transactions tab and confirm Fore Coffee appears
      await tester.tap(find.bySemanticsLabel('Transactions'));
      await tester.pumpAndSettle();
      expect(find.text('Fore Coffee'), findsOneWidget);
      expect(find.text('-Rp 45.000'), findsWidgets);
    },
  );

  testWidgets(
    'Editing and dismissing Monthly Budget modal sheets disposes controllers cleanly',
    (tester) async {
      final db = TingDatabase(
        DatabaseConnection(
          NativeDatabase.memory(),
          closeStreamsSynchronously: true,
        ),
      );
      addTearDown(db.close);
      await db.setConfig(AppConfigKeys.ownerNamePrompted, 'true');

      tester.view.physicalSize = const Size(390 * 2, 844 * 2);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db)],
          child: const TingApp(),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Open Monthly Budget sheet from Dashboard, save Rp 5.000.000
      await tester.tap(find.text('Monthly Budget'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, '5000000');
      await tester.tap(find.text('Save Budget'));
      // Pump mid-exit animation frames (when controller.dispose() previously crashed)
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pumpAndSettle();
      expect(find.textContaining('Rp 5.000.000'), findsOneWidget);

      // 2. Open Monthly Budget from Settings and dismiss via barrier tap
      await tester.tap(find.bySemanticsLabel('Settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Monthly Budget'));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(10, 10));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pumpAndSettle();

      // 3. Re-open Monthly Budget in Settings and save new amount
      await tester.tap(find.text('Monthly Budget'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, '6000000');
      await tester.tap(find.text('Save Budget'));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pumpAndSettle();
      expect(find.text('Rp 6.000.000'), findsOneWidget);
    },
  );

  testWidgets(
    'First-launch owner name prompt can be skipped once, and Settings edits primary name & aliases cleanly',
    (tester) async {
      final db = TingDatabase(
        DatabaseConnection(
          NativeDatabase.memory(),
          closeStreamsSynchronously: true,
        ),
      );
      addTearDown(db.close);

      tester.view.physicalSize = const Size(390 * 2, 844 * 2);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db)],
          child: const TingApp(),
        ),
      );
      // Wait deterministically for TingShell's async post-frame startup checks
      // (SQLite seed + config read) to schedule the onboarding modal sheet.
      for (var i = 0; i < 30; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 50));
        if (find.text("What's your name?").evaluate().isNotEmpty) {
          break;
        }
      }
      await tester.pumpAndSettle();

      // 1. Optional first-launch prompt appears and can be skipped cleanly.
      expect(find.text("What's your name?"), findsOneWidget);
      expect(find.text('Skip for now'), findsOneWidget);
      await tester.tap(find.text('Skip for now'));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pumpAndSettle();
      expect(find.text("What's your name?"), findsNothing);
      expect(await db.getConfig(AppConfigKeys.ownerNamePrompted), 'true');

      // 2. Open Settings -> Your Name, save Primary Name + Alias.
      await tester.tap(find.bySemanticsLabel('Settings'));
      await tester.pumpAndSettle();
      expect(find.text('Your Name'), findsOneWidget);
      await tester.tap(find.text('Your Name'));
      await tester.pumpAndSettle();

      final fields = find.byType(TextField);
      expect(fields, findsNWidgets(2));
      await tester.enterText(fields.at(0), 'Raka Pratama Putra Wijaya');
      await tester.enterText(fields.at(1), 'Raka P W');
      await tester.tap(find.text('Add'));
      await tester.pump();
      expect(find.text('Raka P W'), findsOneWidget);

      await tester.tap(find.text('Save Name'));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pumpAndSettle();

      expect(
        await db.getConfig(AppConfigKeys.ownerName),
        'Raka Pratama Putra Wijaya',
      );
      expect(
        OwnerProfile.decodeAliases(
          await db.getConfig(AppConfigKeys.ownerNameAliases),
        ),
        ['Raka P W'],
      );
      expect(find.text('Raka Pratama Putra Wijaya'), findsOneWidget);
      expect(find.text('1 alias'), findsOneWidget);
    },
  );
}
