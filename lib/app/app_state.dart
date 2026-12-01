import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../data/app_repository.dart';
import '../models/app_settings.dart';
import '../models/customer.dart';
import '../models/order.dart';
import '../models/product.dart';
import '../models/tank_levels.dart';
import '../services/exchange_rate_service.dart';
import '../services/media_service.dart';
import '../services/pricing_service.dart';
import '../services/whatsapp_service.dart';

/// Línea borrador en el carrito / checkout antes de guardarse como [OrderItem].
class DraftOrderLine {
  const DraftOrderLine({
    required this.product,
    required this.quantity,
    this.status = OrderItemStatus.deliveredPaid,
    this.jugIsFilled,
    this.photoPath,
  });

  final ProductType product;
  final int quantity;
  final OrderItemStatus status;
  final bool? jugIsFilled;
  final String? photoPath;

  DraftOrderLine copyWith({
    ProductType? product,
    int? quantity,
    OrderItemStatus? status,
    bool? jugIsFilled,
    String? photoPath,
    bool clearPhotoPath = false,
  }) {
    return DraftOrderLine(
      product: product ?? this.product,
      quantity: quantity ?? this.quantity,
      status: status ?? this.status,
      jugIsFilled: jugIsFilled ?? this.jugIsFilled,
      photoPath: clearPhotoPath ? null : (photoPath ?? this.photoPath),
    );
  }
}

/// Entrada de pago al cerrar una venta (admite pago único o dividido, Bs. o USD).
class DraftPaymentInput {
  const DraftPaymentInput({
    required this.method,
    required this.expectedBs,
    required this.receivedBs,
    this.receivedUsd,
  });

  final PaymentMethod method;
  final double expectedBs;
  final double receivedBs;
  final double? receivedUsd;
}

/// Estado central de la aplicación (arquitectura offline-first).
class AppState extends ChangeNotifier {
  AppState({
    required this._repository,
    required this._exchangeRateService,
    required this._mediaService,
  });

  final AppRepository _repository;
  final ExchangeRateService _exchangeRateService;
  final MediaService _mediaService;
  final Uuid _uuid = const Uuid();

  AppSettings _settings = AppSettings(updatedAt: DateTime.now());
  TankLevels _tankLevels = TankLevels(updatedAt: DateTime.now());
  List<Customer> _customers = [];
  List<SaleOrder> _orders = [];
  List<OrderItem> _items = [];
  List<OrderPayment> _payments = [];

  bool _isLoading = true;
  bool _isSyncingRate = false;
  String? _rateStatusNote;
  Timer? _tankSaveDebounce;
  final ValueNotifier<AppThemePreference> themePreferenceNotifier =
      ValueNotifier<AppThemePreference>(AppThemePreference.system);

  @override
  void dispose() {
    _tankSaveDebounce?.cancel();
    themePreferenceNotifier.dispose();
    super.dispose();
  }

  AppSettings get settings => _settings;
  TankLevels get tankLevels => _tankLevels;
  List<Customer> get customers => List.unmodifiable(_customers);
  List<SaleOrder> get orders => List.unmodifiable(_orders);
  List<OrderItem> get items => List.unmodifiable(_items);
  List<OrderPayment> get payments => List.unmodifiable(_payments);
  bool get isLoading => _isLoading;
  bool get isSyncingRate => _isSyncingRate;
  String? get rateStatusNote => _rateStatusNote;
  MediaService get mediaService => _mediaService;

  /// Indica si la tasa ya fue consultada hoy (fecha local del dispositivo).
  bool get hasRateFetchedToday {
    final updated = _settings.rateUpdatedAt;
    if (updated == null) return false;
    final now = DateTime.now();
    return updated.year == now.year &&
        updated.month == now.month &&
        updated.day == now.day;
  }

  Future<void> init({bool fetchRateOnStartup = true}) async {
    _isLoading = true;
    notifyListeners();

    await _repository.init();
    await _reloadAll();

    _isLoading = false;
    notifyListeners();

    if (fetchRateOnStartup) {
      // Consulta solo 1 vez al día en segundo plano sin bloquear el arranque.
      checkDailyExchangeRateIfNeeded();
    }
  }

