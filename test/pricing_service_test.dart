import 'package:flutter_test/flutter_test.dart';
import 'package:h20_live/models/app_settings.dart';
import 'package:h20_live/models/order.dart';
import 'package:h20_live/models/product.dart';
import 'package:h20_live/services/pricing_service.dart';
import 'package:h20_live/utils/number_formatting.dart';

void main() {
  group('PricingService - catálogo y redondeo', () {
    const baseSettings = AppSettings(
      baseRefill20LUsd: 0.70,
      bottle1LBs: 50.0,
      jugWithRefill20LBs: 9000.0,
      jugOnly20LBs: 0.0,
      exchangeRateBs: 60.0,
      roundingEnabled: true,
      roundingMultiple: 5,
    );

    test('calcula precios proporcionales en USD desde recarga 20 L', () {
      expect(
        PricingService.unitPriceUsd(ProductType.refill20L, baseSettings),
        closeTo(0.70, 1e-9),
      );
      expect(
        PricingService.unitPriceUsd(ProductType.refill15L, baseSettings),
        closeTo(0.525, 1e-9),
      );
      expect(
        PricingService.unitPriceUsd(ProductType.refill10L, baseSettings),
        closeTo(0.35, 1e-9),
      );
      expect(
        PricingService.unitPriceUsd(ProductType.refill5L, baseSettings),
        closeTo(0.175, 1e-9),
      );
      expect(
        PricingService.unitPriceUsd(ProductType.bottle1L, baseSettings),
        isNull,
      );
    });

    test('redondea al múltiplo de 5 superior por defecto (ej. 37 -> 40)', () {
      expect(PricingService.roundBs(37.0, baseSettings), 40.0);
      expect(PricingService.roundBs(40.0, baseSettings), 40.0);
      expect(PricingService.roundBs(35.01, baseSettings), 40.0);
      expect(PricingService.roundBs(0.0, baseSettings), 0.0);

      // 0.70 * 60 = 42 -> 45 Bs.
      expect(
        PricingService.unitPriceBs(ProductType.refill20L, baseSettings),
        45.0,
      );
      // 0.525 * 60 = 31.5 -> 35 Bs.
      expect(
        PricingService.unitPriceBs(ProductType.refill15L, baseSettings),
        35.0,
      );
      // 0.35 * 60 = 21 -> 25 Bs.
      expect(
        PricingService.unitPriceBs(ProductType.refill10L, baseSettings),
        25.0,
      );
      // 0.175 * 60 = 10.5 -> 15 Bs.
      expect(
        PricingService.unitPriceBs(ProductType.refill5L, baseSettings),
        15.0,
      );
    });

    test('permite desactivar redondeo o cambiar múltiplo', () {
      final noRounding = baseSettings.copyWith(roundingEnabled: false);
      expect(
        PricingService.unitPriceBs(ProductType.refill15L, noRounding),
        31.5,
      );

      final multiple10 = baseSettings.copyWith(roundingMultiple: 10);
      expect(PricingService.roundBs(42.0, multiple10), 50.0);
    });

    test('tarifas fijas en Bs. no dependen de la tasa del dólar', () {
      final highRate = baseSettings.copyWith(exchangeRateBs: 120.0);
      expect(
        PricingService.unitPriceBs(ProductType.bottle1L, highRate),
        50.0,
      );
      expect(
        PricingService.unitPriceBs(ProductType.jugWithRefill20L, highRate),
        9000.0,
      );
      expect(
        PricingService.unitPriceBs(ProductType.jugOnly20L, highRate),
        0.0,
      );
    });
  });

  group('PricingService - política de fiados y tolerancia de efectivo', () {
    final now = DateTime(2026, 11, 29, 10, 0);
    final creditRefill = OrderItem(
      id: 'item-1',
      orderId: 'ord-1',
      customerId: 'cust-1',
      product: ProductType.refill20L,
      quantity: 2,
      status: OrderItemStatus.credit,
      unitPriceBs: 45.0,
      unitPriceUsd: 0.70,
      exchangeRateAtSale: 60.0,
      isPaid: false,
      isDelivered: true,
      createdAt: now,
      updatedAt: now,
    );

    test('cobra monto histórico cuando la política es historical', () {
      const settings = AppSettings(
        exchangeRateBs: 100.0,
        debtRatePolicy: DebtRatePolicy.historical,
      );
      expect(PricingService.debtAmountBs(creditRefill, settings), 90.0);
    });

    test('recalcula a tasa actual cuando la política es currentRate', () {
      const settings = AppSettings(
        exchangeRateBs: 100.0,
        roundingEnabled: true,
        roundingMultiple: 5,
        debtRatePolicy: DebtRatePolicy.currentRate,
      );
      // 0.70 * 100 = 70 Bs. * 2 = 140 Bs.
      expect(PricingService.debtAmountBs(creditRefill, settings), 140.0);
    });

    test('valida margen de faltante en efectivo, permite pago de más y desactivación', () {
      const settings = AppSettings(
        cashToleranceEnabled: true,
        cashToleranceBs: 10.0,
      );
      expect(
        PricingService.isWithinCashTolerance(
          expectedBs: 100.0,
          receivedBs: 90.0,
          settings: settings,
        ),
        isTrue,
      );
      // Pagar de más siempre está permitido (incluso por encima de 10 Bs.)
      expect(
        PricingService.isWithinCashTolerance(
          expectedBs: 100.0,
          receivedBs: 150.0,
          settings: settings,
        ),
        isTrue,
      );
      expect(
        PricingService.isWithinCashTolerance(
          expectedBs: 100.0,
          receivedBs: 85.0,
          settings: settings,
        ),
        isFalse,
      );

      // Si se desactiva el margen, permite cualquier monto >= 0
      const disabled = AppSettings(cashToleranceEnabled: false);
      expect(
        PricingService.isWithinCashTolerance(
          expectedBs: 100.0,
          receivedBs: 50.0,
          settings: disabled,
        ),
        isTrue,
      );
    });

    test('NumberFormatting formatea y parsea miles con punto y decimales con coma', () {
      expect(NumberFormatting.formatInput(9000, maxDecimals: 0), '9.000');
      expect(
        NumberFormatting.formatInput(1250.5, fixedDecimals: true),
        '1.250,50',
      );
      expect(NumberFormatting.parseDouble('9.000'), 9000.0);
      expect(NumberFormatting.parseDouble('1.250,50'), 1250.5);
      expect(NumberFormatting.parseDouble('0,70'), 0.7);
    });
  });
}
