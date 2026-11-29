/// Niveles visuales (0 a 100%) de los dos tanques cilíndricos del local.
class TankLevels {
  const TankLevels({
    this.rawWaterPercent = 75,
    this.filteredWaterPercent = 80,
    required this.updatedAt,
  });

  /// Tanque 1: Agua recibida de la calle (cruda).
  final int rawWaterPercent;

  /// Tanque 2: Agua filtrada (lista para despacho).
  final int filteredWaterPercent;

  final DateTime updatedAt;

  static const int lowLevelThreshold = 20;

  bool get isRawLow => rawWaterPercent <= lowLevelThreshold;
  bool get isFilteredLow => filteredWaterPercent <= lowLevelThreshold;

  TankLevels copyWith({
    int? rawWaterPercent,
    int? filteredWaterPercent,
    DateTime? updatedAt,
  }) {
    return TankLevels(
      rawWaterPercent: (rawWaterPercent ?? this.rawWaterPercent).clamp(0, 100),
      filteredWaterPercent:
          (filteredWaterPercent ?? this.filteredWaterPercent).clamp(0, 100),
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, Object?> toMap() => {
    'id': 'default',
    'raw_water_percent': rawWaterPercent,
    'filtered_water_percent': filteredWaterPercent,
    'updated_at': updatedAt.toIso8601String(),
  };

  factory TankLevels.fromMap(Map<String, Object?> map) {
    return TankLevels(
      rawWaterPercent: ((map['raw_water_percent'] as int?) ?? 75).clamp(0, 100),
      filteredWaterPercent: ((map['filtered_water_percent'] as int?) ?? 80)
          .clamp(0, 100),
      updatedAt:
          DateTime.tryParse((map['updated_at'] as String?) ?? '') ??
          DateTime.now(),
    );
  }
}
