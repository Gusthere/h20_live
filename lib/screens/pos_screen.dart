import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../app/app_state.dart';
import '../models/customer.dart';
import '../models/order.dart';
import '../models/product.dart';
import '../services/pricing_service.dart';
import '../widgets/customer_autocomplete.dart';
import '../widgets/pago_movil_modal.dart';

/// Pantalla POS de mostrador optimizada para operar con una sola mano (<5s por venta) (§2.3, §2.4).
class PosScreen extends StatefulWidget {
  const PosScreen({super.key, required this.appState});

  final AppState appState;

  @override
  State<PosScreen> createState() => _PosScreenState();
}

class _PosScreenState extends State<PosScreen> {
  final Map<ProductType, int> _cart = {};

  int get _totalUnits => _cart.values.fold(0, (a, b) => a + b);

  double get _cartTotalBs {
    var total = 0.0;
    for (final entry in _cart.entries) {
      total +=
          PricingService.unitPriceBs(entry.key, widget.appState.settings) *
          entry.value;
    }
    return total;
  }

  void _increment(ProductType product) {
    setState(() {
      _cart[product] = (_cart[product] ?? 0) + 1;
    });
  }

  void _decrement(ProductType product) {
    final current = _cart[product] ?? 0;
    if (current <= 0) return;
    setState(() {
      if (current == 1) {
        _cart.remove(product);
      } else {
        _cart[product] = current - 1;
      }
    });
  }

  void _clearCart() {
    setState(() => _cart.clear());
  }

  Future<void> _openCheckout() async {
    if (_cart.isEmpty) return;
    final initialLines = _cart.entries
        .map(
          (e) => DraftOrderLine(
            product: e.key,
            quantity: e.value,
            status: OrderItemStatus.deliveredPaid,
          ),
        )
        .toList();

    final completed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => _CheckoutSheet(
        appState: widget.appState,
        initialLines: initialLines,
      ),
    );