  /// Verifica si cambió el día local y actualiza la tasa BCV si no está en modo manual.
  /// Se llama al iniciar y cada vez que la app vuelve a primer plano (`resumed`).
  Future<void> checkDailyExchangeRateIfNeeded() async {
    if (_settings.isManualRateOverride || hasRateFetchedToday) return;
    await refreshExchangeRateFromApi();
  }

  Future<void> _reloadAll() async {
    _settings = await _repository.getSettings();
    themePreferenceNotifier.value = _settings.themePreference;
    _tankLevels = await _repository.getTankLevels();
    _customers = await _repository.getCustomers();
    _orders = await _repository.getOrders();
    _items = await _repository.getOrderItems();
    _payments = await _repository.getOrderPayments();
  }

  // --- Tasa de Cambio y Configuración ---

  Future<bool> refreshExchangeRateFromApi({
    bool clearManualOverride = false,
    bool forceFetch = false,
  }) async {
    if (_isSyncingRate) return false;
    if (!forceFetch &&
        !clearManualOverride &&
        !_settings.isManualRateOverride &&
        hasRateFetchedToday) {
      return true;
    }

    _isSyncingRate = true;
    notifyListeners();

    try {
      final result = await _exchangeRateService.fetchOfficialRate();
      if (result == null) {
        _rateStatusNote = 'Sin conexión — usando tasa en caché';
        return false;
      }

      if (_settings.isManualRateOverride && !clearManualOverride) {
        _rateStatusNote =
            'Tasa manual activa (BCV: ${result.rateBs.toStringAsFixed(2)} Bs.)';
        return true;
      }

      _settings = _settings.copyWith(
        exchangeRateBs: result.rateBs,
        isManualRateOverride: false,
        rateUpdatedAt: result.fetchedAt,
        updatedAt: DateTime.now(),
      );
      _rateStatusNote = 'Actualizada desde ${result.source}';
      await _repository.saveSettings(_settings);
      return true;
    } finally {
      _isSyncingRate = false;
      notifyListeners();
    }
  }

  Future<void> setThemePreference(AppThemePreference preference) async {
    if (_settings.themePreference == preference) return;
    _settings = _settings.copyWith(
      themePreference: preference,
      updatedAt: DateTime.now(),
    );
    themePreferenceNotifier.value = preference;
    notifyListeners();
    await _repository.saveSettings(_settings);
  }

  Future<void> setManualExchangeRate(double rateBs) async {
    if (rateBs <= 0) return;
    final now = DateTime.now();
    _settings = _settings.copyWith(
      exchangeRateBs: rateBs,
      isManualRateOverride: true,
      rateUpdatedAt: now,
      updatedAt: now,
    );
    _rateStatusNote = 'Tasa manual activa';
    notifyListeners();
    await _repository.saveSettings(_settings);
  }

  Future<void> updateSettings(AppSettings updated) async {
    _settings = updated.copyWith(updatedAt: DateTime.now());
    themePreferenceNotifier.value = _settings.themePreference;
    notifyListeners();
    await _repository.saveSettings(_settings);
  }

  Future<QrCropResult> updatePagoMovilQrFromGallery() async {
    final previousPath = _settings.pagoMovilQrPath;
    final result = await _mediaService.pickAndAutoCropQr();
    if (!result.isSuccess) return result;

    _settings = _settings.copyWith(
      pagoMovilQrPath: result.croppedPath,
      updatedAt: DateTime.now(),
    );
    await _repository.saveSettings(_settings);
    if (previousPath != null && previousPath != result.croppedPath) {
      await _mediaService.deleteSavedQr(previousPath);
    }
    notifyListeners();
    return result;
  }

