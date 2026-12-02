import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:h20_live/app/app_state.dart';
import 'package:h20_live/data/in_memory_repository.dart';
import 'package:h20_live/models/app_settings.dart';
import 'package:h20_live/models/cloud_sync.dart';
import 'package:h20_live/models/order.dart';
import 'package:h20_live/models/product.dart';
import 'package:h20_live/models/tank.dart';
import 'package:h20_live/services/exchange_rate_service.dart';
import 'package:h20_live/services/media_service.dart';
import 'package:h20_live/services/supabase_cloud_client.dart';
import 'package:h20_live/services/sync_service.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _NoopMediaService implements MediaService {
  @override
  Future<String?> captureCustodyBottlePhoto() async => null;

  @override
  Future<void> deleteCustodyPhoto(String? photoPath) async {}

  @override
  Future<void> deleteSavedQr(String? qrPath) async {}

  @override
  Future<QrCropResult> pickAndAutoCropQr() async =>
      const QrCropResult.success('/tmp/fake_qr.png');
}

CloudSession _buildSession({
  CloudRole role = CloudRole.admin,
  bool allowOperatorDeleteDebt = false,
  bool initialUploadDone = true,
}) {
  return CloudSession(
    supabaseUrl: 'https://demo.supabase.co',
    supabaseAnonKey: 'anon-test-key',
    userId: 'user-1',
    email: 'dueno@h2o.test',
    username: 'dueno',
    displayName: 'Gustavo',
    accessToken: 'jwt-valid',
    refreshToken: 'refresh-valid',
    tokenExpiresAt: DateTime.now().add(const Duration(hours: 1)),
    storeId: 'store-1',
    storeName: 'H2O Centro',
    role: role,
    allowOperatorDeleteDebt: allowOperatorDeleteDebt,
    initialUploadDone: initialUploadDone,
    updatedAt: DateTime.now(),
  );
}

