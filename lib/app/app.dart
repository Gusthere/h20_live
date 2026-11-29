import 'package:material_ui/material_ui.dart';

import '../screens/home_shell.dart';
import 'app_state.dart';

/// Aplicación principal de H2O Live.
class H2oLiveApp extends StatelessWidget {
  const H2oLiveApp({super.key, required this.appState});

  final AppState appState;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'H2O Live',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF0277BD),
          brightness: Brightness.light,
        ),
        useMaterial3: true,
        appBarTheme: const AppBarTheme(
          centerTitle: false,
          surfaceTintColor: Colors.transparent,
        ),
      ),
      home: HomeShell(appState: appState),
    );
  }
}
