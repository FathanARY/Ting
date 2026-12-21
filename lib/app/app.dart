import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/database/database_provider.dart';
import 'shell/ting_shell.dart';
import 'theme/ting_theme.dart';

/// Root Ting Material 3 application widget with OLED Dark-first dual theme support.
class TingApp extends ConsumerWidget {
  const TingApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode =
        ref.watch(themeModeConfigProvider).valueOrNull ?? ThemeMode.dark;

    return MaterialApp(
      title: 'Ting!',
      debugShowCheckedModeBanner: false,
      theme: TingTheme.light(),
      darkTheme: TingTheme.dark(),
      themeMode: themeMode,
      home: const TingShell(),
    );
  }
}
