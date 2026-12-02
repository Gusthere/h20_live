import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../app/app_state.dart';
import '../app/app_theme.dart';
import '../models/order.dart';
import '../models/product.dart';
import '../services/pricing_service.dart';
import '../services/tank_inventory_service.dart';
import '../services/whatsapp_service.dart';
import '../utils/number_formatting.dart';

/// Modal reutilizable para liquidar un pendiente/fiado o un botellón dejado en el local.
///
/// Usa lista vertical limpia (1 toque para Pago Móvil / Punto de Venta) y deja
/// Efectivo Bs. como última opción con ajuste rápido -10 / +10 al seleccionarlo.
Future<bool> showSettlePendingModal(
  BuildContext context, {
  required AppState appState,
  required OrderItem item,
  bool defaultDeliver = true,
}) async {
  final expectedBs = PricingService.debtAmountBs(item, appState.settings);
  final rate = appState.settings.exchangeRateBs;
  PaymentMethod? expandedMethod;
  var alsoDeliver = !item.isDelivered && defaultDeliver;
  final cashCtrl = TextEditingController(
    text: NumberFormatting.formatInput(expectedBs, maxDecimals: 0),
  );
  final usdCtrl = TextEditingController(
    text: NumberFormatting.formatInput(
      rate > 0 ? expectedBs / rate : 0,
      fixedDecimals: true,
    ),
  );
  String? errorMsg;

  // Orden: Pago Móvil, Punto de Venta, Divisas USD y Efectivo Bs. al final.
  const orderedMethods = [
    PaymentMethod.pagoMovil,
    PaymentMethod.posCard,
    PaymentMethod.cashUsd,
    PaymentMethod.cashBs,
  ];

  final settled = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setModalState) {
        final tokens = H2oColors.of(ctx);

        void stepCash(int delta) {
          final current =
              NumberFormatting.parseDouble(cashCtrl.text) ?? expectedBs;
          final next = (current + delta).clamp(0.0, 999999999.0);
          setModalState(() {
            errorMsg = null;
            cashCtrl.text = NumberFormatting.formatInput(next, maxDecimals: 0);
          });
        }

        Future<void> confirmDirect(PaymentMethod method) async {
          await appState.settlePendingItem(
            itemId: item.id,
            method: method,
            alsoMarkDelivered: alsoDeliver,
          );
          if (ctx.mounted) Navigator.of(ctx).pop(true);
        }

        return Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(ctx).viewInsets.bottom,
          ),
          child: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Liquidar pendiente · ${PricingService.formatBs(expectedBs)}',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: tokens.ink,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${item.quantity}x ${item.product.shortLabel}',
                    style: TextStyle(fontSize: 13, color: tokens.muted),
                  ),
                  if (!item.isDelivered) ...[
                    const SizedBox(height: 4),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: alsoDeliver,
                      title: const Text('Marcar también como entregado'),
                      onChanged: (v) =>
                          setModalState(() => alsoDeliver = v ?? true),
                    ),
                  ],
                  const SizedBox(height: 6),
                  for (final method in orderedMethods) ...[
                    ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                      title: Text(
                        method.label,
                        style: TextStyle(
                          fontWeight: expandedMethod == method
                              ? FontWeight.w800
                              : FontWeight.w600,
                        ),
                      ),
                      trailing: Icon(
                        expandedMethod == method
                            ? Icons.expand_less_rounded
                            : Icons.chevron_right_rounded,
                      ),
                      onTap: () {
                        if (method == PaymentMethod.pagoMovil ||
                            method == PaymentMethod.posCard) {
                          confirmDirect(method);
                        } else {
                          setModalState(() {
                            errorMsg = null;
                            expandedMethod = expandedMethod == method
                                ? null
                                : method;
                          });
                        }
                      },
                    ),
                    if (expandedMethod == method &&
                        method == PaymentMethod.cashUsd) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(4, 2, 4, 10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            TextField(
                              controller: usdCtrl,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              inputFormatters: const [
                                ThousandsSeparatorInputFormatter(),
                              ],
                              decoration: const InputDecoration(
                                labelText: 'Monto recibido en USD',
                                prefixText: '\$ ',
                              ),
                            ),
                            if (errorMsg != null) ...[
                              const SizedBox(height: 6),
                              Text(
                                errorMsg!,
                                style: TextStyle(
                                  color: tokens.danger,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                            const SizedBox(height: 10),
                            SizedBox(
                              height: 46,
                              child: FilledButton.icon(
                                onPressed: () async {
                                  final parsedUsd =
                                      NumberFormatting.parseDouble(
                                        usdCtrl.text,
                                      );
                                  if (parsedUsd == null || parsedUsd <= 0) {
                                    setModalState(
                                      () => errorMsg =
                                          'Ingresa un monto válido en USD.',
                                    );
                                    return;
                                  }
                                  await appState.settlePendingItem(
                                    itemId: item.id,
                                    method: PaymentMethod.cashUsd,
                                    receivedUsd: parsedUsd,
                                    alsoMarkDelivered: alsoDeliver,
                                  );
                                  if (ctx.mounted) Navigator.of(ctx).pop(true);
                                },
                                icon: const Icon(Icons.check_rounded),
                                label: const Text('Confirmar en USD'),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    if (expandedMethod == method &&
                        method == PaymentMethod.cashBs) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(4, 2, 4, 10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                SizedBox(
                                  width: 48,
                                  height: 48,
                                  child: OutlinedButton(
                                    onPressed: () => stepCash(-10),
                                    style: OutlinedButton.styleFrom(
                                      padding: EdgeInsets.zero,
                                    ),
                                    child: const Text(
                                      '-10',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: TextField(
                                    key: const Key('field_settle_cash_received'),
                                    controller: cashCtrl,
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                          decimal: true,
                                        ),
                                    inputFormatters: const [
                                      ThousandsSeparatorInputFormatter(),
                                    ],
                                    onChanged: (_) {
                                      if (errorMsg != null) {
                                        setModalState(() => errorMsg = null);
                                      }
                                    },
                                    decoration: const InputDecoration(
                                      labelText: 'Recibido en efectivo',
                                      suffixText: 'Bs.',
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                SizedBox(
                                  width: 48,
                                  height: 48,
                                  child: OutlinedButton(
                                    onPressed: () => stepCash(10),
                                    style: OutlinedButton.styleFrom(
                                      padding: EdgeInsets.zero,
                                    ),
                                    child: const Text(
                                      '+10',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            if (errorMsg != null) ...[
                              const SizedBox(height: 6),
                              Text(
                                errorMsg!,
                                style: TextStyle(
                                  color: tokens.danger,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                            const SizedBox(height: 10),
                            SizedBox(
                              height: 46,
                              child: FilledButton.icon(
                                key: const Key('btn_confirm_settle'),
                                onPressed: () async {
                                  final parsed = NumberFormatting.parseDouble(
                                    cashCtrl.text,
                                  );
                                  if (parsed == null || parsed <= 0) {
                                    setModalState(
                                      () => errorMsg =
                                          'Ingresa un monto válido en Bs.',
                                    );
                                    return;
                                  }
                                  if (!PricingService.isWithinCashTolerance(
                                    expectedBs: expectedBs,
                                    receivedBs: parsed,
                                    settings: appState.settings,
                                  )) {
                                    setModalState(
                                      () => errorMsg =
                                          'El faltante excede el margen permitido (${NumberFormatting.formatInput(appState.settings.cashToleranceBs, maxDecimals: 0)} Bs.).',
                                    );
                                    return;
                                  }
                                  await appState.settlePendingItem(
                                    itemId: item.id,
                                    method: PaymentMethod.cashBs,
                                    receivedBsOverride: parsed,
                                    alsoMarkDelivered: alsoDeliver,
                                  );
                                  if (ctx.mounted) Navigator.of(ctx).pop(true);
                                },
                                icon: const Icon(Icons.check_rounded),
                                label: Text(
                                  alsoDeliver
                                      ? 'Cobrar efectivo y Entregar'
                                      : 'Confirmar cobro en efectivo',
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ],
              ),
            ),
          ),
        );
      },
    ),
  );

  Future<void>.delayed(const Duration(milliseconds: 350), () {
    cashCtrl.dispose();
    usdCtrl.dispose();
  });
  return settled == true;
}

/// Modal para fusionar un ítem pendiente con otros grupos compatibles
/// (mismo cliente, producto, estado y llenado).
Future<bool> showMergeItemsModal(
  BuildContext context, {
  required AppState appState,
  required OrderItem primaryItem,
  required List<OrderItem> compatibleOthers,
}) async {
  if (compatibleOthers.isEmpty) return false;
  final selectedIds = <String>{for (final o in compatibleOthers) o.id};

  final merged = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setModalState) {
        final tokens = H2oColors.of(ctx);
        final extraQty = compatibleOthers
            .where((o) => selectedIds.contains(o.id))
            .fold<int>(0, (sum, o) => sum + o.quantity);
        final totalQty = primaryItem.quantity + extraQty;

        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Fusionar grupos · ${primaryItem.product.shortLabel}',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: tokens.ink,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Grupo base: ${primaryItem.quantity}x ${primaryItem.product.shortLabel}. Selecciona los grupos que deseas unir:',
                  style: TextStyle(fontSize: 12.5, color: tokens.muted),
                ),
                const SizedBox(height: 10),
                for (final other in compatibleOthers)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: selectedIds.contains(other.id),
                    title: Text(
                      '${other.quantity}x ${other.product.shortLabel}',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(other.status.shortLabel),
                    onChanged: (checked) {
                      setModalState(() {
                        if (checked == true) {
                          selectedIds.add(other.id);
                        } else {
                          selectedIds.remove(other.id);
                        }
                      });
                    },
                  ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 48,
                  child: FilledButton.icon(
                    onPressed: selectedIds.isEmpty
                        ? null
                        : () async {
                            await appState.mergeOrderItems(
                              primaryItemId: primaryItem.id,
                              mergeItemIds: selectedIds.toList(),
                            );
                            if (ctx.mounted) Navigator.of(ctx).pop(true);
                          },
                    icon: const Icon(Icons.call_merge_rounded),
                    label: Text(
                      'Fusionar en 1 grupo ($totalQty × ${primaryItem.product.shortLabel})',
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );

  return merged == true;
}

/// Modal rápido de entrega (total por defecto en 1 toque, o parcial con opción
/// de tomar nueva foto para los botellones restantes y borrar la anterior).
Future<bool> showDeliverItemModal(
  BuildContext context, {
  required AppState appState,
  required OrderItem item,
}) async {
  if (item.quantity <= 1) {
    await appState.markItemDelivered(item.id);
    return true;
  }

  var deliverQty = item.quantity;
  String? newRemainingPhotoPath;

  final confirmed = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setModalState) {
        final tokens = H2oColors.of(ctx);
        final remaining = item.quantity - deliverQty;
        final isPartial = remaining > 0;
        final hasNewPhoto =
            newRemainingPhotoPath != null &&
            newRemainingPhotoPath!.isNotEmpty &&
            File(newRemainingPhotoPath!).existsSync();

        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Entregar ${item.product.shortLabel}',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: tokens.ink,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Hay ${item.quantity} uds. pendientes. Confirma directo para entregar todo o ajusta la cantidad.',
                  style: TextStyle(fontSize: 12.5, color: tokens.muted),
                ),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    SizedBox(
                      width: 48,
                      height: 48,
                      child: OutlinedButton(
                        onPressed: deliverQty > 1
                            ? () => setModalState(() => deliverQty--)
                            : null,
                        style: OutlinedButton.styleFrom(
                          padding: EdgeInsets.zero,
                        ),
                        child: const Icon(Icons.remove_rounded),
                      ),
                    ),
                    const SizedBox(width: 20),
                    Column(
                      children: [
                        Text(
                          '$deliverQty de ${item.quantity}',
                          style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w900,
                            color: tokens.ink,
                          ),
                        ),
                        Text(
                          isPartial
                              ? 'Quedarán $remaining pendientes'
                              : 'Entrega completa',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: isPartial
                                ? tokens.warningBorder
                                : tokens.success,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(width: 20),
                    SizedBox(
                      width: 48,
                      height: 48,
                      child: OutlinedButton(
                        onPressed: deliverQty < item.quantity
                            ? () => setModalState(() => deliverQty++)
                            : null,
                        style: OutlinedButton.styleFrom(
                          padding: EdgeInsets.zero,
                        ),
                        child: const Icon(Icons.add_rounded),
                      ),
                    ),
                  ],
                ),
                if (isPartial && item.status.hasPhysicalCustody) ...[
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            final path = await appState.mediaService
                                .captureCustodyBottlePhoto();
                            if (path == null) return;
                            final prevTemp = newRemainingPhotoPath;
                            setModalState(() => newRemainingPhotoPath = path);
                            if (prevTemp != null && prevTemp != path) {
                              await appState.mediaService.deleteCustodyPhoto(
                                prevTemp,
                              );
                            }
                          },
                          icon: const Icon(Icons.camera_alt_outlined, size: 18),
                          label: Text(
                            hasNewPhoto
                                ? 'Cambiar foto restantes'
                                : 'Nueva foto ($remaining restantes)',
                          ),
                        ),
                      ),
                      if (hasNewPhoto) ...[
                        const SizedBox(width: 10),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: Image.file(
                            File(newRemainingPhotoPath!),
                            width: 44,
                            height: 44,
                            fit: BoxFit.cover,
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Si tomas una nueva foto, la foto anterior se borrará automáticamente.',
                    style: TextStyle(fontSize: 11.5, color: tokens.muted),
                  ),
                ],
                const SizedBox(height: 16),
                SizedBox(
                  height: 48,
                  child: FilledButton.icon(
                    onPressed: () async {
                      await appState.deliverOrderItemPartial(
                        itemId: item.id,
                        deliveredQuantity: deliverQty,
                        newRemainingPhotoPath: isPartial
                            ? newRemainingPhotoPath
                            : null,
                      );
                      if (ctx.mounted) Navigator.of(ctx).pop(true);
                    },
                    icon: const Icon(Icons.check_rounded),
                    label: Text(
                      isPartial
                          ? 'Entregar $deliverQty y dejar $remaining'
                          : 'Entregar todos (${item.quantity})',
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );

  // Si canceló el modal tras haber tomado una foto temporal nueva, purgarla.
  if (confirmed != true && newRemainingPhotoPath != null) {
    await appState.mediaService.deleteCustodyPhoto(newRemainingPhotoPath);
  }
  return confirmed == true;
}

/// Modal para cambiar el estado especial de un ítem (y vacío/lleno), mostrando
/// sus implicaciones reales de dinero y agua en Tanque 2.
Future<bool> showChangeItemStatusModal(
  BuildContext context, {
  required AppState appState,
  required OrderItem item,
}) async {
  var selectedStatus = item.status;
  var jugFilled =
      item.jugIsFilled ?? (item.status == OrderItemStatus.paidJugAtStore);
  var paymentMethod = PaymentMethod.cashBs;
  final expectedBs = PricingService.debtAmountBs(item, appState.settings);
  final cashCtrl = TextEditingController(
    text: NumberFormatting.formatInput(expectedBs, maxDecimals: 0),
  );
  final usdCtrl = TextEditingController(
    text: NumberFormatting.formatInput(
      appState.settings.exchangeRateBs > 0
          ? expectedBs / appState.settings.exchangeRateBs
          : 0,
      fixedDecimals: true,
    ),
  );
  String? errorMsg;

  final updated = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setModalState) {
        final tokens = H2oColors.of(ctx);
        final supportsFill =
            selectedStatus == OrderItemStatus.paidJugAtStore ||
            selectedStatus == OrderItemStatus.unpaidJugAtStore;
        final becomingPaid = !item.isPaid && selectedStatus.isPaidInitially;
        final becomingUnpaid = item.isPaid && !selectedStatus.isPaidInitially;

        final hadWater =
            item.isDelivered ||
            TankInventoryService.itemConsumesWaterAtCreation(item);
        final previewItem = item.copyWith(
          status: selectedStatus,
          isPaid: selectedStatus.isPaidInitially,
          isDelivered: selectedStatus.isDeliveredInitially,
          jugIsFilled: supportsFill ? jugFilled : null,
          clearJugIsFilled: !supportsFill,
        );
        final willHaveWater =
            previewItem.isDelivered ||
            TankInventoryService.itemConsumesWaterAtCreation(previewItem);
        final waterBreakdown = TankInventoryService.calculateDeductionForItems(
          items: [item],
          bottleRinseWasteMl: appState.settings.bottleRinseWasteMl,
        );

        String waterImpactText;
        if (!hadWater && willHaveWater && waterBreakdown.totalLiters > 0) {
          waterImpactText =
              'Tanque 2: descontará -${NumberFormatting.formatInput(waterBreakdown.totalLiters, maxDecimals: 1)} L';
        } else if (hadWater && !willHaveWater && waterBreakdown.totalLiters > 0) {
          waterImpactText =
              'Tanque 2: devolverá +${NumberFormatting.formatInput(waterBreakdown.totalLiters, maxDecimals: 1)} L';
        } else {
          waterImpactText = 'Tanque 2: sin cambio de litros';
        }

        void stepCash(int delta) {
          final current =
              NumberFormatting.parseDouble(cashCtrl.text) ?? expectedBs;
          final next = (current + delta).clamp(0.0, 999999999.0);
          setModalState(() {
            errorMsg = null;
            cashCtrl.text = NumberFormatting.formatInput(next, maxDecimals: 0);
          });
        }

        return Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(ctx).viewInsets.bottom,
          ),
          child: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Cambiar estado · ${item.quantity}x ${item.product.shortLabel}',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: tokens.ink,
                    ),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<OrderItemStatus>(
                    initialValue: selectedStatus,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Nuevo estado'),
                    items: OrderItemStatus.values
                        .map(
                          (s) => DropdownMenuItem(
                            value: s,
                            child: Text(s.label, style: const TextStyle(fontSize: 13.5)),
                          ),
                        )
                        .toList(),
                    onChanged: (s) {
                      if (s == null) return;
                      setModalState(() {
                        selectedStatus = s;
                        errorMsg = null;
                        if (s == OrderItemStatus.paidJugAtStore) {
                          jugFilled = item.jugIsFilled ?? true;
                        } else if (s == OrderItemStatus.unpaidJugAtStore) {
                          jugFilled = item.jugIsFilled ?? false;
                        }
                      });
                    },
                  ),
                  if (supportsFill) ...[
                    const SizedBox(height: 12),
                    SegmentedButton<bool>(
                      segments: const [
                        ButtonSegment(value: false, label: Text('Vacío')),
                        ButtonSegment(value: true, label: Text('Lleno')),
                      ],
                      selected: {jugFilled},
                      onSelectionChanged: (sel) =>
                          setModalState(() => jugFilled = sel.first),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: tokens.neutralTint,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: tokens.border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          waterImpactText,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: tokens.ink,
                          ),
                        ),
                        if (becomingPaid)
                          Text(
                            'Dinero: registrará cobro de ${PricingService.formatBs(expectedBs)}.',
                            style: TextStyle(
                              fontSize: 12,
                              color: tokens.success,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        if (becomingUnpaid)
                          Text(
                            'Dinero: pasará a deuda por cobrar (${PricingService.formatBs(expectedBs)}).',
                            style: TextStyle(
                              fontSize: 12,
                              color: tokens.warningBorder,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (becomingPaid) ...[
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final m in PaymentMethod.values)
                          ChoiceChip(
                            label: Text(m.label),
                            selected: paymentMethod == m,
                            onSelected: (_) => setModalState(() {
                              paymentMethod = m;
                              errorMsg = null;
                            }),
                          ),
                      ],
                    ),
                    if (paymentMethod == PaymentMethod.cashBs) ...[
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          SizedBox(
                            width: 48,
                            height: 48,
                            child: OutlinedButton(
                              onPressed: () => stepCash(-10),
                              style: OutlinedButton.styleFrom(
                                padding: EdgeInsets.zero,
                              ),
                              child: const Text(
                                '-10',
                                style: TextStyle(fontWeight: FontWeight.w800),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: cashCtrl,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              inputFormatters: const [
                                ThousandsSeparatorInputFormatter(),
                              ],
                              decoration: const InputDecoration(
                                labelText: 'Recibido en efectivo',
                                suffixText: 'Bs.',
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          SizedBox(
                            width: 48,
                            height: 48,
                            child: OutlinedButton(
                              onPressed: () => stepCash(10),
                              style: OutlinedButton.styleFrom(
                                padding: EdgeInsets.zero,
                              ),
                              child: const Text(
                                '+10',
                                style: TextStyle(fontWeight: FontWeight.w800),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ] else if (paymentMethod == PaymentMethod.cashUsd) ...[
                      const SizedBox(height: 10),
                      TextField(
                        controller: usdCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        inputFormatters: const [
                          ThousandsSeparatorInputFormatter(),
                        ],
                        decoration: const InputDecoration(
                          labelText: 'Monto recibido en USD',
                          prefixText: '\$ ',
                        ),
                      ),
                    ],
                  ],
                  if (errorMsg != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      errorMsg!,
                      style: TextStyle(
                        color: tokens.danger,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  SizedBox(
                    height: 48,
                    child: FilledButton.icon(
                      onPressed: () async {
                        double? receivedBsOverride;
                        double? receivedUsd;
                        if (becomingPaid) {
                          if (paymentMethod == PaymentMethod.cashBs) {
                            final parsed = NumberFormatting.parseDouble(
                              cashCtrl.text,
                            );
                            if (parsed == null || parsed <= 0) {
                              setModalState(
                                () => errorMsg = 'Ingresa un monto válido.',
                              );
                              return;
                            }
                            if (!PricingService.isWithinCashTolerance(
                              expectedBs: expectedBs,
                              receivedBs: parsed,
                              settings: appState.settings,
                            )) {
                              setModalState(
                                () => errorMsg =
                                    'El faltante excede el margen configurado.',
                              );
                              return;
                            }
                            receivedBsOverride = parsed;
                          } else if (paymentMethod == PaymentMethod.cashUsd) {
                            final parsedUsd = NumberFormatting.parseDouble(
                              usdCtrl.text,
                            );
                            if (parsedUsd == null || parsedUsd <= 0) {
                              setModalState(
                                () => errorMsg = 'Ingresa un monto en USD.',
                              );
                              return;
                            }
                            receivedUsd = parsedUsd;
                          }
                        }

                        await appState.changePendingItemStatus(
                          itemId: item.id,
                          newStatus: selectedStatus,
                          newJugIsFilled: supportsFill ? jugFilled : null,
                          paymentMethodIfBecomingPaid:
                              becomingPaid ? paymentMethod : null,
                          receivedBsOverride: receivedBsOverride,
                          receivedUsd: receivedUsd,
                        );
                        if (ctx.mounted) Navigator.of(ctx).pop(true);
                      },
                      icon: const Icon(Icons.check_rounded),
                      label: const Text('Aplicar cambio de estado'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );

  Future<void>.delayed(const Duration(milliseconds: 350), () {
    cashCtrl.dispose();
    usdCtrl.dispose();
  });
  return updated == true;
}

/// Envía por WhatsApp un aviso predeterminado indicando al cliente que sus
/// botellones ya están llenos y listos para retirar.
///
/// Si el botellón figuraba como **Vacío**, pregunta si desea marcarlo como
/// **Lleno** (descontando del Tanque 2) antes de abrir WhatsApp.
Future<void> notifyJugReadyForPickup(
  BuildContext context, {
  required AppState appState,
  required OrderItem item,
}) async {
  var targetItem = item;
  if (item.jugIsFilled == false && item.status.hasPhysicalCustody) {
    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Avisar botellones listos'),
        content: Text(
          'Este grupo (${item.quantity}x ${item.product.shortLabel}) figura como Vacío. '
          '¿Deseas marcarlo como Lleno (descuenta del Tanque 2) antes de enviar el WhatsApp?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(null),
            child: const Text('Cancelar'),
          ),
          OutlinedButton(
            onPressed: () => Navigator.of(ctx).pop('only_send'),
            child: const Text('Solo enviar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop('fill_and_send'),
            child: const Text('Marcar lleno y avisar'),
          ),
        ],
      ),
    );
    if (action == null) return;
    if (action == 'fill_and_send') {
      await appState.changePendingItemStatus(
        itemId: item.id,
        newStatus: item.status,
        newJugIsFilled: true,
      );
      targetItem = appState.items.where((i) => i.id == item.id).firstOrNull ?? item;
    }
  }

  final customer = appState.customerById(targetItem.customerId);
  final message = WhatsAppService.buildJugReadyForPickupMessage(
    customer: customer,
    item: targetItem,
  );
  await WhatsAppService.sendToWhatsApp(
    message: message,
    rawPhone: customer?.phone ?? '',
  );
}

/// Modal táctil para reagrupar N botellones en subgrupos personalizados
/// (ej. 7 -> [3, 3, 1]). Cumple objetivos táctiles >= 48dp y espaciado >= 8px.
Future<List<int>?> showSplitQuantityModal(
  BuildContext context, {
  required int totalQuantity,
  required String productLabel,
}) async {
  if (totalQuantity < 2) return null;

  final firstHalf = (totalQuantity + 1) ~/ 2;
  final groups = <int>[firstHalf, totalQuantity - firstHalf];

  return showModalBottomSheet<List<int>>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setModalState) {
        final tokens = H2oColors.of(ctx);
        final assigned = groups.fold<int>(0, (sum, q) => sum + q);
        final unassigned = totalQuantity - assigned;
        final canAddGroup = groups.length < totalQuantity &&
            (unassigned > 0 || groups.any((g) => g > 1));

        void addGroup() {
          setModalState(() {
            if (unassigned > 0) {
              groups.add(1);
            } else {
              // Toma 1 unidad del grupo más grande para crear el nuevo grupo en 1 toque.
              var maxIdx = 0;
              for (var i = 1; i < groups.length; i++) {
                if (groups[i] > groups[maxIdx]) maxIdx = i;
              }
              if (groups[maxIdx] > 1) {
                groups[maxIdx] -= 1;
                groups.add(1);
              }
            }
          });
        }

        void splitOneByOne() {
          setModalState(() {
            groups
              ..clear()
              ..addAll(List<int>.filled(totalQuantity, 1));
          });
        }

        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Reagrupar $totalQuantity × $productLabel',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: tokens.ink,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  unassigned == 0
                      ? 'Total asignado: $assigned de $totalQuantity (${groups.join(' + ')})'
                      : 'Faltan $unassigned por asignar para completar $totalQuantity',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: unassigned == 0
                        ? tokens.success
                        : tokens.warningBorder,
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ActionChip(
                      avatar: const Icon(Icons.add_rounded, size: 18),
                      label: const Text('Nuevo grupo'),
                      onPressed: canAddGroup ? addGroup : null,
                    ),
                    if (totalQuantity <= 10)
                      ActionChip(
                        avatar: const Icon(Icons.view_module_outlined, size: 18),
                        label: const Text('1 por 1'),
                        onPressed: splitOneByOne,
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                for (var i = 0; i < groups.length; i++)
                  Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: tokens.neutralTint,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: tokens.border),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Grupo ${i + 1}',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: tokens.ink,
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 44,
                          height: 44,
                          child: OutlinedButton(
                            onPressed: groups[i] > 1
                                ? () => setModalState(() => groups[i]--)
                                : null,
                            style: OutlinedButton.styleFrom(
                              padding: EdgeInsets.zero,
                            ),
                            child: const Icon(Icons.remove_rounded, size: 18),
                          ),
                        ),
                        SizedBox(
                          width: 40,
                          child: Text(
                            '${groups[i]}',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w900,
                              color: tokens.ink,
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 44,
                          height: 44,
                          child: OutlinedButton(
                            onPressed: unassigned > 0
                                ? () => setModalState(() => groups[i]++)
                                : null,
                            style: OutlinedButton.styleFrom(
                              padding: EdgeInsets.zero,
                            ),
                            child: const Icon(Icons.add_rounded, size: 18),
                          ),
                        ),
                        if (groups.length > 2) ...[
                          const SizedBox(width: 8),
                          SizedBox(
                            width: 44,
                            height: 44,
                            child: IconButton(
                              tooltip: 'Quitar grupo',
                              onPressed: () {
                                setModalState(() {
                                  final removed = groups.removeAt(i);
                                  groups[0] += removed;
                                });
                              },
                              icon: Icon(
                                Icons.close_rounded,
                                color: tokens.danger,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 48,
                  child: FilledButton.icon(
                    onPressed: unassigned == 0 && groups.length >= 2
                        ? () => Navigator.of(ctx).pop(List<int>.from(groups))
                        : null,
                    icon: const Icon(Icons.call_split_rounded),
                    label: Text('Aplicar grupos (${groups.join(' + ')})'),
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
