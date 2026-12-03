import 'package:material_ui/material_ui.dart';

import 'venezuelan_banks.dart';

/// Preferencia visual de tema (sigue al sistema, claro u oscuro).
enum AppThemePreference {
  system,
  light,
  dark,
}

extension AppThemePreferenceX on AppThemePreference {
  String get code => name;

  String get label => switch (this) {
    AppThemePreference.system => 'Sistema',
    AppThemePreference.light => 'Claro',
    AppThemePreference.dark => 'Oscuro',
  };

  ThemeMode get themeMode => switch (this) {
    AppThemePreference.system => ThemeMode.system,
    AppThemePreference.light => ThemeMode.light,
    AppThemePreference.dark => ThemeMode.dark,
  };

  static AppThemePreference fromCode(String? code) {
    return AppThemePreference.values.firstWhere(
      (e) => e.name == code,
      orElse: () => AppThemePreference.system,
    );
  }
}

/// Política para calcular el cobro de fiados pendientes.
enum DebtRatePolicy {
  /// Cobra exactamente el monto en bolívares registrado el día del fiado.
  historical,

  /// Recalcula el monto en bolívares usando la tasa vigente al momento de pagar.
  currentRate,
}

extension DebtRatePolicyX on DebtRatePolicy {
  String get code => name;

  String get label => switch (this) {
    DebtRatePolicy.historical => 'Monto histórico (Bs. del día del fiado)',
    DebtRatePolicy.currentRate => 'Tasa actual (recalcular al cobrar)',
  };

  static DebtRatePolicy fromCode(String? code) {
    return DebtRatePolicy.values.firstWhere(
      (e) => e.name == code,
      orElse: () => DebtRatePolicy.currentRate,
    );
  }
}

/// Configuración persistente del negocio y punto de venta.
class AppSettings {
  const AppSettings({
    this.baseRefill20LUsd = 0.70,
    this.bottle1LBs = 50.0,
    this.jugWithRefill20LBs = 9000.0,
    this.jugOnly20LBs = 0.0,
    this.exchangeRateBs = 60.0,
    this.isManualRateOverride = false,
    this.rateUpdatedAt,
    this.roundingEnabled = true,
    this.roundingMultiple = 5,
    this.debtRatePolicy = DebtRatePolicy.currentRate,
    this.cashToleranceEnabled = true,
    this.cashToleranceBs = 10.0,
    this.bottleRinseWasteMl = 500,
    this.filtrationYieldPercent = 50,
    this.floatingBubbleEnabled = false,
    this.hasSeenOnboarding = false,
    this.lastSeenGuideVersion,
    this.pagoMovilBankCode = '',
    this.pagoMovilPhone = '',
    this.pagoMovilDocType = '',
    this.pagoMovilIdNumber = '',
    this.pagoMovilQrPath,
    this.themePreference = AppThemePreference.system,
    this.updatedAt,
  });

  /// Precio base de referencia en USD para recarga de 20 L.
  final double baseRefill20LUsd;

  /// Tarifa plana en Bs. para botella de 1 L (independiente de la tasa).
  final double bottle1LBs;

  /// Precio fijo en Bs. para envase 20 L + recarga.
  final double jugWithRefill20LBs;

  /// Precio fijo en Bs. para solo envase 20 L (`0` = Por definir).
  final double jugOnly20LBs;

  /// Tasa de cambio activa (Bs. por 1 USD), ya sea de API/caché o manual.
  final double exchangeRateBs;

  /// Indica si la tasa activa fue fijada manualmente por el operador.
  final bool isManualRateOverride;

  /// Fecha/hora local de la última actualización de tasa.
  final DateTime? rateUpdatedAt;

  /// Activa o desactiva el redondeo superior en Bs.
  final bool roundingEnabled;

  /// Múltiplo al que se redondea hacia arriba (por defecto 5 Bs.).
  final int roundingMultiple;

  /// Política de cobro de fiados (monto histórico vs. tasa actual).
  final DebtRatePolicy debtRatePolicy;

  /// Activa o desactiva el límite de faltante en pagos en efectivo Bs.
  /// (Nunca bloquea si el cliente paga de más).
  final bool cashToleranceEnabled;

  /// Tolerancia máxima de faltante en efectivo Bs. (10 Bs. por defecto).
  final double cashToleranceBs;

  /// Merma configurable en mililitros por enjuague de cada botellón recargado (por defecto 500 ml).
  final int bottleRinseWasteMl;

  /// Rendimiento de filtración de Agua Cruda → Agua Filtrada en porcentaje (por defecto 50%:
  /// 200 L de agua cruda producen 100 L de agua filtrada y 100 L de rechazo).
  final int filtrationYieldPercent;