  Future<void> removePagoMovilQr() async {
    final previousPath = _settings.pagoMovilQrPath;
    _settings = _settings.copyWith(
      clearQrPath: true,
      updatedAt: DateTime.now(),
    );
    await _repository.saveSettings(_settings);
    await _mediaService.deleteSavedQr(previousPath);
    notifyListeners();
  }

  // --- Tanques Cilíndricos ---

  Future<void> updateTankLevels({int? rawPercent, int? filteredPercent}) async {
    _tankLevels = _tankLevels.copyWith(
      rawWaterPercent: rawPercent,
      filteredWaterPercent: filteredPercent,
      updatedAt: DateTime.now(),
    );
    notifyListeners();
    _tankSaveDebounce?.cancel();
    _tankSaveDebounce = Timer(const Duration(milliseconds: 220), () {
      _repository.saveTankLevels(_tankLevels);
    });
  }

  // --- Clientes ---

  Customer? customerById(String? id) {
    if (id == null) return null;
    for (final c in _customers) {
      if (c.id == id) return c;
    }
    return null;
  }

  List<Customer> searchCustomers(String query) {
    final normalized = query.trim().toLowerCase();
    if (normalized.isEmpty) return _customers;
    return _customers.where((c) {
      return c.name.toLowerCase().contains(normalized) ||
          c.phone.toLowerCase().contains(normalized);
    }).toList();
  }

  Future<Customer> upsertCustomer({
    String? id,
    required String name,
    String phone = '',
    String notes = '',
  }) async {
    final now = DateTime.now();
    final existing = customerById(id);
    final customer = Customer(
      id: existing?.id ?? _uuid.v4(),
      name: name.trim(),
      phone: phone.trim(),
      notes: notes.trim(),
      createdAt: existing?.createdAt ?? now,
      updatedAt: now,
    );
    await _repository.upsertCustomer(customer);
    await _reloadAll();
    notifyListeners();
    return customer;
  }

  Future<void> mergeCustomers({
    required String sourceCustomerId,
    required String targetCustomerId,
  }) async {
    if (sourceCustomerId == targetCustomerId) return;
    await _repository.mergeCustomers(
      sourceCustomerId: sourceCustomerId,
      targetCustomerId: targetCustomerId,
    );
    await _reloadAll();
    notifyListeners();
  }

  // --- Consultas de Deudas y Custodia ---

  List<OrderItem> pendingDebtItemsForCustomer(String customerId) {
    return _items
        .where((i) => i.customerId == customerId && i.hasPendingDebt)
        .toList();
  }

  double totalDebtForCustomer(String customerId) {
    return pendingDebtItemsForCustomer(customerId).fold<double>(
      0.0,
      (sum, item) => sum + PricingService.debtAmountBs(item, _settings),
    );
  }

  List<OrderItem> get allPendingDebtItems =>
      _items.where((i) => i.hasPendingDebt).toList();

  List<OrderItem> get allPendingDeliveryItems =>
      _items.where((i) => i.hasPendingDelivery).toList();

  /// Botellones físicamente en custodia en el local (mostrados en Dashboard).
  List<OrderItem> get custodyItems =>
      _items.where((i) => i.isCurrentlyInCustody).toList();

  // --- Registro de Ventas y Checkout Unificado ---

