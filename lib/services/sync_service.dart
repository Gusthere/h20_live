import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../data/app_repository.dart';
import '../models/app_settings.dart';
import '../models/cloud_sync.dart';
import '../models/customer.dart';
import '../models/order.dart';
import '../models/product.dart';
import '../models/tank.dart';
import 'supabase_cloud_client.dart';

/// Motor de sincronización bidireccional offline-first (Push de `sync_outbox` + Pull incremental
/// + sincronización y Garbage Collection de fotos de custodia / QR en Supabase Storage).
class SyncService {
  SyncService({
    required this.repository,
    required this.cloudClient,
  });

  final AppRepository repository;
  final SupabaseCloudClient cloudClient;
  final Uuid _uuid = const Uuid();

  /// Encola un snapshot inicial con todos los datos locales existentes
  /// para migrar sin pérdidas al activar la nube por primera vez.
  Future<int> enqueueInitialLocalSnapshot({
    required CloudSession session,
  }) async {
    final customers = await repository.getCustomers();
    final orders = await repository.getOrders();
    final items = await repository.getOrderItems();
    final payments = await repository.getOrderPayments();
    final logs = await repository.getTankLogs(limit: 200);
    final tanks = await repository.getTanks();

    final events = <SyncOutboxEvent>[];
    final now = DateTime.now();

    for (final c in customers) {
      events.add(
        SyncOutboxEvent(
          id: _uuid.v4(),
          eventType: 'upsert_customer',
          payload: {
            'id': c.id,
            'name': c.name,
            'phone': c.phone,
            'notes': c.notes,
          },
          createdAt: now,
        ),
      );
    }

    for (final o in orders) {
      events.add(
        SyncOutboxEvent(
          id: _uuid.v4(),
          eventType: 'create_order',
          payload: {
            'id': o.id,
            'customer_id': o.customerId,
            'exchange_rate_used': o.exchangeRateUsed,
            'total_charged_bs': o.totalChargedBs,
            'settled_debt_amount_bs': o.settledDebtAmountBs,
            'notes': o.notes,
            'client_created_at': o.createdAt.toUtc().toIso8601String(),
          },
          createdAt: now,
        ),
      );
    }

    for (final i in items) {
      events.add(
        SyncOutboxEvent(
          id: _uuid.v4(),
          eventType: 'upsert_order_item',
          payload: _itemToPayload(i, storeId: session.storeId),
          createdAt: now,
        ),
      );
    }

    for (final pay in payments) {
      events.add(
        SyncOutboxEvent(
          id: _uuid.v4(),
          eventType: 'create_payment',
          payload: {
            'id': pay.id,
            'order_id': pay.orderId,
            'method': pay.method.code,
            'expected_bs': pay.expectedBs,
            'received_bs': pay.receivedBs,
            'received_usd': pay.receivedUsd,
            'exchange_rate_used': pay.exchangeRateUsed,
            'client_created_at': pay.createdAt.toUtc().toIso8601String(),
          },
          createdAt: now,
        ),
      );
    }

    for (final l in logs.reversed) {
      events.add(
        SyncOutboxEvent(
          id: _uuid.v4(),
          eventType: 'tank_log',
          payload: {
            'id': l.id,
            'tank_id': l.tankId.code,
            'movement_type': l.movementType.code,
            'delta_liters': l.deltaLiters,
            'waste_liters': l.wasteLiters,
            'resulting_liters': l.resultingLiters,
            'reference_order_id': l.referenceOrderId,
            'notes': l.notes,
            'client_created_at': l.createdAt.toUtc().toIso8601String(),
          },
          createdAt: now,
        ),
      );
    }

    // Fija el saldo actual de ambos tanques como foto/auditoría inicial.
    for (final t in tanks) {
      events.add(
        SyncOutboxEvent(
          id: _uuid.v4(),
          eventType: 'tank_log',
          payload: {
            'id': _uuid.v4(),
            'tank_id': t.id.code,
            'movement_type': TankMovementType.photoAudit.code,
            'delta_liters': 0.0,
            'waste_liters': 0.0,
            'resulting_liters': t.currentLiters,
            'notes': 'Migración inicial desde dispositivo local',
            'client_created_at': now.toUtc().toIso8601String(),
          },
          createdAt: now,
        ),
      );
    }

    await repository.enqueueOutboxEvents(events);
    return events.length;
  }

