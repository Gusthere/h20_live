import 'package:flutter/services.dart';

/// Utilidades para formatear y parsear números con separador de miles `.`
/// y separador decimal `,` (convención venezolana / es_VE).
class NumberFormatting {
  const NumberFormatting._();

  /// Formatea un número para mostrar en un `TextField` (ej. `9000` -> `9.000`, `928.55` -> `928,55`).
  static String formatInput(double value, {int maxDecimals = 2, bool fixedDecimals = false}) {
    final isNegative = value < 0;
    final absVal = value.abs();

    String raw;
    if (fixedDecimals) {
      raw = absVal.toStringAsFixed(maxDecimals);
    } else if (maxDecimals == 0 || absVal == absVal.roundToDouble()) {
      raw = absVal.round().toString();
    } else {
      raw = absVal.toStringAsFixed(maxDecimals);
      // Recorta ceros decimales sobrantes (ej. 12.50 -> 12.5)
      if (raw.contains('.')) {
        raw = raw.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
      }
    }

    final parts = raw.split('.');
    final intFormatted = _insertThousandsDots(parts[0]);
    final prefix = isNegative ? '-' : '';
    if (parts.length > 1 && parts[1].isNotEmpty) {
      return '$prefix$intFormatted,${parts[1]}';
    }
    return '$prefix$intFormatted';
  }

  /// Parsea un texto formateado con miles `.` y decimales `,` (ej. `1.250,50` -> `1250.5`).
  static double? parseDouble(String? raw) {
    final trimmed = (raw ?? '').trim();
    if (trimmed.isEmpty) return null;
    // Si contiene coma, los puntos son separadores de miles y la coma es decimal.
    if (trimmed.contains(',')) {
      final normalized = trimmed.replaceAll('.', '').replaceAll(',', '.');
      return double.tryParse(normalized);
    }
    // Si tiene puntos: si coincide con patrón de miles (ej. 1.000 o 12.345.678), quitarlos.
    if (RegExp(r'^-?\d{1,3}(\.\d{3})+$').hasMatch(trimmed)) {
      return double.tryParse(trimmed.replaceAll('.', ''));
    }
    // Si hay múltiples puntos, quitar todos como separadores de miles.
    if ('.'.allMatches(trimmed).length > 1) {
      return double.tryParse(trimmed.replaceAll('.', ''));
    }
    return double.tryParse(trimmed);
  }

  /// Parsea un entero formateado con miles `.` (ej. `1.000` -> `1000`).
  static int? parseInt(String? raw) {
    final trimmed = (raw ?? '').trim();
    if (trimmed.isEmpty) return null;
    return int.tryParse(trimmed.replaceAll('.', ''));
  }

  static String _insertThousandsDots(String digits) {
    if (digits.length <= 3) return digits;
    final buffer = StringBuffer();
    final rem = digits.length % 3;
    if (rem > 0) {
      buffer.write(digits.substring(0, rem));
      if (digits.length > rem) buffer.write('.');
    }
    for (var i = rem; i < digits.length; i += 3) {
      buffer.write(digits.substring(i, i + 3));
      if (i + 3 < digits.length) buffer.write('.');
    }
    return buffer.toString();
  }
}

/// `TextInputFormatter` que inserta puntos de miles automáticamente al escribir
/// (ej. `9000` -> `9.000`), y usa `,` como separador decimal si [allowDecimal] es `true`.
class ThousandsSeparatorInputFormatter extends TextInputFormatter {
  const ThousandsSeparatorInputFormatter({
    this.allowDecimal = true,
    this.maxDecimals = 2,
  });

  final bool allowDecimal;
  final int maxDecimals;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final raw = newValue.text;
    if (raw.isEmpty) {
      return const TextEditingValue(text: '', selection: TextSelection.collapsed(offset: 0));
    }

    // Limpia caracteres no permitidos.
    final cleaned = allowDecimal
        ? raw.replaceAll(RegExp(r'[^0-9,]'), '')
        : raw.replaceAll(RegExp(r'[^0-9]'), '');

    if (cleaned.isEmpty) {
      return const TextEditingValue(text: '', selection: TextSelection.collapsed(offset: 0));
    }

    String intPart;
    String? decPart;

    if (allowDecimal && cleaned.contains(',')) {
      final idx = cleaned.indexOf(',');
      intPart = cleaned.substring(0, idx);
      decPart = cleaned.substring(idx + 1).replaceAll(',', '');
      if (decPart.length > maxDecimals) {
        decPart = decPart.substring(0, maxDecimals);
      }
    } else {
      intPart = cleaned;
    }

    // Evita ceros a la izquierda innecesarios (conserva un solo '0' si es '0' o '0,...').
    intPart = intPart.replaceFirst(RegExp(r'^0+(?=\d)'), '');
    if (intPart.isEmpty && decPart != null) {
      intPart = '0';
    }

    final formattedInt = NumberFormatting._insertThousandsDots(intPart);
    final formatted = decPart != null ? '$formattedInt,$decPart' : formattedInt;

    // Mantiene el cursor en una posición natural respecto al final.
    final distFromEnd = newValue.text.length - newValue.selection.extentOffset;
    final targetOffset = (formatted.length - distFromEnd).clamp(
      0,
      formatted.length,
    );

    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: targetOffset),
    );
  }
}
