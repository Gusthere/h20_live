import 'dart:io';

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../app/app_state.dart';
import '../app/app_theme.dart';
import '../models/customer.dart';
import '../models/order.dart';
import '../models/product.dart';
import '../services/pricing_service.dart';
import '../services/whatsapp_service.dart';
import '../widgets/coach_mark_tour.dart';
import '../widgets/pending_action_modals.dart';

/// Gestión de fiados pendientes, envases en custodia/por entregar
/// y directorio de clientes (fusión Merge + recordatorio individual WhatsApp) (§2.4, §2.6B).
class PendingScreen extends StatefulWidget {
  const PendingScreen({
    super.key,
    required this.appState,
    this.guideController,
  });

  final AppState appState;
  final ScreenGuideController? guideController;

  @override
  State<PendingScreen> createState() => _PendingScreenState();
}

class _PendingScreenState extends State<PendingScreen> {
  final GlobalKey _tabBarGuideKey = GlobalKey();
  final GlobalKey _listGuideKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    widget.guideController?.bind(_launchGuide);
  }

  @override
  void didUpdateWidget(covariant PendingScreen oldWidget) {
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
      sectionTitle: 'Pendientes',
      steps: [
        CoachMarkStep(
          targetKey: _tabBarGuideKey,
          icon: Icons.tab_rounded,
          title: 'Fiados, Entregas y Clientes',
          description:
              'Cambia entre deudas por cobrar, botellones pendientes por entregar y el directorio de clientes con sus cuentas resumidas.',
          borderRadius: 10,
        ),
        CoachMarkStep(
          targetKey: _listGuideKey,
          icon: Icons.pending_actions_rounded,
          title: 'Acciones por tarjeta',
          description:
              'Toca cualquier tarjeta para cobrar (con ajuste de efectivo), enviar recordatorio por WhatsApp eligiendo si anexar Pago Móvil, entregar eliminando la foto o reagrupar envases.',
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final debts = widget.appState.allPendingDebtItems;
    final deliveries = widget.appState.allPendingDeliveryItems;

    return DefaultTabController(
      length: 3,
      child: Column(
        children: [
          Container(
            key: _tabBarGuideKey,
            child: TabBar(
              tabs: [
                Tab(text: 'Fiados (${debts.length})'),
                Tab(text: 'Entregas (${deliveries.length})'),
                Tab(text: 'Clientes (${widget.appState.customers.length})'),
              ],
            ),
          ),
          Expanded(
            child: Container(
              key: _listGuideKey,
              child: TabBarView(
                children: [
                  _DebtsTab(appState: widget.appState, debts: debts),
                  _DeliveriesTab(
                    appState: widget.appState,
                    deliveries: deliveries,
                  ),
                  _CustomersTab(appState: widget.appState),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DebtsTab extends StatelessWidget {
  const _DebtsTab({required this.appState, required this.debts});

  final AppState appState;
  final List<OrderItem> debts;

  @override
  Widget build(BuildContext context) {
    if (debts.isEmpty) {
      return const Center(
        child: Text('No hay fiados ni envases sin pagar pendientes.'),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(14),
      itemCount: debts.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final item = debts[index];
        final customer = appState.customerById(item.customerId);
        final debtBs = PricingService.debtAmountBs(item, appState.settings);
        final tokens = H2oColors.of(context);
        final fillTag = item.jugIsFilled == true
            ? ' · Lleno'
            : item.jugIsFilled == false
            ? ' · Vacío'
            : '';

        return _MergeablePendingCard(
          item: item,
          customerName: customer?.name ?? 'Cliente',
          appState: appState,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Fila superior: Nombre del cliente + badge cantidad + menú ⋮
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            customer?.name ?? 'Cliente',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w800,
                              color: tokens.ink,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: tokens.refillTint,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  '${item.quantity}x ${item.product.shortLabel}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                    color: tokens.primary,
                                  ),
                                ),
                              ),
                              Text(
                                '${item.status.shortLabel}$fillTag · ${DateFormat('dd/MM/yyyy').format(item.createdAt)}',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: tokens.muted,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    PopupMenuButton<String>(
                      tooltip: 'Más opciones',
                      onSelected: (action) =>
                          _handleDebtMenuAction(context, item, action),
                      itemBuilder: (_) => [
                        const PopupMenuItem(
                          value: 'status',
                          child: Text('Cambiar estado'),
                        ),
                        if (item.quantity > 1)
                          const PopupMenuItem(
                            value: 'split',
                            child: Text('Dividir en grupos'),
                          ),
                        if (appState.canDeleteDebt)
                          PopupMenuItem(
                            value: 'delete',
                            child: Text(
                              'Eliminar por error',
                              style: TextStyle(color: tokens.danger),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                // Fila inferior: Monto destacado a la izquierda + botón Cobrar a la derecha
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Monto actual',
                            style: TextStyle(fontSize: 11, color: tokens.muted),
                          ),
                          Text(
                            PricingService.formatBs(debtBs),
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w900,
                              color: tokens.ink,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: SizedBox(
                        height: 40,
                        child: FilledButton.tonal(
                          onPressed: () async {
                            final settled = await showSettlePendingModal(
                              context,
                              appState: appState,
                              item: item,
                              defaultDeliver: !item.isDelivered,
                            );
                            if (settled && context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'Pendiente liquidado correctamente.',
                                  ),
                                ),
                              );
                            }
                          },
                          child: const Text('Cobrar'),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _handleDebtMenuAction(
    BuildContext context,
    OrderItem item,
    String action,
  ) async {
    if (action == 'status') {
      final changed = await showChangeItemStatusModal(
        context,
        appState: appState,
        item: item,
      );
      if (changed && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Estado actualizado correctamente.')),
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
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Reagrupado en: ${groups.join(' + ')}.'),
            ),
          );
        }
      }
    } else if (action == 'delete' && appState.canDeleteDebt) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Eliminar deuda por error'),
          content: Text(
            '¿Seguro que deseas eliminar ${item.quantity}x ${item.product.shortLabel}? '
            'Si ya se había descontado agua del Tanque 2, se devolverá automáticamente.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFDC2626),
              ),
              child: const Text('Eliminar'),
            ),
          ],
        ),
      );
      if (confirmed == true) {
        await appState.deletePendingDebtItem(item.id);
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Recarga eliminada de las deudas.'),
            ),
          );
        }
      }
    }
  }
}

class _DeliveriesTab extends StatelessWidget {
  const _DeliveriesTab({required this.appState, required this.deliveries});

  final AppState appState;
  final List<OrderItem> deliveries;

  @override
  Widget build(BuildContext context) {
    if (deliveries.isEmpty) {
      return const Center(
        child: Text('No hay botellones pendientes de entrega.'),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(14),
      itemCount: deliveries.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final item = deliveries[index];
        final customer = appState.customerById(item.customerId);
        final tokens = H2oColors.of(context);
        final hasPhoto =
            item.photoPath != null &&
            item.photoPath!.isNotEmpty &&
            File(item.photoPath!).existsSync();
        final fillTag = item.jugIsFilled == true
            ? ' · Lleno'
            : item.jugIsFilled == false
            ? ' · Vacío'
            : '';

        return _MergeablePendingCard(
          item: item,
          customerName: customer?.name ?? 'Cliente',
          appState: appState,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Fila superior: Miniatura/Avatar + Cliente + Producto + Menú ⋮
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (hasPhoto)
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: Image.file(
                          File(item.photoPath!),
                          width: 52,
                          height: 52,
                          fit: BoxFit.cover,
                        ),
                      )
                    else
                      Container(
                        width: 52,
                        height: 52,
                        decoration: BoxDecoration(
                          color: tokens.refillTint,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(
                          Icons.local_drink_outlined,
                          color: tokens.primary,
                          size: 26,
                        ),
                      ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            customer?.name ?? 'Cliente',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w800,
                              color: tokens.ink,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: tokens.refillTint,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  '${item.quantity}x ${item.product.shortLabel}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                    color: tokens.primary,
                                  ),
                                ),
                              ),
                              Text(
                                '${item.status.shortLabel}$fillTag',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: tokens.muted,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    PopupMenuButton<String>(
                      tooltip: 'Más opciones',
                      onSelected: (action) async {
                        if (action == 'status') {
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
                                      : 'Estado actualizado correctamente.',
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
                        } else if (action == 'notify_ready') {
                          await notifyJugReadyForPickup(
                            context,
                            appState: appState,
                            item: item,
                          );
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
                        if (item.status.hasPhysicalCustody)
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
                  ],
                ),
                const SizedBox(height: 10),
                // Fila inferior: Estado de pago + fecha a la izquierda, botón Entregado a la derecha
                Row(
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: item.isPaid
                                  ? tokens.success
                                  : tokens.danger,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              '${item.isPaid ? 'Ya pagado' : 'Aún sin pagar'} · ${DateFormat('dd/MM HH:mm').format(item.createdAt)}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: tokens.muted,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: SizedBox(
                        height: 40,
                        child: FilledButton.tonal(
                          onPressed: () async {
                            final done = await showDeliverItemModal(
                              context,
                              appState: appState,
                              item: item,
                            );
                            if (done && context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'Entrega registrada correctamente.',
                                  ),
                                ),
                              );
                            }
                          },
                          child: const Text('Entregado'),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _CustomersTab extends StatefulWidget {
  const _CustomersTab({required this.appState});

  final AppState appState;

  @override
  State<_CustomersTab> createState() => _CustomersTabState();
}

class _CustomersTabState extends State<_CustomersTab> {
  String _search = '';

  @override
  Widget build(BuildContext context) {
    final customers = widget.appState.searchCustomers(_search);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  onChanged: (v) => setState(() => _search = v),
                  decoration: const InputDecoration(
                    hintText: 'Buscar cliente...',
                    prefixIcon: Icon(Icons.search),
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filledTonal(
                tooltip: 'Nuevo cliente',
                onPressed: () => _showCustomerDialog(context),
                icon: const Icon(Icons.person_add_alt_1),
              ),
              if (widget.appState.customers.length >= 2) ...[
                const SizedBox(width: 6),
                IconButton.outlined(
                  tooltip: 'Fusionar clientes (Merge)',
                  onPressed: () => _showMergeDialog(context),
                  icon: const Icon(Icons.merge_type),
                ),
              ],
            ],
          ),
        ),
        Expanded(
          child: customers.isEmpty
              ? const Center(child: Text('No hay clientes registrados aún.'))
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(14, 6, 14, 20),
                  itemCount: customers.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final customer = customers[index];
                    final debtItems = widget.appState
                        .pendingDebtItemsForCustomer(customer.id);
                    final totalDebtUnits = debtItems.fold<int>(
                      0,
                      (sum, i) => sum + i.quantity,
                    );
                    final totalDebt = widget.appState.totalDebtForCustomer(
                      customer.id,
                    );

                    return Card(
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(
                          color: Theme.of(context).colorScheme.outlineVariant,
                        ),
                      ),
                      child: ListTile(
                        title: Text(
                          customer.name,
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        subtitle: Text(
                          totalDebt > 0
                              ? 'Debe ${PricingService.formatBs(totalDebt)} ($totalDebtUnits ${totalDebtUnits == 1 ? 'botellón' : 'botellones'})'
                              : (customer.phone.isNotEmpty
                                    ? customer.phone
                                    : 'Sin deudas activas'),
                          style: TextStyle(
                            color: totalDebt > 0
                                ? const Color(0xFFC62828)
                                : null,
                            fontWeight: totalDebt > 0 ? FontWeight.w700 : null,
                          ),
                        ),
                        onTap: () =>
                            _showCustomerDialog(context, existing: customer),
                        trailing: debtItems.isNotEmpty
                            ? FilledButton.icon(
                                key: Key('btn_wa_${customer.id}'),
                                onPressed: () => _sendDebtReminderWhatsApp(
                                  context,
                                  customer,
                                  debtItems,
                                ),
                                icon: const Icon(Icons.send, size: 16),
                                label: const Text('WhatsApp'),
                                style: FilledButton.styleFrom(
                                  backgroundColor: const Color(0xFF1B8E3E),
                                  visualDensity: VisualDensity.compact,
                                ),
                              )
                            : const Icon(Icons.edit_outlined, size: 18),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  /// Flujo obligatorio §2.6B: antes de abrir WhatsApp preguntar si desea anexar Pago Móvil.
  Future<void> _sendDebtReminderWhatsApp(
    BuildContext context,
    Customer customer,
    List<OrderItem> debtItems,
  ) async {
    final includePagoMovil = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Enviar estado de cuenta'),
        content: const Text(
          '¿Deseas anexar los datos de Pago Móvil al mensaje?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(null),
            child: const Text('Cancelar'),
          ),
          OutlinedButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Solo cuenta'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Sí, anexar'),
          ),
        ],
      ),
    );

    if (includePagoMovil == null) return;

    final message = WhatsAppService.buildCustomerDebtMessage(
      customer: customer,
      debtItems: debtItems,
      settings: widget.appState.settings,
      includePagoMovil: includePagoMovil,
    );

    await WhatsAppService.sendToWhatsApp(
      message: message,
      rawPhone: customer.phone,
    );
  }

  Future<void> _showCustomerDialog(
    BuildContext context, {
    Customer? existing,
  }) async {
    final result = await showDialog<_CustomerDraftResult>(
      context: context,
      builder: (_) => _CustomerEditorDialog(existing: existing),
    );
    if (result != null) {
      await widget.appState.upsertCustomer(
        id: existing?.id,
        name: result.name,
        phone: result.phone,
        notes: result.notes,
      );
    }
  }

  /// Herramienta de Fusión de Clientes (Merge §2.4).
  Future<void> _showMergeDialog(BuildContext context) async {
    final list = widget.appState.customers;
    if (list.length < 2) return;
    String? sourceId = list.last.id;
    String? targetId = list.first.id;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: const Text('Fusionar clientes (Merge)'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Transfiere todo el historial y pendientes de un perfil duplicado hacia el perfil principal.',
                style: TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: sourceId,
                decoration: const InputDecoration(
                  labelText: 'Perfil duplicado (se eliminará)',
                  border: OutlineInputBorder(),
                ),
                items: list
                    .map(
                      (c) => DropdownMenuItem(value: c.id, child: Text(c.name)),
                    )
                    .toList(),
                onChanged: (v) => setModalState(() => sourceId = v),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: targetId,
                decoration: const InputDecoration(
                  labelText: 'Perfil principal (se conserva)',
                  border: OutlineInputBorder(),
                ),
                items: list
                    .map(
                      (c) => DropdownMenuItem(value: c.id, child: Text(c.name)),
                    )
                    .toList(),
                onChanged: (v) => setModalState(() => targetId = v),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed:
                  sourceId != null && targetId != null && sourceId != targetId
                  ? () => Navigator.of(ctx).pop(true)
                  : null,
              child: const Text('Fusionar'),
            ),
          ],
        ),
      ),
    );

    if (confirmed == true && sourceId != null && targetId != null) {
      await widget.appState.mergeCustomers(
        sourceCustomerId: sourceId!,
        targetCustomerId: targetId!,
      );
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Clientes fusionados correctamente.'),
          ),
        );
      }
    }
  }
}