  /// Activa la burbuja flotante sobre otras apps para volver rápido al Mostrador.
  final bool floatingBubbleEnabled;

  /// Indica si el usuario ya vio (o saltó) la guía rápida de bienvenida en este dispositivo.
  final bool hasSeenOnboarding;

  /// Última versión de novedades/guía vista en este dispositivo (ej. `v2.2.1`).
  final String? lastSeenGuideVersion;

  /// Código SUDEBAN de 4 dígitos del banco para Pago Móvil (ej. `0134`).
  final String pagoMovilBankCode;

  /// Teléfono de Pago Móvil (11 dígitos, ej. `04141234567`).
  final String pagoMovilPhone;

  /// Tipo de documento (`V`, `E`, `J`, `G`, `P` o vacío si no hay número).
  final String pagoMovilDocType;

  /// Número de documento (solo dígitos, o vacío si no está definido).
  final String pagoMovilIdNumber;

  /// Ruta local de la imagen QR ya validada y recortada.
  final String? pagoMovilQrPath;

  /// Preferencia de tema de la interfaz (sistema, claro u oscuro).
  final AppThemePreference themePreference;

  final DateTime? updatedAt;

  /// Nombre formateado del banco para UI y WhatsApp: `(0134) - Banesco`.
  String get pagoMovilBankDisplay =>
      VenezuelanBanks.formatCode(pagoMovilBankCode);

  /// Documento formateado para UI y WhatsApp (ej. `V-12345678`, `J-123456789`).
  String get pagoMovilIdDisplay {
    final number = pagoMovilIdNumber.trim();
    if (number.isEmpty) return '';
    final docType = pagoMovilDocType.trim().isEmpty
        ? 'V'
        : pagoMovilDocType.trim().toUpperCase();
    return '$docType-$number';
  }

  bool get hasPagoMovilConfigured =>
      pagoMovilBankCode.trim().isNotEmpty ||
      pagoMovilPhone.trim().isNotEmpty ||
      pagoMovilIdNumber.trim().isNotEmpty;

