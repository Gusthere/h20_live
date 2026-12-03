import '../models/app_settings.dart';
import '../models/cloud_sync.dart';
import '../models/customer.dart';
import '../models/order.dart';
import '../models/tank.dart';
import '../models/tank_levels.dart';

/// Contrato de persistencia local-first.
///
/// En Fase 1 se respalda en SQLite local (UUIDs + created_at/updated_at).
/// En Fase 2 permitirá acoplar sincronización con Supabase sin tocar la UI.
abstract class AppRepository {
  Future<void> init();

  // Configuración y Tanques
  Future<AppSettings> getSettings();
  Future<void> saveSettings(AppSettings settings);

  Future<TankLevels> getTankLevels();
  Future<void> saveTankLevels(TankLevels levels);

  // Inventario híbrido de doble tanque e historial (v6)
  Future<List<TankEntity>> getTanks();
  Future<void> saveTank(TankEntity tank);
  Future<List<TankLog>> getTankLogs({int limit = 100});
  Future<void> addTankLog(TankLog log);
  Future<void> saveTankUpdatesWithLogs({
    required List<TankEntity> tanks,
    required List<TankLog> logs,
  });

  // Clientes
  Future<List<Customer>> getCustomers();
  Future<void> upsertCustomer(Customer customer);

  /// Fusiona [sourceCustomerId] dentro de [targetCustomerId],
  /// transfiriendo todas sus órdenes e ítems y eliminando el perfil duplicado.
  Future<void> mergeCustomers({
    required String sourceCustomerId,
    required String targetCustomerId,
  });

  // Órdenes, Ítems y Pagos
  Future<List<SaleOrder>> getOrders();
  Future<List<OrderItem>> getOrderItems();
  Future<List<OrderPayment>> getOrderPayments();

  /// Registra una nueva orden junto con sus ítems, pagos y (opcionalmente)
  /// liquida ítems de deuda previa anexados en un checkout unificado.
  Future<void> saveSaleTransaction({
    required SaleOrder order,
    required List<OrderItem> items,
    required List<OrderPayment> payments,
    List<String> settledDebtItemIds = const [],
    DateTime? settledAt,
  });

  Future<void> updateOrderItem(OrderItem item);

  /// Inserta un nuevo ítem (por ejemplo al dividir/reagrupar o hacer entrega parcial).
  Future<void> insertOrderItem(OrderItem item);

  /// Elimina un ítem por error (y su orden padre si queda sin ítems ni pagos).
  Future<void> deleteOrderItem(String itemId);

  /// Registra un pago independiente al liquidar un fiado desde Pendientes/Dashboard.
  Future<void> settleDebtItem({
    required OrderItem updatedItem,
    required SaleOrder settlementOrder,
    required OrderPayment payment,
  });

  // Sesión de nube y cola offline-first (Fase 2 / SQLite v7)
  Future<CloudSession?> getCloudSession();
  Future<void> saveCloudSession(CloudSession session);
  Future<void> clearCloudSession();

  Future<List<SyncOutboxEvent>> getOutboxEvents();
  Future<void> enqueueOutboxEvent(SyncOutboxEvent event);
  Future<void> enqueueOutboxEvents(List<SyncOutboxEvent> events);
  Future<void> deleteOutboxEvents(List<String> ids);
  Future<void> markOutboxError(String id, String error);

  /// Aplica en una transacción los cambios incrementales descargados desde Supabase.
  Future<void> applyCloudPullSnapshot({
    AppSettings? settings,
    List<TankEntity> tanks = const [],
    List<TankLog> tankLogs = const [],
    List<Customer> customers = const [],
    List<SaleOrder> orders = const [],
    List<OrderItem> items = const [],
    List<String> deletedItemIds = const [],
    List<OrderPayment> payments = const [],
  });

  /// Purga todos los datos comerciales locales del local (clientes, ventas,
  /// pendientes, historial, tanques y configuración del negocio), conservando
  /// opcionalmente las preferencias personales del teléfono (tema, burbuja, onboarding).
  Future<void> wipeLocalStoreData({bool keepDevicePreferences = true});
}
