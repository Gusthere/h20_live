import '../models/order.dart';
import '../models/product.dart';
import '../models/tank.dart';

/// Desglose de agua filtrada consumida por un conjunto de ítems despachados.
class WaterDeductionBreakdown {
  const WaterDeductionBreakdown({
    required this.netLiters,
    required this.rinseWasteLiters,
  });

  final double netLiters;
  final double rinseWasteLiters;

  double get totalLiters => netLiters + rinseWasteLiters;
}

/// Desglose de una filtración Tanque 1 (Cruda) → Tanque 2 (Filtrada) considerando
/// el rendimiento de ósmosis inversa (por defecto 50%: se pierde la mitad en rechazo).
class FiltrationTransferBreakdown {
  const FiltrationTransferBreakdown({
    required this.filteredAddedLiters,
    required this.rawConsumedLiters,
    required this.rejectionWasteLiters,
  });

  final double filteredAddedLiters;
  final double rawConsumedLiters;
  final double rejectionWasteLiters;

  bool get hasTransfer => filteredAddedLiters > 0 && rawConsumedLiters > 0;
}

/// Reglas puras de inventario de agua para los dos tanques independientes
/// (deducción por ventas/entregas, transferencia 1:1 y fórmula proyectiva 1/r).
class TankInventoryService {
  const TankInventoryService._();

  /// Calcula el consumo de Agua Filtrada para una lista de ítems despachados.
  ///
  /// - Suma `product.netWaterLiters * quantity`.
  /// - Suma `bottleRinseWasteMl / 1000 * quantity` SOLO en productos con
  ///   `appliesBottleRinseWaste == true` (excluye Botella 1 L y Solo Envase).
  static WaterDeductionBreakdown calculateDeductionForItems({
    required Iterable<OrderItem> items,
    required int bottleRinseWasteMl,
  }) {
    var net = 0.0;
    var waste = 0.0;
    final wastePerJugLiters = bottleRinseWasteMl.clamp(0, 5000) / 1000.0;

    for (final item in items) {
      if (item.quantity <= 0) continue;
      final itemNet = item.product.netWaterLiters * item.quantity;
      if (itemNet <= 0) continue;
      net += itemNet;
      if (item.product.appliesBottleRinseWaste) {
        waste += wastePerJugLiters * item.quantity;
      }
    }

    return WaterDeductionBreakdown(netLiters: net, rinseWasteLiters: waste);
  }

  /// Determina si un ítem recién registrado ya consumió agua filtrada físicamente
  /// (entregado al instante o dejado ya lleno en el local).
  ///
  /// En `paidJugToBring` (envase por traer) o `unpaidJugAtStore` con `jugIsFilled == false`
  /// (envase vacío), el agua se descuenta al marcarlo como entregado.
  static bool itemConsumesWaterAtCreation(OrderItem item) {
    if (item.product.netWaterLiters <= 0) return false;
    return switch (item.status) {
      OrderItemStatus.deliveredPaid => true,
      OrderItemStatus.credit => true,
      OrderItemStatus.paidJugAtStore => item.jugIsFilled != false,
      OrderItemStatus.paidJugToBring => false,
      OrderItemStatus.unpaidJugAtStore => item.jugIsFilled == true,
    };
  }

  /// Determina si marcar como entregado este ítem debe descontar el agua filtrada
  /// (porque todavía no se había descontado al crear la orden).
  static bool itemConsumesWaterOnDelivery(OrderItem item) {
    if (item.product.netWaterLiters <= 0) return false;
    return !itemConsumesWaterAtCreation(item);
  }

  /// Estima cuántas recargas estándar de **20 L** representa el agua disponible
  /// en el Tanque 2 (Agua Filtrada), descontando la merma de enjuague por botellón.
  static int estimateRefills20L({
    required double availableLiters,
    required int bottleRinseWasteMl,
  }) {
    if (availableLiters <= 0) return 0;
    final litersPerJug = 20.0 + (bottleRinseWasteMl.clamp(0, 5000) / 1000.0);
    if (litersPerJug <= 0) return 0;
    return ((availableLiters + 1e-9) / litersPerJug).floor();
  }

  /// Calcula el desglose real de una filtración de Agua Cruda → Agua Filtrada
  /// aplicando el rendimiento [yieldPercent] (por defecto 50%: 200 L cruda → 100 L filtrada + 100 L rechazo).
  static FiltrationTransferBreakdown calculateFiltrationTransfer({
    required double requestedFilteredLiters,
    required TankEntity rawTank,
    required TankEntity filteredTank,
    int yieldPercent = 50,
  }) {
    if (requestedFilteredLiters <= 0 ||
        rawTank.currentLiters <= 0 ||
        filteredTank.freeCapacityLiters <= 0) {
      return const FiltrationTransferBreakdown(
        filteredAddedLiters: 0.0,
        rawConsumedLiters: 0.0,
        rejectionWasteLiters: 0.0,
      );
    }

    final yieldRatio = yieldPercent.clamp(10, 100) / 100.0;
    final maxFilteredFromRaw = rawTank.currentLiters * yieldRatio;
    final maxAllowedFiltered =
        maxFilteredFromRaw < filteredTank.freeCapacityLiters
            ? maxFilteredFromRaw
            : filteredTank.freeCapacityLiters;

    final filteredAdded = requestedFilteredLiters.clamp(0.0, maxAllowedFiltered);
    final rawConsumed = (filteredAdded / yieldRatio).clamp(
      0.0,
      rawTank.currentLiters,
    );
    final rejectionWaste = (rawConsumed - filteredAdded).clamp(
      0.0,
      rawConsumed,
    );

    return FiltrationTransferBreakdown(
      filteredAddedLiters: filteredAdded,
      rawConsumedLiters: rawConsumed,
      rejectionWasteLiters: rejectionWaste,
    );
  }

  /// Calcula los litros efectivos de Agua Filtrada que se pueden obtener desde Cruda,
  /// limitado por el agua disponible en Cruda (según [yieldPercent]) y el espacio libre en Filtrada.
  static double clampTransferLiters({
    required double requestedLiters,
    required TankEntity rawTank,
    required TankEntity filteredTank,
    int yieldPercent = 100,
  }) {
    return calculateFiltrationTransfer(
      requestedFilteredLiters: requestedLiters,
      rawTank: rawTank,
      filteredTank: filteredTank,
      yieldPercent: yieldPercent,
    ).filteredAddedLiters;
  }

  /// Fórmula proyectiva inversa (1/r) para calcular el porcentaje útil de llenado:
  ///
  /// `P(r) = 100 * ((1/r - 1/r_min) / (1/r_max - 1/r_min))`, acotado a `[0.0, 100.0]`.
  ///
  /// Requiere `r > 0` y `r_max > r_min > 0`.
  static double? calculateFillPercentFromRadius({
    required double radius,
    required double? rMin,
    required double? rMax,
  }) {
    if (radius <= 0 || rMin == null || rMax == null) return null;
    if (rMin <= 0 || rMax <= rMin) return null;

    final invR = 1.0 / radius;
    final invMin = 1.0 / rMin;
    final invMax = 1.0 / rMax;
    final denom = invMax - invMin;
    if (denom.abs() < 1e-12) return null;

    final percent = 100.0 * ((invR - invMin) / denom);
    return percent.clamp(0.0, 100.0);
  }
}