    if (completed == true && mounted) {
      _clearCart();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Venta registrada con éxito'),
          duration: Duration(seconds: 2),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = widget.appState.settings;
    final products = ProductType.values;

    return Column(
      children: [
        // Barra discreta de acceso rápido a Pago Móvil y resumen de tasa
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Toca un producto para agregar',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              OutlinedButton.icon(
                key: const Key('btn_quick_pago_movil'),
                onPressed: () => showPagoMovilModal(
                  context,
                  settings: settings,
                  amountBs: _cartTotalBs,
                ),
                icon: const Icon(Icons.qr_code_2, size: 18),
                label: const Text('Pago Móvil'),
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                ),
              ),
            ],
          ),
        ),

        // Cuadrícula táctil grande de productos
        Expanded(
          child: GridView.builder(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 1.28,
            ),
            itemCount: products.length,
            itemBuilder: (context, index) {
              final product = products[index];
              final qty = _cart[product] ?? 0;
              final unitBs = PricingService.unitPriceBs(product, settings);
              final unitUsd = PricingService.unitPriceUsd(product, settings);
              final isPendingDefinition =
                  product == ProductType.jugOnly20L && unitBs <= 0;

              return _ProductTile(
                product: product,
                quantity: qty,
                priceLabel: isPendingDefinition
                    ? 'Por definir'
                    : PricingService.formatBs(unitBs),
                subLabel: unitUsd != null
                    ? PricingService.formatUsd(unitUsd)
                    : 'Tarifa fija Bs.',
                onTap: () => _increment(product),
                onDecrement: qty > 0 ? () => _decrement(product) : null,
              );
            },
          ),
        ),

        // Barra inferior del carrito mixto (al alcance del pulgar)
        Container(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            border: Border(
              top: BorderSide(
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
            ),
            boxShadow: const [
              BoxShadow(
                color: Colors.black12,
                blurRadius: 8,
                offset: Offset(0, -2),
              ),
            ],
          ),
          child: Row(
            children: [
              if (_cart.isNotEmpty)
                IconButton(
                  tooltip: 'Vaciar carrito',
                  onPressed: _clearCart,
                  icon: const Icon(Icons.delete_outline),
                ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _totalUnits == 0
                          ? 'Carrito vacío'
                          : '$_totalUnits ${_totalUnits == 1 ? 'unidad' : 'unidades'} en orden',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                    Text(
                      PricingService.formatBs(_cartTotalBs),
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w900,
                        color: const Color(0xFF01579B),
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(
                height: 48,
                child: FilledButton.icon(
                  key: const Key('btn_checkout'),
                  onPressed: _cart.isEmpty ? null : _openCheckout,
                  icon: const Icon(Icons.check_circle_outline),
                  label: const Text(
                    'Cobrar',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ProductTile extends StatelessWidget {
  const _ProductTile({
    required this.product,
    required this.quantity,
    required this.priceLabel,
    required this.subLabel,
    required this.onTap,
    this.onDecrement,
  });

  final ProductType product;
  final int quantity;
  final String priceLabel;
  final String subLabel;
  final VoidCallback onTap;
  final VoidCallback? onDecrement;

  @override
  Widget build(BuildContext context) {
    final selected = quantity > 0;
    final primary = const Color(0xFF0277BD);

    return Material(
      color: selected
          ? primary.withValues(alpha: 0.11)
          : Theme.of(context).colorScheme.surface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected
                  ? primary
                  : Theme.of(context).colorScheme.outlineVariant,
              width: selected ? 2 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      product.displayName,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 14,
                      ),
                    ),
                  ),
                  if (selected)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: primary,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        '$quantity',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                          fontSize: 13,
                        ),
                      ),
                    ),
                ],
              ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          priceLabel,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w900,
                            color: primary,
                          ),
                        ),
                        Text(
                          subLabel,
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(
                                color: Theme.of(
                                  context,
                                ).colorScheme.onSurfaceVariant,
                              ),
                        ),
                      ],
                    ),
                  ),
                  if (onDecrement != null)
                    InkWell(
                      onTap: onDecrement,
                      borderRadius: BorderRadius.circular(16),
                      child: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                          border: Border.all(color: primary),
                        ),
                        child: Icon(Icons.remove, size: 16, color: primary),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Pasarela de pago unificada:
/// - Por defecto: único pago en Bs. (Efectivo, Pago Móvil o Punto de Venta).
/// - Detecta y permite anexar deudas previas del cliente seleccionado.
/// - Opciones avanzadas colapsables: estados especiales por cantidad + cámara,
///   tolerancia de efectivo (±10 Bs.), pago en USD y pagos múltiples.
class _CheckoutSheet extends StatefulWidget {
  const _CheckoutSheet({
    required this.appState,
    required this.initialLines,
  });

  final AppState appState;
  final List<DraftOrderLine> initialLines;

  @override
  State<_CheckoutSheet> createState() => _CheckoutSheetState();
}

class _CheckoutSheetState extends State<_CheckoutSheet> {
  late List<DraftOrderLine> _lines;
  Customer? _selectedCustomer;
  final Set<String> _selectedDebtIds = {};

  // Flujo rápido por defecto: único método en Bs.
  PaymentMethod _primaryMethod = PaymentMethod.cashBs;
  bool _useSplitPayments = false;
  final List<_SplitRow> _splitRows = [];

