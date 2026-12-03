import '../models/app_settings.dart';
import '../models/cloud_sync.dart';
import '../models/customer.dart';
import '../models/order.dart';
import '../models/tank.dart';
import '../models/tank_levels.dart';
import 'app_repository.dart';

/// Repositorio en memoria útil para pruebas unitarias y de widgets.
class InMemoryAppRepository implements AppRepository {
  InMemoryAppRepository({
    AppSettings? initialSettings,
    TankLevels? initialTanks,
  }) : _settings = initialSettings ?? AppSettings(updatedAt: DateTime.now()),
       _tanks = initialTanks ?? TankLevels(updatedAt: DateTime.now()) {
    final now = DateTime.now();
    _tankEntities[TankId.rawWater] = TankEntity(
      id: TankId.rawWater,
      usableCapacityLiters: 1000.0,
      currentLiters: (_tanks.rawWaterPercent / 100.0) * 1000.0,
      lowAlertPercent: 10,
      updatedAt: now,
    );
    _tankEntities[TankId.filteredWater] = TankEntity(
      id: TankId.filteredWater,
      usableCapacityLiters: 1000.0,
      currentLiters: (_tanks.filteredWaterPercent / 100.0) * 1000.0,
      lowAlertPercent: 10,
      updatedAt: now,
    );
  }

  AppSettings _settings;
  TankLevels _tanks;
  final Map<TankId, TankEntity> _tankEntities = {};
  final List<TankLog> _tankLogs = [];
  final Map<String, Customer> _customers = {};
  final Map<String, SaleOrder> _orders = {};
  final Map<String, OrderItem> _items = {};
  final Map<String, OrderPayment> _payments = {};
  CloudSession? _cloudSession;
  final Map<String, SyncOutboxEvent> _outbox = {};

  @override
  Future<void> init() async {}

  @override
  Future<AppSettings> getSettings() async => _settings;

  @override
  Future<void> saveSettings(AppSettings settings) async {
    _settings = settings;
  }

  @override
  Future<TankLevels> getTankLevels() async => _tanks;

  @override
  Future<void> saveTankLevels(TankLevels levels) async {
    _tanks = levels;
  }

  @override
  Future<List<TankEntity>> getTanks() async => _tankEntities.values.toList();

  @override
  Future<void> saveTank(TankEntity tank) async {
    _tankEntities[tank.id] = tank;
  }

  @override
  Future<List<TankLog>> getTankLogs({int limit = 100}) async {
    final sorted = List<TankLog>.of(_tankLogs)
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return sorted.take(limit).toList();
  }

  @override
  Future<void> addTankLog(TankLog log) async {
    _tankLogs.add(log);
  }

  @override
  Future<void> saveTankUpdatesWithLogs({
    required List<TankEntity> tanks,
    required List<TankLog> logs,
  }) async {
    for (final t in tanks) {
      _tankEntities[t.id] = t;
    }
    _tankLogs.addAll(logs);
  }

  @override
  Future<List<Customer>> getCustomers() async {
    final list = _customers.values.toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return list;
  }

  @override
  Future<void> upsertCustomer(Customer customer) async {
    _customers[customer.id] = customer;
  }

  @override
  Future<void> mergeCustomers({
    required String sourceCustomerId,
    required String targetCustomerId,
  }) async {
    if (sourceCustomerId == targetCustomerId) return;
    final now = DateTime.now();
    for (final entry in _orders.entries.toList()) {
      if (entry.value.customerId == sourceCustomerId) {
        final o = entry.value;
        _orders[entry.key] = SaleOrder(
          id: o.id,
          customerId: targetCustomerId,
          exchangeRateUsed: o.exchangeRateUsed,
          totalChargedBs: o.totalChargedBs,
          settledDebtAmountBs: o.settledDebtAmountBs,
          notes: o.notes,
          createdAt: o.createdAt,
          updatedAt: now,
        );
      }
    }
    for (final entry in _items.entries.toList()) {
      if (entry.value.customerId == sourceCustomerId) {
        _items[entry.key] = entry.value.copyWith(
          customerId: targetCustomerId,
          updatedAt: now,
        );
      }
    }
    _customers.remove(sourceCustomerId);
  }

