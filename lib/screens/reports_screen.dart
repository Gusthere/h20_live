import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../app/app_state.dart';
import '../app/app_theme.dart';
import '../services/pricing_service.dart';
import '../services/whatsapp_service.dart';
import '../widgets/coach_mark_tour.dart';
import '../widgets/cylindrical_tank.dart';
import '../widgets/h2o_logo_icon.dart';
import '../widgets/report_charts.dart';

/// Pantalla de reportes diarios y semanales con exportación gráfica + texto a WhatsApp (§2.6A).
class ReportsScreen extends StatefulWidget {
  const ReportsScreen({
    super.key,
    required this.appState,
    this.guideController,
  });

  final AppState appState;
  final ScreenGuideController? guideController;

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  final GlobalKey _reportCardKey = GlobalKey();
  final GlobalKey _periodSelectorKey = GlobalKey();
  final GlobalKey _shareActionsKey = GlobalKey();
  bool _weekly = false;
  bool _isExporting = false;

  @override
  void initState() {
    super.initState();
    widget.guideController?.bind(_launchGuide);
  }

  @override
  void didUpdateWidget(covariant ReportsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.guideController != widget.guideController) {
      oldWidget.guideController?.unbind(_launchGuide);
      widget.guideController?.bind(_launchGuide);
    }
  }

  @override
  void dispose() {
    widget.guideController?.unbind(_launchGuide);
    super.dispose();
  }

  void _launchGuide() {
    if (!mounted) return;
    showCoachMarkTour(
      context,
      sectionTitle: 'Reportes',
      steps: [
        CoachMarkStep(
          targetKey: _periodSelectorKey,
          icon: Icons.date_range_rounded,
          title: 'Cierre Diario o Semanal',
          description:
              'Alterna entre las ventas del día de hoy (hora local del teléfono) y el acumulado de la semana.',
          borderRadius: 24,
        ),
        CoachMarkStep(
          targetKey: _reportCardKey,
          icon: Icons.bar_chart_rounded,
          title: 'Tarjeta de resumen',
          description:
              'Revisa ingresos por método de pago, unidades vendidas, estado de tanques y cuentas por cobrar en un solo vistazo.',
        ),
        CoachMarkStep(
          targetKey: _shareActionsKey,
          icon: Icons.share_rounded,
          title: 'Enviar cierre por WhatsApp',
          description:
              'Genera la tarjeta como imagen PNG con el resumen de texto listo para enviar, o copia el texto al portapapeles.',
        ),
      ],
    );
  }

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
    final tokens = H2oColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final summary = widget.appState.buildReportSummary(weekly: _weekly);
    final dateFmt = DateFormat('dd/MM/yyyy');

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
      children: [
        SegmentedButton<bool>(
          key: _periodSelectorKey,
          segments: const [
            ButtonSegment(
              value: false,
              label: Text('Diario', maxLines: 1),
              icon: Icon(Icons.today_rounded, size: 18),
            ),
            ButtonSegment(
              value: true,
              label: Text('Semanal', maxLines: 1),
              icon: Icon(Icons.date_range_rounded, size: 18),
            ),
          ],
          selected: {_weekly},
          onSelectionChanged: (set) => setState(() => _weekly = set.first),
        ),
        const SizedBox(height: 14),

        // Tarjeta consolidada exportable como imagen PNG (adaptada a modo claro y oscuro)
        RepaintBoundary(
          key: _reportCardKey,
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: tokens.card,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: tokens.border, width: 1.2),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Encabezado del reporte
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(9),
                      decoration: BoxDecoration(
                        color: tokens.refillTint,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: H2oLogoIcon(
                        size: 24,
                        color: tokens.primary,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'H2O Live · Reporte ${summary.periodLabel}',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: tokens.ink,
                            ),
                          ),
                          Text(
                            _weekly
                                ? '${dateFmt.format(summary.fromDate)} al ${dateFmt.format(summary.toDate)}'
                                : dateFmt.format(summary.fromDate),
                            style: TextStyle(
                              fontSize: 12,
                              color: tokens.muted,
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
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 14,
                  ),
                  decoration: BoxDecoration(
                    color: isDark ? tokens.refillTint : const Color(0xFF01579B),
                    borderRadius: BorderRadius.circular(12),
                    border: isDark ? Border.all(color: tokens.primary) : null,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'TOTAL RECAUDADO',
                        style: TextStyle(
                          color: isDark ? tokens.muted : Colors.white70,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.4,
                        ),
                      ),
                      Text(
                        PricingService.formatBs(summary.totalRevenueBs),
                        style: TextStyle(
                          color: isDark ? tokens.primary : Colors.white,
                          fontSize: 21,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // 1. Gráfica de Ingresos por Método de Pago
                Text(
                  'Ingresos por método de pago',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                    color: tokens.ink,
                  ),
                ),
                const SizedBox(height: 10),
                RevenueMethodChart(
                  revenueByMethodBs: summary.revenueByMethodBs,
                  totalUsdReceived: summary.totalUsdReceived,
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 14),
                  child: Divider(),
                ),

                // 2. Gráfica de Volumen / Estado de Botellones
                Text(
                  'Volumen y estado de botellones',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                    color: tokens.ink,
                  ),
                ),
                const SizedBox(height: 10),
                BottleVolumeChart(
                  unitsCash: summary.unitsSoldCash,
                  unitsCreditUnpaid: summary.unitsCreditUnpaid,
                  unitsPaidUndelivered: summary.unitsPaidUndelivered,
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 14),
                  child: Divider(),
                ),

                // 3. Miniatura de los Dos Tanques Cilíndricos
                Text(
                  'Nivel actual de tanques',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                    color: tokens.ink,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: CylindricalTankWidget(
                        title: 'Tanque 1 (Cruda)',
                        subtitle: '',
                        percent: summary.tankLevels.rawWaterPercent,
                        baseWaterColor: const Color(0xFF5C8D89),
                        width: 78,
                        height: 112,
                        compact: true,
                      ),
                    ),
                    Expanded(
                      child: CylindricalTankWidget(
                        title: 'Tanque 2 (Filtrada)',
                        subtitle: '',
                        percent: summary.tankLevels.filteredWaterPercent,
                        baseWaterColor: tokens.primary,
                        width: 78,
                        height: 112,
                        compact: true,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),

                // Resumen de pendientes activos
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.neutralTint,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Pendientes: ${summary.activePendingCount}',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 12.5,
                          color: tokens.ink,
                        ),
                      ),
                      Text(
                        'Por cobrar: ${PricingService.formatBs(summary.totalActiveDebtBs)}',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 12.5,
                          color: tokens.danger,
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
          key: _shareActionsKey,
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
                    : const Icon(Icons.share_rounded, size: 18),
                label: const Text(
                  'WhatsApp',
                  textAlign: TextAlign.center,
                  maxLines: 1,
                ),
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF1B8E3E),
                  foregroundColor: Colors.white,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => _copyReportText(summary),
                icon: const Icon(Icons.copy_rounded, size: 18),
                label: const Text(
                  'Copiar texto',
                  textAlign: TextAlign.center,
                  maxLines: 1,
                ),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 48),
                  backgroundColor: tokens.card,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
