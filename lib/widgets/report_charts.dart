import 'package:material_ui/material_ui.dart';

import '../app/app_theme.dart';
import '../models/order.dart';
import '../services/pricing_service.dart';

/// Gráfica de distribución porcentual de ingresos recaudados por método de pago (§2.6).
///
/// Muestra una barra apilada proporcional al 100% del total recaudado y el desglose
/// con porcentaje real de cada método (nunca relativo al máximo individual).
class RevenueMethodChart extends StatelessWidget {
  const RevenueMethodChart({
    super.key,
    required this.revenueByMethodBs,
    required this.totalUsdReceived,
  });

  final Map<PaymentMethod, double> revenueByMethodBs;
  final double totalUsdReceived;

  Color _colorFor(PaymentMethod method) => switch (method) {
    PaymentMethod.posCard => const Color(0xFF8B5CF6),
    PaymentMethod.pagoMovil => const Color(0xFF0284C7),
    PaymentMethod.cashBs => const Color(0xFF16A34A),
    PaymentMethod.cashUsd => const Color(0xFFF59E0B),
  };

  @override
  Widget build(BuildContext context) {
    final orderedMethods = [
      PaymentMethod.posCard,
      PaymentMethod.pagoMovil,
      PaymentMethod.cashBs,
      PaymentMethod.cashUsd,
    ];
    final total = orderedMethods.fold<double>(
      0.0,
      (sum, m) => sum + (revenueByMethodBs[m] ?? 0.0),
    );

    final segments = [
      for (final m in orderedMethods)
        _ChartSegment(
          label: m.label,
          valueLabel: m == PaymentMethod.cashUsd && totalUsdReceived > 0
              ? '${PricingService.formatUsd(totalUsdReceived)} (${PricingService.formatBs(revenueByMethodBs[m] ?? 0)})'
              : PricingService.formatBs(revenueByMethodBs[m] ?? 0),
          value: revenueByMethodBs[m] ?? 0.0,
          color: _colorFor(m),
        ),
    ];

    return _ProportionalBreakdownChart(
      segments: segments,
      total: total,
      emptyMessage: 'Sin ingresos registrados en este período.',
    );
  }
}

/// Gráfica comparativa de volumen y estado de botellones proporcional al 100% (§2.6).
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
    final total = (unitsCash + unitsCreditUnpaid + unitsPaidUndelivered)
        .toDouble();

    final segments = [
      _ChartSegment(
        label: 'Al contado (Entregado y Pagado)',
        valueLabel: '$unitsCash uds.',
        value: unitsCash.toDouble(),
        color: const Color(0xFF06B6D4),
      ),
      _ChartSegment(
        label: 'Fiados aún sin pagar',
        valueLabel: '$unitsCreditUnpaid uds.',
        value: unitsCreditUnpaid.toDouble(),
        color: const Color(0xFFEF4444),
      ),
      _ChartSegment(
        label: 'Pagados aún sin entregar',
        valueLabel: '$unitsPaidUndelivered uds.',
        value: unitsPaidUndelivered.toDouble(),
        color: const Color(0xFF3B82F6),
      ),
    ];

    return _ProportionalBreakdownChart(
      segments: segments,
      total: total,
      emptyMessage: 'Sin unidades registradas en este período.',
    );
  }
}

class _ChartSegment {
  const _ChartSegment({
    required this.label,
    required this.valueLabel,
    required this.value,
    required this.color,
  });

  final String label;
  final String valueLabel;
  final double value;
  final Color color;
}

class _ProportionalBreakdownChart extends StatelessWidget {
  const _ProportionalBreakdownChart({
    required this.segments,
    required this.total,
    required this.emptyMessage,
  });

  final List<_ChartSegment> segments;
  final double total;
  final String emptyMessage;

  @override
  Widget build(BuildContext context) {
    final tokens = H2oColors.of(context);
    final activeSegments = segments.where((s) => s.value > 0).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Barra apilada al 100% del total (resumen visual inmediato)
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: SizedBox(
            height: 14,
            width: double.infinity,
            child: activeSegments.isEmpty || total <= 0
                ? Container(color: tokens.neutralTint)
                : Row(
                    children: [
                      for (var i = 0; i < activeSegments.length; i++) ...[
                        Expanded(
                          flex: (activeSegments[i].value * 1000)
                              .round()
                              .clamp(1, 100000000),
                          child: Container(color: activeSegments[i].color),
                        ),
                        if (i < activeSegments.length - 1)
                          SizedBox(
                            width: 2,
                            child: ColoredBox(color: tokens.card),
                          ),
                      ],
                    ],
                  ),
          ),
        ),
        const SizedBox(height: 12),

        if (total <= 0)
          Text(
            emptyMessage,
            style: TextStyle(fontSize: 12.5, color: tokens.muted),
          )
        else
          for (final seg in segments) ...[
            _LegendRow(
              segment: seg,
              ratio: total > 0 ? (seg.value / total).clamp(0.0, 1.0) : 0.0,
            ),
            const SizedBox(height: 8),
          ],
      ],
    );
  }
}

class _LegendRow extends StatelessWidget {
  const _LegendRow({required this.segment, required this.ratio});

  final _ChartSegment segment;
  final double ratio;

  @override
  Widget build(BuildContext context) {
    final tokens = H2oColors.of(context);
    final pct = (ratio * 100).round();
    final isZero = segment.value <= 0;

    return Row(
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            color: isZero
                ? segment.color.withValues(alpha: 0.35)
                : segment.color,
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            segment.label,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: isZero ? FontWeight.w500 : FontWeight.w600,
              color: isZero ? tokens.muted : tokens.ink,
            ),
          ),
        ),
        const SizedBox(width: 6),
        Text(
          '$pct%',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: isZero ? tokens.muted : segment.color,
          ),
        ),
        const SizedBox(width: 10),
        Text(
          segment.valueLabel,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: isZero ? FontWeight.w500 : FontWeight.w800,
            color: isZero ? tokens.muted : tokens.ink,
          ),
        ),
      ],
    );
  }
}