  @override
  Future<List<SaleOrder>> getOrders() async {
    final list = _orders.values.toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  @override
  Future<List<OrderItem>> getOrderItems() async {
    final list = _items.values.toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  @override
  Future<List<OrderPayment>> getOrderPayments() async {
    final list = _payments.values.toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  @override
  Future<void> saveSaleTransaction({
    required SaleOrder order,
    required List<OrderItem> items,
    required List<OrderPayment> payments,
    List<String> settledDebtItemIds = const [],
    DateTime? settledAt,
  }) async {
    _orders[order.id] = order;
    for (final item in items) {
      _items[item.id] = item;
    }
    for (final payment in payments) {
      _payments[payment.id] = payment;
    }
    final ts = settledAt ?? DateTime.now();
    for (final debtId in settledDebtItemIds) {
      final existing = _items[debtId];
      if (existing != null) {
        _items[debtId] = existing.copyWith(
          isPaid: true,
          paidAt: ts,
          updatedAt: ts,
        );
      }
    }
  }

  @override
  Future<void> updateOrderItem(OrderItem item) async {
    _items[item.id] = item;
  }

  @override
  Future<void> insertOrderItem(OrderItem item) async {
    _items[item.id] = item;
  }

  @override
  Future<void> deleteOrderItem(String itemId) async {
    final removed = _items.remove(itemId);
    if (removed != null) {
      final hasMoreItems = _items.values.any((i) => i.orderId == removed.orderId);
      final hasPayments = _payments.values.any((p) => p.orderId == removed.orderId);
      if (!hasMoreItems && !hasPayments) {
        _orders.remove(removed.orderId);
      }
    }
  }

  @override
  Future<void> settleDebtItem({
    required OrderItem updatedItem,
    required SaleOrder settlementOrder,
    required OrderPayment payment,
  }) async {
    _items[updatedItem.id] = updatedItem;
    _orders[settlementOrder.id] = settlementOrder;
    _payments[payment.id] = payment;
  }

  @override
  Future<CloudSession?> getCloudSession() async => _cloudSession;

  @override
  Future<void> saveCloudSession(CloudSession session) async {
    _cloudSession = session;
  }

  @override
  Future<void> clearCloudSession() async {
    _cloudSession = null;
    _outbox.clear();
  }

  @override
  Future<List<SyncOutboxEvent>> getOutboxEvents() async {
    final list = _outbox.values.toList()
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return list;
  }

  @override
  Future<void> enqueueOutboxEvent(SyncOutboxEvent event) async {
    _outbox[event.id] = event;
  }

  @override
  Future<void> enqueueOutboxEvents(List<SyncOutboxEvent> events) async {
    for (final e in events) {
      _outbox[e.id] = e;
    }
  }

  @override
  Future<void> deleteOutboxEvents(List<String> ids) async {
    for (final id in ids) {
      _outbox.remove(id);
    }
  }

  @override
  Future<void> markOutboxError(String id, String error) async {
    final existing = _outbox[id];
    if (existing == null) return;
    _outbox[id] = SyncOutboxEvent(
      id: existing.id,
      eventType: existing.eventType,
      payload: existing.payload,
      createdAt: existing.createdAt,
      attempts: existing.attempts + 1,
      lastError: error,
    );
  }

  @override
  Future<void> applyCloudPullSnapshot({
    AppSettings? settings,
    List<TankEntity> tanks = const [],
    List<TankLog> tankLogs = const [],
    List<Customer> customers = const [],
    List<SaleOrder> orders = const [],
    List<OrderItem> items = const [],
    List<String> deletedItemIds = const [],
    List<OrderPayment> payments = const [],
  }) async {
    if (settings != null) _settings = settings;
    for (final t in tanks) {
      _tankEntities[t.id] = t;
    }
    for (final log in tankLogs) {
      if (!_tankLogs.any((l) => l.id == log.id)) {
        _tankLogs.add(log);
      }
    }
    for (final c in customers) {
      _customers[c.id] = c;
    }
    for (final o in orders) {
      _orders[o.id] = o;
    }
    for (final i in items) {
      _items[i.id] = i;
    }
    for (final id in deletedItemIds) {
      _items.remove(id);
    }
    for (final p in payments) {
      _payments[p.id] = p;
    }
  }

  @override
  Future<void> wipeLocalStoreData({bool keepDevicePreferences = true}) async {
    final now = DateTime.now();
    _settings = AppSettings(
      themePreference: keepDevicePreferences
          ? _settings.themePreference
          : AppThemePreference.system,
      floatingBubbleEnabled: keepDevicePreferences
          ? _settings.floatingBubbleEnabled
          : false,
      hasSeenOnboarding: keepDevicePreferences
          ? _settings.hasSeenOnboarding
          : false,
      lastSeenGuideVersion: keepDevicePreferences
          ? _settings.lastSeenGuideVersion
          : null,
      updatedAt: now,
    );
    _tankEntities[TankId.rawWater] = TankEntity(
      id: TankId.rawWater,
      usableCapacityLiters: 1000.0,
      currentLiters: 800.0,
      lowAlertPercent: 10,
      updatedAt: now,
    );
    _tankEntities[TankId.filteredWater] = TankEntity(
      id: TankId.filteredWater,
      usableCapacityLiters: 1000.0,
      currentLiters: 800.0,
      lowAlertPercent: 10,
      updatedAt: now,
    );
    _tanks = TankLevels(
      rawWaterPercent: 80,
      filteredWaterPercent: 80,
      updatedAt: now,
    );
    _tankLogs.clear();
    _customers.clear();
    _orders.clear();
    _items.clear();
    _payments.clear();
    _outbox.clear();
  }
}