  Future<SaleOrder> registerSale({
    required List<DraftOrderLine> lines,
    required List<DraftPaymentInput> paymentInputs,
    String? customerId,
    List<String> settledDebtItemIds = const [],
    String notes = '',
  }) async {
    final requiresCustomer =
        lines.any((l) => l.status.requiresCustomer) ||
        settledDebtItemIds.isNotEmpty;
    if (requiresCustomer && (customerId == null || customerId.isEmpty)) {
      throw ArgumentError(
        'Se requiere seleccionar un cliente para estados especiales o liquidación de deudas.',
      );
    }

    final now = DateTime.now();
    final orderId = _uuid.v4();
    final rate = _settings.exchangeRateBs;

    final createdItems = <OrderItem>[];
    var currentOrderPaidBs = 0.0;

    for (final line in lines) {
      if (line.quantity <= 0) continue;
      final unitUsd = PricingService.unitPriceUsd(line.product, _settings);
      final unitBs = PricingService.unitPriceBs(line.product, _settings);
      final isPaid = line.status.isPaidInitially;
      final isDelivered = line.status.isDeliveredInitially;

      if (isPaid) {
        currentOrderPaidBs += unitBs * line.quantity;
      }

      createdItems.add(
        OrderItem(
          id: _uuid.v4(),
          orderId: orderId,
          customerId: customerId,
          product: line.product,
          quantity: line.quantity,
          status: line.status,
          unitPriceBs: unitBs,
          unitPriceUsd: unitUsd,
          exchangeRateAtSale: rate,
          isPaid: isPaid,
          isDelivered: isDelivered,
          jugIsFilled: line.jugIsFilled,
          photoPath: line.status.hasPhysicalCustody ? line.photoPath : null,
          createdAt: now,
          updatedAt: now,
          paidAt: isPaid ? now : null,
          deliveredAt: isDelivered ? now : null,
        ),
      );
    }

    // Suma de deudas previas anexadas respetando la política vigente.
    var settledDebtBs = 0.0;
    for (final debtId in settledDebtItemIds) {
      final debtItem = _items.where((i) => i.id == debtId).firstOrNull;
      if (debtItem != null && debtItem.hasPendingDebt) {
        settledDebtBs += PricingService.debtAmountBs(debtItem, _settings);
      }
    }

    final totalChargedBs = currentOrderPaidBs + settledDebtBs;

    final payments = paymentInputs
        .where((p) => p.receivedBs > 0 || (p.receivedUsd ?? 0) > 0)
        .map(
          (p) => OrderPayment(
            id: _uuid.v4(),
            orderId: orderId,
            method: p.method,
            expectedBs: p.expectedBs,
            receivedBs: p.receivedBs,
            receivedUsd: p.receivedUsd,
            exchangeRateUsed: rate,
            createdAt: now,
          ),
        )
        .toList();

    final order = SaleOrder(
      id: orderId,
      customerId: customerId,
      exchangeRateUsed: rate,
      totalChargedBs: totalChargedBs,
      settledDebtAmountBs: settledDebtBs,
      notes: notes.trim(),
      createdAt: now,
      updatedAt: now,
    );

    await _repository.saveSaleTransaction(
      order: order,
      items: createdItems,
      payments: payments,
      settledDebtItemIds: settledDebtItemIds,
      settledAt: now,
    );

    await _reloadAll();
    notifyListeners();
    return order;
  }

  // --- Liquidación y Garbage Collection de Fotos ---

  /// Marca un envase/ítem como entregado y PURGA su foto local si existía.
  Future<void> markItemDelivered(String itemId) async {
    final item = _items.where((i) => i.id == itemId).firstOrNull;
    if (item == null || item.isDelivered) return;

    final photoToDelete = item.photoPath;
    final now = DateTime.now();
    final updated = item.copyWith(
      isDelivered: true,
      deliveredAt: now,
      updatedAt: now,
      clearPhotoPath: true,
    );

    await _repository.updateOrderItem(updated);
    await _mediaService.deleteCustodyPhoto(photoToDelete);
    await _reloadAll();
    notifyListeners();
  }

