import 'product.dart';

/// Los 5 estados posibles por cantidad de producto dentro de una orden (§2.4).
enum OrderItemStatus {
  /// 1. Venta estándar completada al instante.
  deliveredPaid,

  /// 2. Fiado (Crédito): cliente retiró el agua/envase, debe el pago.
  credit,

  /// 3. Pagado - Envase en Local: cliente pagó y dejó sus envases físicamente.
  paidJugAtStore,

  /// 4. Pagado - Envase por Traer: cliente pagó por adelantado sin traer envases.
  paidJugToBring,

  /// 5. Sin Pagar - Envase en Local (Vacío o Lleno).
  unpaidJugAtStore,
}

extension OrderItemStatusX on OrderItemStatus {
  String get code => name;

  String get label => switch (this) {
    OrderItemStatus.deliveredPaid => 'Entregado y Pagado',
    OrderItemStatus.credit => 'Fiado (Crédito)',
    OrderItemStatus.paidJugAtStore => 'Pagado · Envase en local',
    OrderItemStatus.paidJugToBring => 'Pagado · Envase por traer',
    OrderItemStatus.unpaidJugAtStore => 'Sin pagar · Envase en local',
  };

  String get shortLabel => switch (this) {
    OrderItemStatus.deliveredPaid => 'Normal',
    OrderItemStatus.credit => 'Fiado',
    OrderItemStatus.paidJugAtStore => 'Pagado (Local)',
    OrderItemStatus.paidJugToBring => 'Pagado (Traer)',
    OrderItemStatus.unpaidJugAtStore => 'Sin pagar (Local)',
  };

  bool get requiresCustomer => this != OrderItemStatus.deliveredPaid;

  bool get isPaidInitially =>
      this == OrderItemStatus.deliveredPaid ||
      this == OrderItemStatus.paidJugAtStore ||
      this == OrderItemStatus.paidJugToBring;

  bool get isDeliveredInitially =>
      this == OrderItemStatus.deliveredPaid || this == OrderItemStatus.credit;

  /// Estados donde el envase queda físicamente en custodia en el local.
  bool get hasPhysicalCustody =>
      this == OrderItemStatus.paidJugAtStore ||
      this == OrderItemStatus.unpaidJugAtStore;

  static OrderItemStatus fromCode(String? code) {
    return OrderItemStatus.values.firstWhere(
      (s) => s.name == code,
      orElse: () => OrderItemStatus.deliveredPaid,
    );
  }
}

/// Métodos de pago admitidos en el punto de venta (§2.3).
enum PaymentMethod {
  cashBs,
  pagoMovil,
  posCard,
  cashUsd,
}

extension PaymentMethodX on PaymentMethod {
  String get code => name;

  String get label => switch (this) {
    PaymentMethod.cashBs => 'Efectivo Bs.',
    PaymentMethod.pagoMovil => 'Pago Móvil',
    PaymentMethod.posCard => 'Punto de Venta',
    PaymentMethod.cashUsd => 'Divisas USD',
  };

  bool get isUsd => this == PaymentMethod.cashUsd;

  static PaymentMethod fromCode(String? code) {
    return PaymentMethod.values.firstWhere(
      (m) => m.name == code,
      orElse: () => PaymentMethod.cashBs,
    );
  }
}

/// Ítem granular perteneciente a una orden.
class OrderItem {
  const OrderItem({
    required this.id,
    required this.orderId,
    this.customerId,
    required this.product,
    required this.quantity,
    required this.status,
    required this.unitPriceBs,
    this.unitPriceUsd,
    required this.exchangeRateAtSale,
    required this.isPaid,
    required this.isDelivered,
    this.jugIsFilled,
    this.photoPath,
    required this.createdAt,
    required this.updatedAt,
    this.paidAt,
    this.deliveredAt,
  });

  final String id;
  final String orderId;
  final String? customerId;
  final ProductType product;
  final int quantity;
  final OrderItemStatus status;

  /// Precio unitario histórico en Bs. al momento de crear la orden.
  final double unitPriceBs;

  /// Precio unitario en USD (si el producto está indexado al dólar).
  final double? unitPriceUsd;

  /// Tasa vigente cuando se registró la orden.
  final double exchangeRateAtSale;

  final bool isPaid;
  final bool isDelivered;

  /// Para estado `unpaidJugAtStore`: indica si el botellón en local está lleno o vacío.
  final bool? jugIsFilled;

