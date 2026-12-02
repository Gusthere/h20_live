import 'package:flutter_test/flutter_test.dart';
import 'package:h20_live/models/order.dart';
import 'package:h20_live/models/product.dart';
import 'package:h20_live/models/tank.dart';
import 'package:h20_live/services/tank_inventory_service.dart';

OrderItem _buildItem({
  required ProductType product,
  int quantity = 1,
  OrderItemStatus status = OrderItemStatus.deliveredPaid,
  bool? jugIsFilled,
}) {
  final now = DateTime(2026, 12, 1, 10, 0);
  return OrderItem(
    id: 'item-${product.code}',
    orderId: 'order-1',
    product: product,
    quantity: quantity,
    status: status,
    unitPriceBs: 45,
    unitPriceUsd: 0.75,
    exchangeRateAtSale: 60,
    isPaid: status.isPaidInitially,
    isDelivered: status.isDeliveredInitially,
    jugIsFilled: jugIsFilled,
    createdAt: now,
    updatedAt: now,
  );
}

void main() {
  group('TankInventoryService - fórmula proyectiva 1/r', () {
    test('retorna 0% en r_min, 100% en r_max e interpola inversamente', () {
      const rMin = 0.25;
      const rMax = 0.50;

      final atMin = TankInventoryService.calculateFillPercentFromRadius(
        radius: rMin,
        rMin: rMin,
        rMax: rMax,
      );
      final atMax = TankInventoryService.calculateFillPercentFromRadius(
        radius: rMax,
        rMin: rMin,
        rMax: rMax,
      );
      // 1/r_min = 4, 1/r_max = 2 -> punto medio en 1/r es 3 => r = 1/3 ≈ 0.333333
      final atMid = TankInventoryService.calculateFillPercentFromRadius(
        radius: 1.0 / 3.0,
        rMin: rMin,
        rMax: rMax,
      );

      expect(atMin, closeTo(0.0, 1e-6));
      expect(atMax, closeTo(100.0, 1e-6));
      expect(atMid, closeTo(50.0, 1e-6));
    });

    test('aplica clamp [0.0, 100.0] fuera de rango y null con calibración inválida', () {
      expect(
        TankInventoryService.calculateFillPercentFromRadius(
          radius: 0.10,
          rMin: 0.25,
          rMax: 0.50,
        ),
        0.0,
      );
      expect(
        TankInventoryService.calculateFillPercentFromRadius(
          radius: 0.80,
          rMin: 0.25,
          rMax: 0.50,
        ),
        100.0,
      );
      expect(
        TankInventoryService.calculateFillPercentFromRadius(
          radius: 0.30,
          rMin: 0.50,
          rMax: 0.25,
        ),
        isNull,
      );
      expect(
        TankInventoryService.calculateFillPercentFromRadius(
          radius: 0.30,
          rMin: null,
          rMax: 0.50,
        ),
        isNull,
      );
    });
  });

  group('TankInventoryService - deducción de ventas y merma de enjuague', () {
    test('aplica 500 ml de merma en botellones y 0 ml en botella 1 L o solo envase', () {
      final breakdown = TankInventoryService.calculateDeductionForItems(
        items: [
          _buildItem(product: ProductType.refill20L, quantity: 2), // 40 L + 1.0 L
          _buildItem(product: ProductType.jugWithRefill20L, quantity: 1), // 20 L + 0.5 L
          _buildItem(product: ProductType.bottle1L, quantity: 3), // 3 L + 0 L
          _buildItem(product: ProductType.jugOnly20L, quantity: 2), // 0 L + 0 L
        ],
        bottleRinseWasteMl: 500,
      );

      expect(breakdown.netLiters, closeTo(63.0, 1e-6));
      expect(breakdown.rinseWasteLiters, closeTo(1.5, 1e-6));
      expect(breakdown.totalLiters, closeTo(64.5, 1e-6));
    });

    test('respeta momento de consumo según estado especial (creación vs entrega)', () {
      final paidToBring = _buildItem(
        product: ProductType.refill20L,
        status: OrderItemStatus.paidJugToBring,
      );
      final unpaidEmptyAtStore = _buildItem(
        product: ProductType.refill20L,
        status: OrderItemStatus.unpaidJugAtStore,
        jugIsFilled: false,
      );
      final unpaidFilledAtStore = _buildItem(
        product: ProductType.refill20L,
        status: OrderItemStatus.unpaidJugAtStore,
        jugIsFilled: true,
      );
      final paidAtStore = _buildItem(
        product: ProductType.refill20L,
        status: OrderItemStatus.paidJugAtStore,
        jugIsFilled: true,
      );
      final paidEmptyAtStore = _buildItem(
        product: ProductType.refill20L,
        status: OrderItemStatus.paidJugAtStore,
        jugIsFilled: false,
      );

      expect(TankInventoryService.itemConsumesWaterAtCreation(paidToBring), isFalse);
      expect(TankInventoryService.itemConsumesWaterOnDelivery(paidToBring), isTrue);

      expect(TankInventoryService.itemConsumesWaterAtCreation(unpaidEmptyAtStore), isFalse);
      expect(TankInventoryService.itemConsumesWaterOnDelivery(unpaidEmptyAtStore), isTrue);

      expect(TankInventoryService.itemConsumesWaterAtCreation(unpaidFilledAtStore), isTrue);
      expect(TankInventoryService.itemConsumesWaterOnDelivery(unpaidFilledAtStore), isFalse);

      expect(TankInventoryService.itemConsumesWaterAtCreation(paidAtStore), isTrue);
      expect(TankInventoryService.itemConsumesWaterOnDelivery(paidAtStore), isFalse);

      expect(TankInventoryService.itemConsumesWaterAtCreation(paidEmptyAtStore), isFalse);
      expect(TankInventoryService.itemConsumesWaterOnDelivery(paidEmptyAtStore), isTrue);
    });
  });

  group('TankInventoryService - transferencia 1:1 Cruda → Filtrada', () {
    test('limita la transferencia al mínimo entre Cruda disponible y espacio libre en Filtrada', () {
      final now = DateTime(2026, 12, 1);
      final raw = TankEntity(
        id: TankId.rawWater,
        usableCapacityLiters: 1000,
        currentLiters: 180,
        updatedAt: now,
      );
      final filtered = TankEntity(
        id: TankId.filteredWater,
        usableCapacityLiters: 1000,
        currentLiters: 850, // espacio libre: 150 L
        updatedAt: now,
      );

      expect(
        TankInventoryService.clampTransferLiters(
          requestedLiters: 300,
          rawTank: raw,
          filteredTank: filtered,
        ),
        closeTo(150.0, 1e-6),
      );
      expect(
        TankInventoryService.clampTransferLiters(
          requestedLiters: 100,
          rawTank: raw,
          filteredTank: filtered,
        ),
        closeTo(100.0, 1e-6),
      );
    });
  });

  group('TankInventoryService - rendimiento de filtración y estimación 20 L', () {
    test('estima recargas completas de 20 L incluyendo merma de enjuague', () {
      // 1000 L / (20 + 0.5) = 48.78 -> 48 recargas completas
      expect(
        TankInventoryService.estimateRefills20L(
          availableLiters: 1000,
          bottleRinseWasteMl: 500,
        ),
        48,
      );
      // Sin merma: 1000 / 20 = 50 recargas
      expect(
        TankInventoryService.estimateRefills20L(
          availableLiters: 1000,
          bottleRinseWasteMl: 0,
        ),
        50,
      );
      expect(
        TankInventoryService.estimateRefills20L(
          availableLiters: 10,
          bottleRinseWasteMl: 500,
        ),
        0,
      );
    });

    test('calcula consumo de cruda y rechazo con 50% por defecto y rendimiento personalizado', () {
      final now = DateTime(2026, 12, 2);
      final raw = TankEntity(
        id: TankId.rawWater,
        usableCapacityLiters: 1000,
        currentLiters: 300,
        updatedAt: now,
      );
      final filtered = TankEntity(
        id: TankId.filteredWater,
        usableCapacityLiters: 1000,
        currentLiters: 500, // espacio libre: 500 L
        updatedAt: now,
      );

      // 50% rendimiento: con 300 L de Cruda máximo puede producir 150 L de Filtrada
      final at50 = TankInventoryService.calculateFiltrationTransfer(
        requestedFilteredLiters: 200,
        rawTank: raw,
        filteredTank: filtered,
        yieldPercent: 50,
      );
      expect(at50.filteredAddedLiters, closeTo(150.0, 1e-6));
      expect(at50.rawConsumedLiters, closeTo(300.0, 1e-6));
      expect(at50.rejectionWasteLiters, closeTo(150.0, 1e-6));

      // 80% rendimiento: para +160 L filtrada consume 200 L de cruda y rechaza 40 L
      final at80 = TankInventoryService.calculateFiltrationTransfer(
        requestedFilteredLiters: 160,
        rawTank: raw,
        filteredTank: filtered,
        yieldPercent: 80,
      );
      expect(at80.filteredAddedLiters, closeTo(160.0, 1e-6));
      expect(at80.rawConsumedLiters, closeTo(200.0, 1e-6));
      expect(at80.rejectionWasteLiters, closeTo(40.0, 1e-6));
    });
  });
}
