import 'package:material_ui/material_ui.dart';

import '../screens/home_shell.dart';
import 'app_state.dart';
import 'app_theme.dart';
import '../models/app_settings.dart';

/// Aplicación principal de H2O Live.
class H2oLiveApp extends StatelessWidget {
  const H2oLiveApp({super.key, required this.appState});

  final AppState appState;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appState,
      builder: (context, _) {
        return MaterialApp(
          title: 'H2O Live',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          themeMode: appState.settings.themePreference.themeMode,
          home: HomeShell(appState: appState),
        );
      },
    );
  }
}