  /// Ruta local de la fotografía del botellón en custodia.
  /// Debe eliminarse del almacenamiento al marcarse como entregado.
  final String? photoPath;

  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? paidAt;
  final DateTime? deliveredAt;

  /// Monto total histórico en Bs. para este ítem.
  double get historicalTotalBs => unitPriceBs * quantity;

  /// Indica si el ítem tiene deuda pendiente de cobro.
  bool get hasPendingDebt => !isPaid;

  /// Indica si el ítem está físicamente en custodia y aún no se ha entregado.
  bool get isCurrentlyInCustody => status.hasPhysicalCustody && !isDelivered;

  /// Indica si falta entregar el agua/envase al cliente.
  bool get hasPendingDelivery => !isDelivered;

  /// Indica si el compromiso sigue abierto (falta pago o falta entrega).
  bool get isPending => !isPaid || !isDelivered;

  OrderItem copyWith({
    String? id,
    String? orderId,
    String? customerId,
    ProductType? product,
    int? quantity,
    OrderItemStatus? status,
    double? unitPriceBs,
    double? unitPriceUsd,
    double? exchangeRateAtSale,
    bool? isPaid,
    bool? isDelivered,
    bool? jugIsFilled,
    bool clearJugIsFilled = false,
    String? photoPath,
    bool clearPhotoPath = false,
    DateTime? createdAt,
    DateTime? updatedAt,
    DateTime? paidAt,
    bool clearPaidAt = false,
    DateTime? deliveredAt,
    bool clearDeliveredAt = false,
  }) {
    return OrderItem(
      id: id ?? this.id,
      orderId: orderId ?? this.orderId,
      customerId: customerId ?? this.customerId,
      product: product ?? this.product,
      quantity: quantity ?? this.quantity,
      status: status ?? this.status,
      unitPriceBs: unitPriceBs ?? this.unitPriceBs,
      unitPriceUsd: unitPriceUsd ?? this.unitPriceUsd,
      exchangeRateAtSale: exchangeRateAtSale ?? this.exchangeRateAtSale,
      isPaid: isPaid ?? this.isPaid,
      isDelivered: isDelivered ?? this.isDelivered,
      jugIsFilled: clearJugIsFilled ? null : (jugIsFilled ?? this.jugIsFilled),
      photoPath: clearPhotoPath ? null : (photoPath ?? this.photoPath),
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      paidAt: clearPaidAt ? null : (paidAt ?? this.paidAt),
      deliveredAt: clearDeliveredAt ? null : (deliveredAt ?? this.deliveredAt),
    );
  }

  Map<String, Object?> toMap() => {
    'id': id,
    'order_id': orderId,
    'customer_id': customerId,
    'product_code': product.code,
    'quantity': quantity,
    'status': status.code,
    'unit_price_bs': unitPriceBs,
    'unit_price_usd': unitPriceUsd,
    'exchange_rate_at_sale': exchangeRateAtSale,
    'is_paid': isPaid ? 1 : 0,
    'is_delivered': isDelivered ? 1 : 0,
    'jug_is_filled': jugIsFilled == null ? null : (jugIsFilled! ? 1 : 0),
    'photo_path': photoPath,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
    'paid_at': paidAt?.toIso8601String(),
    'delivered_at': deliveredAt?.toIso8601String(),
  };

  factory OrderItem.fromMap(Map<String, Object?> map) {
    final now = DateTime.now();
    return OrderItem(
      id: map['id'] as String,
      orderId: map['order_id'] as String,
      customerId: map['customer_id'] as String?,
      product: ProductTypeX.fromCode((map['product_code'] as String?) ?? ''),
      quantity: (map['quantity'] as int?) ?? 1,
      status: OrderItemStatusX.fromCode(map['status'] as String?),
      unitPriceBs: (map['unit_price_bs'] as num?)?.toDouble() ?? 0.0,
      unitPriceUsd: (map['unit_price_usd'] as num?)?.toDouble(),
      exchangeRateAtSale:
          (map['exchange_rate_at_sale'] as num?)?.toDouble() ?? 60.0,
      isPaid: (map['is_paid'] as int? ?? 1) == 1,
      isDelivered: (map['is_delivered'] as int? ?? 1) == 1,
      jugIsFilled: map['jug_is_filled'] == null
          ? null
          : (map['jug_is_filled'] as int) == 1,
      photoPath: map['photo_path'] as String?,
      createdAt:
          DateTime.tryParse((map['created_at'] as String?) ?? '') ?? now,
      updatedAt:
          DateTime.tryParse((map['updated_at'] as String?) ?? '') ?? now,
      paidAt: map['paid_at'] != null
          ? DateTime.tryParse(map['paid_at'] as String)
          : null,
      deliveredAt: map['delivered_at'] != null
          ? DateTime.tryParse(map['delivered_at'] as String)
          : null,
    );
  }
}