  // Tolerancia de efectivo (monto real recibido editable)
  final TextEditingController _cashReceivedController = TextEditingController();
  final TextEditingController _usdReceivedController = TextEditingController();
  bool _customCashEdited = false;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _lines = List.of(widget.initialLines);
    _syncDefaultReceivedFields();
  }

  @override
  void dispose() {
    _cashReceivedController.dispose();
    _usdReceivedController.dispose();
    for (final row in _splitRows) {
      row.controller.dispose();
    }
    super.dispose();
  }

  List<OrderItem> get _customerPendingDebts {
    final c = _selectedCustomer;
    if (c == null) return const [];
    return widget.appState.pendingDebtItemsForCustomer(c.id);
  }

  bool get _requiresCustomer =>
      _lines.any((l) => l.status.requiresCustomer) ||
      _selectedDebtIds.isNotEmpty;

  double get _currentOrderPayableBs {
    var total = 0.0;
    for (final l in _lines) {
      if (l.status.isPaidInitially) {
        total +=
            PricingService.unitPriceBs(l.product, widget.appState.settings) *
            l.quantity;
      }
    }
    return total;
  }

  double get _selectedDebtsTotalBs {
    var total = 0.0;
    for (final item in _customerPendingDebts) {
      if (_selectedDebtIds.contains(item.id)) {
        total += PricingService.debtAmountBs(item, widget.appState.settings);
      }
    }
    return total;
  }

  double get _consolidatedTotalBs =>
      _currentOrderPayableBs + _selectedDebtsTotalBs;

  void _syncDefaultReceivedFields() {
    if (!_customCashEdited) {
      _cashReceivedController.text = _consolidatedTotalBs.toStringAsFixed(
        _consolidatedTotalBs == _consolidatedTotalBs.roundToDouble() ? 0 : 2,
      );
    }
    final usdEq = PricingService.bsToUsd(
      _consolidatedTotalBs,
      widget.appState.settings.exchangeRateBs,
    );
    _usdReceivedController.text = usdEq.toStringAsFixed(2);
  }

  void _onCustomerSelected(Customer? customer) {
    setState(() {
      _selectedCustomer = customer;
      _selectedDebtIds.clear();
      if (customer != null) {
        // Por defecto preselecciona deudas pendientes para cobro unificado ágil.
        for (final debt in widget.appState.pendingDebtItemsForCustomer(
          customer.id,
        )) {
          _selectedDebtIds.add(debt.id);
        }
      }
      _customCashEdited = false;
      _syncDefaultReceivedFields();
    });
  }

  /// Permite dividir 1 unidad de una línea en otro estado (desglose granular §2.4).
  void _splitLineOneUnit(int index) {
    final line = _lines[index];
    if (line.quantity <= 1) return;
    setState(() {
      _lines[index] = line.copyWith(quantity: line.quantity - 1);
      _lines.insert(
        index + 1,
        DraftOrderLine(
          product: line.product,
          quantity: 1,
          status: OrderItemStatus.credit,
        ),
      );
      _customCashEdited = false;
      _syncDefaultReceivedFields();
    });
  }

  Future<void> _capturePhotoForLine(int index) async {
    final path = await widget.appState.mediaService.captureCustodyBottlePhoto();
    if (path == null || !mounted) return;
    setState(() {
      _lines[index] = _lines[index].copyWith(photoPath: path);
    });
  }

  void _toggleSplitPayments(bool enabled) {
    setState(() {
      _useSplitPayments = enabled;
      if (enabled && _splitRows.isEmpty) {
        final half = (_consolidatedTotalBs / 2).roundToDouble();
        final rest = (_consolidatedTotalBs - half).clamp(0.0, double.infinity);
        _splitRows.addAll([
          _SplitRow(
            method: PaymentMethod.cashBs,
            controller: TextEditingController(text: half.toStringAsFixed(0)),
          ),
          _SplitRow(
            method: PaymentMethod.pagoMovil,
            controller: TextEditingController(text: rest.toStringAsFixed(0)),
          ),
        ]);
      }
    });
  }

  Future<void> _confirmSale() async {
    if (_isSaving) return;

    if (_requiresCustomer && _selectedCustomer == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Selecciona o crea un cliente para registrar fiados, custodia o deudas anexadas.',
          ),
        ),
      );
      return;
    }

    final totalDueBs = _consolidatedTotalBs;
    final payments = <DraftPaymentInput>[];

    if (totalDueBs > 0) {
      if (_useSplitPayments) {
        var coveredBs = 0.0;
        for (final row in _splitRows) {
          final rawVal =
              double.tryParse(row.controller.text.replaceAll(',', '.')) ?? 0.0;
          if (rawVal <= 0) continue;
          if (row.method == PaymentMethod.cashUsd) {
            final bsVal = PricingService.usdToBs(
              rawVal,
              widget.appState.settings.exchangeRateBs,
            );
            coveredBs += bsVal;
            payments.add(
              DraftPaymentInput(
                method: row.method,
                expectedBs: bsVal,
                receivedBs: bsVal,
                receivedUsd: rawVal,
              ),
            );
          } else {
            coveredBs += rawVal;
            payments.add(
              DraftPaymentInput(
                method: row.method,
                expectedBs: rawVal,
                receivedBs: rawVal,
              ),
            );
          }
        }
        final hasCash = payments.any((p) => p.method == PaymentMethod.cashBs);
        final diff = (coveredBs - totalDueBs).abs();
        final maxDiff = hasCash
            ? widget.appState.settings.cashToleranceBs
            : 0.5;
        if (diff > maxDiff + 1e-6) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'La suma de pagos (${PricingService.formatBs(coveredBs)}) '
                'no cuadra con el total (${PricingService.formatBs(totalDueBs)}).',
              ),
            ),
          );
          return;
        }
      } else if (_primaryMethod == PaymentMethod.cashUsd) {
        final usdVal =
            double.tryParse(
              _usdReceivedController.text.replaceAll(',', '.'),
            ) ??
            0.0;
        if (usdVal <= 0) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Ingresa un monto válido en USD.')),
          );
          return;
        }
        payments.add(
          DraftPaymentInput(
            method: PaymentMethod.cashUsd,
            expectedBs: totalDueBs,
            receivedBs: PricingService.usdToBs(
              usdVal,
              widget.appState.settings.exchangeRateBs,
            ),
            receivedUsd: usdVal,
          ),
        );
      } else if (_primaryMethod == PaymentMethod.cashBs) {
        final receivedBs =
            double.tryParse(
              _cashReceivedController.text.replaceAll(',', '.'),
            ) ??
            totalDueBs;
        if (!PricingService.isWithinCashTolerance(
          expectedBs: totalDueBs,
          receivedBs: receivedBs,
          settings: widget.appState.settings,
        )) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'El monto recibido en efectivo excede la tolerancia configurada '
                '(±${widget.appState.settings.cashToleranceBs.toStringAsFixed(0)} Bs.).',
              ),
            ),
          );
          return;
        }
        payments.add(
          DraftPaymentInput(
            method: PaymentMethod.cashBs,
            expectedBs: totalDueBs,
            receivedBs: receivedBs,
          ),
        );
      } else {
        payments.add(
          DraftPaymentInput(
            method: _primaryMethod,
            expectedBs: totalDueBs,
            receivedBs: totalDueBs,
          ),
        );
      }
    }

    setState(() => _isSaving = true);
    try {
      await widget.appState.registerSale(
        lines: _lines,
        paymentInputs: payments,
        customerId: _selectedCustomer?.id,
        settledDebtItemIds: _selectedDebtIds.toList(),
      );
      if (mounted) {
        Navigator.of(context).pop(true);
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final debts = _customerPendingDebts;
    final totalDueBs = _consolidatedTotalBs;

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.86,
        minChildSize: 0.55,
        maxChildSize: 0.96,
        builder: (ctx, scrollController) {
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 12, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Cobrar Orden',
                            style: Theme.of(ctx).textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          Text(
                            'Total a cobrar ahora: ${PricingService.formatBs(totalDueBs)}',
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF0277BD),
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Mostrar Pago Móvil',
                      onPressed: () => showPagoMovilModal(
                        ctx,
                        settings: widget.appState.settings,
                        amountBs: totalDueBs,
                      ),
                      icon: const Icon(Icons.qr_code_2),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(ctx).pop(false),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: ListView(
                  controller: scrollController,
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
                  children: [
                    // 1. Selector de Cliente con Autocompletado (debounce 350ms)
                    CustomerAutocompleteField(
                      appState: widget.appState,
                      selectedCustomer: _selectedCustomer,
                      required: _requiresCustomer,
                      onSelected: _onCustomerSelected,
                    ),

                    // 2. Banner automático de Deuda Previa (Checkout Unificado §2.3)
                    if (debts.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFF3E0),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFFEF6C00)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Icon(
                                  Icons.warning_amber_rounded,
                                  color: Color(0xFFE65100),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'Deuda previa detectada (${debts.length})',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xFFE65100),
                                    ),
                                  ),
                                ),
                                TextButton(
                                  onPressed: () {
                                    setState(() {
                                      if (_selectedDebtIds.length ==
                                          debts.length) {
                                        _selectedDebtIds.clear();
                                      } else {
                                        _selectedDebtIds.addAll(
                                          debts.map((d) => d.id),
                                        );
                                      }
                                      _customCashEdited = false;
                                      _syncDefaultReceivedFields();
                                    });
                                  },
                                  child: Text(
                                    _selectedDebtIds.length == debts.length
                                        ? 'Quitar todas'
                                        : 'Anexar todas',
                                  ),
                                ),
                              ],
                            ),
                            for (final debt in debts)
                              CheckboxListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                value: _selectedDebtIds.contains(debt.id),
                                title: Text(
                                  '${debt.quantity}x ${debt.product.shortLabel} (${debt.status.shortLabel})',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                    fontSize: 13,
                                  ),
                                ),
                                secondary: Text(
                                  PricingService.formatBs(
                                    PricingService.debtAmountBs(
                                      debt,
                                      widget.appState.settings,
                                    ),
                                  ),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                onChanged: (checked) {
                                  setState(() {
                                    if (checked == true) {
                                      _selectedDebtIds.add(debt.id);
                                    } else {
                                      _selectedDebtIds.remove(debt.id);
                                    }
                                    _customCashEdited = false;
                                    _syncDefaultReceivedFields();
                                  });
                                },
                              ),
                          ],
                        ),
                      ),
                    ],

                    const SizedBox(height: 14),

                    // 3. Flujo Rápido Predeterminado: Método único en Bs.
                    if (totalDueBs > 0 && !_useSplitPayments) ...[
                      Text(
                        'Método de pago rápido (Bs.)',
                        style: Theme.of(ctx).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final method in [
                            PaymentMethod.cashBs,
                            PaymentMethod.pagoMovil,
                            PaymentMethod.posCard,
                          ])
                            ChoiceChip(
                              label: Text(method.label),
                              selected: _primaryMethod == method,
                              onSelected: (_) => setState(() {
                                _primaryMethod = method;
                              }),
                            ),
                        ],
                      ),
                      if (_primaryMethod == PaymentMethod.cashBs) ...[
                        const SizedBox(height: 10),
                        TextField(
                          controller: _cashReceivedController,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          onChanged: (_) => _customCashEdited = true,
                          decoration: InputDecoration(
                            labelText:
                                'Efectivo real recibido (tolerancia ±${widget.appState.settings.cashToleranceBs.toStringAsFixed(0)} Bs.)',
                            border: const OutlineInputBorder(),
                            isDense: true,
                            suffixText: 'Bs.',
                          ),
                        ),
                      ],
                    ],

                    const SizedBox(height: 12),

                    // 4. Opciones Avanzadas Colapsables (§2.3, §2.4, §3.2)
                    Card(
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(
                          color: Theme.of(ctx).colorScheme.outlineVariant,
                        ),
                      ),
                      child: ExpansionTile(
                        title: const Text(
                          'Estados especiales, custodia y foto',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: const Text(
                          'Fiado, envase en local, por traer o desglose parcial',
                          style: TextStyle(fontSize: 12),
                        ),
                        childrenPadding: const EdgeInsets.fromLTRB(
                          12,
                          0,
                          12,
                          12,
                        ),
                        children: [
                          for (var i = 0; i < _lines.length; i++)
                            _DraftLineEditor(
                              line: _lines[i],
                              onStatusChanged: (newStatus) {
                                setState(() {
                                  _lines[i] = _lines[i].copyWith(
                                    status: newStatus,
                                    jugIsFilled:
                                        newStatus ==
                                            OrderItemStatus.unpaidJugAtStore
                                        ? (_lines[i].jugIsFilled ?? false)
                                        : null,
                                  );
                                  _customCashEdited = false;
                                  _syncDefaultReceivedFields();
                                });
                              },
                              onJugFilledChanged: (filled) {
                                setState(() {
                                  _lines[i] = _lines[i].copyWith(
                                    jugIsFilled: filled,
                                  );
                                });
                              },
                              onSplitOne: _lines[i].quantity > 1
                                  ? () => _splitLineOneUnit(i)
                                  : null,
                              onTakePhoto: _lines[i].status.hasPhysicalCustody
                                  ? () => _capturePhotoForLine(i)
                                  : null,
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),

                    Card(
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(
                          color: Theme.of(ctx).colorScheme.outlineVariant,
                        ),
                      ),
                      child: ExpansionTile(
                        title: const Text(
                          'Opciones avanzadas de pago (USD / Mixto)',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: const Text(
                          'Divisas en efectivo o dividir entre varios métodos',
                          style: TextStyle(fontSize: 12),
                        ),
                        childrenPadding: const EdgeInsets.fromLTRB(
                          12,
                          0,
                          12,
                          12,
                        ),
                        children: [
                          SwitchListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Pago dividido (múltiples métodos)'),
                            value: _useSplitPayments,
                            onChanged: _toggleSplitPayments,
                          ),
                          if (!_useSplitPayments) ...[
                            CheckboxListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              title: const Text('Pagar en Divisas (USD efectivo)'),
                              value: _primaryMethod == PaymentMethod.cashUsd,
                              onChanged: (checked) {
                                setState(() {
                                  _primaryMethod = checked == true
                                      ? PaymentMethod.cashUsd
                                      : PaymentMethod.cashBs;
                                });
                              },
                            ),
                            if (_primaryMethod == PaymentMethod.cashUsd)
                              TextField(
                                controller: _usdReceivedController,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                      decimal: true,
                                    ),
                                decoration: const InputDecoration(
                                  labelText: 'Monto recibido en USD',
                                  prefixText: '\$ ',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                          ] else ...[
                            for (var i = 0; i < _splitRows.length; i++)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: Row(
                                  children: [
                                    Expanded(
                                      flex: 3,
                                      child: DropdownButtonFormField<PaymentMethod>(
                                        initialValue: _splitRows[i].method,
                                        isDense: true,
                                        decoration: const InputDecoration(
                                          border: OutlineInputBorder(),
                                          contentPadding: EdgeInsets.symmetric(
                                            horizontal: 10,
                                            vertical: 8,
                                          ),
                                        ),
                                        items: PaymentMethod.values
                                            .map(
                                              (m) => DropdownMenuItem(
                                                value: m,
                                                child: Text(
                                                  m.label,
                                                  style: const TextStyle(
                                                    fontSize: 13,
                                                  ),
                                                ),
                                              ),
                                            )
                                            .toList(),
                                        onChanged: (m) {
                                          if (m != null) {
                                            setState(
                                              () => _splitRows[i].method = m,
                                            );
                                          }
                                        },
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      flex: 2,
                                      child: TextField(
                                        controller: _splitRows[i].controller,
                                        keyboardType:
                                            const TextInputType.numberWithOptions(
                                              decimal: true,
                                            ),
                                        decoration: InputDecoration(
                                          border: const OutlineInputBorder(),
                                          isDense: true,
                                          suffixText: _splitRows[i].method.isUsd
                                              ? 'USD'
                                              : 'Bs.',
                                        ),
                                      ),
                                    ),
                                    if (_splitRows.length > 2)
                                      IconButton(
                                        icon: const Icon(
                                          Icons.remove_circle_outline,
                                        ),
                                        onPressed: () {
                                          setState(() {
                                            _splitRows[i].controller.dispose();
                                            _splitRows.removeAt(i);
                                          });
                                        },
                                      ),
                                  ],
                                ),
                              ),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: TextButton.icon(
                                onPressed: () {
                                  setState(() {
                                    _splitRows.add(
                                      _SplitRow(
                                        method: PaymentMethod.posCard,
                                        controller: TextEditingController(
                                          text: '0',
                                        ),
                                      ),
                                    );
                                  });
                                },
                                icon: const Icon(Icons.add),
                                label: const Text('Agregar otro método'),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
                decoration: BoxDecoration(
                  color: Theme.of(ctx).colorScheme.surface,
                  border: Border(
                    top: BorderSide(
                      color: Theme.of(ctx).colorScheme.outlineVariant,
                    ),
                  ),
                ),
                child: SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: FilledButton(
                    key: const Key('btn_confirm_sale'),
                    onPressed: _isSaving ? null : _confirmSale,
                    child: _isSaving
                        ? const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.5,
                              color: Colors.white,
                            ),
                          )
                        : Text(
                            totalDueBs > 0
                                ? 'Confirmar Venta · ${PricingService.formatBs(totalDueBs)}'
                                : 'Guardar Registro (Sin cobro inmediato)',
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _SplitRow {
  _SplitRow({required this.method, required this.controller});
  PaymentMethod method;
  final TextEditingController controller;
}

class _DraftLineEditor extends StatelessWidget {
  const _DraftLineEditor({
    required this.line,
    required this.onStatusChanged,
    required this.onJugFilledChanged,
    this.onSplitOne,
    this.onTakePhoto,
  });

  final DraftOrderLine line;
  final ValueChanged<OrderItemStatus> onStatusChanged;
  final ValueChanged<bool> onJugFilledChanged;
  final VoidCallback? onSplitOne;
  final VoidCallback? onTakePhoto;

  @override
  Widget build(BuildContext context) {
    final hasPhoto =
        line.photoPath != null &&
        line.photoPath!.isNotEmpty &&
        File(line.photoPath!).existsSync();

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Theme.of(
          context,
        ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${line.quantity}x ${line.product.displayName}',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
              if (onSplitOne != null)
                TextButton(
                  onPressed: onSplitOne,
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  child: const Text('Separar 1 ud.'),
                ),
            ],
          ),
          const SizedBox(height: 6),
          DropdownButtonFormField<OrderItemStatus>(
            initialValue: line.status,
            isDense: true,
            decoration: const InputDecoration(
              labelText: 'Estado',
              border: OutlineInputBorder(),
              contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            ),
            items: OrderItemStatus.values
                .map(
                  (s) => DropdownMenuItem(
                    value: s,
                    child: Text(s.label, style: const TextStyle(fontSize: 13)),
                  ),
                )
                .toList(),
            onChanged: (s) {
              if (s != null) onStatusChanged(s);
            },
          ),
          if (line.status == OrderItemStatus.unpaidJugAtStore) ...[
            const SizedBox(height: 8),
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text('Vacío')),
                ButtonSegment(value: true, label: Text('Lleno')),
              ],
              selected: {line.jugIsFilled ?? false},
              onSelectionChanged: (set) => onJugFilledChanged(set.first),
            ),
          ],
          if (onTakePhoto != null) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                OutlinedButton.icon(
                  onPressed: onTakePhoto,
                  icon: const Icon(Icons.camera_alt_outlined, size: 18),
                  label: Text(hasPhoto ? 'Cambiar foto' : 'Tomar foto envase'),
                ),
                if (hasPhoto) ...[
                  const SizedBox(width: 10),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: Image.file(
                      File(line.photoPath!),
                      width: 40,
                      height: 40,
                      fit: BoxFit.cover,
                    ),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }
}