  static Map<String, dynamic> _itemToPayload(
    OrderItem i, {
    String? storeId,
  }) {
    final hasLocalPhoto =
        i.photoPath != null &&
        i.photoPath!.isNotEmpty &&
        !i.isDelivered &&
        i.status.hasPhysicalCustody;
    final objectPath = (hasLocalPhoto && storeId != null)
        ? '$storeId/${i.id}.jpg'
        : null;
    return {
      'id': i.id,
      'order_id': i.orderId,
      'customer_id': i.customerId,
      'product_code': i.product.code,
      'quantity': i.quantity,
      'status': i.status.code,
      'unit_price_bs': i.unitPriceBs,
      'unit_price_usd': i.unitPriceUsd,
      'exchange_rate_at_sale': i.exchangeRateAtSale,
      'is_paid': i.isPaid,
      'is_delivered': i.isDelivered,
      'jug_is_filled': i.jugIsFilled,
      'photo_object_path': objectPath,
      'local_photo_path': hasLocalPhoto ? i.photoPath : null,
      'client_created_at': i.createdAt.toUtc().toIso8601String(),
      'paid_at': i.paidAt?.toUtc().toIso8601String(),
      'delivered_at': i.deliveredAt?.toUtc().toIso8601String(),
    };
  }

  /// Ejecuta un ciclo completo Push (subir outbox) + Pull (descargar cambios de otros teléfonos).
  Future<SyncRunResult> syncNow() async {
    var session = await repository.getCloudSession();
    if (session == null || !session.hasActiveStore) {
      return const SyncRunResult(errorMessage: 'Sin sesión de nube activa.');
    }

    try {
      if (session.isTokenExpiringSoon) {
        session = await cloudClient.refreshSession(session);
        await repository.saveCloudSession(session);
      }

      // 1. PUSH de cola offline (`sync_outbox`)
      final pendingEvents = await repository.getOutboxEvents();
      var pushedCount = 0;
      var driftSeconds = 0;
      var conflicts = <Map<String, dynamic>>[];

      if (pendingEvents.isNotEmpty) {
        // Subir fotos de custodia locales pendientes al bucket compartido antes del push SQL
        for (final event in pendingEvents) {
          if (event.eventType == 'upsert_order_item') {
            final localPath = event.payload['local_photo_path'] as String?;
            final objectPath = event.payload['photo_object_path'] as String?;
            if (localPath != null &&
                objectPath != null &&
                File(localPath).existsSync()) {
              final bytes = await File(localPath).readAsBytes();
              await cloudClient.uploadStorageBytes(
                session: session,
                bucket: 'custody_photos',
                objectPath: objectPath,
                bytes: bytes,
              );
            }
          }
        }

        final pushResp = await cloudClient.pushBatch(
          session: session,
          events: pendingEvents,
        );
        pushedCount = (pushResp['applied_count'] as num?)?.toInt() ?? pendingEvents.length;
        driftSeconds = (pushResp['clock_drift_seconds'] as num?)?.toInt() ?? 0;
        final rawConflicts = pushResp['conflicts'];
        if (rawConflicts is List) {
          conflicts = rawConflicts.whereType<Map<String, dynamic>>().toList();
        }

        // Garbage Collection en Supabase Storage para ítems entregados o eliminados
        for (final event in pendingEvents) {
          final delPath = event.payload['delete_photo_object_path'] as String?;
          if (delPath != null && delPath.isNotEmpty) {
            await cloudClient.deleteStorageObject(
              session: session,
              bucket: 'custody_photos',
              objectPath: delPath,
            );
          }
        }

        await repository.deleteOutboxEvents(
          pendingEvents.map((e) => e.id).toList(),
        );
      }

      // 2. PULL incremental de cambios de otros dispositivos
      final pullResp = await cloudClient.pullChanges(
        session: session,
        since: session.lastPulledAt,
      );
      final pulledCount = await _applyPullPayload(session, pullResp);

      final serverTime =
          DateTime.tryParse((pullResp['server_time'] as String?) ?? '') ??
          DateTime.now().toUtc();
      final storeMap = pullResp['store'] as Map<String, dynamic>?;
      final updatedSession = session.copyWith(
        storeName: (storeMap?['name'] as String?) ?? session.storeName,
        allowOperatorDeleteDebt:
            (storeMap?['allow_operator_delete_debt'] as bool?) ??
            session.allowOperatorDeleteDebt,
        lastPulledAt: serverTime,
        updatedAt: DateTime.now(),
      );
      await repository.saveCloudSession(updatedSession);

      return SyncRunResult(
        pushedCount: pushedCount,
        pulledCount: pulledCount,
        conflicts: conflicts,
        clockDriftSeconds: driftSeconds,
      );
    } catch (e) {
      final msg = e.toString();
      final revoked = msg.toLowerCase().contains('no perteneces a este local');
      return SyncRunResult(
        errorMessage: msg,
        membershipRevoked: revoked,
      );
    }
  }

