import 'dart:io';

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../app/app_state.dart';
import '../models/customer.dart';
import '../models/order.dart';
import '../models/product.dart';
import '../services/pricing_service.dart';
import '../services/whatsapp_service.dart';

/// Gestión de fiados pendientes, envases en custodia/por entregar
/// y directorio de clientes (fusión Merge + recordatorio individual WhatsApp) (§2.4, §2.6B).
class PendingScreen extends StatelessWidget {
  const PendingScreen({super.key, required this.appState});

  final AppState appState;

  @override
  Widget build(BuildContext context) {
    final debts = appState.allPendingDebtItems;
    final deliveries = appState.allPendingDeliveryItems;

    return DefaultTabController(
      length: 3,
      child: Column(
        children: [
          TabBar(
            tabs: [
              Tab(text: 'Fiados (${debts.length})'),
              Tab(text: 'Entregas (${deliveries.length})'),
              Tab(text: 'Clientes (${appState.customers.length})'),
            ],
          ),
          Expanded(
            child: TabBarView(
              children: [
                _DebtsTab(appState: appState, debts: debts),
                _DeliveriesTab(appState: appState, deliveries: deliveries),
                _CustomersTab(appState: appState),
              ],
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
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final item = debts[index];
        final customer = appState.customerById(item.customerId);
        final debtBs = PricingService.debtAmountBs(item, appState.settings);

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
              '${customer?.name ?? 'Cliente'} · ${item.quantity}x ${item.product.shortLabel}',
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            subtitle: Text(
              '${item.status.shortLabel} · ${DateFormat('dd/MM/yyyy').format(item.createdAt)}\n'
              'Monto actual: ${PricingService.formatBs(debtBs)}',
            ),
            isThreeLine: true,
            trailing: FilledButton.tonal(
              onPressed: () => _settleDebtDialog(context, item, debtBs),
              child: const Text('Cobrar'),
            ),
          ),
        );
      },
    );
  }

  Future<void> _settleDebtDialog(
    BuildContext context,
    OrderItem item,
    double amountBs,
  ) async {
    var alsoDeliver = !item.isDelivered;
    final selectedMethod = await showModalBottomSheet<PaymentMethod>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Liquidar pendiente · ${PricingService.formatBs(amountBs)}',
                  style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                if (!item.isDelivered)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: alsoDeliver,
                    title: const Text('Marcar también como entregado'),
                    onChanged: (v) =>
                        setModalState(() => alsoDeliver = v ?? true),
                  ),
                const SizedBox(height: 6),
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
      ),
    );

    if (selectedMethod == null) return;
    await appState.settlePendingItem(
      itemId: item.id,
      method: selectedMethod,
      alsoMarkDelivered: alsoDeliver,
    );
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pendiente liquidado correctamente.')),
      );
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
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final item = deliveries[index];
        final customer = appState.customerById(item.customerId);
        final hasPhoto =
            item.photoPath != null &&
            item.photoPath!.isNotEmpty &&
            File(item.photoPath!).existsSync();

        return Card(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(
              color: Theme.of(context).colorScheme.outlineVariant,
            ),
          ),
          child: ListTile(
            leading: hasPhoto
                ? ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.file(
                      File(item.photoPath!),
                      width: 48,
                      height: 48,
                      fit: BoxFit.cover,
                    ),
                  )
                : const CircleAvatar(
                    child: Icon(Icons.local_drink_outlined),
                  ),
            title: Text(
              '${customer?.name ?? 'Cliente'} · ${item.quantity}x ${item.product.shortLabel}',
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            subtitle: Text(
              '${item.status.label}\n'
              '${item.isPaid ? 'Ya pagado' : 'Aún sin pagar'} · ${DateFormat('dd/MM HH:mm').format(item.createdAt)}',
            ),
            isThreeLine: true,
            trailing: FilledButton.tonal(
              onPressed: () async {
                await appState.markItemDelivered(item.id);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Entrega completada (foto local eliminada si existía).',
                      ),
                    ),
                  );
                }
              },
              child: const Text('Entregado'),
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
                              ? 'Debe ${PricingService.formatBs(totalDebt)} (${debtItems.length} pendientes)'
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
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final phoneCtrl = TextEditingController(text: existing?.phone ?? '');
    final notesCtrl = TextEditingController(text: existing?.notes ?? '');

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(existing == null ? 'Nuevo cliente' : 'Editar cliente'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              decoration: const InputDecoration(
                labelText: 'Nombre o apodo',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: phoneCtrl,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                labelText: 'Teléfono WhatsApp (opcional)',
                hintText: 'Ej. 04141234567',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: notesCtrl,
              decoration: const InputDecoration(
                labelText: 'Notas (opcional)',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () {
              if (nameCtrl.text.trim().isEmpty) return;
              Navigator.of(ctx).pop(true);
            },
            child: const Text('Guardar'),
          ),
        ],
      ),
    );

    if (saved == true) {
      await widget.appState.upsertCustomer(
        id: existing?.id,
        name: nameCtrl.text,
        phone: phoneCtrl.text,
        notes: notesCtrl.text,
      );
    }
    nameCtrl.dispose();
    phoneCtrl.dispose();
    notesCtrl.dispose();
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
