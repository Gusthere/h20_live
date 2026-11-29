import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../app/app_theme.dart';
import '../models/order.dart';
import '../services/pricing_service.dart';

/// Gráfica de distribución de ingresos recaudados por método de pago (§2.6).
class RevenueMethodChart extends StatelessWidget {
  const RevenueMethodChart({
    super.key,
    required this.revenueByMethodBs,
    required this.totalUsdReceived,
  });

  final Map<PaymentMethod, double> revenueByMethodBs;
  final double totalUsdReceived;

  Color _colorFor(PaymentMethod method) => switch (method) {
    PaymentMethod.cashBs => const Color(0xFF2E7D32),
    PaymentMethod.pagoMovil => const Color(0xFF0277BD),
    PaymentMethod.posCard => const Color(0xFF6A1B9A),
    PaymentMethod.cashUsd => const Color(0xFFEF6C00),
  };

  @override
  Widget build(BuildContext context) {
    final maxAmount = revenueByMethodBs.values.fold<double>(0.0, math.max);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final method in PaymentMethod.values) ...[
          _BarItem(
            label: method.label,
            valueLabel: method == PaymentMethod.cashUsd && totalUsdReceived > 0
                ? '${PricingService.formatUsd(totalUsdReceived)} (${PricingService.formatBs(revenueByMethodBs[method] ?? 0)})'
                : PricingService.formatBs(revenueByMethodBs[method] ?? 0),
            ratio: maxAmount > 0
                ? ((revenueByMethodBs[method] ?? 0) / maxAmount).clamp(0.0, 1.0)
                : 0.0,
            color: _colorFor(method),
          ),
          const SizedBox(height: 8),
        ],
      ],
    );
  }
}

/// Gráfica comparativa de volumen y estado de botellones (§2.6).
class BottleVolumeChart extends StatelessWidget {
  const BottleVolumeChart({
    super.key,
    required this.unitsCash,
    required this.unitsCreditUnpaid,
    required this.unitsPaidUndelivered,
  });

  final int unitsCash;
  final int unitsCreditUnpaid;
  final int unitsPaidUndelivered;

  @override
  Widget build(BuildContext context) {
    final maxUnits = [
      unitsCash,
      unitsCreditUnpaid,
      unitsPaidUndelivered,
    ].fold<int>(0, math.max);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _BarItem(
          label: 'Al contado (Entregado y Pagado)',
          valueLabel: '$unitsCash uds.',
          ratio: maxUnits > 0 ? unitsCash / maxUnits : 0.0,
          color: const Color(0xFF00838F),
        ),
        const SizedBox(height: 8),
        _BarItem(
          label: 'Fiados aún sin pagar',
          valueLabel: '$unitsCreditUnpaid uds.',
          ratio: maxUnits > 0 ? unitsCreditUnpaid / maxUnits : 0.0,
          color: const Color(0xFFC62828),
        ),
        const SizedBox(height: 8),
        _BarItem(
          label: 'Pagados aún sin entregar',
          valueLabel: '$unitsPaidUndelivered uds.',
          ratio: maxUnits > 0 ? unitsPaidUndelivered / maxUnits : 0.0,
          color: const Color(0xFF1565C0),
        ),
      ],
    );
  }
}

class _BarItem extends StatelessWidget {
  const _BarItem({
    required this.label,
    required this.valueLabel,
    required this.ratio,
    required this.color,
  });

  final String label;
  final String valueLabel;
  final double ratio;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final tokens = H2oColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
              child: Text(
                label,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: tokens.ink,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              valueLabel,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
                color: tokens.ink,
              ),
            ),
          ],
        ),
        const SizedBox(height: 5),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: SizedBox(
            height: 10,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final barWidth = ratio > 0
                    ? math.max(8.0, constraints.maxWidth * ratio)
                    : 0.0;
                return Stack(
                  children: [
                    Container(
                      width: constraints.maxWidth,
                      color: tokens.neutralTint,
                    ),
                    Container(width: barWidth, color: color),
                  ],
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}
