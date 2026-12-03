import 'dart:io';

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../app/app_state.dart';
import '../app/app_theme.dart';
import '../models/order.dart';
import '../models/product.dart';
import '../models/tank.dart';
import '../services/pricing_service.dart';
import '../services/tank_inventory_service.dart';
import '../utils/number_formatting.dart';
import '../widgets/coach_mark_tour.dart';
import '../widgets/cylindrical_tank.dart';
import '../widgets/pending_action_modals.dart';
import 'tank_photo_measure_screen.dart';

/// Pantalla principal: resumen del día, tanques cilíndricos interactivos
/// y galería visual de botellones actualmente en custodia en el local (§2.4, §2.5).
class DashboardScreen extends StatefulWidget {
  const DashboardScreen({
    super.key,
    required this.appState,
    required this.onGoToPos,
    this.guideController,
  });

  final AppState appState;
  final VoidCallback onGoToPos;
  final ScreenGuideController? guideController;

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  final GlobalKey _quickSaleKey = GlobalKey();
  final GlobalKey _historyKey = GlobalKey();
  final GlobalKey _rawTankGuideKey = GlobalKey();
  final GlobalKey _filteredTankGuideKey = GlobalKey();
  final GlobalKey _refillRawGuideKey = GlobalKey();
  final GlobalKey _transferGuideKey = GlobalKey();
  final GlobalKey _custodyGuideKey = GlobalKey();

  AppState get appState => widget.appState;
  VoidCallback get onGoToPos => widget.onGoToPos;

  @override
  void initState() {
    super.initState();
    widget.guideController?.bind(_launchGuide);
  }

