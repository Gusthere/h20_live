import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:h20_live/app/app_state.dart';
import 'package:h20_live/app/app_theme.dart';
import 'package:h20_live/data/help_content.dart';
import 'package:h20_live/data/in_memory_repository.dart';
import 'package:h20_live/models/app_settings.dart';
import 'package:h20_live/models/cloud_sync.dart';
import 'package:h20_live/models/customer.dart';
import 'package:h20_live/models/order.dart';
import 'package:h20_live/models/product.dart';
import 'package:h20_live/models/tank.dart';
import 'package:h20_live/screens/home_shell.dart';
import 'package:h20_live/screens/settings_screen.dart';
import 'package:h20_live/services/exchange_rate_service.dart';
import 'package:h20_live/services/media_service.dart';
import 'package:h20_live/services/supabase_cloud_client.dart';
import 'package:h20_live/services/supabase_realtime_service.dart';
import 'package:h20_live/services/sync_service.dart';
import 'package:h20_live/widgets/coach_mark_tour.dart';
import 'package:h20_live/widgets/cylindrical_tank.dart';
import 'package:h20_live/widgets/onboarding_tour_dialog.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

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

    test(
      'reinstalacion con login Admin restaura configuracion, tanques, jugIsFilled y separa reportes Diario vs Semanal',
      () async {
        final now = DateTime.now();
        final threeDaysAgo = now.subtract(const Duration(days: 3));
        final repo = InMemoryAppRepository();

        final mockHttp = MockClient((request) async {
          if (request.url.path == '/rest/v1/rpc/resolve_login_email') {
            return http.Response(jsonEncode('dueno@h2o.test'), 200);
          }
          if (request.url.path == '/auth/v1/token') {
            return http.Response(
              jsonEncode({
                'access_token': 'jwt-admin',
                'refresh_token': 'ref-admin',
                'expires_in': 3600,
                'user': {'id': 'uid-admin'},
              }),
              200,
            );
          }
          if (request.url.path == '/rest/v1/profiles') {
            return http.Response(
              jsonEncode([
                {
                  'username': 'g_heredia',
                  'display_name': 'Gustavo',
                  'email': 'dueno@h2o.test',
                },
              ]),
              200,
            );
          }
          if (request.url.path == '/rest/v1/store_members') {
            return http.Response(
              jsonEncode([
                {
                  'store_id': 'store-live',
                  'role': 'admin',
                  'stores': {
                    'name': 'H2O Life',
                    'allow_operator_delete_debt': false,
                  },
                },
              ]),
              200,
            );
          }
          if (request.url.path == '/rest/v1/rpc/sync_pull_changes') {
            return http.Response(
              jsonEncode({
                'server_time': now.toUtc().toIso8601String(),
                'store': {
                  'name': 'H2O Life',
                  'base_refill_20l_usd': 1.20,
                  'bottle_1l_bs': 75.0,
                  'jug_with_refill_20l_bs': 11000.0,
                  'exchange_rate_bs': 420.0,
                  'is_manual_rate_override': false,
                  'rate_updated_at': now.toUtc().toIso8601String(),
                  'rounding_enabled': true,
                  'rounding_multiple': 10,
                  'debt_rate_policy': 'historical',
                  'cash_tolerance_enabled': true,
                  'cash_tolerance_bs': 15.0,
                  'bottle_rinse_waste_ml': 350,
                  'pago_movil_bank_code': '0134',
                  'pago_movil_phone': '04141234567',
                  'pago_movil_doc_type': 'V',
                  'pago_movil_id_number': '12345678',
                },
                'tanks': [
                  {
                    'id': 'raw_water',
                    'usable_capacity_liters': 1500.0,
                    'current_liters': 920.0,
                    'low_alert_percent': 15,
                    'updated_at': now.toUtc().toIso8601String(),
                  },
                  {
                    'id': 'filtered_water',
                    'usable_capacity_liters': 1200.0,
                    'current_liters': 640.0,
                    'low_alert_percent': 20,
                    'updated_at': now.toUtc().toIso8601String(),
                  },
                ],
                'orders': [
                  {
                    'id': 'ord-old',
                    'exchange_rate_used': 400.0,
                    'total_charged_bs': 500.0,
                    'client_created_at': threeDaysAgo.toUtc().toIso8601String(),
                    'server_received_at': now.toUtc().toIso8601String(),
                  },
                  {
                    'id': 'ord-today',
                    'exchange_rate_used': 420.0,
                    'total_charged_bs': 200.0,
                    'client_created_at': now.toUtc().toIso8601String(),
                    'server_received_at': now.toUtc().toIso8601String(),
                  },
                ],
                'order_items': [
                  {
                    'id': 'item-custody',
                    'order_id': 'ord-today',
                    'product_code': 'refill20L',
                    'quantity': 2,
                    'status': 'paidJugAtStore',
                    'unit_price_bs': 100.0,
                    'exchange_rate_at_sale': 420.0,
                    'is_paid': true,
                    'is_delivered': false,
                    'jug_is_filled': false,
                    'client_created_at': now.toUtc().toIso8601String(),
                    'server_received_at': now.toUtc().toIso8601String(),
                  },
                ],
                'order_payments': [
                  {
                    'id': 'pay-old',
                    'order_id': 'ord-old',
                    'method': 'cashBs',
                    'expected_bs': 500.0,
                    'received_bs': 500.0,
                    'exchange_rate_used': 400.0,
                    'client_created_at': threeDaysAgo.toUtc().toIso8601String(),
                    'server_received_at': now.toUtc().toIso8601String(),
                  },
                  {
                    'id': 'pay-today',
                    'order_id': 'ord-today',
                    'method': 'pagoMovil',
                    'expected_bs': 200.0,
                    'received_bs': 200.0,
                    'exchange_rate_used': 420.0,
                    'client_created_at': now.toUtc().toIso8601String(),
                    'server_received_at': now.toUtc().toIso8601String(),
                  },
                ],
              }),
              200,
            );
          }
          return http.Response(jsonEncode([]), 200);
        });

        final state = AppState(
          repository: repo,
          exchangeRateService: ExchangeRateService(),
          mediaService: _NoopMediaService(),
          cloudClient: SupabaseCloudClient(httpClient: mockHttp),
          enableRealtime: false,
        );
        await state.init(fetchRateOnStartup: false);

        await state.signInCloud(
          supabaseUrl: 'https://demo.supabase.co',
          supabaseAnonKey: 'sb_publishable_demo',
          identifier: 'g_heredia',
          password: 'secret',
        );

        // No debe mostrar migración inicial al iniciar sesión en un local existente
        expect(state.cloudSession?.initialUploadDone, isTrue);

        // Configuración completa restaurada
        expect(state.settings.baseRefill20LUsd, 1.20);
        expect(state.settings.bottle1LBs, 75.0);
        expect(state.settings.roundingMultiple, 10);
        expect(state.settings.bottleRinseWasteMl, 350);
        expect(state.settings.pagoMovilBankCode, '0134');
        expect(state.settings.pagoMovilPhone, '04141234567');

        // Ambos tanques restaurados
        expect(state.rawTank.usableCapacityLiters, 1500.0);
        expect(state.rawTank.currentLiters, 920.0);
        expect(state.filteredTank.usableCapacityLiters, 1200.0);
        expect(state.filteredTank.currentLiters, 640.0);

        // Estado Lleno/Vacío de botellones restaurado
        expect(state.items.single.jugIsFilled, isFalse);

        // Reporte Diario (200 Bs.) separado correctamente del Semanal (700 Bs.)
        final daily = state.buildReportSummary(weekly: false, referenceDate: now);
        final weekly = state.buildReportSummary(weekly: true, referenceDate: now);
        expect(daily.totalRevenueBs, 200.0);
        expect(weekly.totalRevenueBs, 700.0);
      },
    );
  });

  group('SupabaseRealtimeService - WebSocket helpers', () {
    test('construye URI wss, payload phx_join y parsea postgres_changes', () {
      final uri = SupabaseRealtimeService.buildWebSocketUri(
        supabaseUrl: 'https://demo.supabase.co/',
        apiKey: 'sb_publishable_xyz',
      );
      expect(uri.scheme, 'wss');
      expect(uri.path, '/realtime/v1/websocket');
      expect(uri.queryParameters['apikey'], 'sb_publishable_xyz');
      expect(uri.queryParameters['vsn'], '1.0.0');

      final join = SupabaseRealtimeService.buildJoinMessage(
        storeId: 'store-123',
        accessToken: 'jwt-abc',
        ref: '1',
      );
      expect(join['topic'], 'realtime:h2o_store_store-123');
      expect(join['event'], 'phx_join');
      final changes =
          ((join['payload'] as Map)['config'] as Map)['postgres_changes'] as List;
      expect(changes.length, 8);

      final table = SupabaseRealtimeService.parseRemoteChangeTable(
        jsonEncode({
          'event': 'postgres_changes',
          'payload': {
            'data': {'table': 'orders', 'type': 'INSERT'},
          },
        }),
      );
      expect(table, 'orders');

      final ignored = SupabaseRealtimeService.parseRemoteChangeTable(
        jsonEncode({'event': 'phx_reply', 'payload': {'status': 'ok'}}),
      );
      expect(ignored, isNull);
    });
  });

  group('SettingsScreen - Bloqueo visual para Operador', () {
    testWidgets('muestra Solo lectura y deshabilita campos comerciales para OPERATOR', (
      tester,
    ) async {
      final repo = InMemoryAppRepository();
      await repo.saveCloudSession(_buildSession(role: CloudRole.operator));
      final state = AppState(
        repository: repo,
        exchangeRateService: ExchangeRateService(),
        mediaService: _NoopMediaService(),
        enableRealtime: false,
      );
      await state.init(fetchRateOnStartup: false);

      await tester.pumpWidget(
        MaterialApp(home: SettingsScreen(appState: state)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Solo lectura'), findsWidgets);
      expect(find.text('Solo lectura (requiere Admin)'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.byKey(const Key('field_rinse_waste_ml')),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      final rinseField = tester.widget<TextFormField>(
        find.byKey(const Key('field_rinse_waste_ml')),
      );
      expect(rinseField.enabled, isFalse);
    });
  });

  group('Seguridad de roles v2.2 (OPERATOR wipe, SUPERADMIN 15 min y expulsión)', () {
    test('OPERATOR borra obligatoriamente todos los datos comerciales locales al cerrar sesión', () async {
      final repo = InMemoryAppRepository();
      await repo.saveCloudSession(_buildSession(role: CloudRole.operator));
      final state = AppState(
        repository: repo,
        exchangeRateService: ExchangeRateService(),
        mediaService: _NoopMediaService(),
        enableRealtime: false,
      );
      await state.init(fetchRateOnStartup: false);
      await state.setThemePreference(AppThemePreference.dark);
      await state.markOnboardingSeen();
      final customer = await state.upsertCustomer(name: 'Cliente Operador');
      await state.registerSale(
        customerId: customer.id,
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
            expectedBs: 45,
            receivedBs: 45,
          ),
        ],
      );
      expect(state.customers, isNotEmpty);
      expect(state.orders, isNotEmpty);

      // Aunque se pase wipeLocalData: false, para OPERATOR siempre se borra todo el negocio.
      await state.signOutCloud(wipeLocalData: false);

      expect(state.isCloudConnected, isFalse);
      expect(state.customers, isEmpty);
      expect(state.orders, isEmpty);
      expect(state.items, isEmpty);
      expect(state.payments, isEmpty);
      expect(state.pendingSyncCount, 0);
      // Preferencias personales del dispositivo se conservan
      expect(state.settings.themePreference, AppThemePreference.dark);
      expect(state.hasSeenOnboarding, isTrue);
    });

    test('ADMIN puede conservar datos locales al cerrar sesión o limpiarlos si lo solicita', () async {
      final repo = InMemoryAppRepository();
      await repo.saveCloudSession(_buildSession(role: CloudRole.admin));
      final state = AppState(
        repository: repo,
        exchangeRateService: ExchangeRateService(),
        mediaService: _NoopMediaService(),
        enableRealtime: false,
      );
      await state.init(fetchRateOnStartup: false);
      await state.upsertCustomer(name: 'Cliente Admin');
      expect(state.customers.length, 1);

      await state.signOutCloud(wipeLocalData: false);
      expect(state.customers.length, 1);

      // Si vuelve a conectar y cierra pidiendo limpieza explícita, sí borra
      await repo.saveCloudSession(_buildSession(role: CloudRole.superadmin));
      await state.init(fetchRateOnStartup: false);
      expect(state.isStoreSuperAdmin, isTrue);
      await state.signOutCloud(wipeLocalData: true);
      expect(state.customers, isEmpty);
    });

    test('expulsión remota detectada en sync limpia datos locales del dispositivo', () async {
      final repo = InMemoryAppRepository();
      await repo.saveCloudSession(_buildSession(role: CloudRole.operator));
      final now = DateTime.now();
      await repo.upsertCustomer(
        Customer(
          id: 'cust-sensitive',
          name: 'Cliente Sensible',
          createdAt: now,
          updatedAt: now,
        ),
      );
      final mockHttp = MockClient((request) async {
        if (request.url.path == '/rest/v1/rpc/sync_pull_changes' ||
            request.url.path == '/rest/v1/rpc/sync_push_batch' ||
            request.url.path == '/functions/v1/sync-push') {
          return http.Response(
            jsonEncode({'message': 'No perteneces a este local'}),
            403,
          );
        }
        return http.Response(jsonEncode([]), 200);
      });
      final state = AppState(
        repository: repo,
        exchangeRateService: ExchangeRateService(),
        mediaService: _NoopMediaService(),
        cloudClient: SupabaseCloudClient(httpClient: mockHttp),
        enableRealtime: false,
      );
      await state.init(fetchRateOnStartup: false);
      expect(state.customers.length, 1);

      final result = await state.syncWithCloud();
      expect(result.membershipRevoked, isTrue);
      expect(state.isCloudConnected, isFalse);
      expect(state.customers, isEmpty);
    });

    test('traspaso de SUPERADMIN valida contraseña y expira en 15 minutos', () async {
      final repo = InMemoryAppRepository();
      await repo.saveCloudSession(_buildSession(role: CloudRole.superadmin));
      bool reauthCalled = false;
      bool requestRpcCalled = false;
      final now = DateTime.now().toUtc();
      final expiresAt = now.add(const Duration(minutes: 15));

      final mockHttp = MockClient((request) async {
        if (request.url.path == '/auth/v1/token') {
          reauthCalled = true;
          return http.Response(
            jsonEncode({
              'access_token': 'jwt-fresh',
              'refresh_token': 'ref-fresh',
              'expires_in': 3600,
              'user': {'id': 'user-1'},
            }),
            200,
          );
        }
        if (request.url.path == '/rest/v1/rpc/request_ownership_transfer') {
          requestRpcCalled = true;
          return http.Response(
            jsonEncode({
              'id': 'tr-1',
              'store_id': 'store-1',
              'from_user_id': 'user-1',
              'to_user_id': 'user-admin-2',
              'status': 'pending',
              'expires_at': expiresAt.toIso8601String(),
            }),
            200,
          );
        }
        if (request.url.path == '/rest/v1/store_ownership_transfers') {
          return http.Response(
            jsonEncode([
              {
                'id': 'tr-1',
                'store_id': 'store-1',
                'from_user_id': 'user-1',
                'to_user_id': 'user-admin-2',
                'status': 'pending',
                'created_at': now.toIso8601String(),
                'expires_at': expiresAt.toIso8601String(),
              },
            ]),
            200,
          );
        }
        if (request.url.path == '/rest/v1/store_members') {
          return http.Response(
            jsonEncode([
              {
                'user_id': 'user-1',
                'role': 'superadmin',
                'joined_at': now.toIso8601String(),
                'profiles': {
                  'username': 'dueno',
                  'display_name': 'Dueño',
                  'email': 'admin@h2o.test',
                },
              },
              {
                'user_id': 'user-admin-2',
                'role': 'admin',
                'joined_at': now.toIso8601String(),
                'profiles': {
                  'username': 'socio_admin',
                  'display_name': 'Socio',
                  'email': 'socio@h2o.test',
                },
              },
            ]),
            200,
          );
        }
        return http.Response(jsonEncode([]), 200);
      });

      final state = AppState(
        repository: repo,
        exchangeRateService: ExchangeRateService(),
        mediaService: _NoopMediaService(),
        cloudClient: SupabaseCloudClient(httpClient: mockHttp),
        enableRealtime: false,
      );
      await state.init(fetchRateOnStartup: false);

      await state.requestOwnershipTransfer(
        targetUserId: 'user-admin-2',
        currentPassword: 'MiPassword123',
      );

      expect(reauthCalled, isTrue);
      expect(requestRpcCalled, isTrue);
      expect(state.pendingOwnershipTransfer, isNotNull);
      expect(state.pendingOwnershipTransfer!.toUserId, 'user-admin-2');
      expect(
        state.pendingOwnershipTransfer!.remainingTime.inMinutes,
        lessThanOrEqualTo(15),
      );
    });
  });

  group('Pulido UX v2.2.1 (Coach-Mark, Novedades, Tanque 2 y AppBar dinámico)', () {
    testWidgets('renderiza tour inicial, novedades de versión y coach-mark paso a paso sin overflow a 360px', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 760);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final btnKey1 = GlobalKey();
      final btnKey2 = GlobalKey();

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Builder(
            builder: (context) => Scaffold(
              body: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  ElevatedButton(
                    key: btnKey1,
                    onPressed: () => showOnboardingTourDialog(context),
                    child: const Text('Abrir Tour'),
                  ),
                  ElevatedButton(
                    key: btnKey2,
                    onPressed: () => showWhatsNewDialog(context),
                    child: const Text('Abrir Novedades'),
                  ),
                  ElevatedButton(
                    onPressed: () => showCoachMarkTour(
                      context,
                      sectionTitle: 'Prueba',
                      steps: [
                        CoachMarkStep(
                          targetKey: btnKey1,
                          icon: Icons.bolt_rounded,
                          title: 'Botón Uno',
                          description: 'Explicación clara del primer botón.',
                        ),
                        CoachMarkStep(
                          targetKey: btnKey2,
                          icon: Icons.auto_awesome_rounded,
                          title: 'Botón Dos',
                          description: 'Explicación clara del segundo botón.',
                        ),
                      ],
                    ),
                    child: const Text('Abrir CoachMark'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      // 1. Tour de bienvenida (instalación nueva)
      await tester.tap(find.text('Abrir Tour'));
      await tester.pumpAndSettle();
      expect(find.text('Vende en menos de 5 segundos'), findsOneWidget);
      await tester.tap(find.text('Siguiente'));
      await tester.pumpAndSettle();
      expect(find.text('Control real de ambos tanques'), findsOneWidget);
      await tester.tap(find.text('Saltar'));
      await tester.pumpAndSettle();

      // 2. Diálogo de novedades (actualización)
      await tester.tap(find.text('Abrir Novedades'));
      await tester.pumpAndSettle();
      expect(
        find.text('Novedades en ${H2oHelpContent.currentGuideVersion}'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('btn_whats_new_accept')));
      await tester.pumpAndSettle();

      // 3. Coach-mark spotlight botón por botón
      await tester.tap(find.text('Abrir CoachMark'));
      await tester.pumpAndSettle();
      expect(find.text('Botón Uno'), findsOneWidget);
      await tester.tap(find.byKey(const Key('btn_coachmark_next')));
      await tester.pumpAndSettle();
      expect(find.text('Botón Dos'), findsOneWidget);
      await tester.tap(find.byKey(const Key('btn_coachmark_back')));
      await tester.pumpAndSettle();
      expect(find.text('Botón Uno'), findsOneWidget);
      await tester.tap(find.byKey(const Key('btn_coachmark_skip')));
      await tester.pumpAndSettle();
      expect(find.text('Botón Uno'), findsNothing);
    });

    testWidgets('Tanque 2 muestra ≈ N dentro del cilindro y lo oculta cuando es < 1 recarga', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: const Scaffold(
            body: Center(
              child: CylindricalTankWidget(
                title: 'Tanque 2',
                subtitle: 'Agua Filtrada',
                percent: 75,
                litersLabel: '750 L',
                estimatedRefills20L: 36,
                baseWaterColor: Colors.blue,
              ),
            ),
          ),
        ),
      );
      expect(find.byKey(const Key('badge_filtered_refills_estimate')), findsOneWidget);
      expect(find.text('≈ 36'), findsOneWidget);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: const Scaffold(
            body: Center(
              child: CylindricalTankWidget(
                title: 'Tanque 2',
                subtitle: 'Agua Filtrada',
                percent: 1,
                litersLabel: '10 L',
                estimatedRefills20L: 0,
                baseWaterColor: Colors.blue,
              ),
            ),
          ),
        ),
      );
      expect(find.byKey(const Key('badge_filtered_refills_estimate')), findsNothing);
    });

    testWidgets('AppBar oculta nube cuando está sincronizado, muestra roja sin conexión y verde breve al reconectar', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 760);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var failNetwork = false;
      final repo = InMemoryAppRepository();
      await repo.saveCloudSession(_buildSession(role: CloudRole.admin));

      final mockHttp = MockClient((request) async {
        if (failNetwork) {
          return http.Response('Offline', 503);
        }
        if (request.url.path == '/rest/v1/rpc/sync_pull_changes') {
          return http.Response(
            jsonEncode({'server_time': DateTime.now().toUtc().toIso8601String()}),
            200,
          );
        }
        if (request.url.path == '/functions/v1/sync-push') {
          return http.Response(jsonEncode({'applied_count': 1}), 200);
        }
        return http.Response(jsonEncode([]), 200);
      });

      final state = AppState(
        repository: repo,
        exchangeRateService: ExchangeRateService(),
        mediaService: _NoopMediaService(),
        cloudClient: SupabaseCloudClient(httpClient: mockHttp),
        enableRealtime: false,
      );
      await state.init(fetchRateOnStartup: false);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: HomeShell(appState: state),
        ),
      );
      await tester.pumpAndSettle();

      // Sincronizado: nube oculta afuera y menú ⋮ visible
      expect(find.byKey(const Key('btn_appbar_menu')), findsOneWidget);
      expect(find.byKey(const Key('btn_cloud_alert_offline')), findsNothing);
      expect(find.byKey(const Key('btn_cloud_alert_reconnected')), findsNothing);

      // Sin conexión: falla sync y aparece la nube roja afuera
      failNetwork = true;
      await state.syncWithCloud();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('btn_cloud_alert_offline')), findsOneWidget);

      // Vuelve la conexión: pasa a verde brevemente y luego vuelve a ocultarse
      failNetwork = false;
      await state.syncWithCloud();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const Key('btn_cloud_alert_reconnected')), findsOneWidget);

      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('btn_cloud_alert_reconnected')), findsNothing);
      expect(find.byKey(const Key('btn_cloud_alert_offline')), findsNothing);
    });
  });
}
