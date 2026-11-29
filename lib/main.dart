import 'package:material_ui/material_ui.dart';

import 'app/app.dart';
import 'app/app_state.dart';
import 'data/sqlite_repository.dart';
import 'services/exchange_rate_service.dart';
import 'services/media_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final appState = AppState(
    repository: SqliteAppRepository(),
    exchangeRateService: ExchangeRateService(),
    mediaService: DeviceMediaService(),
  );
  await appState.init();

  runApp(H2oLiveApp(appState: appState));
}
