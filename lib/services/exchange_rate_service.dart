import 'dart:convert';

import 'package:http/http.dart' as http;

/// Resultado de consulta a la API pública de tasa oficial BCV.
class ExchangeRateFetchResult {
  const ExchangeRateFetchResult({
    required this.rateBs,
    required this.source,
    required this.fetchedAt,
  });

  final double rateBs;
  final String source;
  final DateTime fetchedAt;
}

/// Servicio tolerante a fallos para consultar la tasa oficial BCV.
/// Si no hay conexión o la API falla, devuelve `null` para continuar con caché local.
class ExchangeRateService {
  ExchangeRateService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  static final Uri _dolarApiOficialUri = Uri.parse(
    'https://ve.dolarapi.com/v1/dolares/oficial',
  );

  Future<ExchangeRateFetchResult?> fetchOfficialRate() async {
    try {
      final response = await _client
          .get(_dolarApiOficialUri)
          .timeout(const Duration(seconds: 4));
      if (response.statusCode != 200) return null;

      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) return null;

      final rawValue = decoded['promedio'] ?? decoded['precio'];
      final parsed = rawValue is num
          ? rawValue.toDouble()
          : double.tryParse(rawValue?.toString() ?? '');

      if (parsed == null || parsed <= 0) return null;

      return ExchangeRateFetchResult(
        rateBs: parsed,
        source: 'DolarApi (BCV)',
        fetchedAt: DateTime.now(),
      );
    } catch (_) {
      // Tolerancia offline: nunca bloquear el flujo del mostrador.
      return null;
    }
  }
}