/// Tarjeta arrastrable con pulsación larga (`LongPressDraggable`) + receptor
/// (`DragTarget`) para fusionar dos grupos compatibles soltando uno encima del otro.
class _MergeablePendingCard extends StatelessWidget {
  const _MergeablePendingCard({
    required this.item,
    required this.customerName,
    required this.appState,
    required this.child,
  });

  final OrderItem item;
  final String customerName;
  final AppState appState;
  final Widget child;

  bool _isCompatible(OrderItem dragged) {
    return dragged.id != item.id &&
        dragged.customerId == item.customerId &&
        dragged.product == item.product &&
        dragged.status == item.status &&
        dragged.isPaid == item.isPaid &&
        dragged.isDelivered == item.isDelivered &&
        dragged.jugIsFilled == item.jugIsFilled;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = H2oColors.of(context);

    return DragTarget<OrderItem>(
      onWillAcceptWithDetails: (details) => _isCompatible(details.data),
      onAcceptWithDetails: (details) async {
        final dragged = details.data;
        final totalQty = item.quantity + dragged.quantity;
        await appState.mergeOrderItems(
          primaryItemId: item.id,
          mergeItemIds: [dragged.id],
        );
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Grupos fusionados: ${totalQty}x ${item.product.shortLabel}',
              ),
            ),
          );
        }
      },
      builder: (context, candidateData, rejectedData) {
        final isHovered = candidateData.isNotEmpty;
        final dragged = isHovered ? candidateData.first : null;

        final card = Card(
          elevation: isHovered ? 2 : 0,
          color: isHovered ? tokens.refillTint : null,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(
              color: isHovered ? tokens.primary : tokens.border,
              width: isHovered ? 2.2 : 1.0,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (isHovered && dragged != null)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.primary,
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(12),
                    ),
                  ),
                  child: Text(
                    'Soltar aquí para unir (${dragged.quantity} + ${item.quantity} = ${dragged.quantity + item.quantity})',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              child,
            ],
          ),
        );

        return LongPressDraggable<OrderItem>(
          data: item,
          delay: const Duration(milliseconds: 220),
          feedback: Material(
            color: Colors.transparent,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 280),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: tokens.card,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: tokens.primary, width: 2),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.28),
                      blurRadius: 12,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.drag_indicator_rounded, color: tokens.primary),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        '$customerName · ${item.quantity}x ${item.product.shortLabel}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: tokens.ink,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          childWhenDragging: Opacity(opacity: 0.35, child: card),
          child: card,
        );
      },
    );
  }
}

