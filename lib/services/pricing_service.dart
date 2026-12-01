import 'package:intl/intl.dart';

import '../models/app_settings.dart';
import '../models/order.dart';
import '../models/product.dart';

/// Servicio puro con todas las reglas de cálculo de precios, redondeo,
/// valoración de deudas (tasa histórica vs. actual) y tolerancia de efectivo.
class PricingService {
  const PricingService._();

  static final NumberFormat _bsFormatter = NumberFormat('#,##0.##', 'es_VE');
  static final NumberFormat _usdFormatter = NumberFormat('#,##0.00', 'en_US');

  /// Precio unitario en USD para productos indexados al dólar; `null` para tarifas fijas en Bs.
  static double? unitPriceUsd(ProductType product, AppSettings settings) {
    final factor = product.baseRefillFactor;
    if (factor == null) return null;
    return settings.baseRefill20LUsd * factor;
  }

  /// Redondea [amountBs] al múltiplo superior configurado (ej. 37 -> 40 con múltiplo 5).
  /// Si el redondeo está desactivado, conserva 2 decimales.
  static double roundBs(double amountBs, AppSettings settings) {
    if (amountBs <= 0) return 0.0;
    if (!settings.roundingEnabled || settings.roundingMultiple <= 1) {
      return (amountBs * 100).round() / 100.0;
    }
    final m = settings.roundingMultiple.toDouble();
    const epsilon = 1e-9;
    final steps = ((amountBs - epsilon) / m).ceil();
    return steps * m;
  }

  /// Calcula el precio unitario en Bs. de un producto según configuración y tasa activa.
  static double unitPriceBs(ProductType product, AppSettings settings) {
    final usd = unitPriceUsd(product, settings);
    if (usd != null) {
      final rawBs = usd * settings.exchangeRateBs;
      return roundBs(rawBs, settings);
    }
    return switch (product) {
      ProductType.bottle1L => settings.bottle1LBs,
      ProductType.jugWithRefill20L => settings.jugWithRefill20LBs,
      ProductType.jugOnly20L => settings.jugOnly20LBs,
      _ => 0.0,
    };
  }

  /// Calcula el monto a cobrar por un ítem adeudado según la política configurada
  /// (monto histórico en Bs. vs. recalculado a tasa actual).
  static double debtAmountBs(OrderItem item, AppSettings settings) {
    if (item.isPaid) return 0.0;
    if (settings.debtRatePolicy == DebtRatePolicy.historical) {
      return item.historicalTotalBs;
    }
    if (item.product.isUsdIndexed) {
      final usdUnit = item.unitPriceUsd ?? unitPriceUsd(item.product, settings);
      if (usdUnit != null) {
        final unitAtCurrentRate = roundBs(
          usdUnit * settings.exchangeRateBs,
          settings,
        );
        return unitAtCurrentRate * item.quantity;
      }
    }
    return item.historicalTotalBs;
  }

  /// Convierte un monto en Bs. a USD referenciales usando la tasa activa.
  static double bsToUsd(double amountBs, double exchangeRateBs) {
    if (exchangeRateBs <= 0) return 0.0;
    return amountBs / exchangeRateBs;
  }

  /// Convierte un monto en USD a Bs. usando la tasa activa.
  static double usdToBs(double amountUsd, double exchangeRateBs) {
    if (exchangeRateBs <= 0) return 0.0;
    return amountUsd * exchangeRateBs;
  }

  /// Verifica si el monto recibido en efectivo es aceptable:
  /// - Si el margen está desactivado (`!cashToleranceEnabled`), acepta cualquier monto > 0.
  /// - Si pagan igual o de más (`receivedBs >= expectedBs`), siempre es válido.
  /// - Si falta dinero, valida que el faltante no exceda `cashToleranceBs`.
  static bool isWithinCashTolerance({
    required double expectedBs,
    required double receivedBs,
    required AppSettings settings,
  }) {
    if (receivedBs < 0) return false;
    if (!settings.cashToleranceEnabled) return true;
    if (receivedBs >= expectedBs - 1e-6) return true;
    return (expectedBs - receivedBs) <= settings.cashToleranceBs + 1e-6;
  }

  static String formatBs(double amount) => '${_bsFormatter.format(amount)} Bs.';

  static String formatUsd(double amount) => '\$${_usdFormatter.format(amount)}';
}
