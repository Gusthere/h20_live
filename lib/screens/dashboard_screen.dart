import 'dart:io';

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../app/app_state.dart';
import '../models/order.dart';
import '../models/product.dart';
import '../services/pricing_service.dart';
import '../widgets/cylindrical_tank.dart';

/// Pantalla principal: resumen del día, tanques cilíndricos interactivos
/// y galería visual de botellones actualmente en custodia en el local (§2.4, §2.5).
class DashboardScreen extends StatelessWidget {
  const DashboardScreen({
    super.key,
    required this.appState,
    required this.onGoToPos,
  });

  final AppState appState;
  final VoidCallback onGoToPos;

  @override
  Widget build(BuildContext context) {
    final todaySummary = appState.buildReportSummary(weekly: false);
    final custodyItems = appState.custodyItems;
    final tanks = appState.tankLevels;

    return RefreshIndicator(
      onRefresh: () => appState.refreshExchangeRateFromApi(),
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
                  accent: const Color(0xFF0277BD),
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
                      ? const Color(0xFFC62828)
                      : const Color(0xFF2E7D32),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Acceso ultrarrápido al mostrador
          SizedBox(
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

          // Sección de Tanques Cilíndricos Interactivos (§2.5)
          Card(
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.water_drop_outlined,
                        color: Color(0xFF0277BD),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Inventario Visual de Tanques',
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                      ),
                      Text(
                        'Toca o usa +/-',
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      Expanded(
                        child: CylindricalTankWidget(
                          key: const Key('tank_raw'),
                          title: 'Tanque 1',
                          subtitle: 'Agua cruda (calle)',
                          percent: tanks.rawWaterPercent,
                          baseWaterColor: const Color(0xFF5C8D89),
                          enableDirectDrag: false,
                          onTapTank: () => _showTankAdjustModal(
                            context,
                            title: 'Tanque 1 · Agua cruda',
                            initialPercent: tanks.rawWaterPercent,
                            waterColor: const Color(0xFF5C8D89),
                            onChanged: (v) =>
                                appState.updateTankLevels(rawPercent: v),
                          ),
                          onChanged: (v) =>
                              appState.updateTankLevels(rawPercent: v),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: CylindricalTankWidget(
                          key: const Key('tank_filtered'),
                          title: 'Tanque 2',
                          subtitle: 'Agua filtrada',
                          percent: tanks.filteredWaterPercent,
                          baseWaterColor: const Color(0xFF0288D1),
                          enableDirectDrag: false,
                          onTapTank: () => _showTankAdjustModal(
                            context,
                            title: 'Tanque 2 · Agua filtrada',
                            initialPercent: tanks.filteredWaterPercent,
                            waterColor: const Color(0xFF0288D1),
                            onChanged: (v) =>
                                appState.updateTankLevels(filteredPercent: v),
                          ),
                          onChanged: (v) =>
                              appState.updateTankLevels(filteredPercent: v),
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
    required String title,
    required int initialPercent,
    required Color waterColor,
    required ValueChanged<int> onChanged,
  }) {
    var current = initialPercent;
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      enableDrag: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => SafeArea(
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
                        title,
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
                const SizedBox(height: 4),
                CylindricalTankWidget(
                  title: '',
                  subtitle: 'Arrastra el nivel verticalmente',
                  percent: current,
                  baseWaterColor: waterColor,
                  enableDirectDrag: true,
                  width: 124,
                  height: 185,
                  onChanged: (v) {
                    setModalState(() => current = v);
                    onChanged(v);
                  },
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () => Navigator.of(ctx).pop(),
                    child: const Text('Listo'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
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
    final statusText = item.isPaid
        ? 'PAGADO'
        : 'SIN PAGAR${item.jugIsFilled == true ? ' (Lleno)' : item.jugIsFilled == false ? ' (Vacío)' : ''}';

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
      await appState.markItemDelivered(item.id);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Botellón entregado y foto local eliminada.'),
          ),
        );
      }
      return;
    }

    final amountBs = PricingService.debtAmountBs(item, appState.settings);
    final selectedMethod = await showModalBottomSheet<PaymentMethod>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Cobrar y entregar (${PricingService.formatBs(amountBs)})',
                style: Theme.of(
                  ctx,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 12),
              for (final method in PaymentMethod.values)
                ListTile(
                  title: Text(method.label),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(ctx).pop(method),
                ),
            ],
          ),
        ),
      ),
    );

    if (selectedMethod == null) return;
    await appState.settlePendingItem(
      itemId: item.id,
      method: selectedMethod,
      alsoMarkDelivered: true,
    );
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Cobrado, entregado y foto local eliminada.'),
        ),
      );
    }
  }
}
