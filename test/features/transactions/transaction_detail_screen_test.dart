import 'package:drift/drift.dart' show DatabaseConnection, Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ting/app/theme/ting_theme.dart';
import 'package:ting/core/database/database_provider.dart';
import 'package:ting/core/database/default_seeds.dart';
import 'package:ting/core/database/ting_database.dart';
import 'package:ting/features/transactions/transaction_detail_screen.dart';

void main() {
  testWidgets(
    'renders Note row cleanly without ParentDataWidget error and collapses long Original Message',
    (tester) async {
      final db = TingDatabase(
        DatabaseConnection(
          NativeDatabase.memory(),
          closeStreamsSynchronously: true,
        ),
      );
      addTearDown(db.close);

      final nowMs = DateTime(2026, 12, 21, 9, 44).toUtc().millisecondsSinceEpoch;
      const txId = 'tx-jago-detail-1';
      await db.insertTransaction(
        TransactionsCompanion.insert(
          id: txId,
          amount: 35000,
          type: 'expense',
          merchant: 'Fore Coffee',
          note: const Value(
            'A very long note about an iced Americano bought at Sudirman branch during morning commute',
          ),
          categoryId: const Value(DefaultCategoryIds.foodDrink),
          sourceApp: 'Bank Jago',
          captureMethod: 'email',
          timestamp: nowMs,
          createdAt: nowMs,
          updatedAt: nowMs,
        ),
      );

      final longEmailBody = List.generate(
        12,
        (i) => 'Line ${i + 1}: Bank Jago transaction detail Rp 35.000 at Fore Coffee',
      ).join('\n');

      await db.insertRawLog(
        RawLogsCompanion.insert(
          id: 'log-jago-detail-1',
          sourceApp: 'Bank Jago',
          captureMethod: 'email',
          rawText: longEmailBody,
          rawHash: 'hash-jago-1',
          status: 'parsed',
          transactionId: const Value(txId),
          createdAt: nowMs,
        ),
      );

      final tx = (await db.getTransactionById(txId))!;

      tester.view.physicalSize = const Size(390 * 2, 844 * 2);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
          ],
          child: MaterialApp(
            theme: TingTheme.dark(),
            home: TransactionDetailScreen(transaction: tx),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Zero ErrorWidgets or ParentDataWidget layout exceptions
      expect(find.byType(ErrorWidget), findsNothing);
      expect(tester.takeException(), isNull);

      // Scroll down to Note and Original Message
      await tester.scrollUntilVisible(
        find.text('Original Message'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      expect(find.text('Note'), findsOneWidget);
      expect(find.text('Original Message'), findsOneWidget);
      expect(find.text('Show more'), findsOneWidget);
      expect(find.byType(SelectableText), findsNothing);

      // Expand to full SelectableText and collapse back
      await tester.tap(find.text('Show more'));
      await tester.pumpAndSettle();
      expect(find.text('Show less'), findsOneWidget);
      expect(find.byType(SelectableText), findsOneWidget);

      await tester.tap(find.text('Show less'));
      await tester.pumpAndSettle();
      expect(find.text('Show more'), findsOneWidget);
    },
  );
}