/// Registro de un pago aplicado a una orden (admite pagos simples, mixtos, USD y tolerancia en efectivo).
class OrderPayment {
  const OrderPayment({
    required this.id,
    required this.orderId,
    required this.method,
    required this.expectedBs,
    required this.receivedBs,
    this.receivedUsd,
    required this.exchangeRateUsed,
    required this.createdAt,
  });

  final String id;
  final String orderId;
  final PaymentMethod method;

  /// Monto teórico cubierto por este pago en Bs.
  final double expectedBs;

  /// Monto real ingresado en Bs. (puede diferir ±10 Bs. por tolerancia en efectivo).
  final double receivedBs;

  /// Si `method == PaymentMethod.cashUsd`, monto recibido en dólares.
  final double? receivedUsd;

  final double exchangeRateUsed;
  final DateTime createdAt;

  /// Diferencia aceptada por tolerancia de efectivo (positivo = sobrante, negativo = faltante aceptado).
  double get cashDeltaBs => receivedBs - expectedBs;

  Map<String, Object?> toMap() => {
    'id': id,
    'order_id': orderId,
    'method': method.code,
    'expected_bs': expectedBs,
    'received_bs': receivedBs,
    'received_usd': receivedUsd,
    'exchange_rate_used': exchangeRateUsed,
    'created_at': createdAt.toIso8601String(),
  };

  factory OrderPayment.fromMap(Map<String, Object?> map) {
    return OrderPayment(
      id: map['id'] as String,
      orderId: map['order_id'] as String,
      method: PaymentMethodX.fromCode(map['method'] as String?),
      expectedBs: (map['expected_bs'] as num?)?.toDouble() ?? 0.0,
      receivedBs: (map['received_bs'] as num?)?.toDouble() ?? 0.0,
      receivedUsd: (map['received_usd'] as num?)?.toDouble(),
      exchangeRateUsed:
          (map['exchange_rate_used'] as num?)?.toDouble() ?? 60.0,
      createdAt:
          DateTime.tryParse((map['created_at'] as String?) ?? '') ??
          DateTime.now(),
    );
  }
}

/// Orden de venta (encabezado) que agrupa ítems y pagos.
class SaleOrder {
  const SaleOrder({
    required this.id,
    this.customerId,
    required this.exchangeRateUsed,
    required this.totalChargedBs,
    this.settledDebtAmountBs = 0.0,
    this.notes = '',
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String? customerId;
  final double exchangeRateUsed;

  /// Total cobrado al cerrar la transacción (ítems pagados ahora + deudas previas anexadas).
  final double totalChargedBs;

  /// Monto correspondiente a deudas previas anexadas y liquidadas en esta orden.
  final double settledDebtAmountBs;

  final String notes;
  final DateTime createdAt;
  final DateTime updatedAt;

  Map<String, Object?> toMap() => {
    'id': id,
    'customer_id': customerId,
    'exchange_rate_used': exchangeRateUsed,
    'total_charged_bs': totalChargedBs,
    'settled_debt_amount_bs': settledDebtAmountBs,
    'notes': notes,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
  };

  factory SaleOrder.fromMap(Map<String, Object?> map) {
    final now = DateTime.now();
    return SaleOrder(
      id: map['id'] as String,
      customerId: map['customer_id'] as String?,
      exchangeRateUsed:
          (map['exchange_rate_used'] as num?)?.toDouble() ?? 60.0,
      totalChargedBs: (map['total_charged_bs'] as num?)?.toDouble() ?? 0.0,
      settledDebtAmountBs:
          (map['settled_debt_amount_bs'] as num?)?.toDouble() ?? 0.0,
      notes: (map['notes'] as String?) ?? '',
      createdAt:
          DateTime.tryParse((map['created_at'] as String?) ?? '') ?? now,
      updatedAt:
          DateTime.tryParse((map['updated_at'] as String?) ?? '') ?? now,
    );
  }
}
