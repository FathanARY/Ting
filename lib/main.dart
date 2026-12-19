import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/theme/ting_theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ProviderScope(child: TingBootstrapApp()));
}

class TingBootstrapApp extends StatelessWidget {
  const TingBootstrapApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Ting',
      debugShowCheckedModeBanner: false,
      theme: TingTheme.light(),
      darkTheme: TingTheme.dark(),
      themeMode: ThemeMode.dark,
      home: const Scaffold(
        body: Center(
          child: Text('Ting'),
        ),
      ),
    );
  }
}
