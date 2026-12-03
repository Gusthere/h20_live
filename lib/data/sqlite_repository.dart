import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../models/app_settings.dart';
import '../models/cloud_sync.dart';
import '../models/customer.dart';
import '../models/order.dart';
import '../models/tank.dart';
import '../models/tank_levels.dart';
import 'app_repository.dart';

/// Implementación local-first en SQLite preparada para sincronización futura
/// (UUIDs como claves primarias y marcas `created_at` / `updated_at`).
class SqliteAppRepository implements AppRepository {
  static const _dbName = 'h2o_live.db';
  static const _dbVersion = 9;

  Database? _db;

  Database get _database {
    final db = _db;
    if (db == null) {
      throw StateError('SqliteAppRepository.init() debe llamarse antes de usarlo.');
    }
    return db;
  }

  @override
  Future<void> init() async {
    if (_db != null) return;
    final dbDir = await getDatabasesPath();
    final dbPath = p.join(dbDir, _dbName);
    _db = await openDatabase(
      dbPath,
      version: _dbVersion,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE settings (
            id TEXT PRIMARY KEY,
            base_refill_20l_usd REAL NOT NULL,
            bottle_1l_bs REAL NOT NULL,
            jug_with_refill_20l_bs REAL NOT NULL,
            jug_only_20l_bs REAL NOT NULL,
            exchange_rate_bs REAL NOT NULL,
            is_manual_rate_override INTEGER NOT NULL,
            rate_updated_at TEXT,
            rounding_enabled INTEGER NOT NULL,
            rounding_multiple INTEGER NOT NULL,
            debt_rate_policy TEXT NOT NULL,
            cash_tolerance_enabled INTEGER NOT NULL DEFAULT 1,
            cash_tolerance_bs REAL NOT NULL,
            bottle_rinse_waste_ml INTEGER NOT NULL DEFAULT 500,
            filtration_yield_percent INTEGER NOT NULL DEFAULT 50,
            floating_bubble_enabled INTEGER NOT NULL DEFAULT 0,
            has_seen_onboarding INTEGER NOT NULL DEFAULT 0,
            last_seen_guide_version TEXT,
            pago_movil_bank_code TEXT NOT NULL,
            pago_movil_phone TEXT NOT NULL,
            pago_movil_doc_type TEXT NOT NULL,
            pago_movil_id_number TEXT NOT NULL,
            pago_movil_qr_path TEXT,
            theme_mode TEXT NOT NULL DEFAULT 'system',
            updated_at TEXT NOT NULL
          )
        ''');

        await db.execute('''
          CREATE TABLE tank_levels (
            id TEXT PRIMARY KEY,
            raw_water_percent INTEGER NOT NULL,
            filtered_water_percent INTEGER NOT NULL,
            updated_at TEXT NOT NULL
          )
        ''');

        await db.execute('''
          CREATE TABLE tanks (
            id TEXT PRIMARY KEY,
            name TEXT NOT NULL,
            usable_capacity_liters REAL NOT NULL,
            current_liters REAL NOT NULL,
            low_alert_percent INTEGER NOT NULL DEFAULT 10,
            calib_r_min REAL,
            calib_r_max REAL,
            updated_at TEXT NOT NULL
          )
        ''');

        await db.execute('''
          CREATE TABLE tank_logs (
            id TEXT PRIMARY KEY,
            tank_id TEXT NOT NULL,
            movement_type TEXT NOT NULL,
            delta_liters REAL NOT NULL,
            waste_liters REAL NOT NULL DEFAULT 0,
            resulting_liters REAL NOT NULL,
            reference_order_id TEXT,
            notes TEXT NOT NULL DEFAULT '',
            created_at TEXT NOT NULL
          )
        ''');
        await db.execute(
          'CREATE INDEX idx_tank_logs_created ON tank_logs(created_at DESC)',
        );

        await db.execute('''
          CREATE TABLE customers (
            id TEXT PRIMARY KEY,
            name TEXT NOT NULL,
            phone TEXT NOT NULL,
            notes TEXT NOT NULL,
            created_at TEXT NOT NULL,
            updated_at TEXT NOT NULL
          )
        ''');

        await db.execute('''
          CREATE TABLE orders (
            id TEXT PRIMARY KEY,
            customer_id TEXT,
            exchange_rate_used REAL NOT NULL,
            total_charged_bs REAL NOT NULL,
            settled_debt_amount_bs REAL NOT NULL,
            notes TEXT NOT NULL,
            created_at TEXT NOT NULL,
            updated_at TEXT NOT NULL
          )
        ''');

        await db.execute('''
          CREATE TABLE order_items (
            id TEXT PRIMARY KEY,
            order_id TEXT NOT NULL,
            customer_id TEXT,
            product_code TEXT NOT NULL,
            quantity INTEGER NOT NULL,
            status TEXT NOT NULL,
            unit_price_bs REAL NOT NULL,
            unit_price_usd REAL,
            exchange_rate_at_sale REAL NOT NULL,
            is_paid INTEGER NOT NULL,
            is_delivered INTEGER NOT NULL,
            jug_is_filled INTEGER,
            photo_path TEXT,
            created_at TEXT NOT NULL,
            updated_at TEXT NOT NULL,
            paid_at TEXT,
            delivered_at TEXT
          )
        ''');

        await db.execute('''
          CREATE TABLE order_payments (
            id TEXT PRIMARY KEY,
            order_id TEXT NOT NULL,
            method TEXT NOT NULL,
            expected_bs REAL NOT NULL,
            received_bs REAL NOT NULL,
            received_usd REAL,
            exchange_rate_used REAL NOT NULL,
            created_at TEXT NOT NULL
          )
        ''');

        await db.execute(
          'CREATE INDEX idx_order_items_customer ON order_items(customer_id)',
        );
        await db.execute(
          'CREATE INDEX idx_order_items_pending ON order_items(is_paid, is_delivered)',
        );
        await db.execute(
          'CREATE INDEX idx_orders_created ON orders(created_at)',
        );

        await db.execute('''
          CREATE TABLE cloud_session (
            id INTEGER PRIMARY KEY,
            supabase_url TEXT NOT NULL DEFAULT '',
            supabase_anon_key TEXT NOT NULL DEFAULT '',
            user_id TEXT,
            email TEXT,
            username TEXT,
            display_name TEXT,
            access_token TEXT,
            refresh_token TEXT,
            token_expires_at TEXT,
            store_id TEXT,
            store_name TEXT,
            role TEXT NOT NULL DEFAULT 'operator',
            allow_operator_delete_debt INTEGER NOT NULL DEFAULT 0,
            last_pulled_at TEXT,
            initial_upload_done INTEGER NOT NULL DEFAULT 0,
            updated_at TEXT NOT NULL
          )
        ''');

        await db.execute('''
          CREATE TABLE sync_outbox (
            id TEXT PRIMARY KEY,
            event_type TEXT NOT NULL,
            payload_json TEXT NOT NULL,
            created_at TEXT NOT NULL,
            attempts INTEGER NOT NULL DEFAULT 0,
            last_error TEXT
          )
        ''');
        await db.execute(
          'CREATE INDEX idx_sync_outbox_created ON sync_outbox(created_at ASC)',
        );
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await db.execute(
            "ALTER TABLE settings ADD COLUMN pago_movil_bank_code TEXT NOT NULL DEFAULT ''",
          );
          await db.execute(
            "ALTER TABLE settings ADD COLUMN pago_movil_doc_type TEXT NOT NULL DEFAULT ''",
          );
          await db.execute(
            "ALTER TABLE settings ADD COLUMN pago_movil_id_number TEXT NOT NULL DEFAULT ''",
          );
        }
        if (oldVersion < 3) {
          await db.execute(
            "ALTER TABLE settings ADD COLUMN theme_mode TEXT NOT NULL DEFAULT 'system'",
          );
        }
        if (oldVersion < 4) {
          // Recrea la tabla settings para eliminar las columnas NOT NULL obsoletas
          // de v1 (pago_movil_bank, pago_movil_id) que bloqueaban saveSettings().
          await db.execute('''
            CREATE TABLE settings_v4 (
              id TEXT PRIMARY KEY,
              base_refill_20l_usd REAL NOT NULL,
              bottle_1l_bs REAL NOT NULL,
              jug_with_refill_20l_bs REAL NOT NULL,
              jug_only_20l_bs REAL NOT NULL,
              exchange_rate_bs REAL NOT NULL,
              is_manual_rate_override INTEGER NOT NULL,
              rate_updated_at TEXT,
              rounding_enabled INTEGER NOT NULL,
              rounding_multiple INTEGER NOT NULL,
              debt_rate_policy TEXT NOT NULL,
              cash_tolerance_bs REAL NOT NULL,
              pago_movil_bank_code TEXT NOT NULL,
              pago_movil_phone TEXT NOT NULL,
              pago_movil_doc_type TEXT NOT NULL,
              pago_movil_id_number TEXT NOT NULL,
              pago_movil_qr_path TEXT,
              theme_mode TEXT NOT NULL DEFAULT 'system',
              updated_at TEXT NOT NULL
            )
          ''');
          await db.execute('''
            INSERT INTO settings_v4 (
              id, base_refill_20l_usd, bottle_1l_bs, jug_with_refill_20l_bs,
              jug_only_20l_bs, exchange_rate_bs, is_manual_rate_override,
              rate_updated_at, rounding_enabled, rounding_multiple,
              debt_rate_policy, cash_tolerance_bs, pago_movil_bank_code,
              pago_movil_phone, pago_movil_doc_type, pago_movil_id_number,
              pago_movil_qr_path, theme_mode, updated_at
            )
            SELECT
              id, base_refill_20l_usd, bottle_1l_bs, jug_with_refill_20l_bs,
              jug_only_20l_bs, exchange_rate_bs, is_manual_rate_override,
              rate_updated_at, rounding_enabled, rounding_multiple,
              debt_rate_policy, cash_tolerance_bs, pago_movil_bank_code,
              pago_movil_phone, pago_movil_doc_type, pago_movil_id_number,
              pago_movil_qr_path, theme_mode, updated_at
            FROM settings
          ''');
          await db.execute('DROP TABLE settings');
          await db.execute('ALTER TABLE settings_v4 RENAME TO settings');
        }
        if (oldVersion < 5) {
          await db.execute(
            'ALTER TABLE settings ADD COLUMN cash_tolerance_enabled INTEGER NOT NULL DEFAULT 1',
          );
          await db.execute(
            'ALTER TABLE settings ADD COLUMN floating_bubble_enabled INTEGER NOT NULL DEFAULT 0',
          );
        }
        if (oldVersion < 6) {
          await db.execute(
            'ALTER TABLE settings ADD COLUMN bottle_rinse_waste_ml INTEGER NOT NULL DEFAULT 500',
          );
          await db.execute('''
            CREATE TABLE IF NOT EXISTS tanks (
              id TEXT PRIMARY KEY,
              name TEXT NOT NULL,
              usable_capacity_liters REAL NOT NULL,
              current_liters REAL NOT NULL,
              low_alert_percent INTEGER NOT NULL DEFAULT 10,
              calib_r_min REAL,
              calib_r_max REAL,
              updated_at TEXT NOT NULL
            )
          ''');
          await db.execute('''
            CREATE TABLE IF NOT EXISTS tank_logs (
              id TEXT PRIMARY KEY,
              tank_id TEXT NOT NULL,
              movement_type TEXT NOT NULL,
              delta_liters REAL NOT NULL,
              waste_liters REAL NOT NULL DEFAULT 0,
              resulting_liters REAL NOT NULL,
              reference_order_id TEXT,
              notes TEXT NOT NULL DEFAULT '',
              created_at TEXT NOT NULL
            )
          ''');
          await db.execute(
            'CREATE INDEX IF NOT EXISTS idx_tank_logs_created ON tank_logs(created_at DESC)',
          );
          // Migra porcentajes previos de tank_levels a litros útiles (base 1000 L)
          final legacy = await db.query(
            'tank_levels',
            where: 'id = ?',
            whereArgs: ['default'],
            limit: 1,
          );
          final rawPct = legacy.isNotEmpty
              ? ((legacy.first['raw_water_percent'] as int?) ?? 75)
              : 75;
          final filtPct = legacy.isNotEmpty
              ? ((legacy.first['filtered_water_percent'] as int?) ?? 80)
              : 80;
          final nowIso = DateTime.now().toIso8601String();
          await db.insert('tanks', {
            'id': TankId.rawWater.code,
            'name': TankId.rawWater.title,
            'usable_capacity_liters': 1000.0,
            'current_liters': (rawPct / 100.0) * 1000.0,
            'low_alert_percent': 10,
            'calib_r_min': null,
            'calib_r_max': null,
            'updated_at': nowIso,
          }, conflictAlgorithm: ConflictAlgorithm.ignore);
          await db.insert('tanks', {
            'id': TankId.filteredWater.code,
            'name': TankId.filteredWater.title,
            'usable_capacity_liters': 1000.0,
            'current_liters': (filtPct / 100.0) * 1000.0,
            'low_alert_percent': 10,
            'calib_r_min': null,
            'calib_r_max': null,
            'updated_at': nowIso,
          }, conflictAlgorithm: ConflictAlgorithm.ignore);
        }
        if (oldVersion < 7) {
          await db.execute('''
            CREATE TABLE IF NOT EXISTS cloud_session (
              id INTEGER PRIMARY KEY,
              supabase_url TEXT NOT NULL DEFAULT '',
              supabase_anon_key TEXT NOT NULL DEFAULT '',
              user_id TEXT,
              email TEXT,
              username TEXT,
              display_name TEXT,
              access_token TEXT,
              refresh_token TEXT,
              token_expires_at TEXT,
              store_id TEXT,
              store_name TEXT,
              role TEXT NOT NULL DEFAULT 'operator',
              allow_operator_delete_debt INTEGER NOT NULL DEFAULT 0,
              last_pulled_at TEXT,
              initial_upload_done INTEGER NOT NULL DEFAULT 0,
              updated_at TEXT NOT NULL
            )
          ''');
          await db.execute('''
            CREATE TABLE IF NOT EXISTS sync_outbox (
              id TEXT PRIMARY KEY,
              event_type TEXT NOT NULL,
              payload_json TEXT NOT NULL,
              created_at TEXT NOT NULL,
              attempts INTEGER NOT NULL DEFAULT 0,
              last_error TEXT
            )
          ''');
          await db.execute(
            'CREATE INDEX IF NOT EXISTS idx_sync_outbox_created ON sync_outbox(created_at ASC)',
          );
        }
        if (oldVersion < 8) {
          await db.execute(
            'ALTER TABLE settings ADD COLUMN filtration_yield_percent INTEGER NOT NULL DEFAULT 50',
          );
          await db.execute(
            'ALTER TABLE settings ADD COLUMN has_seen_onboarding INTEGER NOT NULL DEFAULT 0',
          );
        }
        if (oldVersion < 9) {
          await db.execute(
            'ALTER TABLE settings ADD COLUMN last_seen_guide_version TEXT',
          );
        }
      },
    );
  }

  @override
  Future<AppSettings> getSettings() async {
    final rows = await _database.query(
      'settings',
      where: 'id = ?',
      whereArgs: ['default'],
      limit: 1,
    );
    if (rows.isEmpty) {
      final defaults = AppSettings(updatedAt: DateTime.now());
      await saveSettings(defaults);
      return defaults;
    }
    return AppSettings.fromMap(rows.first);
  }

  @override
  Future<void> saveSettings(AppSettings settings) async {
    await _database.insert(
      'settings',
      settings.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<TankLevels> getTankLevels() async {
    final rows = await _database.query(
      'tank_levels',
      where: 'id = ?',
      whereArgs: ['default'],
      limit: 1,
    );
    if (rows.isEmpty) {
      final defaults = TankLevels(updatedAt: DateTime.now());
      await saveTankLevels(defaults);
      return defaults;
    }
    return TankLevels.fromMap(rows.first);
  }

  @override
  Future<void> saveTankLevels(TankLevels levels) async {
    await _database.insert(
      'tank_levels',
      levels.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<List<TankEntity>> getTanks() async {
    final rows = await _database.query('tanks');
    if (rows.isEmpty) {
      final now = DateTime.now();
      final legacy = await getTankLevels();
      final defaults = [
        TankEntity(
          id: TankId.rawWater,
          usableCapacityLiters: 1000.0,
          currentLiters: (legacy.rawWaterPercent / 100.0) * 1000.0,
          lowAlertPercent: 10,
          updatedAt: now,
        ),
        TankEntity(
          id: TankId.filteredWater,
          usableCapacityLiters: 1000.0,
          currentLiters: (legacy.filteredWaterPercent / 100.0) * 1000.0,
          lowAlertPercent: 10,
          updatedAt: now,
        ),
      ];
      for (final tank in defaults) {
        await saveTank(tank);
      }
      return defaults;
    }
    return rows.map(TankEntity.fromMap).toList();
  }

  @override
  Future<void> saveTank(TankEntity tank) async {
    await _database.insert(
      'tanks',
      tank.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<List<TankLog>> getTankLogs({int limit = 100}) async {
    final rows = await _database.query(
      'tank_logs',
      orderBy: 'created_at DESC',
      limit: limit,
    );
    return rows.map(TankLog.fromMap).toList();
  }

  @override
  Future<void> addTankLog(TankLog log) async {
    await _database.insert(
      'tank_logs',
      log.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<void> saveTankUpdatesWithLogs({
    required List<TankEntity> tanks,
    required List<TankLog> logs,
  }) async {
    await _database.transaction((txn) async {
      for (final tank in tanks) {
        await txn.insert(
          'tanks',
          tank.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      for (final log in logs) {
        await txn.insert(
          'tank_logs',
          log.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    });
  }

  @override
  Future<List<Customer>> getCustomers() async {
    final rows = await _database.query(
      'customers',
      orderBy: 'LOWER(name) ASC',
    );
    return rows.map(Customer.fromMap).toList();
  }

  @override
  Future<void> upsertCustomer(Customer customer) async {
    await _database.insert(
      'customers',
      customer.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<void> mergeCustomers({
    required String sourceCustomerId,
    required String targetCustomerId,
  }) async {
    if (sourceCustomerId == targetCustomerId) return;
    final nowIso = DateTime.now().toIso8601String();
    await _database.transaction((txn) async {
      await txn.update(
        'orders',
        {'customer_id': targetCustomerId, 'updated_at': nowIso},
        where: 'customer_id = ?',
        whereArgs: [sourceCustomerId],
      );
      await txn.update(
        'order_items',
        {'customer_id': targetCustomerId, 'updated_at': nowIso},
        where: 'customer_id = ?',
        whereArgs: [sourceCustomerId],
      );
      await txn.delete(
        'customers',
        where: 'id = ?',
        whereArgs: [sourceCustomerId],
      );
    });
  }

  @override
  Future<List<SaleOrder>> getOrders() async {
    final rows = await _database.query('orders', orderBy: 'created_at DESC');
    return rows.map(SaleOrder.fromMap).toList();
  }

  @override
  Future<List<OrderItem>> getOrderItems() async {
    final rows = await _database.query(
      'order_items',
      orderBy: 'created_at DESC',
    );
    return rows.map(OrderItem.fromMap).toList();
  }

  @override
  Future<List<OrderPayment>> getOrderPayments() async {
    final rows = await _database.query(
      'order_payments',
      orderBy: 'created_at DESC',
    );
    return rows.map(OrderPayment.fromMap).toList();
  }

  @override
  Future<void> saveSaleTransaction({
    required SaleOrder order,
    required List<OrderItem> items,
    required List<OrderPayment> payments,
    List<String> settledDebtItemIds = const [],
    DateTime? settledAt,
  }) async {
    final paidTimestamp = (settledAt ?? DateTime.now()).toIso8601String();
    await _database.transaction((txn) async {
      await txn.insert(
        'orders',
        order.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      for (final item in items) {
        await txn.insert(
          'order_items',
          item.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      for (final payment in payments) {
        await txn.insert(
          'order_payments',
          payment.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      for (final debtId in settledDebtItemIds) {
        await txn.update(
          'order_items',
          {
            'is_paid': 1,
            'paid_at': paidTimestamp,
            'updated_at': paidTimestamp,
          },
          where: 'id = ?',
          whereArgs: [debtId],
        );
      }
    });
  }

  @override
  Future<void> updateOrderItem(OrderItem item) async {
    await _database.update(
      'order_items',
      item.toMap(),
      where: 'id = ?',
      whereArgs: [item.id],
    );
  }

  @override
  Future<void> insertOrderItem(OrderItem item) async {
    await _database.insert(
      'order_items',
      item.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<void> deleteOrderItem(String itemId) async {
    await _database.transaction((txn) async {
      final rows = await txn.query(
        'order_items',
        columns: ['order_id'],
        where: 'id = ?',
        whereArgs: [itemId],
        limit: 1,
      );
      if (rows.isEmpty) return;
      final orderId = rows.first['order_id'] as String?;
      await txn.delete('order_items', where: 'id = ?', whereArgs: [itemId]);
      if (orderId != null && orderId.isNotEmpty) {
        final remainingItems = await txn.query(
          'order_items',
          columns: ['id'],
          where: 'order_id = ?',
          whereArgs: [orderId],
          limit: 1,
        );
        final remainingPayments = await txn.query(
          'order_payments',
          columns: ['id'],
          where: 'order_id = ?',
          whereArgs: [orderId],
          limit: 1,
        );
        if (remainingItems.isEmpty && remainingPayments.isEmpty) {
          await txn.delete('orders', where: 'id = ?', whereArgs: [orderId]);
        }
      }
    });
  }

  @override
  Future<void> settleDebtItem({
    required OrderItem updatedItem,
    required SaleOrder settlementOrder,
    required OrderPayment payment,
  }) async {
    await _database.transaction((txn) async {
      await txn.update(
        'order_items',
        updatedItem.toMap(),
        where: 'id = ?',
        whereArgs: [updatedItem.id],
      );
      await txn.insert(
        'orders',
        settlementOrder.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      await txn.insert(
        'order_payments',
        payment.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    });
  }

  @override
  Future<CloudSession?> getCloudSession() async {
    final rows = await _database.query(
      'cloud_session',
      where: 'id = ?',
      whereArgs: [1],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return CloudSession.fromMap(rows.first);
  }

  @override
  Future<void> saveCloudSession(CloudSession session) async {
    await _database.insert(
      'cloud_session',
      session.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<void> clearCloudSession() async {
    await _database.delete('cloud_session');
    await _database.delete('sync_outbox');
  }

  @override
  Future<List<SyncOutboxEvent>> getOutboxEvents() async {
    final rows = await _database.query(
      'sync_outbox',
      orderBy: 'created_at ASC',
    );
    return rows.map(SyncOutboxEvent.fromMap).toList();
  }

  @override
  Future<void> enqueueOutboxEvent(SyncOutboxEvent event) async {
    await _database.insert(
      'sync_outbox',
      event.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<void> enqueueOutboxEvents(List<SyncOutboxEvent> events) async {
    if (events.isEmpty) return;
    await _database.transaction((txn) async {
      for (final event in events) {
        await txn.insert(
          'sync_outbox',
          event.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    });
  }

  @override
  Future<void> deleteOutboxEvents(List<String> ids) async {
    if (ids.isEmpty) return;
    await _database.transaction((txn) async {
      for (final id in ids) {
        await txn.delete('sync_outbox', where: 'id = ?', whereArgs: [id]);
      }
    });
  }

  @override
  Future<void> markOutboxError(String id, String error) async {
    await _database.rawUpdate(
      'UPDATE sync_outbox SET attempts = attempts + 1, last_error = ? WHERE id = ?',
      [error, id],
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
    await _database.transaction((txn) async {
      if (settings != null) {
        await txn.insert(
          'settings',
          settings.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      for (final tank in tanks) {
        await txn.insert(
          'tanks',
          tank.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      for (final log in tankLogs) {
        await txn.insert(
          'tank_logs',
          log.toMap(),
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      }
      for (final customer in customers) {
        await txn.insert(
          'customers',
          customer.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      for (final order in orders) {
        await txn.insert(
          'orders',
          order.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      for (final item in items) {
        await txn.insert(
          'order_items',
          item.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      for (final deletedId in deletedItemIds) {
        await txn.delete(
          'order_items',
          where: 'id = ?',
          whereArgs: [deletedId],
        );
      }
      for (final payment in payments) {
        await txn.insert(
          'order_payments',
          payment.toMap(),
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      }
    });
  }

  @override
  Future<void> wipeLocalStoreData({bool keepDevicePreferences = true}) async {
    final currentSettings = await getSettings();
    final now = DateTime.now();
    final cleanSettings = AppSettings(
      themePreference: keepDevicePreferences
          ? currentSettings.themePreference
          : AppThemePreference.system,
      floatingBubbleEnabled: keepDevicePreferences
          ? currentSettings.floatingBubbleEnabled
          : false,
      hasSeenOnboarding: keepDevicePreferences
          ? currentSettings.hasSeenOnboarding
          : false,
      lastSeenGuideVersion: keepDevicePreferences
          ? currentSettings.lastSeenGuideVersion
          : null,
      updatedAt: now,
    );

    await _database.transaction((txn) async {
      await txn.delete('order_payments');
      await txn.delete('order_items');
      await txn.delete('orders');
      await txn.delete('customers');
      await txn.delete('tank_logs');
      await txn.delete('sync_outbox');
      await txn.insert(
        'settings',
        cleanSettings.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      await txn.insert(
        'tanks',
        TankEntity(
          id: TankId.rawWater,
          usableCapacityLiters: 1000.0,
          currentLiters: 800.0,
          lowAlertPercent: 10,
          updatedAt: now,
        ).toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      await txn.insert(
        'tanks',
        TankEntity(
          id: TankId.filteredWater,
          usableCapacityLiters: 1000.0,
          currentLiters: 800.0,
          lowAlertPercent: 10,
          updatedAt: now,
        ).toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      await txn.insert(
        'tank_levels',
        TankLevels(
          rawWaterPercent: 80,
          filteredWaterPercent: 80,
          updatedAt: now,
        ).toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    });
  }
}
