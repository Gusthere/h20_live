import 'package:material_ui/material_ui.dart';

import '../models/app_settings.dart';
import '../screens/home_shell.dart';
import 'app_state.dart';
import 'app_theme.dart';

/// Aplicación principal de H2O Live.
/// Solo reconstruye [MaterialApp] cuando cambia la preferencia de tema.
class H2oLiveApp extends StatelessWidget {
  const H2oLiveApp({super.key, required this.appState});

  final AppState appState;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<AppThemePreference>(
      valueListenable: appState.themePreferenceNotifier,
      builder: (context, themePref, _) {
        return MaterialApp(
          title: 'H2O Live',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          themeMode: themePref.themeMode,
          home: HomeShell(appState: appState),
        );
      },
    );
  }
}
