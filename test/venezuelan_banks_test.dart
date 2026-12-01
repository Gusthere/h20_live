import 'package:flutter_test/flutter_test.dart';
import 'package:h20_live/app/app_state.dart';
import 'package:h20_live/app/app_theme.dart';
import 'package:h20_live/data/in_memory_repository.dart';
import 'package:h20_live/models/app_settings.dart';
import 'package:h20_live/models/venezuelan_banks.dart';
import 'package:h20_live/screens/settings_screen.dart';
import 'package:h20_live/services/exchange_rate_service.dart';
import 'package:h20_live/services/media_service.dart';
import 'package:material_ui/material_ui.dart';

class _StubMediaService implements MediaService {
  @override
  Future<String?> captureCustodyBottlePhoto() async => null;

  @override
  Future<void> deleteCustodyPhoto(String? photoPath) async {}

  @override
  Future<void> deleteSavedQr(String? qrPath) async {}

  @override
  Future<QrCropResult> pickAndAutoCropQr() async =>
      const QrCropResult.failure('Sin QR');
}

void main() {
  group('VenezuelanBanks - formato y validaciones', () {
    test('formatea el código de 4 dígitos como (0134) - Banesco', () {
      expect(VenezuelanBanks.formatCode('0134'), '(0134) - Banesco');
      expect(VenezuelanBanks.formatCode('0102'), '(0102) - Banco de Venezuela');
      expect(VenezuelanBanks.formatCode(''), '');
    });

    test('valida teléfono venezolano correctamente', () {
      expect(VenezuelanBanks.validatePhone(''), isNull);
      expect(VenezuelanBanks.validatePhone('04141234567'), isNull);
      expect(VenezuelanBanks.validatePhone('04129998877'), isNull);
      expect(VenezuelanBanks.validatePhone('0414123'), isNotNull);
      expect(VenezuelanBanks.validatePhone('02121234567'), isNotNull);
    });

    test('valida número de documento según tipo (V, E, J, G, P)', () {
      expect(
        VenezuelanBanks.validateDocumentNumber(
          rawNumber: '',
          docType: PagoMovilDocType.v,
        ),
        isNull,
      );
      expect(
        VenezuelanBanks.validateDocumentNumber(
          rawNumber: '12345678',
          docType: PagoMovilDocType.v,
        ),
        isNull,
      );
      expect(
        VenezuelanBanks.validateDocumentNumber(
          rawNumber: '12345',
          docType: PagoMovilDocType.v,
        ),
        isNotNull,
      );
      expect(
        VenezuelanBanks.validateDocumentNumber(
          rawNumber: '123456789',
          docType: PagoMovilDocType.j,
        ),
        isNull,
      );
      expect(
        VenezuelanBanks.validateDocumentNumber(
          rawNumber: '1234567',
          docType: PagoMovilDocType.j,
        ),
        isNotNull,
      );
    });
  });

  testWidgets('SettingsScreen guarda código de banco y tipo+número separados', (
    WidgetTester tester,
  ) async {
    final appState = AppState(
      repository: InMemoryAppRepository(initialSettings: const AppSettings()),
      exchangeRateService: ExchangeRateService(),
      mediaService: _StubMediaService(),
    );
    await appState.init(fetchRateOnStartup: false);

    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        home: SettingsScreen(appState: appState),
      ),
    );
    await tester.pumpAndSettle();

    // Desplazar hasta el bloque de Pago Móvil
    final listScrollable = find.byType(Scrollable).first;
    final bankDropdown = find.byKey(const Key('dropdown_pago_movil_bank'));
    await tester.scrollUntilVisible(
      bankDropdown,
      250,
      scrollable: listScrollable,
    );
    await tester.drag(listScrollable, const Offset(0, -180));
    await tester.pumpAndSettle();
    await tester.tap(bankDropdown);
    await tester.pumpAndSettle();
    await tester.tap(find.text('(0134) - Banesco').last);
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('field_pago_movil_phone')),
      '04241234567',
    );

    final docDropdown = find.byKey(const Key('dropdown_pago_movil_doc_type'));
    await tester.scrollUntilVisible(
      docDropdown,
      200,
      scrollable: listScrollable,
    );
    await tester.tap(docDropdown);
    await tester.pumpAndSettle();
    await tester.tap(find.text('J').last);
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('field_pago_movil_id_number')),
      '401234567',
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('btn_save_settings')));
    await tester.pumpAndSettle();

    expect(appState.settings.pagoMovilBankCode, '0134');
    expect(appState.settings.pagoMovilBankDisplay, '(0134) - Banesco');
    expect(appState.settings.pagoMovilPhone, '04241234567');
    expect(appState.settings.pagoMovilDocType, 'J');
    expect(appState.settings.pagoMovilIdNumber, '401234567');
    expect(appState.settings.pagoMovilIdDisplay, 'J-401234567');
  });
}
