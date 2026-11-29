import '../models/app_settings.dart';
import '../models/customer.dart';
import '../models/order.dart';
import '../models/tank_levels.dart';
import 'app_repository.dart';

/// Repositorio en memoria útil para pruebas unitarias y de widgets.
class InMemoryAppRepository implements AppRepository {
  InMemoryAppRepository({
    AppSettings? initialSettings,
    TankLevels? initialTanks,
  }) : _settings = initialSettings ?? AppSettings(updatedAt: DateTime.now()),
       _tanks = initialTanks ?? TankLevels(updatedAt: DateTime.now());

  AppSettings _settings;
  TankLevels _tanks;
  final Map<String, Customer> _customers = {};
  final Map<String, SaleOrder> _orders = {};
  final Map<String, OrderItem> _items = {};
  final Map<String, OrderPayment> _payments = {};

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
  Future<void> settleDebtItem({
    required OrderItem updatedItem,
    required SaleOrder settlementOrder,
    required OrderPayment payment,
  }) async {
    _items[updatedItem.id] = updatedItem;
    _orders[settlementOrder.id] = settlementOrder;
    _payments[payment.id] = payment;
  }
}
