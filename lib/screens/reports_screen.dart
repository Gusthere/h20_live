import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../app/app_state.dart';
import '../services/pricing_service.dart';
import '../services/whatsapp_service.dart';
import '../widgets/cylindrical_tank.dart';
import '../widgets/report_charts.dart';

/// Pantalla de reportes diarios y semanales con exportación gráfica + texto a WhatsApp (§2.6A).
class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key, required this.appState});

  final AppState appState;

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  final GlobalKey _reportCardKey = GlobalKey();
  bool _weekly = false;
  bool _isExporting = false;

  Future<Uint8List?> _captureReportCardPng() async {
    try {
      final boundary =
          _reportCardKey.currentContext?.findRenderObject()
              as RenderRepaintBoundary?;
      if (boundary == null) return null;
      final image = await boundary.toImage(pixelRatio: 2.5);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      return byteData?.buffer.asUint8List();
    } catch (_) {
      return null;
    }
  }

  Future<void> _shareToWhatsApp(ReportSummary summary) async {
    if (_isExporting) return;
    setState(() => _isExporting = true);
    try {
      final text = WhatsAppService.buildGeneralReportText(
        summary: summary,
        settings: widget.appState.settings,
      );
      final pngBytes = await _captureReportCardPng();
      await WhatsAppService.shareGeneralReport(
        summaryText: text,
        cardImageBytes: pngBytes,
      );
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  Future<void> _copyReportText(ReportSummary summary) async {
    final text = WhatsAppService.buildGeneralReportText(
      summary: summary,
      settings: widget.appState.settings,
    );
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Resumen copiado al portapapeles')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final summary = widget.appState.buildReportSummary(weekly: _weekly);
    final dateFmt = DateFormat('dd/MM/yyyy');

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(
              value: false,
              label: Text('Cierre Diario'),
              icon: Icon(Icons.today),
            ),
            ButtonSegment(
              value: true,
              label: Text('Semanal (7 días)'),
              icon: Icon(Icons.date_range),
            ),
          ],
          selected: {_weekly},
          onSelectionChanged: (set) => setState(() => _weekly = set.first),
        ),
        const SizedBox(height: 14),

        // Tarjeta consolidada exportable como imagen PNG
        RepaintBoundary(
          key: _reportCardKey,
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: const Color(0xFFB3E5FC), width: 1.5),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x12000000),
                  blurRadius: 10,
                  offset: Offset(0, 4),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Encabezado del reporte
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: const Color(0xFFE1F5FE),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        Icons.water_drop,
                        color: Color(0xFF0277BD),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'H2O Live · Reporte ${summary.periodLabel}',
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w900,
                              color: Color(0xFF0B3C5D),
                            ),
                          ),
                          Text(
                            _weekly
                                ? '${dateFmt.format(summary.fromDate)} al ${dateFmt.format(summary.toDate)}'
                                : dateFmt.format(summary.fromDate),
                            style: const TextStyle(
                              fontSize: 12,
                              color: Colors.black54,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),

                // Total recaudado
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFF01579B),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'TOTAL RECAUDADO',
                        style: TextStyle(
                          color: Colors.white70,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        PricingService.formatBs(summary.totalRevenueBs),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 22,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // 1. Gráfica de Ingresos por Método de Pago
                const Text(
                  'Ingresos por método de pago',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                ),
                const SizedBox(height: 8),
                RevenueMethodChart(
                  revenueByMethodBs: summary.revenueByMethodBs,
                  totalUsdReceived: summary.totalUsdReceived,
                ),
                const Divider(height: 20),

                // 2. Gráfica de Volumen / Estado de Botellones
                const Text(
                  'Volumen y estado de botellones',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                ),
                const SizedBox(height: 8),
                BottleVolumeChart(
                  unitsCash: summary.unitsSoldCash,
                  unitsCreditUnpaid: summary.unitsCreditUnpaid,
                  unitsPaidUndelivered: summary.unitsPaidUndelivered,
                ),
                const Divider(height: 20),

                // 3. Miniatura de los Dos Tanques Cilíndricos
                const Text(
                  'Nivel actual de tanques',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    CylindricalTankWidget(
                      title: 'Tanque 1 (Cruda)',
                      subtitle: '',
                      percent: summary.tankLevels.rawWaterPercent,
                      baseWaterColor: const Color(0xFF5C8D89),
                      width: 78,
                      height: 112,
                      compact: true,
                    ),
                    CylindricalTankWidget(
                      title: 'Tanque 2 (Filtrada)',
                      subtitle: '',
                      percent: summary.tankLevels.filteredWaterPercent,
                      baseWaterColor: const Color(0xFF0288D1),
                      width: 78,
                      height: 112,
                      compact: true,
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // Resumen de pendientes activos
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF5F8FA),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Pendientes activos: ${summary.activePendingCount}',
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 12,
                        ),
                      ),
                      Text(
                        'Por cobrar: ${PricingService.formatBs(summary.totalActiveDebtBs)}',
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 12,
                          color: Color(0xFFC62828),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),

        // Botones de Exportación Rápida a WhatsApp
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: _isExporting
                    ? null
                    : () => _shareToWhatsApp(summary),
                icon: _isExporting
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.share),
                label: const Text('Compartir WhatsApp'),
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF1B8E3E),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
              ),
            ),
            const SizedBox(width: 10),
            OutlinedButton.icon(
              onPressed: () => _copyReportText(summary),
              icon: const Icon(Icons.copy),
              label: const Text('Copiar texto'),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  vertical: 14,
                  horizontal: 14,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