void main() {
  group('SupabaseCloudClient - Auth por usuario o correo', () {
    test(
      'signInWithIdentifier resuelve nombre de usuario via resolve_login_email e hidrata local',
      () async {
        final calledPaths = <String>[];
        final mockHttp = MockClient((request) async {
          calledPaths.add(request.url.path);
          if (request.url.path == '/rest/v1/rpc/resolve_login_email') {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            expect(body['p_identifier'], 'operador1');
            return http.Response(jsonEncode('op1@h2o.test'), 200);
          }
          if (request.url.path == '/auth/v1/token') {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            expect(body['email'], 'op1@h2o.test');
            return http.Response(
              jsonEncode({
                'access_token': 'jwt-op1',
                'refresh_token': 'ref-op1',
                'expires_in': 3600,
                'user': {'id': 'uid-op1'},
              }),
              200,
            );
          }
          if (request.url.path == '/rest/v1/profiles') {
            return http.Response(
              jsonEncode([
                {
                  'username': 'operador1',
                  'display_name': 'María',
                  'email': 'op1@h2o.test',
                },
              ]),
              200,
            );
          }
          if (request.url.path == '/rest/v1/store_members') {
            return http.Response(
              jsonEncode([
                {
                  'store_id': 'store-abc',
                  'role': 'operator',
                  'stores': {
                    'name': 'H2O Barquisimeto',
                    'allow_operator_delete_debt': true,
                  },
                },
              ]),
              200,
            );
          }
          return http.Response('Not found', 404);
        });

        final client = SupabaseCloudClient(httpClient: mockHttp);
        final session = await client.signInWithIdentifier(
          supabaseUrl: 'https://demo.supabase.co/',
          supabaseAnonKey: 'anon-key',
          identifier: 'Operador1',
          password: 'secret',
        );

        expect(calledPaths, contains('/rest/v1/rpc/resolve_login_email'));
        expect(session.userId, 'uid-op1');
        expect(session.email, 'op1@h2o.test');
        expect(session.username, 'operador1');
        expect(session.displayName, 'María');
        expect(session.storeId, 'store-abc');
        expect(session.storeName, 'H2O Barquisimeto');
        expect(session.role, CloudRole.operator);
        expect(session.allowOperatorDeleteDebt, isTrue);
      },
    );

    test('signInWithIdentifier con correo omite resolve_login_email', () async {
      var resolveCalled = false;
      final mockHttp = MockClient((request) async {
        if (request.url.path == '/rest/v1/rpc/resolve_login_email') {
          resolveCalled = true;
        }
        if (request.url.path == '/auth/v1/token') {
          return http.Response(
            jsonEncode({
              'access_token': 'jwt-email',
              'refresh_token': 'ref-email',
              'expires_in': 3600,
              'user': {'id': 'uid-2'},
            }),
            200,
          );
        }
        return http.Response(jsonEncode([]), 200);
      });

      final client = SupabaseCloudClient(httpClient: mockHttp);
      final session = await client.signInWithIdentifier(
        supabaseUrl: 'https://demo.supabase.co',
        supabaseAnonKey: 'anon-key',
        identifier: 'correo@h2o.test',
        password: 'secret',
      );

      expect(resolveCalled, isFalse);
      expect(session.email, 'correo@h2o.test');
    });
    test(
      'soporta nueva Publishable Key (sb_publishable_...) sin enviarla en Authorization',
      () async {
        final mockHttp = MockClient((request) async {
          if (request.url.path == '/rest/v1/rpc/resolve_login_email') {
            expect(request.headers['apikey'], 'sb_publishable_demo123');
            expect(request.headers.containsKey('Authorization'), isFalse);
            return http.Response(jsonEncode('demo@h2o.test'), 200);
          }
          if (request.url.path == '/auth/v1/token') {
            expect(request.headers['apikey'], 'sb_publishable_demo123');
            expect(request.headers.containsKey('Authorization'), isFalse);
            return http.Response(
              jsonEncode({
                'access_token': 'jwt-user-token',
                'refresh_token': 'ref-token',
                'expires_in': 3600,
                'user': {'id': 'uid-pub'},
              }),
              200,
            );
          }
          // Una vez autenticado, SÍ debe enviar Authorization: Bearer <user_jwt>
          expect(request.headers['apikey'], 'sb_publishable_demo123');
          expect(request.headers['Authorization'], 'Bearer jwt-user-token');
          return http.Response(jsonEncode([]), 200);
        });

        final client = SupabaseCloudClient(httpClient: mockHttp);
        final session = await client.signInWithIdentifier(
          supabaseUrl: 'https://demo.supabase.co',
          supabaseAnonKey: 'sb_publishable_demo123',
          identifier: 'demo',
          password: 'secret',
        );
        expect(session.userId, 'uid-pub');
      },
    );
  });

  group('SyncService - Push offline-first, fallback RPC y Pull incremental', () {
    test(
      'sincroniza cola outbox, aplica cambios remotos de otro teléfono y limpia outbox',
      () async {
        final repo = InMemoryAppRepository();
        await repo.saveCloudSession(_buildSession());

        // Encola un cliente local pendiente por subir
        await repo.enqueueOutboxEvent(
          SyncOutboxEvent(
            id: 'evt-1',
            eventType: 'upsert_customer',
            payload: {
              'id': 'cust-local',
              'name': 'Cliente Local',
              'phone': '04141112233',
              'notes': '',
            },
            createdAt: DateTime.now(),
          ),
        );

        var pushedEventCount = 0;
        final mockHttp = MockClient((request) async {
          if (request.url.path == '/functions/v1/sync-push') {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            final events = body['events'] as List<dynamic>;
            pushedEventCount = events.length;
            return http.Response(
              jsonEncode({
                'applied_count': events.length,
                'clock_drift_seconds': 2,
                'conflicts': [],
              }),
              200,
            );
          }
          if (request.url.path == '/rest/v1/rpc/sync_pull_changes') {
            return http.Response(
              jsonEncode({
                'server_time': '2026-12-02T12:00:00Z',
                'store': {
                  'name': 'H2O Centro Actualizado',
                  'allow_operator_delete_debt': true,
                  'base_refill_20l_usd': 1.5,
                  'exchange_rate_bs': 65.0,
                  'rate_updated_at': '2026-12-02T11:55:00Z',
                },
                'tanks': [
                  {
                    'id': 'raw_water',
                    'usable_capacity_liters': 1000.0,
                    'current_liters': 750.0,
                    'low_alert_percent': 15,
                    'updated_at': '2026-12-02T11:55:00Z',
                  },
                ],
                'customers': [
                  {
                    'id': 'cust-remote',
                    'name': 'Cliente Otro Teléfono',
                    'phone': '04129998877',
                    'notes': 'Frecuente',
                    'created_at': '2026-12-02T11:50:00Z',
                    'updated_at': '2026-12-02T11:50:00Z',
                  },
                ],
                'orders': [],
                'order_items': [],
                'order_payments': [],
                'tank_logs': [],
              }),
              200,
            );
          }
          return http.Response('Not found', 404);
        });

        final syncService = SyncService(
          repository: repo,
          cloudClient: SupabaseCloudClient(httpClient: mockHttp),
        );

        final result = await syncService.syncNow();
        expect(result.isSuccess, isTrue);
        expect(pushedEventCount, 1);
        expect(result.pushedCount, 1);
        expect(result.pulledCount, 1);
        expect(await repo.getOutboxEvents(), isEmpty);

        // Verifica que los cambios remotos se guardaron localmente
        final customers = await repo.getCustomers();
        expect(
          customers.any((c) => c.id == 'cust-remote'),
          isTrue,
        );
        final tanks = await repo.getTanks();
        final rawTank = tanks.firstWhere((t) => t.id == TankId.rawWater);
        expect(rawTank.currentLiters, 750.0);

        final settings = await repo.getSettings();
        expect(settings.baseRefill20LUsd, 1.5);
        expect(settings.exchangeRateBs, 65.0);

        final updatedSession = await repo.getCloudSession();
        expect(updatedSession?.storeName, 'H2O Centro Actualizado');
        expect(updatedSession?.allowOperatorDeleteDebt, isTrue);
        expect(updatedSession?.lastPulledAt, isNotNull);
      },
    );

    test(
      'usa fallback a sync_push_batch si Edge Function sync-push devuelve 404',
      () async {
        final repo = InMemoryAppRepository();
        await repo.saveCloudSession(_buildSession());
        await repo.enqueueOutboxEvent(
          SyncOutboxEvent(
            id: 'evt-fallback',
            eventType: 'upsert_customer',
            payload: {'id': 'c1', 'name': 'Ana'},
            createdAt: DateTime.now(),
          ),
        );

        var rpcFallbackUsed = false;
        final mockHttp = MockClient((request) async {
          if (request.url.path == '/functions/v1/sync-push') {
            return http.Response('Function not deployed', 404);
          }
          if (request.url.path == '/rest/v1/rpc/sync_push_batch') {
            rpcFallbackUsed = true;
            return http.Response(
              jsonEncode({'applied_count': 1, 'clock_drift_seconds': 0}),
              200,
            );
          }
          if (request.url.path == '/rest/v1/rpc/sync_pull_changes') {
            return http.Response(
              jsonEncode({'server_time': '2026-12-02T12:00:00Z'}),
              200,
            );
          }
          return http.Response('Unexpected', 500);
        });

        final syncService = SyncService(
          repository: repo,
          cloudClient: SupabaseCloudClient(httpClient: mockHttp),
        );

        final res = await syncService.syncNow();
        expect(res.isSuccess, isTrue);
        expect(rpcFallbackUsed, isTrue);
        expect(await repo.getOutboxEvents(), isEmpty);
      },
    );

    test(
      'preserva sync_outbox intacta ante fallo de red (offline-first)',
      () async {
        final repo = InMemoryAppRepository();
        await repo.saveCloudSession(_buildSession());
        await repo.enqueueOutboxEvent(
          SyncOutboxEvent(
            id: 'evt-offline',
            eventType: 'upsert_customer',
            payload: {'id': 'c-off', 'name': 'Sin Internet'},
            createdAt: DateTime.now(),
          ),
        );

        final mockHttp = MockClient((_) async {
          return http.Response('Service Unavailable', 503);
        });

        final syncService = SyncService(
          repository: repo,
          cloudClient: SupabaseCloudClient(httpClient: mockHttp),
        );

        final res = await syncService.syncNow();
        expect(res.isSuccess, isFalse);
        expect(res.errorMessage, isNotNull);
        final remaining = await repo.getOutboxEvents();
        expect(remaining.length, 1);
        expect(remaining.first.id, 'evt-offline');
      },
    );

    test(
      'en modo BCV nunca revierte una tasa local reciente a 60 Bs. y preserva tema/burbuja/calibracion por dispositivo',
      () async {
        final localRateDate = DateTime.utc(2026, 12, 2, 14, 0);
        final repo = InMemoryAppRepository(
          initialSettings: AppSettings(
            exchangeRateBs: 415.25,
            isManualRateOverride: false,
            rateUpdatedAt: localRateDate,
            themePreference: AppThemePreference.dark,
            floatingBubbleEnabled: true,
          ),
        );
        await repo.saveTank(
          TankEntity(
            id: TankId.rawWater,
            usableCapacityLiters: 1000,
            currentLiters: 600,
            calibRMin: 0.22,
            calibRMax: 0.44,
            updatedAt: DateTime.now(),
          ),
        );
        await repo.saveCloudSession(_buildSession());

        final mockHttp = MockClient((request) async {
          if (request.url.path == '/rest/v1/rpc/sync_pull_changes') {
            return http.Response(
              jsonEncode({
                'server_time': '2026-12-02T15:00:00Z',
                'store': {
                  'name': 'H2O Life',
                  'base_refill_20l_usd': 1.25,
                  'exchange_rate_bs': 60.0,
                  'is_manual_rate_override': false,
                  'rate_updated_at': null,
                },
                'tanks': [
                  {
                    'id': 'raw_water',
                    'usable_capacity_liters': 1200.0,
                    'current_liters': 700.0,
                    'low_alert_percent': 12,
                    'calib_r_min': null,
                    'calib_r_max': null,
                    'updated_at': '2026-12-02T14:55:00Z',
                  },
                ],
              }),
              200,
            );
          }
          return http.Response('Unexpected', 500);
        });

        final syncService = SyncService(
          repository: repo,
          cloudClient: SupabaseCloudClient(httpClient: mockHttp),
        );

        final res = await syncService.syncNow();
        expect(res.isSuccess, isTrue);

        final settings = await repo.getSettings();
        // Tasa BCV reciente intacta (no bajó a 60 Bs.), precio compartido sí actualizado
        expect(settings.exchangeRateBs, 415.25);
        expect(settings.baseRefill20LUsd, 1.25);
        // Preferencias personales intactas
        expect(settings.themePreference, AppThemePreference.dark);
        expect(settings.floatingBubbleEnabled, isTrue);

        // Capacidad y litros de tanque sincronizados, calibración de cámara preservada
        final rawTank = (await repo.getTanks()).firstWhere(
          (t) => t.id == TankId.rawWater,
        );
        expect(rawTank.usableCapacityLiters, 1200.0);
        expect(rawTank.currentLiters, 700.0);
        expect(rawTank.calibRMin, 0.22);
        expect(rawTank.calibRMax, 0.44);
      },
    );

    test(
      'admin con initialUploadDone=false no sobrescribe configuracion ni tanques locales con defaults de servidor',
      () async {
        final repo = InMemoryAppRepository(
          initialSettings: const AppSettings(
            baseRefill20LUsd: 1.40,
            exchangeRateBs: 420.0,
            pagoMovilPhone: '04141234567',
          ),
        );
        await repo.saveCloudSession(
          _buildSession(role: CloudRole.admin, initialUploadDone: false),
        );

        final mockHttp = MockClient((request) async {
          if (request.url.path == '/rest/v1/rpc/sync_pull_changes') {
            return http.Response(
              jsonEncode({
                'server_time': '2026-12-02T15:00:00Z',
                'store': {
                  'name': 'H2O Life',
                  'base_refill_20l_usd': 0.75,
                  'exchange_rate_bs': 60.0,
                  'is_manual_rate_override': true,
                  'pago_movil_phone': '',
                },
                'tanks': [
                  {
                    'id': 'raw_water',
                    'usable_capacity_liters': 1000.0,
                    'current_liters': 800.0,
                    'low_alert_percent': 10,
                  },
                ],
              }),
              200,
            );
          }
          return http.Response('Unexpected', 500);
        });

        final syncService = SyncService(
          repository: repo,
          cloudClient: SupabaseCloudClient(httpClient: mockHttp),
        );

        final res = await syncService.syncNow();
        expect(res.isSuccess, isTrue);

        final settings = await repo.getSettings();
        expect(settings.baseRefill20LUsd, 1.40);
        expect(settings.exchangeRateBs, 420.0);
        expect(settings.pagoMovilPhone, '04141234567');
      },
    );
  });

  group('AppState - Roles, permisos y cola outbox en ventas', () {
    test(
      'permisos ADMIN vs OPERATOR y permiso configurable de borrar deudas',
      () async {
        final repo = InMemoryAppRepository();
        final state = AppState(
          repository: repo,
          exchangeRateService: ExchangeRateService(),
          mediaService: _NoopMediaService(),
        );
        await state.init(fetchRateOnStartup: false);

        // Modo local (sin nube): acceso completo
        expect(state.isCloudConnected, isFalse);
        expect(state.isStoreAdmin, isTrue);
        expect(state.canDeleteDebt, isTrue);

        // Operador sin permiso para eliminar deudas
        await repo.saveCloudSession(
          _buildSession(
            role: CloudRole.operator,
            allowOperatorDeleteDebt: false,
          ),
        );
        await state.init(fetchRateOnStartup: false);
        expect(state.isCloudConnected, isTrue);
        expect(state.isStoreAdmin, isFalse);
        expect(state.canDeleteDebt, isFalse);

        // Operador con permiso habilitado por el dueño
        await repo.saveCloudSession(
          _buildSession(
            role: CloudRole.operator,
            allowOperatorDeleteDebt: true,
          ),
        );
        await state.init(fetchRateOnStartup: false);
        expect(state.isStoreAdmin, isFalse);
        expect(state.canDeleteDebt, isTrue);
      },
    );

    test(
      'registrar una venta conectado a la nube encola eventos en sync_outbox',
      () async {
        final repo = InMemoryAppRepository();
        await repo.saveCloudSession(_buildSession());

        final mockHttp = MockClient((_) async => http.Response('Offline', 503));
        final state = AppState(
          repository: repo,
          exchangeRateService: ExchangeRateService(),
          mediaService: _NoopMediaService(),
          cloudClient: SupabaseCloudClient(httpClient: mockHttp),
        );
        await state.init(fetchRateOnStartup: false);

        await state.registerSale(
          lines: const [
            DraftOrderLine(
              product: ProductType.refill20L,
              quantity: 1,
              status: OrderItemStatus.deliveredPaid,
            ),
          ],
          paymentInputs: const [
            DraftPaymentInput(
              method: PaymentMethod.cashBs,
              expectedBs: 60.0,
              receivedBs: 60.0,
            ),
          ],
        );

        final outbox = await repo.getOutboxEvents();
        expect(outbox.any((e) => e.eventType == 'create_order'), isTrue);
        expect(outbox.any((e) => e.eventType == 'upsert_order_item'), isTrue);
        expect(outbox.any((e) => e.eventType == 'create_payment'), isTrue);
        expect(outbox.any((e) => e.eventType == 'tank_log'), isTrue);
        expect(state.pendingSyncCount, outbox.length);
      },
    );
  });
}
