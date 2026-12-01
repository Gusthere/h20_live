/// Catálogo de productos del sistema H2O Live.
///
/// Las recargas de 20L, 15L, 10L y 5L calculan su precio proporcionalmente
/// desde el precio base de 20L en USD. La botella de 1L y la venta de envases
/// utilizan tarifas fijas configurables en bolívares.
enum ProductType {
  refill20L,
  refill15L,
  refill10L,
  refill5L,
  bottle1L,
  jugWithRefill20L,
  jugOnly20L,
}

extension ProductTypeX on ProductType {
  String get code => name;

  String get displayName => switch (this) {
    ProductType.refill20L => 'Recarga 20 L',
    ProductType.refill15L => 'Recarga 15 L',
    ProductType.refill10L => 'Recarga 10 L',
    ProductType.refill5L => 'Recarga 5 L',
    ProductType.bottle1L => 'Botella 1 L',
    ProductType.jugWithRefill20L => 'Envase 20\u00A0L + Recarga',
    ProductType.jugOnly20L => 'Solo Envase 20\u00A0L',
  };

  String get shortLabel => switch (this) {
    ProductType.refill20L => '20 L',
    ProductType.refill15L => '15 L',
    ProductType.refill10L => '10 L',
    ProductType.refill5L => '5 L',
    ProductType.bottle1L => '1 L',
    ProductType.jugWithRefill20L => 'Envase + 20 L',
    ProductType.jugOnly20L => 'Solo Envase',
  };

  /// Proporción respecto al precio base de recarga de 20L en USD.
  /// Devuelve `null` para productos con tarifa fija en bolívares.
  double? get baseRefillFactor => switch (this) {
    ProductType.refill20L => 1.0,
    ProductType.refill15L => 0.75,
    ProductType.refill10L => 0.50,
    ProductType.refill5L => 0.25,
    ProductType.bottle1L => null,
    ProductType.jugWithRefill20L => null,
    ProductType.jugOnly20L => null,
  };

  bool get isUsdIndexed => baseRefillFactor != null;

  bool get isRefill =>
      this == ProductType.refill20L ||
      this == ProductType.refill15L ||
      this == ProductType.refill10L ||
      this == ProductType.refill5L ||
      this == ProductType.bottle1L;

  /// Litros netos de Agua Filtrada que consume cada unidad despachada.
  double get netWaterLiters => switch (this) {
    ProductType.refill20L => 20.0,
    ProductType.refill15L => 15.0,
    ProductType.refill10L => 10.0,
    ProductType.refill5L => 5.0,
    ProductType.bottle1L => 1.0,
    ProductType.jugWithRefill20L => 20.0,
    ProductType.jugOnly20L => 0.0,
  };

  /// Indica si aplica merma por enjuague de botellón (no aplica a Botella 1 L ni Solo Envase).
  bool get appliesBottleRinseWaste => switch (this) {
    ProductType.refill20L => true,
    ProductType.refill15L => true,
    ProductType.refill10L => true,
    ProductType.refill5L => true,
    ProductType.jugWithRefill20L => true,
    ProductType.bottle1L => false,
    ProductType.jugOnly20L => false,
  };

  static ProductType fromCode(String code) {
    return ProductType.values.firstWhere(
      (p) => p.name == code,
      orElse: () => ProductType.refill20L,
    );
  }
}