  Future<int> _applyPullPayload(
    CloudSession session,
    Map<String, dynamic> pullResp,
  ) async {
    var totalPulled = 0;

    // Si el administrador acaba de crear el local y aún no sube sus datos locales,
    // nunca sobrescribimos su configuración ni sus tanques con los defaults vacíos del servidor.
    final protectUnsyncedAdminLocalState =
        session.isAdmin && !session.initialUploadDone;

    AppSettings? updatedSettings;
    final storeMap = pullResp['store'] as Map<String, dynamic>?;
    if (storeMap != null && !protectUnsyncedAdminLocalState) {
      final localSettings = await repository.getSettings();
      String? qrLocalPath = localSettings.pagoMovilQrPath;
      var clearLocalQr = false;
      final hasQrKey = storeMap.containsKey('pago_movil_qr_object_path');
      final remoteQrObj = storeMap['pago_movil_qr_object_path'] as String?;
      if (remoteQrObj != null && remoteQrObj.isNotEmpty) {
        qrLocalPath =
            await _ensureLocalQrCached(session, remoteQrObj) ?? qrLocalPath;
      } else if (hasQrKey &&
          qrLocalPath != null &&
          p.basename(qrLocalPath).startsWith('cloud_qr')) {
        clearLocalQr = true;
      }

      final remoteIsManual =
          (storeMap['is_manual_rate_override'] as bool?) ??
          localSettings.isManualRateOverride;
      final remoteRate = (storeMap['exchange_rate_bs'] as num?)?.toDouble();
      final remoteRateUpdatedAt = DateTime.tryParse(
        (storeMap['rate_updated_at'] as String?) ?? '',
      )?.toLocal();

      // Política de tasa de cambio:
      // - Si el Admin fijó tasa manual (`remoteIsManual == true`), todos la adoptan.
      // - En modo BCV automático (`remoteIsManual == false`), nunca retrocedemos a una
      //   tasa vieja o al valor por defecto de 60 Bs. sin `rate_updated_at`: solo
      //   adoptamos la remota si tiene fecha más reciente que la local.
      double nextRateBs = localSettings.exchangeRateBs;
      DateTime? nextRateUpdatedAt = localSettings.rateUpdatedAt;
      if (remoteIsManual) {
        if (remoteRate != null && remoteRate > 0) {
          nextRateBs = remoteRate;
          nextRateUpdatedAt = remoteRateUpdatedAt ?? nextRateUpdatedAt;
        }
      } else if (remoteRate != null &&
          remoteRate > 0 &&
          remoteRateUpdatedAt != null &&
          (localSettings.rateUpdatedAt == null ||
              remoteRateUpdatedAt.isAfter(localSettings.rateUpdatedAt!))) {
        nextRateBs = remoteRate;
        nextRateUpdatedAt = remoteRateUpdatedAt;
      }

      // Nota: `themePreference` y `floatingBubbleEnabled` son personales por teléfono
      // y NO se sobrescriben al sincronizar el local.
      updatedSettings = localSettings.copyWith(
        baseRefill20LUsd:
            (storeMap['base_refill_20l_usd'] as num?)?.toDouble() ??
            localSettings.baseRefill20LUsd,
        bottle1LBs:
            (storeMap['bottle_1l_bs'] as num?)?.toDouble() ??
            localSettings.bottle1LBs,
        jugWithRefill20LBs:
            (storeMap['jug_with_refill_20l_bs'] as num?)?.toDouble() ??
            localSettings.jugWithRefill20LBs,
        jugOnly20LBs:
            (storeMap['jug_only_20l_bs'] as num?)?.toDouble() ??
            localSettings.jugOnly20LBs,
        exchangeRateBs: nextRateBs,
        isManualRateOverride: remoteIsManual,
        rateUpdatedAt: nextRateUpdatedAt,
        roundingEnabled:
            (storeMap['rounding_enabled'] as bool?) ??
            localSettings.roundingEnabled,
        roundingMultiple:
            (storeMap['rounding_multiple'] as num?)?.toInt() ??
            localSettings.roundingMultiple,
        debtRatePolicy: DebtRatePolicyX.fromCode(
          storeMap['debt_rate_policy'] as String?,
        ),
        cashToleranceEnabled:
            (storeMap['cash_tolerance_enabled'] as bool?) ??
            localSettings.cashToleranceEnabled,
        cashToleranceBs:
            (storeMap['cash_tolerance_bs'] as num?)?.toDouble() ??
            localSettings.cashToleranceBs,
        bottleRinseWasteMl:
            (storeMap['bottle_rinse_waste_ml'] as num?)?.toInt() ??
            localSettings.bottleRinseWasteMl,
        filtrationYieldPercent:
            (storeMap['filtration_yield_percent'] as num?)?.toInt() ??
            localSettings.filtrationYieldPercent,
        pagoMovilBankCode:
            (storeMap['pago_movil_bank_code'] as String?) ??
            localSettings.pagoMovilBankCode,
        pagoMovilPhone:
            (storeMap['pago_movil_phone'] as String?) ??
            localSettings.pagoMovilPhone,
        pagoMovilDocType:
            (storeMap['pago_movil_doc_type'] as String?) ??
            localSettings.pagoMovilDocType,
        pagoMovilIdNumber:
            (storeMap['pago_movil_id_number'] as String?) ??
            localSettings.pagoMovilIdNumber,
        pagoMovilQrPath: clearLocalQr ? null : qrLocalPath,
        clearQrPath: clearLocalQr,
        updatedAt: DateTime.now(),
      );
    }

    final tanks = <TankEntity>[];
    final rawTanks = pullResp['tanks'];
    if (rawTanks is List && !protectUnsyncedAdminLocalState) {
      final localTanksList = await repository.getTanks();
      final localTanksById = {for (final t in localTanksList) t.id: t};
      for (final r in rawTanks.whereType<Map<String, dynamic>>()) {
        final tankId = TankId.fromCode(r['id'] as String?);
        final localTank = localTanksById[tankId];
        // La calibración fotográfica depende de la cámara de cada teléfono;
        // nunca la borramos con `null` remoto.
        tanks.add(
          TankEntity(
            id: tankId,
            usableCapacityLiters:
                (r['usable_capacity_liters'] as num?)?.toDouble() ?? 1000.0,
            currentLiters: (r['current_liters'] as num?)?.toDouble() ?? 0.0,
            lowAlertPercent: (r['low_alert_percent'] as num?)?.toInt() ?? 10,
            calibRMin:
                localTank?.calibRMin ?? (r['calib_r_min'] as num?)?.toDouble(),
            calibRMax:
                localTank?.calibRMax ?? (r['calib_r_max'] as num?)?.toDouble(),
            updatedAt:
                DateTime.tryParse((r['updated_at'] as String?) ?? '')
                    ?.toLocal() ??
                DateTime.now(),
          ),
        );
      }
    }

    final tankLogs = <TankLog>[];
    final rawLogs = pullResp['tank_logs'];
    if (rawLogs is List) {
      for (final r in rawLogs.whereType<Map<String, dynamic>>()) {
        tankLogs.add(
          TankLog(
            id: r['id'] as String,
            tankId: TankId.fromCode(r['tank_id'] as String?),
            movementType: TankMovementType.fromCode(
              r['movement_type'] as String?,
            ),
            deltaLiters: (r['delta_liters'] as num?)?.toDouble() ?? 0.0,
            wasteLiters: (r['waste_liters'] as num?)?.toDouble() ?? 0.0,
            resultingLiters:
                (r['resulting_liters'] as num?)?.toDouble() ?? 0.0,
            referenceOrderId: r['reference_order_id'] as String?,
            notes: (r['notes'] as String?) ?? '',
            createdAt:
                DateTime.tryParse(
                  (r['client_created_at'] as String?) ??
                      (r['server_received_at'] as String?) ??
                      '',
                )?.toLocal() ??
                DateTime.now(),
          ),
        );
      }
      totalPulled += tankLogs.length;
    }

    final customers = <Customer>[];
    final rawCustomers = pullResp['customers'];
    if (rawCustomers is List) {
      for (final r in rawCustomers.whereType<Map<String, dynamic>>()) {
        if (r['deleted_at'] != null) continue;
        customers.add(
          Customer(
            id: r['id'] as String,
            name: (r['name'] as String?) ?? 'Cliente',
            phone: (r['phone'] as String?) ?? '',
            notes: (r['notes'] as String?) ?? '',
            createdAt:
                DateTime.tryParse((r['created_at'] as String?) ?? '')
                    ?.toLocal() ??
                DateTime.now(),
            updatedAt:
                DateTime.tryParse((r['updated_at'] as String?) ?? '')
                    ?.toLocal() ??
                DateTime.now(),
          ),
        );
      }
      totalPulled += customers.length;
    }

    final orders = <SaleOrder>[];
    final rawOrders = pullResp['orders'];
    if (rawOrders is List) {
      for (final r in rawOrders.whereType<Map<String, dynamic>>()) {
        orders.add(
          SaleOrder(
            id: r['id'] as String,
            customerId: r['customer_id'] as String?,
            exchangeRateUsed:
                (r['exchange_rate_used'] as num?)?.toDouble() ?? 60.0,
            totalChargedBs:
                (r['total_charged_bs'] as num?)?.toDouble() ?? 0.0,
            settledDebtAmountBs:
                (r['settled_debt_amount_bs'] as num?)?.toDouble() ?? 0.0,
            notes: (r['notes'] as String?) ?? '',
            createdAt:
                DateTime.tryParse(
                  (r['client_created_at'] as String?) ??
                      (r['server_received_at'] as String?) ??
                      '',
                )?.toLocal() ??
                DateTime.now(),
            updatedAt:
                DateTime.tryParse((r['updated_at'] as String?) ?? '')
                    ?.toLocal() ??
                DateTime.now(),
          ),
        );
      }
      totalPulled += orders.length;
    }

    final items = <OrderItem>[];
    final deletedItemIds = <String>[];
    final rawItems = pullResp['order_items'];
    if (rawItems is List) {
      for (final r in rawItems.whereType<Map<String, dynamic>>()) {
        final itemId = r['id'] as String;
        if (r['deleted_at'] != null) {
          deletedItemIds.add(itemId);
          continue;
        }
        String? localPhotoPath;
        final remotePhotoObj = r['photo_object_path'] as String?;
        final isDelivered = (r['is_delivered'] as bool?) ?? true;
        if (!isDelivered && remotePhotoObj != null && remotePhotoObj.isNotEmpty) {
          localPhotoPath = await _ensureLocalCustodyPhotoCached(
            session,
            itemId,
            remotePhotoObj,
          );
        }

        items.add(
          OrderItem(
            id: itemId,
            orderId: r['order_id'] as String,
            customerId: r['customer_id'] as String?,
            product: ProductTypeX.fromCode((r['product_code'] as String?) ?? ''),
            quantity: (r['quantity'] as num?)?.toInt() ?? 1,
            status: OrderItemStatusX.fromCode(r['status'] as String?),
            unitPriceBs: (r['unit_price_bs'] as num?)?.toDouble() ?? 0.0,
            unitPriceUsd: (r['unit_price_usd'] as num?)?.toDouble(),
            exchangeRateAtSale:
                (r['exchange_rate_at_sale'] as num?)?.toDouble() ?? 60.0,
            isPaid: (r['is_paid'] as bool?) ?? true,
            isDelivered: isDelivered,
            jugIsFilled: r['jug_is_filled'] as bool?,
            photoPath: localPhotoPath,
            createdAt:
                DateTime.tryParse(
                  (r['client_created_at'] as String?) ??
                      (r['server_received_at'] as String?) ??
                      '',
                )?.toLocal() ??
                DateTime.now(),
            updatedAt:
                DateTime.tryParse((r['updated_at'] as String?) ?? '')
                    ?.toLocal() ??
                DateTime.now(),
            paidAt: r['paid_at'] != null
                ? DateTime.tryParse(r['paid_at'] as String)?.toLocal()
                : null,
            deliveredAt: r['delivered_at'] != null
                ? DateTime.tryParse(r['delivered_at'] as String)?.toLocal()
                : null,
          ),
        );
      }
      totalPulled += items.length + deletedItemIds.length;
    }

    final payments = <OrderPayment>[];
    final rawPayments = pullResp['order_payments'];
    if (rawPayments is List) {
      for (final r in rawPayments.whereType<Map<String, dynamic>>()) {
        payments.add(
          OrderPayment(
            id: r['id'] as String,
            orderId: r['order_id'] as String,
            method: PaymentMethodX.fromCode(r['method'] as String?),
            expectedBs: (r['expected_bs'] as num?)?.toDouble() ?? 0.0,
            receivedBs: (r['received_bs'] as num?)?.toDouble() ?? 0.0,
            receivedUsd: (r['received_usd'] as num?)?.toDouble(),
            exchangeRateUsed:
                (r['exchange_rate_used'] as num?)?.toDouble() ?? 60.0,
            createdAt:
                DateTime.tryParse(
                  (r['client_created_at'] as String?) ??
                      (r['server_received_at'] as String?) ??
                      '',
                )?.toLocal() ??
                DateTime.now(),
          ),
        );
      }
      totalPulled += payments.length;
    }

    await repository.applyCloudPullSnapshot(
      settings: updatedSettings,
      tanks: tanks,
      tankLogs: tankLogs,
      customers: customers,
      orders: orders,
      items: items,
      deletedItemIds: deletedItemIds,
      payments: payments,
    );

    return totalPulled;
  }