  @override
  void didUpdateWidget(covariant DashboardScreen oldWidget) {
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
      sectionTitle: 'Inicio',
      steps: [
        CoachMarkStep(
          targetKey: _quickSaleKey,
          icon: Icons.point_of_sale_rounded,
          title: 'Nueva Venta Rápida',
          description:
              'Te lleva directo al Mostrador para registrar una venta en menos de 5 segundos.',
        ),
        CoachMarkStep(
          targetKey: _rawTankGuideKey,
          icon: Icons.water_drop_outlined,
          title: 'Tanque 1 · Agua Cruda',
          description:
              'Toca el cilindro para ajustar su nivel manualmente o medirlo con la cámara guiada.',
        ),
        CoachMarkStep(
          targetKey: _filteredTankGuideKey,
          icon: Icons.local_drink_outlined,
          title: 'Tanque 2 · Agua Filtrada',
          description:
              'Se descuenta solo con cada venta (litros + merma de enjuague). Dentro verás ≈ cuántas recargas de 20 L alcanzan; si queda menos de 1, desaparece.',
        ),
        CoachMarkStep(
          targetKey: _refillRawGuideKey,
          icon: Icons.local_shipping_outlined,
          title: 'Llenar Agua Cruda',
          description:
              'Registra aquí cuando llega cisterna o recarga de la calle para subir el nivel del Tanque 1.',
        ),
        CoachMarkStep(
          targetKey: _transferGuideKey,
          icon: Icons.swap_horiz_rounded,
          title: 'Filtrar (Tanque 1 → Tanque 2)',
          description:
              'Pasa agua de Cruda a Filtrada aplicando automáticamente el rendimiento configurado (50% por defecto: la mitad es agua de rechazo).',
        ),
        CoachMarkStep(
          targetKey: _historyKey,
          icon: Icons.history_rounded,
          title: 'Historial de tanques',
          description:
              'Consulta cada cisterna, filtración, ajuste manual, medición por foto y descuento por ventas.',
        ),
        CoachMarkStep(
          targetKey: _custodyGuideKey,
          icon: Icons.inventory_2_outlined,
          title: 'Botellones en el local',
          description:
              'Muestra los envases dejados en custodia. Al entregar un botellón, su foto se elimina automáticamente para no llenar el teléfono.',
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final todaySummary = appState.buildReportSummary(weekly: false);
    final custodyItems = appState.custodyItems;
    final rawTank = appState.rawTank;
    final filteredTank = appState.filteredTank;
    final tokens = H2oColors.of(context);

    return RefreshIndicator(
      onRefresh: () async {
        await appState.refreshExchangeRateFromApi();
        if (appState.isCloudConnected) {
          await appState.syncWithCloud();
        }
      },
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          // Resumen rápido del día
          Row(
            children: [
              Expanded(
                child: _MetricCard(
                  title: 'Recaudado hoy',
                  value: PricingService.formatBs(todaySummary.totalRevenueBs),
                  subtitle:
                      '${todaySummary.unitsSoldCash} uds. al contado',
                  icon: Icons.payments_outlined,
                  accent: tokens.primary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _MetricCard(
                  title: 'Por cobrar',
                  value: PricingService.formatBs(
                    todaySummary.totalActiveDebtBs,
                  ),
                  subtitle:
                      '${appState.allPendingDebtItems.length} fiados activos',
                  icon: Icons.receipt_long_outlined,
                  accent: todaySummary.totalActiveDebtBs > 0
                      ? tokens.danger
                      : tokens.success,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Acceso ultrarrápido al mostrador
          SizedBox(
            key: _quickSaleKey,
            width: double.infinity,
            height: 52,
            child: FilledButton.icon(
              onPressed: onGoToPos,
              icon: const Icon(Icons.point_of_sale),
              label: const Text(
                'Nueva Venta Rápida',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
            ),
          ),
          const SizedBox(height: 18),

          // Sección de Tanques Cilíndricos Interactivos (Doble Tanque Híbrido)
          Card(
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: tokens.border),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.water_drop_outlined, color: tokens.primary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Inventario de Tanques',
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                      ),
                      TextButton.icon(
                        key: _historyKey,
                        onPressed: () => _showTankLogsModal(context),
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                        ),
                        icon: const Icon(Icons.history_rounded, size: 18),
                        label: const Text('Historial'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Container(
                          key: _rawTankGuideKey,
                          child: CylindricalTankWidget(
                            key: const Key('tank_raw'),
                            title: rawTank.id.title,
                            subtitle: rawTank.id.subtitle,
                            percent: rawTank.fillPercentRounded,
                            lowAlertPercent: rawTank.lowAlertPercent,
                            litersLabel:
                                '${NumberFormatting.formatInput(rawTank.currentLiters, maxDecimals: 0)} L',
                            baseWaterColor: const Color(0xFF5C8D89),
                            enableDirectDrag: false,
                            showStepControls: false,
                            onTapTank: () => _showTankAdjustModal(
                              context,
                              tank: rawTank,
                              waterColor: const Color(0xFF5C8D89),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Container(
                          key: _filteredTankGuideKey,
                          child: CylindricalTankWidget(
                            key: const Key('tank_filtered'),
                            title: filteredTank.id.title,
                            subtitle: filteredTank.id.subtitle,
                            percent: filteredTank.fillPercentRounded,
                            lowAlertPercent: filteredTank.lowAlertPercent,
                            litersLabel:
                                '${NumberFormatting.formatInput(filteredTank.currentLiters, maxDecimals: 0)} L',
                            estimatedRefills20L:
                                appState.estimatedFilteredRefills20L,
                            baseWaterColor: tokens.primary,
                            enableDirectDrag: false,
                            showStepControls: false,
                            onTapTank: () => _showTankAdjustModal(
                              context,
                              tank: filteredTank,
                              waterColor: tokens.primary,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: Container(
                          key: _refillRawGuideKey,
                          child: OutlinedButton.icon(
                            key: const Key('btn_refill_raw_tank'),
                            onPressed: () => _showRawRefillModal(context),
                            icon: const Icon(
                              Icons.local_shipping_outlined,
                              size: 18,
                            ),
                            label: const Text(
                              'Llenar Cruda',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Container(
                          key: _transferGuideKey,
                          child: FilledButton.tonalIcon(
                            key: const Key('btn_transfer_raw_to_filtered'),
                            onPressed: () => _showTransferModal(context),
                            icon: const Icon(Icons.swap_horiz_rounded, size: 18),
                            label: const Text(
                              'Filtrar (1→2)',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 18),

          // Galería visual de Botellones en Custodia en el Local (§2.4)
          Row(
            key: _custodyGuideKey,
            children: [
              const Icon(Icons.inventory_2_outlined, color: Color(0xFF01579B)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Botellones en el Local (${custodyItems.length})',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (custodyItems.isEmpty)
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: Theme.of(
                  context,
                ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Text(
                'No hay botellones en custodia en el local en este momento.',
                textAlign: TextAlign.center,
              ),
            )
          else
            SizedBox(
              height: 235,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: custodyItems.length,
                separatorBuilder: (_, _) => const SizedBox(width: 12),
                itemBuilder: (context, index) {
                  final item = custodyItems[index];
                  return _CustodyCard(
                    item: item,
                    appState: appState,
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _showTankAdjustModal(
    BuildContext context, {
    required TankEntity tank,
    required Color waterColor,
  }) {
    final initialPercent = tank.fillPercentRounded;
    var currentPercent = initialPercent;
    var selectedType = TankMovementType.manualAdjust;

    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      enableDrag: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final tokens = H2oColors.of(ctx);
          final targetLiters = (tank.usableCapacityLiters * currentPercent) / 100.0;
          final deltaLiters = targetLiters - tank.currentLiters;
          final hasChanged = currentPercent != initialPercent;
          final rawTank = appState.rawTank;
          final filteredTank = appState.filteredTank;

          final isRaw = tank.id == TankId.rawWater;
          final secondaryIsTransfer = !isRaw || deltaLiters < 0;
          final secondaryType = secondaryIsTransfer
              ? TankMovementType.filtrationTransfer
              : TankMovementType.ciscoRefill;
          final secondaryLabel =
              secondaryIsTransfer ? 'Transferir 1→2' : 'Recarga';

          final bool secondaryEnabled;
          String? validationNote;
          if (isRaw) {
            if (deltaLiters < 0) {
              secondaryEnabled = filteredTank.freeCapacityLiters > 0;
              if (!secondaryEnabled) {
                validationNote = 'Tanque 2 ya está lleno para transferir.';
              }
            } else {
              secondaryEnabled = deltaLiters > 0;
            }
          } else {
            if (deltaLiters > 0 && rawTank.currentLiters <= 0) {
              secondaryEnabled = false;
              validationNote = 'Sin agua disponible en Tanque 1 para transferir.';
            } else {
              secondaryEnabled = deltaLiters > 0 && rawTank.currentLiters > 0;
              if (selectedType == TankMovementType.filtrationTransfer &&
                  deltaLiters > rawTank.currentLiters) {
                validationNote =
                    'Máximo transferible desde Tanque 1: ${NumberFormatting.formatInput(rawTank.currentLiters, maxDecimals: 0)} L.';
              }
            }
          }

          final effectiveSelectedType =
              (selectedType == secondaryType && secondaryEnabled)
                  ? selectedType
                  : TankMovementType.manualAdjust;

          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      const SizedBox(width: 40),
                      Expanded(
                        child: Text(
                          '${tank.id.title} · ${tank.id.subtitle}',
                          textAlign: TextAlign.center,
                          style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Cerrar',
                        onPressed: () => Navigator.of(ctx).pop(),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                  Text(
                    'Capacidad útil: ${NumberFormatting.formatInput(tank.usableCapacityLiters, maxDecimals: 0)} L · Alerta ≤ ${tank.lowAlertPercent}%',
                    style: TextStyle(fontSize: 12, color: tokens.muted),
                  ),
                  const SizedBox(height: 8),
                  CylindricalTankWidget(
                    title: '',
                    subtitle: 'Arrastra el nivel verticalmente',
                    percent: currentPercent,
                    lowAlertPercent: tank.lowAlertPercent,
                    litersLabel:
                        '${NumberFormatting.formatInput(targetLiters, maxDecimals: 0)} L',
                    baseWaterColor: waterColor,
                    enableDirectDrag: true,
                    width: 124,
                    height: 185,
                    onChanged: (v) {
                      setModalState(() {
                        currentPercent = v;
                        final nextTarget =
                            (tank.usableCapacityLiters * v) / 100.0;
                        final nextDelta = nextTarget - tank.currentLiters;
                        if (isRaw && nextDelta < 0 &&
                            selectedType == TankMovementType.ciscoRefill) {
                          selectedType = TankMovementType.manualAdjust;
                        } else if (nextDelta <= 0 && !isRaw) {
                          selectedType = TankMovementType.manualAdjust;
                        } else if (nextDelta == 0) {
                          selectedType = TankMovementType.manualAdjust;
                        }
                      });
                    },
                  ),
                  const SizedBox(height: 14),
                  // Sección siempre visible por encima del botón de foto para
                  // evitar que el tanque salte verticalmente al arrastrar.
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: tokens.neutralTint,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: tokens.border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          hasChanged
                              ? 'Clasificar cambio (${deltaLiters >= 0 ? '+' : ''}${NumberFormatting.formatInput(deltaLiters, maxDecimals: 0)} L)'
                              : 'Tipo de movimiento',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: tokens.ink,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: _ModalTypeButton(
                                label: 'Corrección',
                                selected: effectiveSelectedType ==
                                    TankMovementType.manualAdjust,
                                enabled: true,
                                onTap: () => setModalState(
                                  () => selectedType =
                                      TankMovementType.manualAdjust,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _ModalTypeButton(
                                label: secondaryLabel,
                                selected: effectiveSelectedType == secondaryType,
                                enabled: secondaryEnabled,
                                onTap: secondaryEnabled
                                    ? () => setModalState(
                                        () => selectedType = secondaryType,
                                      )
                                    : null,
                              ),
                            ),
                          ],
                        ),
                        if (validationNote != null) ...[
                          const SizedBox(height: 6),
                          Text(
                            validationNote,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: tokens.warningBorder,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      key: Key('btn_photo_measure_${tank.id.code}'),
                      onPressed: () async {
                        Navigator.of(ctx).pop();
                        final detected = await Navigator.of(context)
                            .push<double?>(
                              MaterialPageRoute<double?>(
                                builder: (_) => TankPhotoMeasureScreen(
                                  appState: appState,
                                  tankId: tank.id,
                                ),
                              ),
                            );
                        if (detected != null && context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                '${tank.id.title} actualizado por foto a ${detected.round()}%.',
                              ),
                            ),
                          );
                        }
                      },
                      icon: const Icon(Icons.camera_alt_outlined, size: 19),
                      label: Text(
                        tank.isPhotoCalibrated
                            ? 'Medir con foto guiada'
                            : 'Calibrar / Medir con foto',
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    height: 46,
                    child: FilledButton(
                      onPressed: () async {
                        if (hasChanged) {
                          await appState.adjustTankLevel(
                            tankId: tank.id,
                            targetLiters: targetLiters,
                            movementType: effectiveSelectedType,
                          );
                        }
                        if (ctx.mounted) Navigator.of(ctx).pop();
                      },
                      child: Text(hasChanged ? 'Confirmar ajuste' : 'Listo'),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _showRawRefillModal(BuildContext context) {
    final rawTank = appState.rawTank;
    final initialPercent = rawTank.fillPercentRounded;
    var targetPercent = initialPercent;
    var source = 'Agua de la calle';

    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      enableDrag: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final tokens = H2oColors.of(ctx);
          final targetLiters =
              (rawTank.usableCapacityLiters * targetPercent) / 100.0;
          final addedLiters = (targetLiters - rawTank.currentLiters).clamp(
            0.0,
            rawTank.freeCapacityLiters,
          );

          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const SizedBox(width: 40),
                      Expanded(
                        child: Text(
                          'Llenar Tanque 1 (Cruda)',
                          textAlign: TextAlign.center,
                          style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Cerrar',
                        onPressed: () => Navigator.of(ctx).pop(),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  SegmentedButton<String>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(
                        value: 'Agua de la calle',
                        label: Text('Agua de la calle'),
                        icon: Icon(Icons.water_rounded, size: 17),
                      ),
                      ButtonSegment(
                        value: 'Cisterna',
                        label: Text('Cisterna'),
                        icon: Icon(Icons.local_shipping_outlined, size: 17),
                      ),
                    ],
                    selected: {source},
                    onSelectionChanged: (sel) =>
                        setModalState(() => source = sel.first),
                  ),
                  const SizedBox(height: 12),
                  Center(
                    child: CylindricalTankWidget(
                      title: '',
                      subtitle: 'Arrastra hasta el nuevo nivel',
                      percent: targetPercent,
                      lowAlertPercent: rawTank.lowAlertPercent,
                      litersLabel:
                          '${NumberFormatting.formatInput(targetLiters, maxDecimals: 0)} L',
                      baseWaterColor: const Color(0xFF5C8D89),
                      enableDirectDrag: true,
                      width: 124,
                      height: 180,
                      onChanged: (v) {
                        setModalState(
                          () => targetPercent = v.clamp(initialPercent, 100),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final detected = await Navigator.of(ctx).push<double?>(
                        MaterialPageRoute<double?>(
                          builder: (_) => TankPhotoMeasureScreen(
                            appState: appState,
                            tankId: TankId.rawWater,
                            returnPercentOnly: true,
                          ),
                        ),
                      );
                      if (detected != null) {
                        setModalState(() {
                          targetPercent = detected.round().clamp(
                            initialPercent,
                            100,
                          );
                        });
                      }
                    },
                    icon: const Icon(Icons.camera_alt_outlined, size: 18),
                    label: Text(
                      rawTank.isPhotoCalibrated
                          ? 'Medir nuevo nivel con foto'
                          : 'Calibrar / Medir con foto',
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    addedLiters > 0
                        ? 'Ingreso estimado: +${NumberFormatting.formatInput(addedLiters, maxDecimals: 0)} L ($source)'
                        : 'Sube el nivel arrastrando el tanque o mide con foto.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: addedLiters > 0 ? tokens.success : tokens.muted,
                    ),
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    height: 46,
                    child: FilledButton.icon(
                      onPressed: addedLiters <= 0
                          ? null
                          : () async {
                              final added = await appState
                                  .registerRawTankRefill(
                                    liters: addedLiters,
                                    notes: source,
                                  );
                              if (ctx.mounted) Navigator.of(ctx).pop();
                              if (context.mounted && added > 0) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      'Recarga ($source): +${NumberFormatting.formatInput(added, maxDecimals: 0)} L en Tanque 1.',
                                    ),
                                  ),
                                );
                              }
                            },
                      icon: const Icon(Icons.check_rounded),
                      label: const Text('Confirmar llenado'),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _showTransferModal(BuildContext context) {
    final rawTank = appState.rawTank;
    final filteredTank = appState.filteredTank;
    final yieldPercent = appState.settings.filtrationYieldPercent;
    final maxBreakdown = TankInventoryService.calculateFiltrationTransfer(
      requestedFilteredLiters: filteredTank.usableCapacityLiters,
      rawTank: rawTank,
      filteredTank: filteredTank,
      yieldPercent: yieldPercent,
    );
    final maxTransfer = maxBreakdown.filteredAddedLiters;
    final initialFilteredPct = filteredTank.fillPercentRounded;
    final maxTargetLiters = filteredTank.currentLiters + maxTransfer;
    final maxTargetPct = filteredTank.usableCapacityLiters > 0
        ? ((maxTargetLiters / filteredTank.usableCapacityLiters) * 100.0)
              .round()
              .clamp(initialFilteredPct, 100)
        : initialFilteredPct;
    var targetFilteredPct = initialFilteredPct;

    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      enableDrag: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final tokens = H2oColors.of(ctx);
          final targetLiters =
              (filteredTank.usableCapacityLiters * targetFilteredPct) / 100.0;
          final requestedFiltered =
              (targetLiters - filteredTank.currentLiters).clamp(0.0, maxTransfer);
          final breakdown = TankInventoryService.calculateFiltrationTransfer(
            requestedFilteredLiters: requestedFiltered,
            rawTank: rawTank,
            filteredTank: filteredTank,
            yieldPercent: yieldPercent,
          );
          final transferLiters = breakdown.filteredAddedLiters;
          final rawConsumedLiters = breakdown.rawConsumedLiters;
          final rejectionWasteLiters = breakdown.rejectionWasteLiters;
          final remainingRawLiters =
              (rawTank.currentLiters - rawConsumedLiters).clamp(
                0.0,
                rawTank.usableCapacityLiters,
              );
          final remainingRawPct = rawTank.usableCapacityLiters > 0
              ? ((remainingRawLiters / rawTank.usableCapacityLiters) * 100.0)
                    .round()
              : 0;
          final targetRefills = TankInventoryService.estimateRefills20L(
            availableLiters: targetLiters,
            bottleRinseWasteMl: appState.settings.bottleRinseWasteMl,
          );

          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const SizedBox(width: 40),
                      Expanded(
                        child: Text(
                          'Filtrar (Tanque 1 → Tanque 2)',
                          textAlign: TextAlign.center,
                          style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Cerrar',
                        onPressed: () => Navigator.of(ctx).pop(),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                  if (maxTransfer <= 0)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      child: Text(
                        rawTank.currentLiters <= 0
                            ? 'No hay agua disponible en Tanque 1 (Cruda).'
                            : 'El Tanque 2 (Filtrada) ya está lleno.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: tokens.warningBorder,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    )
                  else ...[
                    Text(
                      'Rendimiento $yieldPercent% · Cruda: ${NumberFormatting.formatInput(rawTank.currentLiters, maxDecimals: 0)} L · Máx. en Tanque 2: $maxTargetPct%',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12, color: tokens.muted),
                    ),
                    const SizedBox(height: 10),
                    Center(
                      child: CylindricalTankWidget(
                        title: 'Tanque 2 (Filtrada)',
                        subtitle: '≈ $targetRefills recargas de 20 L',
                        percent: targetFilteredPct,
                        lowAlertPercent: filteredTank.lowAlertPercent,
                        litersLabel:
                            '${NumberFormatting.formatInput(targetLiters, maxDecimals: 0)} L',
                        baseWaterColor: tokens.primary,
                        enableDirectDrag: true,
                        width: 124,
                        height: 180,
                        onChanged: (v) {
                          setModalState(
                            () => targetFilteredPct = v.clamp(
                              initialFilteredPct,
                              maxTargetPct,
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      onPressed: () async {
                        final detected = await Navigator.of(ctx).push<double?>(
                          MaterialPageRoute<double?>(
                            builder: (_) => TankPhotoMeasureScreen(
                              appState: appState,
                              tankId: TankId.filteredWater,
                              returnPercentOnly: true,
                            ),
                          ),
                        );
                        if (detected != null) {
                          setModalState(() {
                            targetFilteredPct = detected.round().clamp(
                              initialFilteredPct,
                              maxTargetPct,
                            );
                          });
                        }
                      },
                      icon: const Icon(Icons.camera_alt_outlined, size: 18),
                      label: Text(
                        filteredTank.isPhotoCalibrated
                            ? 'Medir Tanque 2 con foto'
                            : 'Calibrar / Medir con foto',
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      transferLiters > 0
                          ? '+${NumberFormatting.formatInput(transferLiters, maxDecimals: 0)} L Filtrada · Consume ${NumberFormatting.formatInput(rawConsumedLiters, maxDecimals: 0)} L de Cruda'
                                '${rejectionWasteLiters > 0 ? ' (${NumberFormatting.formatInput(rejectionWasteLiters, maxDecimals: 0)} L rechazo)' : ''}\n'
                                'Cruda quedará en $remainingRawPct% (${NumberFormatting.formatInput(remainingRawLiters, maxDecimals: 0)} L)'
                          : 'Sube el nivel de Tanque 2 o mide con foto.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color:
                            transferLiters > 0 ? tokens.primary : tokens.muted,
                      ),
                    ),
                    const SizedBox(height: 14),
                    SizedBox(
                      height: 46,
                      child: FilledButton.icon(
                        onPressed: transferLiters <= 0
                            ? null
                            : () async {
                                final transferred = await appState
                                    .transferRawToFiltered(
                                      liters: transferLiters,
                                    );
                                if (ctx.mounted) Navigator.of(ctx).pop();
                                if (context.mounted && transferred > 0) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        'Se filtraron ${NumberFormatting.formatInput(transferred, maxDecimals: 0)} L hacia Tanque 2.',
                                      ),
                                    ),
                                  );
                                }
                              },
                        icon: const Icon(Icons.swap_horiz_rounded),
                        label: const Text('Confirmar trasvase'),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _showTankLogsModal(BuildContext context) {
    final logs = appState.tankLogs;
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        final tokens = H2oColors.of(ctx);
        return DraggableScrollableSheet(
          initialChildSize: 0.65,
          minChildSize: 0.4,
          maxChildSize: 0.9,
          expand: false,
          builder: (ctx, scrollCtrl) => SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 12, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Historial de Movimientos (${logs.length})',
                          style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.of(ctx).pop(),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: logs.isEmpty
                      ? const Center(
                          child: Text(
                            'Aún no hay movimientos registrados en los tanques.',
                          ),
                        )
                      : ListView.separated(
                          controller: scrollCtrl,
                          padding: const EdgeInsets.all(16),
                          itemCount: logs.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 8),
                          itemBuilder: (_, index) {
                            final log = logs[index];
                            final isPositive = log.deltaLiters >= 0;
                            final color = isPositive
                                ? tokens.success
                                : tokens.danger;
                            final icon = switch (log.movementType) {
                              TankMovementType.ciscoRefill =>
                                Icons.local_shipping_outlined,
                              TankMovementType.filtrationTransfer =>
                                Icons.swap_horiz_rounded,
                              TankMovementType.saleDeduction =>
                                Icons.point_of_sale_rounded,
                              TankMovementType.manualAdjust =>
                                Icons.tune_rounded,
                              TankMovementType.photoAudit =>
                                Icons.camera_alt_outlined,
                            };

                            final deltaStr =
                                '${isPositive ? '+' : '-'}${NumberFormatting.formatInput(log.deltaLiters.abs(), maxDecimals: 1)} L';
                            final wasteNote = log.wasteLiters > 0
                                ? ' (neto ${NumberFormatting.formatInput(log.netLiters, maxDecimals: 1)} L + merma ${NumberFormatting.formatInput(log.wasteLiters, maxDecimals: 1)} L)'
                                : '';

                            return Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: tokens.card,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: tokens.border),
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Container(
                                    width: 36,
                                    height: 36,
                                    decoration: BoxDecoration(
                                      color: color.withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Icon(icon, size: 19, color: color),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                '${log.tankId.title} · ${log.movementType.label}',
                                                style: TextStyle(
                                                  fontWeight: FontWeight.w700,
                                                  fontSize: 13,
                                                  color: tokens.ink,
                                                ),
                                              ),
                                            ),
                                            Text(
                                              deltaStr,
                                              style: TextStyle(
                                                fontWeight: FontWeight.w800,
                                                fontSize: 13,
                                                color: color,
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          'Quedó en ${NumberFormatting.formatInput(log.resultingLiters, maxDecimals: 0)} L$wasteNote',
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            color: tokens.muted,
                                          ),
                                        ),
                                        if (log.notes.isNotEmpty)
                                          Text(
                                            log.notes,
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              color: tokens.muted,
                                            ),
                                          ),
                                        const SizedBox(height: 2),
                                        Text(
                                          DateFormat(
                                            'dd/MM/yyyy HH:mm',
                                          ).format(log.createdAt),
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            color: tokens.muted,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.title,
    required this.value,
    required this.subtitle,
    required this.icon,
    required this.accent,
  });

  final String title;
  final String value;
  final String subtitle;
  final IconData icon;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 0,
      color: accent.withValues(alpha: 0.08),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: accent.withValues(alpha: 0.25)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 18, color: accent),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    title,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: accent,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              subtitle,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CustodyCard extends StatelessWidget {
  const _CustodyCard({required this.item, required this.appState});

  final OrderItem item;
  final AppState appState;

  @override
  Widget build(BuildContext context) {
    final customer = appState.customerById(item.customerId);
    final hasPhoto =
        item.photoPath != null &&
        item.photoPath!.isNotEmpty &&
        File(item.photoPath!).existsSync();
    final statusColor = item.isPaid
        ? const Color(0xFF2E7D32)
        : const Color(0xFFC62828);
    final fillSuffix = item.jugIsFilled == true
        ? ' (Lleno)'
        : item.jugIsFilled == false
        ? ' (Vacío)'
        : '';
    final statusText = '${item.isPaid ? 'PAGADO' : 'SIN PAGAR'}$fillSuffix';

    return SizedBox(
      width: 195,
      child: Card(
        elevation: 0,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: Theme.of(context).colorScheme.outlineVariant,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (hasPhoto)
                    Image.file(File(item.photoPath!), fit: BoxFit.cover)
                  else
                    Container(
                      color: const Color(0xFFE1F5FE),
                      child: const Center(
                        child: Icon(
                          Icons.local_drink_outlined,
                          size: 46,
                          color: Color(0xFF0288D1),
                        ),
                      ),
                    ),
                  Positioned(
                    top: 8,
                    left: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: statusColor,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        statusText,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    top: 4,
                    right: 4,
                    child: Material(
                      color: Colors.black.withValues(alpha: 0.45),
                      shape: const CircleBorder(),
                      child: PopupMenuButton<String>(
                        padding: EdgeInsets.zero,
                        iconSize: 18,
                        icon: const Icon(
                          Icons.more_vert_rounded,
                          color: Colors.white,
                        ),
                        onSelected: (action) async {
                          if (action == 'notify_ready') {
                            await notifyJugReadyForPickup(
                              context,
                              appState: appState,
                              item: item,
                            );
                          } else if (action == 'status') {
                            final wasEmpty = item.jugIsFilled == false;
                            final changed = await showChangeItemStatusModal(
                              context,
                              appState: appState,
                              item: item,
                            );
                            if (changed && context.mounted) {
                              final updated = appState.items
                                  .where((i) => i.id == item.id)
                                  .firstOrNull;
                              final becameFilled =
                                  wasEmpty && updated?.jugIsFilled == true;
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    becameFilled
                                        ? 'Marcado como lleno. ¿Avisar al cliente?'
                                        : 'Estado actualizado.',
                                  ),
                                  action: becameFilled && updated != null
                                      ? SnackBarAction(
                                          label: 'WhatsApp',
                                          onPressed: () =>
                                              notifyJugReadyForPickup(
                                                context,
                                                appState: appState,
                                                item: updated,
                                              ),
                                        )
                                      : null,
                                ),
                              );
                            }
                          } else if (action == 'split') {
                            final groups = await showSplitQuantityModal(
                              context,
                              totalQuantity: item.quantity,
                              productLabel: item.product.shortLabel,
                            );
                            if (groups != null) {
                              await appState.splitOrderItem(
                                itemId: item.id,
                                groupQuantities: groups,
                              );
                            }
                          }
                        },
                        itemBuilder: (_) => [
                          const PopupMenuItem(
                            value: 'notify_ready',
                            child: Text('Avisar por WhatsApp (listos)'),
                          ),
                          const PopupMenuItem(
                            value: 'status',
                            child: Text('Cambiar estado / Vacío-Lleno'),
                          ),
                          if (item.quantity > 1)
                            const PopupMenuItem(
                              value: 'split',
                              child: Text('Dividir en grupos'),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    customer?.name ?? 'Cliente',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  Text(
                    '${item.quantity}x ${item.product.shortLabel} · ${DateFormat('dd/MM HH:mm').format(item.createdAt)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    height: 34,
                    child: FilledButton.tonal(
                      onPressed: () => _handleQuickAction(context),
                      child: Text(
                        item.isPaid ? 'Entregar' : 'Cobrar y Entregar',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _handleQuickAction(BuildContext context) async {
    if (item.isPaid) {
      final done = await showDeliverItemModal(
        context,
        appState: appState,
        item: item,
      );
      if (done && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Entrega registrada correctamente.')),
        );
      }
      return;
    }

    final settled = await showSettlePendingModal(
      context,
      appState: appState,
      item: item,
      defaultDeliver: true,
    );
    if (settled && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Cobro registrado correctamente.'),
        ),
      );
    }
  }
}

class _ModalTypeButton extends StatelessWidget {
  const _ModalTypeButton({
    required this.label,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final bool enabled;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = H2oColors.of(context);
    final bg = !enabled
        ? tokens.card.withValues(alpha: 0.45)
        : selected
            ? tokens.primary.withValues(alpha: 0.16)
            : tokens.card;
    final borderColor = !enabled
        ? tokens.border.withValues(alpha: 0.5)
        : selected
            ? tokens.primary
            : tokens.border;
    final textColor = !enabled
        ? tokens.muted.withValues(alpha: 0.5)
        : selected
            ? tokens.primary
            : tokens.ink;

    return InkWell(
      onTap: enabled ? onTap : null,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        height: 40,
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: borderColor,
            width: selected && enabled ? 1.6 : 1.0,
          ),
        ),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: selected && enabled ? FontWeight.w800 : FontWeight.w600,
            color: textColor,
          ),
        ),
      ),
    );
  }
}