  AppSettings copyWith({
    double? baseRefill20LUsd,
    double? bottle1LBs,
    double? jugWithRefill20LBs,
    double? jugOnly20LBs,
    double? exchangeRateBs,
    bool? isManualRateOverride,
    DateTime? rateUpdatedAt,
    bool? roundingEnabled,
    int? roundingMultiple,
    DebtRatePolicy? debtRatePolicy,
    bool? cashToleranceEnabled,
    double? cashToleranceBs,
    int? bottleRinseWasteMl,
    int? filtrationYieldPercent,
    bool? floatingBubbleEnabled,
    bool? hasSeenOnboarding,
    String? lastSeenGuideVersion,
    String? pagoMovilBankCode,
    String? pagoMovilPhone,
    String? pagoMovilDocType,
    String? pagoMovilIdNumber,
    String? pagoMovilQrPath,
    bool clearQrPath = false,
    AppThemePreference? themePreference,
    DateTime? updatedAt,
  }) {
    return AppSettings(
      baseRefill20LUsd: baseRefill20LUsd ?? this.baseRefill20LUsd,
      bottle1LBs: bottle1LBs ?? this.bottle1LBs,
      jugWithRefill20LBs: jugWithRefill20LBs ?? this.jugWithRefill20LBs,
      jugOnly20LBs: jugOnly20LBs ?? this.jugOnly20LBs,
      exchangeRateBs: exchangeRateBs ?? this.exchangeRateBs,
      isManualRateOverride: isManualRateOverride ?? this.isManualRateOverride,
      rateUpdatedAt: rateUpdatedAt ?? this.rateUpdatedAt,
      roundingEnabled: roundingEnabled ?? this.roundingEnabled,
      roundingMultiple: roundingMultiple ?? this.roundingMultiple,
      debtRatePolicy: debtRatePolicy ?? this.debtRatePolicy,
      cashToleranceEnabled: cashToleranceEnabled ?? this.cashToleranceEnabled,
      cashToleranceBs: cashToleranceBs ?? this.cashToleranceBs,
      bottleRinseWasteMl: (bottleRinseWasteMl ?? this.bottleRinseWasteMl).clamp(
        0,
        5000,
      ),
      filtrationYieldPercent:
          (filtrationYieldPercent ?? this.filtrationYieldPercent).clamp(
            10,
            100,
          ),
      floatingBubbleEnabled:
          floatingBubbleEnabled ?? this.floatingBubbleEnabled,
      hasSeenOnboarding: hasSeenOnboarding ?? this.hasSeenOnboarding,
      lastSeenGuideVersion: lastSeenGuideVersion ?? this.lastSeenGuideVersion,
      pagoMovilBankCode: pagoMovilBankCode ?? this.pagoMovilBankCode,
      pagoMovilPhone: pagoMovilPhone ?? this.pagoMovilPhone,
      pagoMovilDocType: pagoMovilDocType ?? this.pagoMovilDocType,
      pagoMovilIdNumber: pagoMovilIdNumber ?? this.pagoMovilIdNumber,
      pagoMovilQrPath: clearQrPath
          ? null
          : (pagoMovilQrPath ?? this.pagoMovilQrPath),
      themePreference: themePreference ?? this.themePreference,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, Object?> toMap() => {
    'id': 'default',
    'base_refill_20l_usd': baseRefill20LUsd,
    'bottle_1l_bs': bottle1LBs,
    'jug_with_refill_20l_bs': jugWithRefill20LBs,
    'jug_only_20l_bs': jugOnly20LBs,
    'exchange_rate_bs': exchangeRateBs,
    'is_manual_rate_override': isManualRateOverride ? 1 : 0,
    'rate_updated_at': rateUpdatedAt?.toIso8601String(),
    'rounding_enabled': roundingEnabled ? 1 : 0,
    'rounding_multiple': roundingMultiple,
    'debt_rate_policy': debtRatePolicy.code,
    'cash_tolerance_enabled': cashToleranceEnabled ? 1 : 0,
    'cash_tolerance_bs': cashToleranceBs,
    'bottle_rinse_waste_ml': bottleRinseWasteMl,
    'filtration_yield_percent': filtrationYieldPercent,
    'floating_bubble_enabled': floatingBubbleEnabled ? 1 : 0,
    'has_seen_onboarding': hasSeenOnboarding ? 1 : 0,
    'last_seen_guide_version': lastSeenGuideVersion,
    'pago_movil_bank_code': pagoMovilBankCode,
    'pago_movil_phone': pagoMovilPhone,
    'pago_movil_doc_type': pagoMovilDocType,
    'pago_movil_id_number': pagoMovilIdNumber,
    'pago_movil_qr_path': pagoMovilQrPath,
    'theme_mode': themePreference.code,
    'updated_at': (updatedAt ?? DateTime.now()).toIso8601String(),
  };

  factory AppSettings.fromMap(Map<String, Object?> map) {
    return AppSettings(
      baseRefill20LUsd: (map['base_refill_20l_usd'] as num?)?.toDouble() ?? 0.70,
      bottle1LBs: (map['bottle_1l_bs'] as num?)?.toDouble() ?? 50.0,
      jugWithRefill20LBs:
          (map['jug_with_refill_20l_bs'] as num?)?.toDouble() ?? 9000.0,
      jugOnly20LBs: (map['jug_only_20l_bs'] as num?)?.toDouble() ?? 0.0,
      exchangeRateBs: (map['exchange_rate_bs'] as num?)?.toDouble() ?? 60.0,
      isManualRateOverride: (map['is_manual_rate_override'] as int? ?? 0) == 1,
      rateUpdatedAt: map['rate_updated_at'] != null
          ? DateTime.tryParse(map['rate_updated_at'] as String)
          : null,
      roundingEnabled: (map['rounding_enabled'] as int? ?? 1) == 1,
      roundingMultiple: (map['rounding_multiple'] as int?) ?? 5,
      debtRatePolicy: DebtRatePolicyX.fromCode(
        map['debt_rate_policy'] as String?,
      ),
      cashToleranceEnabled: (map['cash_tolerance_enabled'] as int? ?? 1) == 1,
      cashToleranceBs: (map['cash_tolerance_bs'] as num?)?.toDouble() ?? 10.0,
      bottleRinseWasteMl: ((map['bottle_rinse_waste_ml'] as int?) ?? 500).clamp(
        0,
        5000,
      ),
      filtrationYieldPercent: ((map['filtration_yield_percent'] as int?) ?? 50)
          .clamp(10, 100),
      floatingBubbleEnabled:
          (map['floating_bubble_enabled'] as int? ?? 0) == 1,
      hasSeenOnboarding: (map['has_seen_onboarding'] as int? ?? 0) == 1,
      lastSeenGuideVersion: map['last_seen_guide_version'] as String?,
      pagoMovilBankCode: (map['pago_movil_bank_code'] as String?) ?? '',
      pagoMovilPhone: (map['pago_movil_phone'] as String?) ?? '',
      pagoMovilDocType: (map['pago_movil_doc_type'] as String?) ?? '',
      pagoMovilIdNumber: (map['pago_movil_id_number'] as String?) ?? '',
      pagoMovilQrPath: map['pago_movil_qr_path'] as String?,
      themePreference: AppThemePreferenceX.fromCode(
        map['theme_mode'] as String?,
      ),
      updatedAt: map['updated_at'] != null
          ? DateTime.tryParse(map['updated_at'] as String)
          : null,
    );
  }
}
