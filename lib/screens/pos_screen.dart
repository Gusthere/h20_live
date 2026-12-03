import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../app/app_state.dart';
import '../app/app_theme.dart';
import '../models/customer.dart';
import '../models/order.dart';
import '../models/product.dart';
import '../services/pricing_service.dart';
import '../utils/number_formatting.dart';
import '../widgets/coach_mark_tour.dart';
import '../widgets/customer_autocomplete.dart';
import '../widgets/pago_movil_modal.dart';
import '../widgets/pending_action_modals.dart';

/// Pantalla POS de mostrador optimizada para operar con una sola mano (<5s por venta) (§2.3, §2.4).
class PosScreen extends StatefulWidget {
  const PosScreen({
    super.key,
    required this.appState,
    this.guideController,
    this.rateChipKey,
  });

  final AppState appState;
  final ScreenGuideController? guideController;
  final GlobalKey? rateChipKey;

  @override
  State<PosScreen> createState() => _PosScreenState();
}

class _PosScreenState extends State<PosScreen> {
  final Map<ProductType, int> _cart = {};
  final GlobalKey _pagoMovilGuideKey = GlobalKey();
  final GlobalKey _featured20LGuideKey = GlobalKey();
  final GlobalKey _cartBarGuideKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    widget.guideController?.bind(_launchGuide);
  }

  @override
  void didUpdateWidget(covariant PosScreen oldWidget) {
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
      sectionTitle: 'Mostrador',
      steps: [
        if (widget.rateChipKey != null)
          CoachMarkStep(
            targetKey: widget.rateChipKey!,
            icon: Icons.currency_exchange_rounded,
            title: 'Tasa BCV o Manual',
            description:
                'Toca aquí para refrescar la tasa oficial del BCV o fijar una tasa manual (si eres Administrador).',
            borderRadius: 20,
          ),
        CoachMarkStep(
          targetKey: _pagoMovilGuideKey,
          icon: Icons.qr_code_2_rounded,
          title: 'Datos de Pago Móvil y QR',
          description:
              'Abre al instante el código QR recortado y los datos bancarios del local para mostrárselos al cliente.',
        ),
        CoachMarkStep(
          targetKey: _featured20LGuideKey,
          icon: Icons.water_drop_rounded,
          title: 'Catálogo táctil rápido',
          description:
              'Toca cualquier producto para sumarlo al carrito. Los precios de 20 L, 15 L, 10 L y 5 L se calculan solos con la tasa y redondeo superior.',
        ),
        CoachMarkStep(
          targetKey: _cartBarGuideKey,
          icon: Icons.point_of_sale_rounded,
          title: 'Carrito y botón Cobrar',
          description:
              'Pulsa Cobrar para confirmar el método de pago. Allí también puedes desplegar USD, pagos divididos, fiados, foto de envase o anexar deudas previas.',
        ),
      ],
    );
  }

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
      enableDrag: false,
      isDismissible: false,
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

  String _priceLabelFor(ProductType product) {
    final unitBs = PricingService.unitPriceBs(
      product,
      widget.appState.settings,
    );
    if (product == ProductType.jugOnly20L && unitBs <= 0) {
      return 'Por definir';
    }
    return PricingService.formatBs(unitBs);
  }

  @override
  Widget build(BuildContext context) {
    final settings = widget.appState.settings;
    final tokens = H2oColors.of(context);
    const featuredProduct = ProductType.refill20L;
    final gridProducts = ProductType.values
        .where((p) => p != featuredProduct)
        .toList();

    return Column(
      children: [
        // Cabecera limpia con acceso rápido a Pago Móvil
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Catálogo',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: tokens.ink,
                  ),
                ),
              ),
              Container(
                key: _pagoMovilGuideKey,
                child: OutlinedButton.icon(
                  key: const Key('btn_quick_pago_movil'),
                  onPressed: () => showPagoMovilModal(
                    context,
                    settings: settings,
                    amountBs: _cartTotalBs,
                  ),
                  icon: Icon(
                    Icons.qr_code_2_rounded,
                    size: 18,
                    color: tokens.primary,
                  ),
                  label: const Text('Pago Móvil'),
                  style: OutlinedButton.styleFrom(
                    backgroundColor: tokens.card,
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),

        // Catálogo: Recarga 20 L destacada arriba + grilla simétrica 2x3 debajo
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 16),
            children: [
              Container(
                key: _featured20LGuideKey,
                child: _FeaturedRefillTile(
                  product: featuredProduct,
                  quantity: _cart[featuredProduct] ?? 0,
                  priceLabel: _priceLabelFor(featuredProduct),
                  onTap: () => _increment(featuredProduct),
                  onDecrement: (_cart[featuredProduct] ?? 0) > 0
                      ? () => _decrement(featuredProduct)
                      : null,
                ),
              ),
              const SizedBox(height: 12),
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  childAspectRatio: 1.56,
                ),
                itemCount: gridProducts.length,
                itemBuilder: (context, index) {
                  final product = gridProducts[index];
                  final qty = _cart[product] ?? 0;
                  return _ProductTile(
                    product: product,
                    quantity: qty,
                    priceLabel: _priceLabelFor(product),
                    onTap: () => _increment(product),
                    onDecrement: qty > 0 ? () => _decrement(product) : null,
                  );
                },
              ),
            ],
          ),
        ),

        // Barra inferior del carrito mixto (al alcance del pulgar)
        Container(
          key: _cartBarGuideKey,
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
          decoration: BoxDecoration(
            color: tokens.card,
            border: Border(top: BorderSide(color: tokens.border)),
          ),
          child: Row(
            children: [
              if (_cart.isNotEmpty) ...[
                IconButton.outlined(
                  tooltip: 'Vaciar carrito',
                  onPressed: _clearCart,
                  icon: Icon(
                    Icons.delete_outline_rounded,
                    size: 20,
                    color: tokens.muted,
                  ),
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _totalUnits == 0
                          ? 'Carrito vacío'
                          : '$_totalUnits ${_totalUnits == 1 ? 'unidad' : 'unidades'}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: tokens.muted,
                      ),
                    ),
                    Text(
                      PricingService.formatBs(_cartTotalBs),
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -0.4,
                        color: _cart.isEmpty ? tokens.muted : tokens.ink,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              SizedBox(
                height: 48,
                child: FilledButton.icon(
                  key: const Key('btn_checkout'),
                  onPressed: _cart.isEmpty ? null : _openCheckout,
                  icon: const Icon(Icons.check_rounded, size: 20),
                  label: const Text('Cobrar'),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Tarjeta destacada de ancho completo para el producto más vendido: Recarga 20 L.
class _FeaturedRefillTile extends StatelessWidget {
  const _FeaturedRefillTile({
    required this.product,
    required this.quantity,
    required this.priceLabel,
    required this.onTap,
    this.onDecrement,
  });

  final ProductType product;
  final int quantity;
  final String priceLabel;
  final VoidCallback onTap;
  final VoidCallback? onDecrement;

  @override
  Widget build(BuildContext context) {
    final tokens = H2oColors.of(context);
    final selected = quantity > 0;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(AppTheme.cardRadius),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppTheme.cardRadius),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
          decoration: BoxDecoration(
            color: selected ? tokens.refillTint : tokens.card,
            borderRadius: BorderRadius.circular(AppTheme.cardRadius),
            border: Border.all(
              color: selected
                  ? tokens.primary
                  : tokens.primary.withValues(alpha: 0.45),
              width: selected ? 2 : 1.3,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: selected ? tokens.primary : tokens.refillTint,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  Icons.water_drop_rounded,
                  size: 24,
                  color: selected
                      ? (isDark ? const Color(0xFF062033) : Colors.white)
                      : tokens.primary,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      product.displayName,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: tokens.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      priceLabel,
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -0.3,
                        color: tokens.primary,
                      ),
                    ),
                  ],
                ),
              ),
              if (selected) ...[
                InkWell(
                  onTap: onDecrement,
                  borderRadius: BorderRadius.circular(18),
                  child: Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: tokens.card,
                      shape: BoxShape.circle,
                      border: Border.all(color: tokens.primary),
                    ),
                    child: Icon(
                      Icons.remove_rounded,
                      size: 18,
                      color: tokens.primary,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.primary,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    '$quantity',
                    style: TextStyle(
                      color: isDark ? const Color(0xFF062033) : Colors.white,
                      fontWeight: FontWeight.w900,
                      fontSize: 15,
                    ),
                  ),
                ),
              ] else
                Icon(
                  Icons.add_circle_outline_rounded,
                  size: 26,
                  color: tokens.primary.withValues(alpha: 0.75),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Tarjeta compacta de producto en la grilla 2x3 (solo precio en Bs., sin ruido).
class _ProductTile extends StatelessWidget {
  const _ProductTile({
    required this.product,
    required this.quantity,
    required this.priceLabel,
    required this.onTap,
    this.onDecrement,
  });

  final ProductType product;
  final int quantity;
  final String priceLabel;
  final VoidCallback onTap;
  final VoidCallback? onDecrement;

  @override
  Widget build(BuildContext context) {
    final tokens = H2oColors.of(context);
    final selected = quantity > 0;
    final isRefill = product.isRefill;
    final accentColor = isRefill ? tokens.primary : tokens.muted;
    final chipBg = isRefill ? tokens.refillTint : tokens.neutralTint;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(AppTheme.cardRadius),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppTheme.cardRadius),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: selected
                ? (isRefill ? tokens.refillTint : tokens.neutralTint)
                : tokens.card,
            borderRadius: BorderRadius.circular(AppTheme.cardRadius),
            border: Border.all(
              color: selected ? tokens.primary : tokens.border,
              width: selected ? 1.8 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 26,
                    height: 26,
                    decoration: BoxDecoration(
                      color: chipBg,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(
                      isRefill
                          ? Icons.water_drop_outlined
                          : Icons.inventory_2_outlined,
                      size: 15,
                      color: accentColor,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      product.displayName,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                        height: 1.15,
                        color: tokens.ink,
                      ),
                    ),
                  ),
                  if (selected) ...[
                    const SizedBox(width: 4),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: tokens.primary,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        '$quantity',
                        style: TextStyle(
                          color: isDark
                              ? const Color(0xFF062033)
                              : Colors.white,
                          fontWeight: FontWeight.w900,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Text(
                      priceLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -0.2,
                        color: isRefill ? tokens.primary : tokens.ink,
                      ),
                    ),
                  ),
                  if (onDecrement != null)
                    InkWell(
                      onTap: onDecrement,
                      borderRadius: BorderRadius.circular(16),
                      child: Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(
                          color: tokens.card,
                          shape: BoxShape.circle,
                          border: Border.all(color: tokens.primary),
                        ),
                        child: Icon(
                          Icons.remove_rounded,
                          size: 16,
                          color: tokens.primary,
                        ),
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

/// Pasarela de pago unificada (<5s por venta estándar):
/// - Cabecera con total protagonista y resumen compacto de ítems.
/// - 3 tarjetas táctiles en fila (Efectivo, Pago Móvil, Punto).
/// - Chip rápido de Cliente (se abre al tocar o al elegir estado especial).
/// - Tolerancia de efectivo colapsada por defecto (se despliega solo si hace falta).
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

  // Flujo rápido por defecto: único método en Bs. (Punto primero).
  PaymentMethod _primaryMethod = PaymentMethod.posCard;
  bool _useSplitPayments = false;
  final List<_SplitRow> _splitRows = [];

  // Controles colapsables para mantener el modal limpio en ventas rápidas
  bool _showCustomerPicker = false;
  bool _showCashAdjustment = false;
  bool _specialStatesExpanded = false;
  bool _advancedPaymentExpanded = false;

  // Tolerancia de efectivo (monto real recibido editable)
  final TextEditingController _cashReceivedController = TextEditingController();
  final TextEditingController _usdReceivedController = TextEditingController();
  bool _customCashEdited = false;
  bool _isSaving = false;
  String? _errorMessage;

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

  String get _orderSummaryLine {
    return _lines
        .map((l) => '${l.quantity}× ${l.product.shortLabel}')
        .join(' · ');
  }

  void _syncDefaultReceivedFields() {
    if (!_customCashEdited) {
      _cashReceivedController.text = NumberFormatting.formatInput(
        _consolidatedTotalBs,
      );
    }
    final usdEq = PricingService.bsToUsd(
      _consolidatedTotalBs,
      widget.appState.settings.exchangeRateBs,
    );
    _usdReceivedController.text = NumberFormatting.formatInput(
      usdEq,
      fixedDecimals: true,
    );
  }

  void _stepCashReceived(double deltaBs) {
    final current =
        NumberFormatting.parseDouble(_cashReceivedController.text) ??
        _consolidatedTotalBs;
    final next = (current + deltaBs).clamp(0.0, 999999999.0);
    setState(() {
      _customCashEdited = true;
      _errorMessage = null;
      _cashReceivedController.text = NumberFormatting.formatInput(next);
    });
  }

  void _onCustomerSelected(Customer? customer) {
    setState(() {
      _errorMessage = null;
      _selectedCustomer = customer;
      _selectedDebtIds.clear();
      if (customer != null) {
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

  Future<void> _splitLineIntoGroups(int index) async {
    final line = _lines[index];
    if (line.quantity <= 1) return;
    final groups = await showSplitQuantityModal(
      context,
      totalQuantity: line.quantity,
      productLabel: line.product.shortLabel,
    );
    if (groups == null || groups.length < 2 || !mounted) return;
    setState(() {
      _lines[index] = line.copyWith(quantity: groups.first);
      for (var g = 1; g < groups.length; g++) {
        _lines.insert(
          index + g,
          DraftOrderLine(
            product: line.product,
            quantity: groups[g],
            status: line.status,
            jugIsFilled: line.jugIsFilled,
          ),
        );
      }
      _customCashEdited = false;
      _syncDefaultReceivedFields();
    });
  }

  void _mergeDraftLineInto(int draggedIndex, int targetIndex) {
    if (draggedIndex == targetIndex) return;
    if (draggedIndex < 0 ||
        draggedIndex >= _lines.length ||
        targetIndex < 0 ||
        targetIndex >= _lines.length) {
      return;
    }
    final dragged = _lines[draggedIndex];
    final target = _lines[targetIndex];
    if (dragged.product != target.product ||
        dragged.status != target.status ||
        dragged.jugIsFilled != target.jugIsFilled) {
      return;
    }
    final keptPhoto =
        (target.photoPath != null && target.photoPath!.isNotEmpty)
        ? target.photoPath
        : dragged.photoPath;
    setState(() {
      _lines[targetIndex] = target.copyWith(
        quantity: target.quantity + dragged.quantity,
        photoPath: keptPhoto,
      );
      _lines.removeAt(draggedIndex);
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
      _errorMessage = null;
      _useSplitPayments = enabled;
      if (enabled && _splitRows.isEmpty) {
        final half = (_consolidatedTotalBs / 2).roundToDouble();
        final rest = (_consolidatedTotalBs - half).clamp(0.0, double.infinity);
        _splitRows.addAll([
          _SplitRow(
            method: PaymentMethod.cashBs,
            controller: TextEditingController(
              text: NumberFormatting.formatInput(half, maxDecimals: 0),
            ),
          ),
          _SplitRow(
            method: PaymentMethod.pagoMovil,
            controller: TextEditingController(
              text: NumberFormatting.formatInput(rest, maxDecimals: 0),
            ),
          ),
        ]);
      }
    });
  }

  Future<void> _confirmSale() async {
    if (_isSaving) return;
    setState(() => _errorMessage = null);

    if (_requiresCustomer && _selectedCustomer == null) {
      setState(() {
        _showCustomerPicker = true;
        _errorMessage =
            'Selecciona o crea un cliente para registrar fiados, custodia o deudas anexadas.';
      });
      return;
    }

    final totalDueBs = _consolidatedTotalBs;
    final payments = <DraftPaymentInput>[];

    if (totalDueBs > 0) {
      if (_useSplitPayments) {
        var coveredBs = 0.0;
        for (final row in _splitRows) {
          final rawVal = NumberFormatting.parseDouble(row.controller.text) ?? 0.0;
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
        final isValidTotal = hasCash
            ? PricingService.isWithinCashTolerance(
                expectedBs: totalDueBs,
                receivedBs: coveredBs,
                settings: widget.appState.settings,
              )
            : (coveredBs - totalDueBs).abs() <= 0.5 + 1e-6;
        if (!isValidTotal) {
          setState(
            () => _errorMessage =
                'La suma de pagos (${PricingService.formatBs(coveredBs)}) '
                'no cuadra con el total (${PricingService.formatBs(totalDueBs)}).',
          );
          return;
        }
      } else if (_primaryMethod == PaymentMethod.cashUsd) {
        final usdVal =
            NumberFormatting.parseDouble(_usdReceivedController.text) ?? 0.0;
        if (usdVal <= 0) {
          setState(() => _errorMessage = 'Ingresa un monto válido en USD.');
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
        final receivedBs = _showCashAdjustment
            ? (NumberFormatting.parseDouble(_cashReceivedController.text) ??
                  totalDueBs)
            : totalDueBs;
        if (!PricingService.isWithinCashTolerance(
          expectedBs: totalDueBs,
          receivedBs: receivedBs,
          settings: widget.appState.settings,
        )) {
          setState(
            () => _errorMessage =
                'El faltante en efectivo excede el margen configurado '
                '(hasta ${NumberFormatting.formatInput(widget.appState.settings.cashToleranceBs, maxDecimals: 0)} Bs.).',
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
    final tokens = H2oColors.of(context);
    final debts = _customerPendingDebts;
    final totalDueBs = _consolidatedTotalBs;
    final showCustomerField =
        _showCustomerPicker || _requiresCustomer || _selectedCustomer != null;

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.88,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Cabecera compacta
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
                          style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w900,
                            color: tokens.ink,
                          ),
                        ),
                        Text(
                          _orderSummaryLine,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: tokens.muted),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Cerrar',
                    onPressed: () => Navigator.of(context).pop(false),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: tokens.border),

            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
                children: [
                  // Tarjeta protagonista del Total
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                    decoration: BoxDecoration(
                      color: tokens.refillTint,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: tokens.primary.withValues(alpha: 0.55),
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'TOTAL A COBRAR',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.6,
                                  color: tokens.muted,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                PricingService.formatBs(totalDueBs),
                                style: TextStyle(
                                  fontSize: 28,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: -0.5,
                                  color: tokens.primary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton.filledTonal(
                          tooltip: 'Mostrar Pago Móvil y QR',
                          onPressed: () => showPagoMovilModal(
                            context,
                            settings: widget.appState.settings,
                            amountBs: totalDueBs,
                          ),
                          icon: Icon(
                            Icons.qr_code_2_rounded,
                            color: tokens.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  // 1. Selector de método de pago rápido: Punto, Pago Móvil, Efectivo
                  if (totalDueBs > 0 && !_useSplitPayments) ...[
                    Row(
                      children: [
                        Expanded(
                          child: _PaymentMethodCard(
                            label: 'Punto',
                            icon: Icons.credit_card_rounded,
                            selected: _primaryMethod == PaymentMethod.posCard,
                            onTap: () => setState(() {
                              _errorMessage = null;
                              _primaryMethod = PaymentMethod.posCard;
                            }),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _PaymentMethodCard(
                            label: 'Pago Móvil',
                            icon: Icons.phone_android_rounded,
                            selected: _primaryMethod == PaymentMethod.pagoMovil,
                            onTap: () => setState(() {
                              _errorMessage = null;
                              _primaryMethod = PaymentMethod.pagoMovil;
                            }),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _PaymentMethodCard(
                            label: 'Efectivo',
                            icon: Icons.payments_outlined,
                            selected: _primaryMethod == PaymentMethod.cashBs,
                            onTap: () => setState(() {
                              _errorMessage = null;
                              _primaryMethod = PaymentMethod.cashBs;
                            }),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                  ],

                  // 2. Acciones rápidas 50/50 en una misma fila (sin saltos bruscos de vista)
                  if (!showCustomerField ||
                      (totalDueBs > 0 &&
                          !_useSplitPayments &&
                          _primaryMethod == PaymentMethod.cashBs &&
                          !_showCashAdjustment)) ...[
                    Row(
                      children: [
                        if (!showCustomerField)
                          Expanded(
                            child: OutlinedButton.icon(
                              key: const Key('chip_add_customer'),
                              onPressed: () {
                                setState(() => _showCustomerPicker = true);
                              },
                              icon: Icon(
                                Icons.person_add_alt_1_outlined,
                                size: 17,
                                color: tokens.primary,
                              ),
                              label: Text(
                                'Asociar cliente',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: tokens.ink,
                                ),
                              ),
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size(0, 40),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                ),
                              ),
                            ),
                          ),
                        if (!showCustomerField &&
                            totalDueBs > 0 &&
                            !_useSplitPayments &&
                            _primaryMethod == PaymentMethod.cashBs &&
                            !_showCashAdjustment)
                          const SizedBox(width: 8),
                        if (totalDueBs > 0 &&
                            !_useSplitPayments &&
                            _primaryMethod == PaymentMethod.cashBs &&
                            !_showCashAdjustment)
                          Expanded(
                            child: OutlinedButton.icon(
                              key: const Key('chip_cash_tolerance'),
                              onPressed: () {
                                setState(() => _showCashAdjustment = true);
                              },
                              icon: Icon(
                                Icons.tune_rounded,
                                size: 17,
                                color: tokens.muted,
                              ),
                              label: Text(
                                widget.appState.settings.cashToleranceEnabled
                                    ? 'Sencillo'
                                    : 'Editar monto',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: tokens.ink,
                                ),
                              ),
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size(0, 40),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],

                  // Campo de efectivo expandido con botones rápidos -10 / +10
                  if (totalDueBs > 0 &&
                      !_useSplitPayments &&
                      _primaryMethod == PaymentMethod.cashBs &&
                      _showCashAdjustment) ...[
                    const SizedBox(height: 10),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        OutlinedButton(
                          key: const Key('btn_cash_minus_10'),
                          onPressed: () => _stepCashReceived(-10),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(48, 44),
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                          ),
                          child: const Text(
                            '-10',
                            style: TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: TextField(
                            key: const Key('field_cash_received'),
                            controller: _cashReceivedController,
                            keyboardType:
                                const TextInputType.numberWithOptions(
                                  decimal: true,
                                ),
                            inputFormatters: const [
                              ThousandsSeparatorInputFormatter(),
                            ],
                            onChanged: (_) {
                              _customCashEdited = true;
                              if (_errorMessage != null) {
                                setState(() => _errorMessage = null);
                              }
                            },
                            decoration: const InputDecoration(
                              labelText: 'Efectivo recibido',
                              suffixText: 'Bs.',
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        OutlinedButton(
                          key: const Key('btn_cash_plus_10'),
                          onPressed: () => _stepCashReceived(10),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(48, 44),
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                          ),
                          child: const Text(
                            '+10',
                            style: TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Usar monto exacto',
                          onPressed: () {
                            setState(() {
                              _showCashAdjustment = false;
                              _customCashEdited = false;
                              _errorMessage = null;
                              _syncDefaultReceivedFields();
                            });
                          },
                          icon: const Icon(Icons.close_rounded, size: 20),
                        ),
                      ],
                    ),
                  ],

                  if (showCustomerField) ...[
                    const SizedBox(height: 10),
                    CustomerAutocompleteField(
                      appState: widget.appState,
                      selectedCustomer: _selectedCustomer,
                      required: _requiresCustomer,
                      onSelected: _onCustomerSelected,
                    ),
                  ],

                    // Banner automático de Deuda Previa (Checkout Unificado §2.3)
                    if (debts.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: tokens.warningBg,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: tokens.warningBorder),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  Icons.warning_amber_rounded,
                                  color: tokens.warningBorder,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'Deuda previa detectada (${debts.length})',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w800,
                                      color: tokens.ink,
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

                    const SizedBox(height: 12),

                    // 3. Opciones Avanzadas Colapsables (§2.3, §2.4, §3.2)
                    Card(
                      key: const ValueKey('card_special_states'),
                      child: ExpansionTile(
                        key: const ValueKey('tile_special_states'),
                        initiallyExpanded: _specialStatesExpanded,
                        onExpansionChanged: (v) => _specialStatesExpanded = v,
                        shape: const Border(),
                        collapsedShape: const Border(),
                        dense: true,
                        title: Text(
                          'Estados especiales, custodia y foto',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                            color: tokens.ink,
                          ),
                        ),
                        subtitle: Text(
                          'Fiado, envase en local, por traer o desglose',
                          style: TextStyle(fontSize: 12, color: tokens.muted),
                        ),
                        childrenPadding: const EdgeInsets.fromLTRB(
                          12,
                          0,
                          12,
                          12,
                        ),
                        children: [
                          for (var i = 0; i < _lines.length; i++)
                            DragTarget<int>(
                              onWillAcceptWithDetails: (details) {
                                final draggedIdx = details.data;
                                if (draggedIdx == i ||
                                    draggedIdx < 0 ||
                                    draggedIdx >= _lines.length) {
                                  return false;
                                }
                                final dragged = _lines[draggedIdx];
                                final target = _lines[i];
                                return dragged.product == target.product &&
                                    dragged.status == target.status &&
                                    dragged.jugIsFilled == target.jugIsFilled;
                              },
                              onAcceptWithDetails: (details) =>
                                  _mergeDraftLineInto(details.data, i),
                              builder: (ctx, candidateData, _) {
                                final isHover = candidateData.isNotEmpty;
                                final draggedIdx = isHover
                                    ? candidateData.first
                                    : null;
                                final editor = _DraftLineEditor(
                                  line: _lines[i],
                                  isDropTarget: isHover,
                                  dropHint: (isHover &&
                                          draggedIdx != null &&
                                          draggedIdx < _lines.length)
                                      ? 'Soltar para unir (${_lines[draggedIdx].quantity} + ${_lines[i].quantity} = ${_lines[draggedIdx].quantity + _lines[i].quantity})'
                                      : null,
                                  onStatusChanged: (newStatus) {
                                    setState(() {
                                      _lines[i] = _lines[i].copyWith(
                                        status: newStatus,
                                        jugIsFilled:
                                            newStatus ==
                                                OrderItemStatus.unpaidJugAtStore
                                            ? (_lines[i].jugIsFilled ?? false)
                                            : newStatus ==
                                                  OrderItemStatus.paidJugAtStore
                                            ? (_lines[i].jugIsFilled ?? true)
                                            : null,
                                      );
                                      if (newStatus.requiresCustomer) {
                                        _showCustomerPicker = true;
                                      }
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
                                  onSplitGroups: _lines[i].quantity > 1
                                      ? () => _splitLineIntoGroups(i)
                                      : null,
                                  onTakePhoto:
                                      _lines[i].status.hasPhysicalCustody
                                      ? () => _capturePhotoForLine(i)
                                      : null,
                                );

                                return LongPressDraggable<int>(
                                  data: i,
                                  delay: const Duration(milliseconds: 220),
                                  feedback: Material(
                                    color: Colors.transparent,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 14,
                                        vertical: 10,
                                      ),
                                      decoration: BoxDecoration(
                                        color: tokens.card,
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(
                                          color: tokens.primary,
                                          width: 2,
                                        ),
                                      ),
                                      child: Text(
                                        '${_lines[i].quantity}x ${_lines[i].product.shortLabel}',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w800,
                                          color: tokens.ink,
                                        ),
                                      ),
                                    ),
                                  ),
                                  childWhenDragging: Opacity(
                                    opacity: 0.35,
                                    child: editor,
                                  ),
                                  child: editor,
                                );
                              },
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),

                    Card(
                      key: const ValueKey('card_advanced_payment'),
                      child: ExpansionTile(
                        key: const ValueKey('tile_advanced_payment'),
                        initiallyExpanded: _advancedPaymentExpanded,
                        onExpansionChanged: (v) => _advancedPaymentExpanded = v,
                        shape: const Border(),
                        collapsedShape: const Border(),
                        dense: true,
                        title: Text(
                          'Pago en divisas (USD) o mixto',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                            color: tokens.ink,
                          ),
                        ),
                        subtitle: Text(
                          'Cobrar en dólares o dividir entre varios métodos',
                          style: TextStyle(fontSize: 12, color: tokens.muted),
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
                              title: const Text(
                                'Pagar en Divisas (USD efectivo)',
                              ),
                              value: _primaryMethod == PaymentMethod.cashUsd,
                              onChanged: (checked) {
                                setState(() {
                                  _errorMessage = null;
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
                                inputFormatters: const [
                                  ThousandsSeparatorInputFormatter(),
                                ],
                                decoration: const InputDecoration(
                                  labelText: 'Monto recibido en USD',
                                  prefixText: '\$ ',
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
                                      child:
                                          DropdownButtonFormField<
                                            PaymentMethod
                                          >(
                                            initialValue: _splitRows[i].method,
                                            isDense: true,
                                            isExpanded: true,
                                            decoration: const InputDecoration(
                                              contentPadding:
                                                  EdgeInsets.symmetric(
                                                    horizontal: 10,
                                                    vertical: 12,
                                                  ),
                                            ),
                                            items: PaymentMethod.values
                                                .map(
                                                  (m) => DropdownMenuItem(
                                                    value: m,
                                                    child: Text(
                                                      m.label,
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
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
                                    const SizedBox(width: 6),
                                    Expanded(
                                      flex: 2,
                                      child: TextField(
                                        controller: _splitRows[i].controller,
                                        keyboardType:
                                            const TextInputType.numberWithOptions(
                                              decimal: true,
                                            ),
                                        inputFormatters: const [
                                          ThousandsSeparatorInputFormatter(),
                                        ],
                                        decoration: InputDecoration(
                                          contentPadding:
                                              const EdgeInsets.symmetric(
                                                horizontal: 10,
                                                vertical: 12,
                                              ),
                                          suffixText: _splitRows[i].method.isUsd
                                              ? 'USD'
                                              : 'Bs.',
                                        ),
                                      ),
                                    ),
                                    if (_splitRows.length > 2) ...[
                                      const SizedBox(width: 2),
                                      IconButton(
                                        tooltip: 'Quitar método',
                                        visualDensity: VisualDensity.compact,
                                        padding: EdgeInsets.zero,
                                        constraints:
                                            const BoxConstraints.tightFor(
                                              width: 34,
                                              height: 38,
                                            ),
                                        icon: const Icon(
                                          Icons.remove_circle_outline,
                                          size: 20,
                                        ),
                                        onPressed: () {
                                          setState(() {
                                            _splitRows[i].controller.dispose();
                                            _splitRows.removeAt(i);
                                          });
                                        },
                                      ),
                                    ],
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

              // Pie fijo con banner de error inline + botón principal centrado
              Container(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
                decoration: BoxDecoration(
                  color: tokens.card,
                  border: Border(top: BorderSide(color: tokens.border)),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_errorMessage != null) ...[
                      Container(
                        key: const Key('checkout_error_banner'),
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        margin: const EdgeInsets.only(bottom: 10),
                        decoration: BoxDecoration(
                          color: tokens.danger.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: tokens.danger),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.error_outline_rounded,
                              size: 20,
                              color: tokens.danger,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                _errorMessage!,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: tokens.ink,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    SizedBox(
                      width: double.infinity,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 50),
                        child: FilledButton(
                          key: const Key('btn_confirm_sale'),
                          onPressed: _isSaving ? null : _confirmSale,
                          style: FilledButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 12,
                            ),
                          ),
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
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w800,
                                  ),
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
}

class _PaymentMethodCard extends StatelessWidget {
  const _PaymentMethodCard({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = H2oColors.of(context);
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
          decoration: BoxDecoration(
            color: selected ? tokens.refillTint : tokens.card,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected ? tokens.primary : tokens.border,
              width: selected ? 1.8 : 1,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 22,
                color: selected ? tokens.primary : tokens.muted,
              ),
              const SizedBox(height: 5),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                  color: selected ? tokens.primary : tokens.ink,
                ),
              ),
            ],
          ),
        ),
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
    this.onSplitGroups,
    this.onTakePhoto,
    this.isDropTarget = false,
    this.dropHint,
  });

  final DraftOrderLine line;
  final ValueChanged<OrderItemStatus> onStatusChanged;
  final ValueChanged<bool> onJugFilledChanged;
  final VoidCallback? onSplitGroups;
  final VoidCallback? onTakePhoto;
  final bool isDropTarget;
  final String? dropHint;

  @override
  Widget build(BuildContext context) {
    final tokens = H2oColors.of(context);
    final hasPhoto =
        line.photoPath != null &&
        line.photoPath!.isNotEmpty &&
        File(line.photoPath!).existsSync();
    final supportsFillChoice =
        line.status == OrderItemStatus.unpaidJugAtStore ||
        line.status == OrderItemStatus.paidJugAtStore;
    final defaultFilled = line.status == OrderItemStatus.paidJugAtStore;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: isDropTarget ? tokens.refillTint : tokens.neutralTint,
        borderRadius: BorderRadius.circular(10),
        border: isDropTarget
            ? Border.all(color: tokens.primary, width: 2)
            : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (dropHint != null) ...[
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: tokens.primary,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                dropHint!,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
          Row(
            children: [
              Expanded(
                child: Text(
                  '${line.quantity}x ${line.product.displayName}',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: tokens.ink,
                  ),
                ),
              ),
              if (onSplitGroups != null)
                TextButton.icon(
                  onPressed: onSplitGroups,
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  icon: const Icon(Icons.call_split_rounded, size: 16),
                  label: const Text('Dividir'),
                ),
            ],
          ),
          const SizedBox(height: 6),
          DropdownButtonFormField<OrderItemStatus>(
            initialValue: line.status,
            isDense: true,
            decoration: const InputDecoration(labelText: 'Estado'),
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
          if (supportsFillChoice) ...[
            const SizedBox(height: 8),
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text('Vacío')),
                ButtonSegment(value: true, label: Text('Lleno')),
              ],
              selected: {line.jugIsFilled ?? defaultFilled},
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
