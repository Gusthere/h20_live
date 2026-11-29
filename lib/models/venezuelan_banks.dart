/// Catálogo de bancos venezolanos (códigos SUDEBAN de 4 dígitos)
/// y tipos de documento para Pago Móvil.
class VenezuelanBank {
  const VenezuelanBank({required this.code, required this.name});

  final String code;
  final String name;

  /// Formato de visualización solicitado: `(0134) - Banesco`.
  String get displayLabel => '($code) - $name';
}

/// Tipos de documento admitidos para Pago Móvil en Venezuela.
enum PagoMovilDocType {
  v('V', 'V'),
  e('E', 'E'),
  j('J', 'J'),
  g('G', 'G'),
  p('P', 'P');

  const PagoMovilDocType(this.code, this.label);

  final String code;
  final String label;

  static PagoMovilDocType? fromCode(String? code) {
    final normalized = (code ?? '').trim().toUpperCase();
    for (final item in values) {
      if (item.code == normalized) return item;
    }
    return null;
  }
}

class VenezuelanBanks {
  const VenezuelanBanks._();

  static const List<VenezuelanBank> all = [
    VenezuelanBank(code: '0102', name: 'Banco de Venezuela'),
    VenezuelanBank(code: '0104', name: 'Venezolano de Crédito'),
    VenezuelanBank(code: '0105', name: 'Mercantil'),
    VenezuelanBank(code: '0108', name: 'BBVA Provincial'),
    VenezuelanBank(code: '0114', name: 'Bancaribe'),
    VenezuelanBank(code: '0115', name: 'Banco Exterior'),
    VenezuelanBank(code: '0128', name: 'Banco Caroní'),
    VenezuelanBank(code: '0134', name: 'Banesco'),
    VenezuelanBank(code: '0137', name: 'Banco Sofitasa'),
    VenezuelanBank(code: '0138', name: 'Banco Plaza'),
    VenezuelanBank(code: '0146', name: 'Bangente'),
    VenezuelanBank(code: '0151', name: 'BFC Banco Fondo Común'),
    VenezuelanBank(code: '0156', name: '100% Banco'),
    VenezuelanBank(code: '0157', name: 'DelSur'),
    VenezuelanBank(code: '0163', name: 'Banco del Tesoro'),
    VenezuelanBank(code: '0166', name: 'Banco Agrícola de Venezuela'),
    VenezuelanBank(code: '0168', name: 'Bancrecer'),
    VenezuelanBank(code: '0169', name: 'R4 Banco Microfinanciero'),
    VenezuelanBank(code: '0171', name: 'Banco Activo'),
    VenezuelanBank(code: '0172', name: 'Bancamiga'),
    VenezuelanBank(code: '0174', name: 'Banplus'),
    VenezuelanBank(code: '0175', name: 'Banco Digital de los Trabajadores'),
    VenezuelanBank(code: '0177', name: 'BANFANB'),
    VenezuelanBank(code: '0178', name: 'N58 Banco Digital'),
    VenezuelanBank(code: '0191', name: 'BNC Banco Nacional de Crédito'),
  ];

  static const List<String> validMobilePrefixes = [
    '0412',
    '0414',
    '0424',
    '0416',
    '0426',
  ];

  static VenezuelanBank? findByCode(String? code) {
    final normalized = (code ?? '').trim();
    if (normalized.isEmpty) return null;
    for (final bank in all) {
      if (bank.code == normalized) return bank;
    }
    return null;
  }

  /// Devuelve `(0134) - Banesco` a partir del código de 4 dígitos guardado en BD.
  static String formatCode(String? code) {
    final normalized = (code ?? '').trim();
    if (normalized.isEmpty) return '';
    final bank = findByCode(normalized);
    return bank?.displayLabel ?? '($normalized)';
  }

  /// Valida un número telefónico venezolano para Pago Móvil (11 dígitos con prefijo válido).
  /// Devuelve `null` si es válido o si está vacío (campo opcional).
  static String? validatePhone(String? rawValue) {
    final value = (rawValue ?? '').trim();
    if (value.isEmpty) return null;
    if (!RegExp(r'^\d{11}$').hasMatch(value)) {
      return 'Debe tener 11 dígitos (ej. 04141234567)';
    }
    final prefix = value.substring(0, 4);
    if (!validMobilePrefixes.contains(prefix)) {
      return 'Prefijo inválido (usa 0412, 0414, 0424, 0416 o 0426)';
    }
    return null;
  }

  /// Valida el número de cédula/RIF/pasaporte según el tipo de documento seleccionado.
  /// Devuelve `null` si es válido o si está vacío.
  static String? validateDocumentNumber({
    required String? rawNumber,
    required PagoMovilDocType docType,
  }) {
    final value = (rawNumber ?? '').trim();
    if (value.isEmpty) return null;
    if (!RegExp(r'^\d+$').hasMatch(value)) {
      return 'Solo se permiten números';
    }
    return switch (docType) {
      PagoMovilDocType.v || PagoMovilDocType.e =>
        (value.length < 6 || value.length > 9)
            ? 'Cédula inválida (6 a 9 dígitos)'
            : null,
      PagoMovilDocType.j || PagoMovilDocType.g =>
        (value.length < 8 || value.length > 10)
            ? 'RIF inválido (8 a 10 dígitos sin guiones)'
            : null,
      PagoMovilDocType.p =>
        (value.length < 6 || value.length > 12)
            ? 'Pasaporte inválido (6 a 12 dígitos)'
            : null,
    };
  }
}