  Future<String?> _ensureLocalCustodyPhotoCached(
    CloudSession session,
    String itemId,
    String objectPath,
  ) async {
    try {
      final docDir = await getApplicationDocumentsDirectory();
      final photosDir = Directory(p.join(docDir.path, 'custody_photos'));
      if (!await photosDir.exists()) {
        await photosDir.create(recursive: true);
      }
      final file = File(p.join(photosDir.path, 'cloud_$itemId.jpg'));
      if (await file.exists()) return file.path;

      final bytes = await cloudClient.downloadStorageBytes(
        session: session,
        bucket: 'custody_photos',
        objectPath: objectPath,
      );
      if (bytes == null || bytes.isEmpty) return null;
      await file.writeAsBytes(bytes, flush: true);
      return file.path;
    } catch (_) {
      return null;
    }
  }

  Future<String?> _ensureLocalQrCached(
    CloudSession session,
    String objectPath,
  ) async {
    try {
      final docDir = await getApplicationDocumentsDirectory();
      final qrDir = Directory(p.join(docDir.path, 'pago_movil'));
      if (!await qrDir.exists()) {
        await qrDir.create(recursive: true);
      }
      final bytes = await cloudClient.downloadStorageBytes(
        session: session,
        bucket: 'pago_movil_qr',
        objectPath: objectPath,
      );
      if (bytes == null || bytes.isEmpty) return null;

      // Nombre basado en hash del contenido para evitar caché obsoleta de Image.file
      var hash = 2166136261;
      for (final b in bytes) {
        hash = ((hash ^ b) * 16777619) & 0xFFFFFFFF;
      }
      final fileName = 'cloud_qr_${hash.toRadixString(16)}.png';
      final file = File(p.join(qrDir.path, fileName));
      if (!await file.exists()) {
        await file.writeAsBytes(bytes, flush: true);
        // Limpiar versiones antiguas `cloud_qr*.png`
        await for (final entity in qrDir.list()) {
          if (entity is File) {
            final name = p.basename(entity.path);
            if (name.startsWith('cloud_qr') && name != fileName) {
              try {
                await entity.delete();
              } catch (_) {}
            }
          }
        }
      }
      return file.path;
    } catch (_) {
      return null;
    }
  }
}
