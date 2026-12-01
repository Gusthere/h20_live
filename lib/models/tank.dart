/// Identificador de los dos tanques físicos independientes del local.
enum TankId {
  rawWater('raw_water', 'Tanque 1', 'Agua cruda (calle)'),
  filteredWater('filtered_water', 'Tanque 2', 'Agua filtrada');

  const TankId(this.code, this.title, this.subtitle);

  final String code;
  final String title;
  final String subtitle;

  static TankId fromCode(String? code) {
    return TankId.values.firstWhere(
      (t) => t.code == code,
      orElse: () => TankId.rawWater,
    );
  }
}

/// Tipos de movimiento registrados en el historial local (`tank_logs`).
enum TankMovementType {
  ciscoRefill('CISCO_REFILL', 'Recarga externa'),
  filtrationTransfer('FILTRATION_TRANSFER', 'Filtrado / Trasvase'),
  saleDeduction('SALE_DEDUCTION', 'Venta despachada'),
  manualAdjust('MANUAL_ADJUST', 'Ajuste manual'),
  photoAudit('PHOTO_AUDIT', 'Medición por foto');

  const TankMovementType(this.code, this.label);

  final String code;
  final String label;

  static TankMovementType fromCode(String? code) {
    return TankMovementType.values.firstWhere(
      (m) => m.code == code,
      orElse: () => TankMovementType.manualAdjust,
    );
  }
}

/// Entidad independiente de un tanque con capacidad útil (`0%` operativo = corte de succión)
/// y calibración proyectiva de 2 puntos (`r_min`, `r_max`).
class TankEntity {
  const TankEntity({
    required this.id,
    this.usableCapacityLiters = 1000.0,
    required this.currentLiters,
    this.lowAlertPercent = 10,
    this.calibRMin,
    this.calibRMax,
    required this.updatedAt,
  });

  final TankId id;

  /// Capacidad útil máxima en litros (por encima de la toma de succión).
  final double usableCapacityLiters;

  /// Volumen útil actual en litros (`0` = punto donde la bomba deja de succionar).
  final double currentLiters;

  /// Porcentaje preventivo de alerta visual (por defecto 10%).
  final int lowAlertPercent;

  /// Radio relativo normalizado en `0%` operativo (corte de succión).
  final double? calibRMin;

  /// Radio relativo normalizado en `100%` útil (tanque lleno).
  final double? calibRMax;

  final DateTime updatedAt;

  /// Porcentaje útil actual (0.0 a 100.0).
  double get fillPercent {
    if (usableCapacityLiters <= 0) return 0.0;
    return ((currentLiters / usableCapacityLiters) * 100.0).clamp(0.0, 100.0);
  }

  int get fillPercentRounded => fillPercent.round().clamp(0, 100);

  bool get isLow => fillPercent <= lowAlertPercent + 1e-6;

  bool get isPhotoCalibrated =>
      calibRMin != null &&
      calibRMax != null &&
      calibRMin! > 0 &&
      calibRMax! > calibRMin!;

  double get freeCapacityLiters =>
      (usableCapacityLiters - currentLiters).clamp(0.0, usableCapacityLiters);

  TankEntity copyWith({
    TankId? id,
    double? usableCapacityLiters,
    double? currentLiters,
    int? lowAlertPercent,
    double? calibRMin,
    double? calibRMax,
    bool clearCalibration = false,
    DateTime? updatedAt,
  }) {
    final cap = (usableCapacityLiters ?? this.usableCapacityLiters).clamp(
      1.0,
      1000000.0,
    );
    final liters = (currentLiters ?? this.currentLiters).clamp(0.0, cap);
    return TankEntity(
      id: id ?? this.id,
      usableCapacityLiters: cap,
      currentLiters: liters,
      lowAlertPercent: (lowAlertPercent ?? this.lowAlertPercent).clamp(1, 50),
      calibRMin: clearCalibration ? null : (calibRMin ?? this.calibRMin),
      calibRMax: clearCalibration ? null : (calibRMax ?? this.calibRMax),
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, Object?> toMap() => {
    'id': id.code,
    'name': id.title,
    'usable_capacity_liters': usableCapacityLiters,
    'current_liters': currentLiters,
    'low_alert_percent': lowAlertPercent,
    'calib_r_min': calibRMin,
    'calib_r_max': calibRMax,
    'updated_at': updatedAt.toIso8601String(),
  };

  factory TankEntity.fromMap(Map<String, Object?> map) {
    final id = TankId.fromCode(map['id'] as String?);
    final cap = ((map['usable_capacity_liters'] as num?)?.toDouble() ?? 1000.0)
        .clamp(1.0, 1000000.0);
    final liters = ((map['current_liters'] as num?)?.toDouble() ?? 0.0).clamp(
      0.0,
      cap,
    );
    return TankEntity(
      id: id,
      usableCapacityLiters: cap,
      currentLiters: liters,
      lowAlertPercent: ((map['low_alert_percent'] as int?) ?? 10).clamp(1, 50),
      calibRMin: (map['calib_r_min'] as num?)?.toDouble(),
      calibRMax: (map['calib_r_max'] as num?)?.toDouble(),
      updatedAt:
          DateTime.tryParse((map['updated_at'] as String?) ?? '') ??
          DateTime.now(),
    );
  }
}

/// Registro atómico en `tank_logs` (9 columnas limpias, listo para Fase 2).
class TankLog {
  const TankLog({
    required this.id,
    required this.tankId,
    required this.movementType,
    required this.deltaLiters,
    this.wasteLiters = 0.0,
    required this.resultingLiters,
    this.referenceOrderId,
    this.notes = '',
    required this.createdAt,
  });

  final String id;
  final TankId tankId;
  final TankMovementType movementType;

  /// Variación total en litros (`+` ingreso, `-` salida).
  final double deltaLiters;

  /// Merma incluida en el movimiento (ej. enjuague de botellón en ventas).
  final double wasteLiters;

  /// Litros útiles resultantes en el tanque tras el movimiento.
  final double resultingLiters;

  final String? referenceOrderId;
  final String notes;
  final DateTime createdAt;

  /// Litros netos (excluyendo la merma).
  double get netLiters => (deltaLiters.abs() - wasteLiters).clamp(0.0, 1e9);

  Map<String, Object?> toMap() => {
    'id': id,
    'tank_id': tankId.code,
    'movement_type': movementType.code,
    'delta_liters': deltaLiters,
    'waste_liters': wasteLiters,
    'resulting_liters': resultingLiters,
    'reference_order_id': referenceOrderId,
    'notes': notes,
    'created_at': createdAt.toIso8601String(),
  };

  factory TankLog.fromMap(Map<String, Object?> map) {
    return TankLog(
      id: map['id'] as String,
      tankId: TankId.fromCode(map['tank_id'] as String?),
      movementType: TankMovementType.fromCode(map['movement_type'] as String?),
      deltaLiters: (map['delta_liters'] as num?)?.toDouble() ?? 0.0,
      wasteLiters: (map['waste_liters'] as num?)?.toDouble() ?? 0.0,
      resultingLiters: (map['resulting_liters'] as num?)?.toDouble() ?? 0.0,
      referenceOrderId: map['reference_order_id'] as String?,
      notes: (map['notes'] as String?) ?? '',
      createdAt:
          DateTime.tryParse((map['created_at'] as String?) ?? '') ??
          DateTime.now(),
    );
  }
}