  /// Cobra un ítem pendiente de pago (y opcionalmente lo marca entregado + borra foto).
  Future<void> settlePendingItem({
    required String itemId,
    required PaymentMethod method,
    double? receivedBsOverride,
    double? receivedUsd,
    bool alsoMarkDelivered = false,
  }) async {
    final item = _items.where((i) => i.id == itemId).firstOrNull;
    if (item == null) return;

    final now = DateTime.now();
    final expectedBs = PricingService.debtAmountBs(item, _settings);
    final actualBs =
        receivedBsOverride ??
        (method == PaymentMethod.cashUsd && receivedUsd != null
            ? PricingService.usdToBs(receivedUsd, _settings.exchangeRateBs)
            : expectedBs);

    final photoToDelete = alsoMarkDelivered ? item.photoPath : null;
    final updatedItem = item.copyWith(
      isPaid: true,
      paidAt: now,
      isDelivered: alsoMarkDelivered ? true : item.isDelivered,
      deliveredAt: alsoMarkDelivered ? now : item.deliveredAt,
      clearPhotoPath: alsoMarkDelivered,
      updatedAt: now,
    );

    final orderId = _uuid.v4();
    final settlementOrder = SaleOrder(
      id: orderId,
      customerId: item.customerId,
      exchangeRateUsed: _settings.exchangeRateBs,
      totalChargedBs: expectedBs,
      settledDebtAmountBs: expectedBs,
      notes: 'Cobro de pendiente',
      createdAt: now,
      updatedAt: now,
    );

    final payment = OrderPayment(
      id: _uuid.v4(),
      orderId: orderId,
      method: method,
      expectedBs: expectedBs,
      receivedBs: actualBs,
      receivedUsd: receivedUsd,
      exchangeRateUsed: _settings.exchangeRateBs,
      createdAt: now,
    );

    await _repository.settleDebtItem(
      updatedItem: updatedItem,
      settlementOrder: settlementOrder,
      payment: payment,
    );

    if (alsoMarkDelivered) {
      await _mediaService.deleteCustodyPhoto(photoToDelete);
    }

    await _reloadAll();
    notifyListeners();
  }

  // --- Agregación de Reportes (Fechas Locales) ---

  ReportSummary buildReportSummary({required bool weekly, DateTime? referenceDate}) {
    final now = referenceDate ?? DateTime.now();
    final startOfToday = DateTime(now.year, now.month, now.day);
    final fromDate = weekly
        ? startOfToday.subtract(const Duration(days: 6))
        : startOfToday;
    final endExclusive = startOfToday.add(const Duration(days: 1));

    final periodPayments = _payments.where(
      (p) => !p.createdAt.isBefore(fromDate) && p.createdAt.isBefore(endExclusive),
    );
    final periodItems = _items.where(
      (i) => !i.createdAt.isBefore(fromDate) && i.createdAt.isBefore(endExclusive),
    );

    final revenueByMethod = <PaymentMethod, double>{
      for (final m in PaymentMethod.values) m: 0.0,
    };
    var totalRevenueBs = 0.0;
    var totalUsdReceived = 0.0;

    for (final payment in periodPayments) {
      revenueByMethod[payment.method] =
          (revenueByMethod[payment.method] ?? 0.0) + payment.receivedBs;
      totalRevenueBs += payment.receivedBs;
      if (payment.method == PaymentMethod.cashUsd) {
        totalUsdReceived += payment.receivedUsd ?? 0.0;
      }
    }

    var unitsCash = 0;
    var unitsCreditUnpaid = 0;
    var unitsPaidUndelivered = 0;

    for (final item in periodItems) {
      if (item.isPaid && item.isDelivered) {
        unitsCash += item.quantity;
      } else if (!item.isPaid) {
        unitsCreditUnpaid += item.quantity;
      } else if (item.isPaid && !item.isDelivered) {
        unitsPaidUndelivered += item.quantity;
      }
    }

    final totalActiveDebtBs = allPendingDebtItems.fold<double>(
      0.0,
      (sum, item) => sum + PricingService.debtAmountBs(item, _settings),
    );
    final activePendingCount = _items.where((i) => i.isPending).length;

    return ReportSummary(
      periodLabel: weekly ? 'Semanal (7 días)' : 'Diario',
      fromDate: fromDate,
      toDate: startOfToday,
      revenueByMethodBs: revenueByMethod,
      totalUsdReceived: totalUsdReceived,
      totalRevenueBs: totalRevenueBs,
      unitsSoldCash: unitsCash,
      unitsCreditUnpaid: unitsCreditUnpaid,
      unitsPaidUndelivered: unitsPaidUndelivered,
      totalActiveDebtBs: totalActiveDebtBs,
      activePendingCount: activePendingCount,
      tankLevels: _tankLevels,
    );
  }
}
