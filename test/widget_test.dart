import 'package:flutter_test/flutter_test.dart';
import 'package:h20_live/app/app.dart';
import 'package:h20_live/app/app_state.dart';
import 'package:h20_live/data/in_memory_repository.dart';
import 'package:h20_live/models/app_settings.dart';
import 'package:h20_live/services/exchange_rate_service.dart';
import 'package:h20_live/services/media_service.dart';
import 'package:material_ui/material_ui.dart';

class _TestMediaService implements MediaService {
  @override
  Future<String?> captureCustodyBottlePhoto() async => null;

  @override
  Future<void> deleteCustodyPhoto(String? photoPath) async {}

  @override
  Future<void> deleteSavedQr(String? qrPath) async {}

  @override
  Future<QrCropResult> pickAndAutoCropQr() async =>
      const QrCropResult.failure('Sin QR en prueba');
}

void main() {
  testWidgets('flujo rápido POS, Pago Móvil modal y Dashboard de tanques', (
    WidgetTester tester,
  ) async {
    final appState = AppState(
      repository: InMemoryAppRepository(
        initialSettings: const AppSettings(
          exchangeRateBs: 60.0,
          pagoMovilBankCode: '0102',
          pagoMovilPhone: '04120001122',
          pagoMovilDocType: 'V',
          pagoMovilIdNumber: '9999999',
        ),
      ),
      exchangeRateService: ExchangeRateService(),
      mediaService: _TestMediaService(),
    );
    await appState.init(fetchRateOnStartup: false);

    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(H2oLiveApp(appState: appState));
    await tester.pumpAndSettle();

    // Pantalla inicial: Mostrador POS
    expect(find.text('H2O Live · Mostrador'), findsOneWidget);

    // Agregar 1 recarga 20L (45 Bs.) + 1 botella 1L (50 Bs.) = 95 Bs.
    await tester.tap(find.text('Recarga 20 L'));
    await tester.pump();
    await tester.scrollUntilVisible(find.text('Botella 1 L'), 120);
    await tester.tap(find.text('Botella 1 L'));
    await tester.pump();

    expect(find.text('2 unidades en orden'), findsOneWidget);

    // Abrir modal rápido de Pago Móvil
    await tester.tap(find.byKey(const Key('btn_quick_pago_movil')));
    await tester.pumpAndSettle();
    expect(find.text('Datos de Pago Móvil'), findsOneWidget);
    expect(find.text('(0102) - Banco de Venezuela'), findsOneWidget);
    expect(find.text('V-9999999'), findsOneWidget);

    // Cerrar modal de Pago Móvil
    await tester.tap(find.text('Cerrar'));
    await tester.pumpAndSettle();

    // Cobrar orden rápida
    await tester.tap(find.byKey(const Key('btn_checkout')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('btn_confirm_sale')));
    await tester.pumpAndSettle();

    expect(appState.orders.length, 1);
    expect(appState.orders.first.totalChargedBs, 95.0);

    // Ir al Dashboard (Inicio) y verificar tanques cilíndricos
    await tester.tap(find.text('Inicio'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('tank_raw')), findsOneWidget);
    expect(find.byKey(const Key('tank_filtered')), findsOneWidget);
  });
}
