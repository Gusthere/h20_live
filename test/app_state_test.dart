import 'package:flutter_test/flutter_test.dart';
import 'package:h20_live/app/app_state.dart';
import 'package:h20_live/data/in_memory_repository.dart';
import 'package:h20_live/models/app_settings.dart';
import 'package:h20_live/models/order.dart';
import 'package:h20_live/models/product.dart';
import 'package:h20_live/models/tank.dart';
import 'package:h20_live/services/exchange_rate_service.dart';
import 'package:h20_live/services/media_service.dart';
import 'package:h20_live/services/whatsapp_service.dart';

class _FakeMediaService implements MediaService {
  final List<String> deletedPhotos = [];

  @override
  Future<String?> captureCustodyBottlePhoto() async => '/tmp/fake_bottle.jpg';

  @override
  Future<void> deleteCustodyPhoto(String? photoPath) async {
    if (photoPath != null) deletedPhotos.add(photoPath);
  }

  @override
  Future<void> deleteSavedQr(String? qrPath) async {}

  @override
  Future<QrCropResult> pickAndAutoCropQr() async =>
      const QrCropResult.success('/tmp/fake_qr.png');
}

void main() {
  group('AppState - flujos críticos de negocio', () {
    late AppState state;
    late _FakeMediaService fakeMedia;

    setUp(() async {
      fakeMedia = _FakeMediaService();
      state = AppState(
        repository: InMemoryAppRepository(
          initialSettings: const AppSettings(
            exchangeRateBs: 60.0,
            pagoMovilBankCode: '0134',
            pagoMovilPhone: '04141234567',
            pagoMovilDocType: 'V',
            pagoMovilIdNumber: '12345678',
          ),
        ),
        exchangeRateService: ExchangeRateService(),
        mediaService: fakeMedia,
      );
      await state.init(fetchRateOnStartup: false);
    });

    test('exige cliente cuando hay estados especiales', () async {
      await expectLater(
        () => state.registerSale(
          lines: const [
            DraftOrderLine(
              product: ProductType.refill20L,
              quantity: 1,
              status: OrderItemStatus.credit,
            ),
          ],
          paymentInputs: const [],
        ),
        throwsArgumentError,
      );
    });

    test('checkout unificado anexa y liquida deudas previas del cliente', () async {
      final maria = await state.upsertCustomer(name: 'María Pérez');

      // 1. Registrar fiado previo (1 recarga 20L = 45 Bs.)
      await state.registerSale(
        customerId: maria.id,
        lines: const [
          DraftOrderLine(
            product: ProductType.refill20L,
            quantity: 1,
            status: OrderItemStatus.credit,
          ),
        ],
        paymentInputs: const [],
      );

      final pendingBefore = state.pendingDebtItemsForCustomer(maria.id);
      expect(pendingBefore.length, 1);
      expect(state.totalDebtForCustomer(maria.id), 45.0);

      // 2. Nueva compra (1 botella 1L = 50 Bs.) anexando la deuda previa (45 Bs.) -> Total 95 Bs.
      final order = await state.registerSale(
        customerId: maria.id,
        lines: const [
          DraftOrderLine(
            product: ProductType.bottle1L,
            quantity: 1,
            status: OrderItemStatus.deliveredPaid,
          ),
        ],
        settledDebtItemIds: [pendingBefore.first.id],
        paymentInputs: const [
          DraftPaymentInput(
            method: PaymentMethod.pagoMovil,
            expectedBs: 95.0,
            receivedBs: 95.0,
          ),
        ],
      );

      expect(order.totalChargedBs, 95.0);
      expect(order.settledDebtAmountBs, 45.0);
      expect(state.pendingDebtItemsForCustomer(maria.id), isEmpty);
    });

    test('garbage collection elimina foto local al entregar envase en custodia', () async {
      final juan = await state.upsertCustomer(name: 'Juan');
      await state.registerSale(
        customerId: juan.id,
        lines: const [
          DraftOrderLine(
            product: ProductType.refill20L,
            quantity: 2,
            status: OrderItemStatus.paidJugAtStore,
            photoPath: '/local/custody/jug_123.jpg',
          ),
        ],
        paymentInputs: const [
          DraftPaymentInput(
            method: PaymentMethod.cashBs,
            expectedBs: 90.0,
            receivedBs: 90.0,
          ),
        ],
      );

      expect(state.custodyItems.length, 1);
      final custodyId = state.custodyItems.first.id;

      await state.markItemDelivered(custodyId);

      expect(state.custodyItems, isEmpty);
      expect(fakeMedia.deletedPhotos, contains('/local/custody/jug_123.jpg'));
      final updated = state.items.firstWhere((i) => i.id == custodyId);
      expect(updated.photoPath, isNull);
      expect(updated.isDelivered, isTrue);
    });

    test('fusión de clientes (Merge) transfiere deudas y elimina duplicado', () async {
      final c1 = await state.upsertCustomer(name: 'Carlos Principal');
      final c2 = await state.upsertCustomer(name: 'Carlitos Duplicado');

      await state.registerSale(
        customerId: c2.id,
        lines: const [
          DraftOrderLine(
            product: ProductType.refill10L,
            quantity: 1,
            status: OrderItemStatus.credit,
          ),
        ],
        paymentInputs: const [],
      );

      await state.mergeCustomers(
        sourceCustomerId: c2.id,
        targetCustomerId: c1.id,
      );

      expect(state.customers.length, 1);
      expect(state.customers.first.id, c1.id);
      expect(state.pendingDebtItemsForCustomer(c1.id).length, 1);
    });

    test('actualiza niveles de tanques y detecta alerta <= 20%', () async {
      await state.updateTankLevels(rawPercent: 15, filteredPercent: 60);
      expect(state.tankLevels.rawWaterPercent, 15);
      expect(state.tankLevels.isRawLow, isTrue);
      expect(state.tankLevels.isFilteredLow, isFalse);
    });

    test('formatea recordatorio WhatsApp con y sin datos de Pago Móvil', () async {
      final ana = await state.upsertCustomer(name: 'Ana Gómez');
      await state.registerSale(
        customerId: ana.id,
        lines: const [
          DraftOrderLine(
            product: ProductType.refill20L,
            quantity: 2,
            status: OrderItemStatus.credit,
          ),
        ],
        paymentInputs: const [],
      );
      final debts = state.pendingDebtItemsForCustomer(ana.id);

      final withPm = WhatsAppService.buildCustomerDebtMessage(
        customer: ana,
        debtItems: debts,
        settings: state.settings,
        includePagoMovil: true,
      );
      expect(withPm, contains('(0134) - Banesco'));
      expect(withPm, contains('04141234567'));
      expect(withPm, contains('V-12345678'));

      final withoutPm = WhatsAppService.buildCustomerDebtMessage(
        customer: ana,
        debtItems: debts,
        settings: state.settings,
        includePagoMovil: false,
      );
      expect(withoutPm, isNot(contains('(0134) - Banesco')));
    });

    test('solo consulta tasa 1 vez al día y guarda preferencia de tema', () async {
      await state.updateSettings(
        state.settings.copyWith(rateUpdatedAt: DateTime.now()),
      );
      expect(state.hasRateFetchedToday, isTrue);

      await state.setThemePreference(AppThemePreference.dark);
      expect(state.settings.themePreference, AppThemePreference.dark);
    });

    test('descuenta Agua Filtrada automáticamente en ventas y entregas diferidas', () async {
      final initialFiltered = state.filteredTank.currentLiters; // 800 L
      final cliente = await state.upsertCustomer(name: 'Pedro');

      // 1. Venta inmediata: 2 recargas 20 L (40 L + 1 L merma) + 1 botella 1 L (1 L + 0 merma) = 42 L
      await state.registerSale(
        lines: const [
          DraftOrderLine(product: ProductType.refill20L, quantity: 2),
          DraftOrderLine(product: ProductType.bottle1L, quantity: 1),
        ],
        paymentInputs: const [
          DraftPaymentInput(
            method: PaymentMethod.cashBs,
            expectedBs: 140,
            receivedBs: 140,
          ),
        ],
      );

      expect(state.filteredTank.currentLiters, closeTo(initialFiltered - 42.0, 1e-6));
      expect(state.tankLogs.first.movementType, TankMovementType.saleDeduction);
      expect(state.tankLogs.first.wasteLiters, closeTo(1.0, 1e-6));

      // 2. Estado diferido (pagado pero envase por traer): NO descuenta al crear, SÍ al entregar.
      final beforeDeferred = state.filteredTank.currentLiters;
      await state.registerSale(
        customerId: cliente.id,
        lines: const [
          DraftOrderLine(
            product: ProductType.refill20L,
            quantity: 1,
            status: OrderItemStatus.paidJugToBring,
          ),
        ],
        paymentInputs: const [
          DraftPaymentInput(
            method: PaymentMethod.cashBs,
            expectedBs: 45,
            receivedBs: 45,
          ),
        ],
      );
      expect(state.filteredTank.currentLiters, closeTo(beforeDeferred, 1e-6));

      final pendingItem = state.allPendingDeliveryItems.first;
      await state.markItemDelivered(pendingItem.id);
      expect(state.filteredTank.currentLiters, closeTo(beforeDeferred - 20.5, 1e-6));
    });

    test('recarga Cruda, transfiere 1:1 a Filtrada y calibra/mide por foto', () async {
      await state.adjustTankLevel(
        tankId: TankId.rawWater,
        targetLiters: 400,
        movementType: TankMovementType.manualAdjust,
      );
      await state.adjustTankLevel(
        tankId: TankId.filteredWater,
        targetLiters: 500,
        movementType: TankMovementType.manualAdjust,
      );

      final added = await state.registerRawTankRefill(liters: 300, notes: 'Cisterna');
      expect(added, closeTo(300, 1e-6));
      expect(state.rawTank.currentLiters, closeTo(700, 1e-6));

      final moved = await state.transferRawToFiltered(liters: 250);
      expect(moved, closeTo(250, 1e-6));
      expect(state.rawTank.currentLiters, closeTo(450, 1e-6));
      expect(state.filteredTank.currentLiters, closeTo(750, 1e-6));

      await state.saveTankPhotoCalibration(
        tankId: TankId.filteredWater,
        isFullPoint: false,
        radiusNormalized: 0.25,
      );
      await state.saveTankPhotoCalibration(
        tankId: TankId.filteredWater,
        isFullPoint: true,
        radiusNormalized: 0.50,
      );
      expect(state.filteredTank.isPhotoCalibrated, isTrue);
      expect(state.rawTank.isPhotoCalibrated, isTrue);

      await state.applyPhotoMeasurement(
        tankId: TankId.filteredWater,
        detectedPercent: 50.0,
        radiusNormalized: 0.333,
      );
      expect(state.filteredTank.currentLiters, closeTo(500.0, 1e-6));
      expect(state.tankLogs.first.movementType, TankMovementType.photoAudit);

      await state.clearTankPhotoCalibration();
      expect(state.filteredTank.isPhotoCalibrated, isFalse);
      expect(state.rawTank.isPhotoCalibrated, isFalse);
      expect(state.filteredTank.calibRMin, isNull);
      expect(state.filteredTank.calibRMax, isNull);
    });
  });
}
