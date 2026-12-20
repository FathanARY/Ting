import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ting/app/theme/ting_theme.dart';
import 'package:ting/core/database/database_provider.dart';
import 'package:ting/core/database/ting_database.dart';
import 'package:ting/features/ingestion/email_credentials_store.dart';
import 'package:ting/features/ingestion/email_ingestor.dart';
import 'package:ting/features/settings/email_sync_screen.dart';

class _MemorySecureStore implements SecureKeyValueStore {
  final Map<String, String> _map = {};

  @override
  Future<void> delete(String key) async => _map.remove(key);

  @override
  Future<String?> read(String key) async => _map[key];

  @override
  Future<void> write(String key, String value) async => _map[key] = value;
}

void main() {
  testWidgets(
    'Connect Gmail sheet on iOS validates empty/invalid Client ID and triggers ASWebAuthenticationSession',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);

      final db = TingDatabase(
        DatabaseConnection(
          NativeDatabase.memory(),
          closeStreamsSynchronously: true,
        ),
      );
      addTearDown(db.close);

      final store = EmailCredentialsStore(_MemorySecureStore());
      const platformChannel = MethodChannel('com.ting.app/platform');
      String? invokedMethod;
      Map<Object?, Object?>? invokedArgs;

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(platformChannel, (call) async {
        invokedMethod = call.method;
        invokedArgs = call.arguments as Map<Object?, Object?>?;
        throw PlatformException(
          code: 'CANCELLED',
          message: 'Google sign-in cancelled',
        );
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(platformChannel, null);
      });

      tester.view.physicalSize = const Size(390 * 2, 844 * 2);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            emailCredentialsStoreProvider.overrideWithValue(store),
          ],
          child: MaterialApp(
            theme: TingTheme.dark(),
            home: const EmailSyncScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Open Connect Gmail sheet
      await tester.tap(find.text('Connect Gmail'));
      await tester.pumpAndSettle();
      expect(find.text('Continue with Google'), findsOneWidget);
      expect(find.text('Client Secret (optional)'), findsNothing);

      // 1. Tapping Continue with Google while empty shows inline guidance
      await tester.tap(find.text('Continue with Google'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Enter your Google iOS Client ID first'),
        findsOneWidget,
      );
      expect(invokedMethod, isNull);

      // 2. Entering malformed Client ID shows format validation error
      await tester.enterText(find.byType(TextField).first, 'invalid-id');
      await tester.tap(find.text('Continue with Google'));
      await tester.pumpAndSettle();
      expect(
        find.text('Client ID must end with .apps.googleusercontent.com'),
        findsOneWidget,
      );
      expect(invokedMethod, isNull);

      // 3. Valid iOS Client ID launches native ASWebAuthenticationSession
      await tester.enterText(
        find.byType(TextField).first,
        '123456-myios.apps.googleusercontent.com',
      );
      await tester.tap(find.text('Continue with Google'));
      await tester.pumpAndSettle();

      expect(invokedMethod, 'startWebAuthSession');
      expect(
        invokedArgs?['callbackScheme'],
        'com.googleusercontent.apps.123456-myios',
      );
      expect(find.text('Google sign-in cancelled'), findsOneWidget);
    },
  );
}
