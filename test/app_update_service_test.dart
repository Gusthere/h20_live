import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:h20_live/services/app_update_service.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  group('AppUpdateService - manifiesto y comparación de versiones', () {
    test('parsea version.json válido y detecta actualización disponible u obligatoria', () {
      final info = AppUpdateInfo.fromJson({
        'latestVersion': '1.2.0',
        'latestBuild': 5,
        'minRequiredBuild': 3,
        'apkUrl':
            'https://github.com/Gusthere/h20_live/releases/download/v1.2.0/h2o-live-v1.2.0.apk',
        'notes': 'Mejoras de rendimiento y sincronización.',
      });

      expect(info, isNotNull);
      expect(info!.isAvailableFor(1), isTrue);
      expect(info.isMandatoryFor(1), isTrue);
      expect(info.isAvailableFor(3), isTrue);
      expect(info.isMandatoryFor(3), isFalse);
      expect(info.isAvailableFor(5), isFalse);
      expect(info.isMandatoryFor(5), isFalse);
    });

    test('ignora manifiestos incompletos o inválidos', () {
      expect(AppUpdateInfo.fromJson({'latestVersion': '', 'latestBuild': 2}), isNull);
      expect(AppUpdateInfo.fromJson({'latestVersion': '1.1.0', 'latestBuild': 0}), isNull);
    });

    test('fetchLatestManifest funciona offline-safe ante errores HTTP o de red', () async {
      final mockOk = MockClient((_) async {
        return http.Response(
          jsonEncode({
            'latestVersion': '2.0.0',
            'latestBuild': 10,
            'minRequiredBuild': 1,
            'apkUrl': 'https://example.com/app.apk',
            'notes': 'Fase 2',
          }),
          200,
        );
      });
      final info = await AppUpdateService.fetchLatestManifest(client: mockOk);
      expect(info, isNotNull);
      expect(info!.latestVersion, '2.0.0');
      expect(info.latestBuild, 10);

      final mock404 = MockClient((_) async => http.Response('Not Found', 404));
      expect(
        await AppUpdateService.fetchLatestManifest(client: mock404),
        isNull,
      );

      final mockError = MockClient((_) async => throw Exception('Sin internet'));
      expect(
        await AppUpdateService.fetchLatestManifest(client: mockError),
        isNull,
      );
    });
  });
}
