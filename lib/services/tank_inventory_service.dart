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

  /// Calcula los litros efectivos que se pueden transferir 1:1 de Cruda → Filtrada,
  /// limitado por el agua disponible en Cruda y el espacio libre en Filtrada.
  static double clampTransferLiters({
    required double requestedLiters,
    required TankEntity rawTank,
    required TankEntity filteredTank,
  }) {
    if (requestedLiters <= 0) return 0.0;
    final maxAllowed = rawTank.currentLiters < filteredTank.freeCapacityLiters
        ? rawTank.currentLiters
        : filteredTank.freeCapacityLiters;
    return requestedLiters.clamp(0.0, maxAllowed);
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