class _CustomerDraftResult {
  const _CustomerDraftResult({
    required this.name,
    required this.phone,
    required this.notes,
  });

  final String name;
  final String phone;
  final String notes;
}

/// Diálogo con estado propio para gestionar el ciclo de vida de sus
/// `TextEditingController` sin disponerlos antes de que termine la animación de cierre.
class _CustomerEditorDialog extends StatefulWidget {
  const _CustomerEditorDialog({this.existing});

  final Customer? existing;

  @override
  State<_CustomerEditorDialog> createState() => _CustomerEditorDialogState();
}

class _CustomerEditorDialogState extends State<_CustomerEditorDialog> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _phoneCtrl;
  late final TextEditingController _notesCtrl;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.existing?.name ?? '');
    _phoneCtrl = TextEditingController(text: widget.existing?.phone ?? '');
    _notesCtrl = TextEditingController(text: widget.existing?.notes ?? '');
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(
        widget.existing == null ? 'Nuevo cliente' : 'Editar cliente',
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _nameCtrl,
              decoration: const InputDecoration(
                labelText: 'Nombre o apodo',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _phoneCtrl,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                labelText: 'Teléfono WhatsApp (opcional)',
                hintText: 'Ej. 04141234567',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _notesCtrl,
              decoration: const InputDecoration(
                labelText: 'Notas (opcional)',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(null),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () {
            final name = _nameCtrl.text.trim();
            if (name.isEmpty) return;
            Navigator.of(context).pop(
              _CustomerDraftResult(
                name: name,
                phone: _phoneCtrl.text.trim(),
                notes: _notesCtrl.text.trim(),
              ),
            );
          },
          child: const Text('Guardar'),
        ),
      ],
    );
  }
}
