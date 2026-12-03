import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../data/app_repository.dart';
import '../data/help_content.dart';
import '../models/app_settings.dart';
import '../models/cloud_sync.dart';
import '../models/customer.dart';
import '../models/order.dart';
import '../models/product.dart';
import '../models/tank.dart';
import '../models/tank_levels.dart';
import '../services/exchange_rate_service.dart';
import '../services/media_service.dart';
import '../services/pricing_service.dart';
import '../services/supabase_cloud_client.dart';
import '../services/supabase_realtime_service.dart';
import '../services/sync_service.dart';
import '../services/tank_inventory_service.dart';
import '../services/tank_notification_service.dart';
import '../services/whatsapp_service.dart';

/// Línea borrador en el carrito / checkout antes de guardarse como [OrderItem].
class DraftOrderLine {
  const DraftOrderLine({
    required this.product,
    required this.quantity,
    this.status = OrderItemStatus.deliveredPaid,
    this.jugIsFilled,
    this.photoPath,
  });

  final ProductType product;
  final int quantity;
  final OrderItemStatus status;
  final bool? jugIsFilled;
  final String? photoPath;

  DraftOrderLine copyWith({
    ProductType? product,
    int? quantity,
    OrderItemStatus? status,
    bool? jugIsFilled,
    String? photoPath,
    bool clearPhotoPath = false,
  }) {
    return DraftOrderLine(
      product: product ?? this.product,
      quantity: quantity ?? this.quantity,
      status: status ?? this.status,
      jugIsFilled: jugIsFilled ?? this.jugIsFilled,
      photoPath: clearPhotoPath ? null : (photoPath ?? this.photoPath),
    );
  }
}

/// Entrada de pago al cerrar una venta (admite pago único o dividido, Bs. o USD).
class DraftPaymentInput {
  const DraftPaymentInput({
    required this.method,
    required this.expectedBs,
    required this.receivedBs,
    this.receivedUsd,
  });

  final PaymentMethod method;
  final double expectedBs;
  final double receivedBs;
  final double? receivedUsd;
}

/// Estado central de la aplicación (arquitectura offline-first).
class AppState extends ChangeNotifier {
  AppState({
    required this._repository,
    required this._exchangeRateService,
    required this._mediaService,
    SupabaseCloudClient? cloudClient,
    this.enableRealtime = true,
  }) : _cloudClient = cloudClient ?? SupabaseCloudClient() {
    _syncService = SyncService(
      repository: _repository,
      cloudClient: _cloudClient,
    );
    if (enableRealtime) {
      _realtimeService = SupabaseRealtimeService(
        onRemoteChange: _handleRealtimeRemoteChange,
        onConnectionChanged: (_) => notifyListeners(),
      );
    }
  }

  final AppRepository _repository;
  final ExchangeRateService _exchangeRateService;
  final MediaService _mediaService;
  final SupabaseCloudClient _cloudClient;
  final bool enableRealtime;
  late final SyncService _syncService;
  SupabaseRealtimeService? _realtimeService;
  final Uuid _uuid = const Uuid();

  AppSettings _settings = AppSettings(updatedAt: DateTime.now());
  TankLevels _tankLevels = TankLevels(updatedAt: DateTime.now());
  TankEntity _rawTank = TankEntity(
    id: TankId.rawWater,
    usableCapacityLiters: 1000.0,
    currentLiters: 800.0,
    lowAlertPercent: 10,
    updatedAt: DateTime.now(),
  );
  TankEntity _filteredTank = TankEntity(
    id: TankId.filteredWater,
    usableCapacityLiters: 1000.0,
    currentLiters: 800.0,
    lowAlertPercent: 10,
    updatedAt: DateTime.now(),
  );
  List<TankLog> _tankLogs = [];
  List<Customer> _customers = [];
  List<SaleOrder> _orders = [];
  List<OrderItem> _items = [];
  List<OrderPayment> _payments = [];

  bool _isLoading = true;
  bool _allowAutoOnboarding = false;
  bool _isSyncingRate = false;
  bool _wasFilteredTankLow = false;
  String? _rateStatusNote;
  CloudSession? _cloudSession;
  int _pendingSyncCount = 0;
  bool _isSyncingCloud = false;
  bool _isUpdatingQr = false;
  String? _lastSyncError;
  List<StoreMemberInfo> _storeMembers = const [];
  OwnershipTransferInfo? _pendingOwnershipTransfer;
  Timer? _tankSaveDebounce;
  final ValueNotifier<AppThemePreference> themePreferenceNotifier =
      ValueNotifier<AppThemePreference>(AppThemePreference.system);
  final ValueNotifier<String?> remoteUpdateNoticeNotifier =
      ValueNotifier<String?>(null);

  @override
  void dispose() {
    _tankSaveDebounce?.cancel();
    unawaited(_realtimeService?.dispose());
    themePreferenceNotifier.dispose();
    remoteUpdateNoticeNotifier.dispose();
    super.dispose();
  }

  AppSettings get settings => _settings;
  TankLevels get tankLevels => _tankLevels;
  TankEntity get rawTank => _rawTank;
  TankEntity get filteredTank => _filteredTank;
  TankEntity tankById(TankId id) =>
      id == TankId.rawWater ? _rawTank : _filteredTank;
  List<TankLog> get tankLogs => List.unmodifiable(_tankLogs);
  List<Customer> get customers => List.unmodifiable(_customers);
  List<SaleOrder> get orders => List.unmodifiable(_orders);
  List<OrderItem> get items => List.unmodifiable(_items);
  List<OrderPayment> get payments => List.unmodifiable(_payments);
  bool get isLoading => _isLoading;
  bool get isSyncingRate => _isSyncingRate;
  String? get rateStatusNote => _rateStatusNote;
  MediaService get mediaService => _mediaService;
  CloudSession? get cloudSession => _cloudSession;
  bool get isCloudConnected => _cloudSession?.hasActiveStore == true;
  bool get isStoreSuperAdmin =>
      !isCloudConnected || (_cloudSession?.isSuperAdmin ?? false);
  bool get isStoreAdmin => !isCloudConnected || (_cloudSession?.isAdmin ?? false);
  bool get canDeleteDebt =>
      !isCloudConnected ||
      (_cloudSession?.isAdmin ?? false) ||
      (_cloudSession?.allowOperatorDeleteDebt ?? false);
  int get pendingSyncCount => _pendingSyncCount;
  bool get isSyncingCloud => _isSyncingCloud;
  bool get isRealtimeConnected => _realtimeService?.isConnected ?? false;
  bool get hasLocalDataToMigrate =>
      _customers.isNotEmpty || _orders.isNotEmpty || _items.isNotEmpty;
  int get estimatedFilteredRefills20L => TankInventoryService.estimateRefills20L(
    availableLiters: _filteredTank.currentLiters,
    bottleRinseWasteMl: _settings.bottleRinseWasteMl,
  );
  bool get hasSeenOnboarding => _settings.hasSeenOnboarding;
  String? get lastSeenGuideVersion => _settings.lastSeenGuideVersion;
  bool get shouldAutoShowOnboarding =>
      _allowAutoOnboarding && !_settings.hasSeenOnboarding;
  bool get shouldAutoShowWhatsNew =>
      _allowAutoOnboarding &&
      _settings.hasSeenOnboarding &&
      H2oHelpContent.hasReleaseHighlights &&
      _settings.lastSeenGuideVersion != H2oHelpContent.currentGuideVersion;
  bool get isCloudOfflineOrPending =>
      isCloudConnected && (_lastSyncError != null || _pendingSyncCount > 0);
  String? get lastSyncError => _lastSyncError;
  List<StoreMemberInfo> get storeMembers => List.unmodifiable(_storeMembers);
  OwnershipTransferInfo? get pendingOwnershipTransfer =>
      _pendingOwnershipTransfer;

  /// Indica si la tasa ya fue consultada hoy (fecha local del dispositivo).
  bool get hasRateFetchedToday {
    final updated = _settings.rateUpdatedAt;
    if (updated == null) return false;
    final now = DateTime.now();
    return updated.year == now.year &&
        updated.month == now.month &&
        updated.day == now.day;
  }

  Future<void> init({bool fetchRateOnStartup = true}) async {
    _isLoading = true;
    _allowAutoOnboarding = fetchRateOnStartup;
    notifyListeners();

    await _repository.init();
    await _reloadAll();
    _wasFilteredTankLow = _filteredTank.isLow;

    _isLoading = false;
    notifyListeners();

    if (fetchRateOnStartup) {
      // Consulta solo 1 vez al día en segundo plano sin bloquear el arranque.
      checkDailyExchangeRateIfNeeded();
      TankNotificationService.requestPermissionIfNeeded();
      if (isCloudConnected) {
        unawaited(syncWithCloud());
        unawaited(connectRealtimeIfNeeded());
      }
    }
  }

  /// Verifica si cambió el día local y actualiza la tasa BCV si no está en modo manual.
  /// Se llama al iniciar y cada vez que la app vuelve a primer plano (`resumed`).
  Future<void> checkDailyExchangeRateIfNeeded() async {
    if (_settings.isManualRateOverride || hasRateFetchedToday) return;
    await refreshExchangeRateFromApi();
  }

  Future<void> _reloadAll() async {
    _settings = await _repository.getSettings();
    themePreferenceNotifier.value = _settings.themePreference;
    final tanks = await _repository.getTanks();
    for (final t in tanks) {
      if (t.id == TankId.rawWater) {
        _rawTank = t;
      } else if (t.id == TankId.filteredWater) {
        _filteredTank = t;
      }
    }
    // Sincroniza calibración compartida si solo uno de los dos tanques tenía un punto guardado.
    final sharedMin = _rawTank.calibRMin ?? _filteredTank.calibRMin;
    final sharedMax = _rawTank.calibRMax ?? _filteredTank.calibRMax;
    if (sharedMin != null || sharedMax != null) {
      _rawTank = _rawTank.copyWith(calibRMin: sharedMin, calibRMax: sharedMax);
      _filteredTank = _filteredTank.copyWith(
        calibRMin: sharedMin,
        calibRMax: sharedMax,
      );
    }
    _tankLevels = TankLevels(
      rawWaterPercent: _rawTank.fillPercentRounded,
      filteredWaterPercent: _filteredTank.fillPercentRounded,
      updatedAt: _rawTank.updatedAt.isAfter(_filteredTank.updatedAt)
          ? _rawTank.updatedAt
          : _filteredTank.updatedAt,
    );
    _tankLogs = await _repository.getTankLogs(limit: 150);
    _customers = await _repository.getCustomers();
    _orders = await _repository.getOrders();
    _items = await _repository.getOrderItems();
    _payments = await _repository.getOrderPayments();
    _cloudSession = await _repository.getCloudSession();
    _pendingSyncCount = (await _repository.getOutboxEvents()).length;

    if (!_isLoading) {
      final nowLow = _filteredTank.isLow;
      if (!_wasFilteredTankLow && nowLow) {
        unawaited(
          TankNotificationService.notifyFilteredTankLow(
            percent: _filteredTank.fillPercentRounded,
            liters: _filteredTank.currentLiters,
            thresholdPercent: _filteredTank.lowAlertPercent,
          ),
        );
      }
      _wasFilteredTankLow = nowLow;
    }
  }

  // --- Tasa de Cambio y Configuración ---

  Future<bool> refreshExchangeRateFromApi({
    bool clearManualOverride = false,
    bool forceFetch = false,
  }) async {
    if (_isSyncingRate) return false;
    if (!forceFetch &&
        !clearManualOverride &&
        !_settings.isManualRateOverride &&
        hasRateFetchedToday) {
      return true;
    }

    _isSyncingRate = true;
    notifyListeners();

    try {
      final result = await _exchangeRateService.fetchOfficialRate();
      if (result == null) {
        _rateStatusNote = 'Sin conexión — usando tasa en caché';
        return false;
      }

      if (_settings.isManualRateOverride && !clearManualOverride) {
        _rateStatusNote =
            'Tasa manual activa (BCV: ${result.rateBs.toStringAsFixed(2)} Bs.)';
        return true;
      }

      _settings = _settings.copyWith(
        exchangeRateBs: result.rateBs,
        isManualRateOverride: false,
        rateUpdatedAt: result.fetchedAt,
        updatedAt: DateTime.now(),
      );
      _rateStatusNote = 'Actualizada desde ${result.source}';
      await _repository.saveSettings(_settings);
      if (isCloudConnected && isStoreAdmin && _cloudSession != null) {
        _realtimeService?.suppressLocalEcho();
        unawaited(
          _cloudClient
              .updateStoreSettings(session: _cloudSession!, settings: _settings)
              .catchError((_) {}),
        );
      }
      return true;
    } finally {
      _isSyncingRate = false;
      notifyListeners();
    }
  }

  Future<void> setThemePreference(AppThemePreference preference) async {
    if (_settings.themePreference == preference) return;
    _settings = _settings.copyWith(
      themePreference: preference,
      updatedAt: DateTime.now(),
    );
    themePreferenceNotifier.value = preference;
    notifyListeners();
    await _repository.saveSettings(_settings);
  }

  /// Marca la guía inicial de bienvenida como vista (solo en este dispositivo).
  Future<void> markOnboardingSeen() async {
    if (_settings.hasSeenOnboarding &&
        _settings.lastSeenGuideVersion == H2oHelpContent.currentGuideVersion) {
      return;
    }
    _settings = _settings.copyWith(
      hasSeenOnboarding: true,
      lastSeenGuideVersion: H2oHelpContent.currentGuideVersion,
      updatedAt: DateTime.now(),
    );
    notifyListeners();
    await _repository.saveSettings(_settings);
  }

  /// Marca las novedades de la versión actual como vistas (solo en este dispositivo).
  Future<void> markWhatsNewSeen() async {
    if (_settings.lastSeenGuideVersion == H2oHelpContent.currentGuideVersion) {
      return;
    }
    _settings = _settings.copyWith(
      lastSeenGuideVersion: H2oHelpContent.currentGuideVersion,
      updatedAt: DateTime.now(),
    );
    notifyListeners();
    await _repository.saveSettings(_settings);
  }

  Future<void> setManualExchangeRate(double rateBs) async {
    if (rateBs <= 0) return;
    final now = DateTime.now();
    _settings = _settings.copyWith(
      exchangeRateBs: rateBs,
      isManualRateOverride: true,
      rateUpdatedAt: now,
      updatedAt: now,
    );
    _rateStatusNote = 'Tasa manual activa';
    notifyListeners();
    await _repository.saveSettings(_settings);
    if (isCloudConnected && isStoreAdmin && _cloudSession != null) {
      _realtimeService?.suppressLocalEcho();
      unawaited(
        _cloudClient
            .updateStoreSettings(session: _cloudSession!, settings: _settings)
            .catchError((_) {}),
      );
    }
  }

  Future<void> updateSettings(AppSettings updated) async {
    _settings = updated.copyWith(updatedAt: DateTime.now());
    themePreferenceNotifier.value = _settings.themePreference;
    notifyListeners();
    await _repository.saveSettings(_settings);
    if (isCloudConnected && isStoreAdmin && _cloudSession != null) {
      _realtimeService?.suppressLocalEcho();
      unawaited(
        _cloudClient
            .updateStoreSettings(session: _cloudSession!, settings: _settings)
            .catchError((_) {}),
      );
    }
  }

  Future<QrCropResult> updatePagoMovilQrFromGallery() async {
    _isUpdatingQr = true;
    try {
      final previousPath = _settings.pagoMovilQrPath;
      final result = await _mediaService.pickAndAutoCropQr();
      if (!result.isSuccess) return result;

      _settings = _settings.copyWith(
        pagoMovilQrPath: result.croppedPath,
        updatedAt: DateTime.now(),
      );
      await _repository.saveSettings(_settings);
      if (previousPath != null && previousPath != result.croppedPath) {
        await _mediaService.deleteSavedQr(previousPath);
      }
      notifyListeners();

      if (isCloudConnected &&
          isStoreAdmin &&
          _cloudSession != null &&
          result.croppedPath != null) {
        final session = _cloudSession!;
        final localFile = File(result.croppedPath!);
        _realtimeService?.suppressLocalEcho(const Duration(seconds: 5));
        try {
          if (localFile.existsSync()) {
            final bytes = await localFile.readAsBytes();
            final objectPath = '${session.storeId}/qr.png';
            final uploaded = await _cloudClient.uploadStorageBytes(
              session: session,
              bucket: 'pago_movil_qr',
              objectPath: objectPath,
              bytes: bytes,
              contentType: 'image/png',
            );
            if (uploaded) {
              await _cloudClient.updateStoreSettings(
                session: session,
                settings: _settings,
                qrObjectPath: objectPath,
              );
            }
          }
        } catch (_) {
          // Offline-first: queda guardado localmente aunque no haya red en este instante.
        }
      }
      return result;
    } finally {
      _isUpdatingQr = false;
    }
  }

  Future<void> removePagoMovilQr() async {
    _isUpdatingQr = true;
    try {
      final previousPath = _settings.pagoMovilQrPath;
      _settings = _settings.copyWith(
        clearQrPath: true,
        updatedAt: DateTime.now(),
      );
      await _repository.saveSettings(_settings);
      await _mediaService.deleteSavedQr(previousPath);
      notifyListeners();
      if (isCloudConnected && isStoreAdmin && _cloudSession != null) {
        final session = _cloudSession!;
        _realtimeService?.suppressLocalEcho(const Duration(seconds: 5));
        try {
          await _cloudClient.deleteStorageObject(
            session: session,
            bucket: 'pago_movil_qr',
            objectPath: '${session.storeId}/qr.png',
          );
          await _cloudClient.updateStoreSettings(
            session: session,
            settings: _settings,
            clearQrObjectPath: true,
          );
        } catch (_) {}
      }
    } finally {
      _isUpdatingQr = false;
    }
  }

  // --- Tanques Cilíndricos e Inventario de Agua ---

  Future<void> updateTankLevels({int? rawPercent, int? filteredPercent}) async {
    final now = DateTime.now();
    if (rawPercent != null) {
      final clamped = rawPercent.clamp(0, 100);
      _rawTank = _rawTank.copyWith(
        currentLiters: (_rawTank.usableCapacityLiters * clamped) / 100.0,
        updatedAt: now,
      );
    }
    if (filteredPercent != null) {
      final clamped = filteredPercent.clamp(0, 100);
      _filteredTank = _filteredTank.copyWith(
        currentLiters: (_filteredTank.usableCapacityLiters * clamped) / 100.0,
        updatedAt: now,
      );
    }
    _syncLegacyTankLevels(now);
    notifyListeners();
    _tankSaveDebounce?.cancel();
    _tankSaveDebounce = Timer(const Duration(milliseconds: 220), () async {
      await _repository.saveTank(_rawTank);
      await _repository.saveTank(_filteredTank);
      await _repository.saveTankLevels(_tankLevels);
    });
  }

  void _syncLegacyTankLevels(DateTime now) {
    _tankLevels = TankLevels(
      rawWaterPercent: _rawTank.fillPercentRounded,
      filteredWaterPercent: _filteredTank.fillPercentRounded,
      updatedAt: now,
    );
  }

  /// Registra ingreso externo de agua (cisterna / red pública) en Tanque 1 (Cruda).
  Future<double> registerRawTankRefill({
    required double liters,
    String notes = '',
  }) async {
    if (liters <= 0) return 0.0;
    final now = DateTime.now();
    final previous = _rawTank.currentLiters;
    final updated = _rawTank.copyWith(
      currentLiters: previous + liters,
      updatedAt: now,
    );
    final actualDelta = updated.currentLiters - previous;
    if (actualDelta <= 0) return 0.0;

    final log = TankLog(
      id: _uuid.v4(),
      tankId: TankId.rawWater,
      movementType: TankMovementType.ciscoRefill,
      deltaLiters: actualDelta,
      resultingLiters: updated.currentLiters,
      notes: notes.trim(),
      createdAt: now,
    );

    await _repository.saveTankUpdatesWithLogs(tanks: [updated], logs: [log]);
    await _enqueueTankLogIfConnected(log);
    await _reloadAll();
    notifyListeners();
    _triggerBackgroundSync();
    return actualDelta;
  }

  /// Transfiere agua desde Tanque 1 (Cruda) hacia Tanque 2 (Filtrada) aplicando
  /// el rendimiento de filtración configurado (por defecto 50%: se pierde la mitad en rechazo).
  ///
  /// [liters] representa los litros filtrados deseados en Tanque 2.
  /// Devuelve los litros efectivamente añadidos a Agua Filtrada.
  Future<double> transferRawToFiltered({
    required double liters,
    String notes = '',
  }) async {
    final breakdown = TankInventoryService.calculateFiltrationTransfer(
      requestedFilteredLiters: liters,
      rawTank: _rawTank,
      filteredTank: _filteredTank,
      yieldPercent: _settings.filtrationYieldPercent,
    );
    if (!breakdown.hasTransfer) return 0.0;

    final now = DateTime.now();
    final updatedRaw = _rawTank.copyWith(
      currentLiters: _rawTank.currentLiters - breakdown.rawConsumedLiters,
      updatedAt: now,
    );
    final updatedFiltered = _filteredTank.copyWith(
      currentLiters: _filteredTank.currentLiters + breakdown.filteredAddedLiters,
      updatedAt: now,
    );

    final trimmedNotes = notes.trim();
    final yieldLabel = '${_settings.filtrationYieldPercent}%';
    final rawLog = TankLog(
      id: _uuid.v4(),
      tankId: TankId.rawWater,
      movementType: TankMovementType.filtrationTransfer,
      deltaLiters: -breakdown.rawConsumedLiters,
      wasteLiters: breakdown.rejectionWasteLiters,
      resultingLiters: updatedRaw.currentLiters,
      notes: trimmedNotes.isEmpty
          ? 'Filtración hacia Tanque 2 (rendimiento $yieldLabel)'
          : trimmedNotes,
      createdAt: now,
    );
    final filteredLog = TankLog(
      id: _uuid.v4(),
      tankId: TankId.filteredWater,
      movementType: TankMovementType.filtrationTransfer,
      deltaLiters: breakdown.filteredAddedLiters,
      resultingLiters: updatedFiltered.currentLiters,
      notes: trimmedNotes.isEmpty
          ? 'Filtrado desde Tanque 1 (rendimiento $yieldLabel)'
          : trimmedNotes,
      createdAt: now,
    );

    await _repository.saveTankUpdatesWithLogs(
      tanks: [updatedRaw, updatedFiltered],
      logs: [rawLog, filteredLog],
    );
    await _enqueueTankLogIfConnected(rawLog);
    await _enqueueTankLogIfConnected(filteredLog);
    await _reloadAll();
    notifyListeners();
    _triggerBackgroundSync();
    return breakdown.filteredAddedLiters;
  }

  /// Aplica un ajuste manual clasificado desde el modal interactivo de tanques.
  ///
  /// Si el operador clasifica el movimiento como `filtrationTransfer`, sincroniza
  /// automáticamente ambos tanques respetando el rendimiento de filtración configurado.
  Future<void> adjustTankLevel({
    required TankId tankId,
    required double targetLiters,
    required TankMovementType movementType,
    String notes = '',
  }) async {
    final currentTank = tankById(tankId);
    final clampedTarget = targetLiters.clamp(0.0, currentTank.usableCapacityLiters);
    final delta = clampedTarget - currentTank.currentLiters;
    if (delta.abs() < 0.01) return;

    if (movementType == TankMovementType.filtrationTransfer) {
      if (tankId == TankId.filteredWater && delta > 0) {
        await transferRawToFiltered(liters: delta, notes: notes);
        return;
      }
      if (tankId == TankId.rawWater && delta < 0) {
        final yieldRatio = _settings.filtrationYieldPercent.clamp(10, 100) / 100.0;
        await transferRawToFiltered(
          liters: delta.abs() * yieldRatio,
          notes: notes,
        );
        return;
      }
    }

    final now = DateTime.now();
    final updated = currentTank.copyWith(
      currentLiters: clampedTarget,
      updatedAt: now,
    );
    final log = TankLog(
      id: _uuid.v4(),
      tankId: tankId,
      movementType: movementType,
      deltaLiters: updated.currentLiters - currentTank.currentLiters,
      resultingLiters: updated.currentLiters,
      notes: notes.trim(),
      createdAt: now,
    );

    await _repository.saveTankUpdatesWithLogs(tanks: [updated], logs: [log]);
    await _enqueueTankLogIfConnected(log);
    await _reloadAll();
    notifyListeners();
    _triggerBackgroundSync();
  }

  /// Guarda un punto de calibración proyectiva (`r_min` para 0% o `r_max` para 100%)
  /// y lo comparte automáticamente entre ambos tanques (son idénticos).
  Future<void> saveTankPhotoCalibration({
    required TankId tankId,
    required bool isFullPoint,
    required double radiusNormalized,
  }) async {
    if (radiusNormalized <= 0) return;
    final now = DateTime.now();
    final updatedRaw = _rawTank.copyWith(
      calibRMax: isFullPoint ? radiusNormalized : null,
      calibRMin: isFullPoint ? null : radiusNormalized,
      updatedAt: now,
    );
    final updatedFiltered = _filteredTank.copyWith(
      calibRMax: isFullPoint ? radiusNormalized : null,
      calibRMin: isFullPoint ? null : radiusNormalized,
      updatedAt: now,
    );
    await _repository.saveTankUpdatesWithLogs(
      tanks: [updatedRaw, updatedFiltered],
      logs: const [],
    );
    await _reloadAll();
    notifyListeners();
  }

  /// Borra la calibración fotográfica compartida (0% y 100%) de ambos tanques
  /// para poder recalibrarlos desde cero.
  Future<void> clearTankPhotoCalibration([TankId? tankId]) async {
    final now = DateTime.now();
    final updatedRaw = _rawTank.copyWith(
      clearCalibration: true,
      updatedAt: now,
    );
    final updatedFiltered = _filteredTank.copyWith(
      clearCalibration: true,
      updatedAt: now,
    );
    await _repository.saveTankUpdatesWithLogs(
      tanks: [updatedRaw, updatedFiltered],
      logs: const [],
    );
    await _reloadAll();
    notifyListeners();
  }

  /// Aplica una medición confirmada por foto guiada y la registra como `PHOTO_AUDIT`.
  Future<void> applyPhotoMeasurement({
    required TankId tankId,
    required double detectedPercent,
    required double radiusNormalized,
  }) async {
    final currentTank = tankById(tankId);
    final clampedPct = detectedPercent.clamp(0.0, 100.0);
    final targetLiters = (currentTank.usableCapacityLiters * clampedPct) / 100.0;
    final now = DateTime.now();
    final updated = currentTank.copyWith(
      currentLiters: targetLiters,
      updatedAt: now,
    );
    final log = TankLog(
      id: _uuid.v4(),
      tankId: tankId,
      movementType: TankMovementType.photoAudit,
      deltaLiters: updated.currentLiters - currentTank.currentLiters,
      resultingLiters: updated.currentLiters,
      notes: 'Auditoría foto (${clampedPct.toStringAsFixed(1)}%, r=${radiusNormalized.toStringAsFixed(3)})',
      createdAt: now,
    );

    await _repository.saveTankUpdatesWithLogs(tanks: [updated], logs: [log]);
    await _enqueueTankLogIfConnected(log);
    await _reloadAll();
    notifyListeners();
    _triggerBackgroundSync();
  }

  /// Actualiza la capacidad útil (L) y umbral de alerta (%) de un tanque.
  Future<void> updateTankConfig({
    required TankId tankId,
    required double usableCapacityLiters,
    required int lowAlertPercent,
  }) async {
    final currentTank = tankById(tankId);
    final updated = currentTank.copyWith(
      usableCapacityLiters: usableCapacityLiters,
      lowAlertPercent: lowAlertPercent,
      updatedAt: DateTime.now(),
    );
    await _repository.saveTank(updated);
    await _reloadAll();
    notifyListeners();
    if (isCloudConnected && isStoreAdmin && _cloudSession != null) {
      unawaited(
        _cloudClient
            .updateTankConfig(session: _cloudSession!, tank: updated)
            .catchError((_) {}),
      );
    }
  }

  Future<void> _deductFilteredWaterForItems({
    required Iterable<OrderItem> items,
    required String referenceOrderId,
    required DateTime now,
    required String notes,
  }) async {
    final breakdown = TankInventoryService.calculateDeductionForItems(
      items: items,
      bottleRinseWasteMl: _settings.bottleRinseWasteMl,
    );
    if (breakdown.totalLiters <= 0) return;

    final previous = _filteredTank.currentLiters;
    final updatedFiltered = _filteredTank.copyWith(
      currentLiters: previous - breakdown.totalLiters,
      updatedAt: now,
    );
    final log = TankLog(
      id: _uuid.v4(),
      tankId: TankId.filteredWater,
      movementType: TankMovementType.saleDeduction,
      deltaLiters: -breakdown.totalLiters,
      wasteLiters: breakdown.rinseWasteLiters,
      resultingLiters: updatedFiltered.currentLiters,
      referenceOrderId: referenceOrderId,
      notes: notes,
      createdAt: now,
    );
    await _repository.saveTankUpdatesWithLogs(
      tanks: [updatedFiltered],
      logs: [log],
    );
    await _enqueueTankLogIfConnected(log);
  }

  Future<void> _restoreFilteredWaterForItems({
    required Iterable<OrderItem> items,
    required String referenceOrderId,
    required DateTime now,
    required String notes,
  }) async {
    final breakdown = TankInventoryService.calculateDeductionForItems(
      items: items,
      bottleRinseWasteMl: _settings.bottleRinseWasteMl,
    );
    if (breakdown.totalLiters <= 0) return;

    final previous = _filteredTank.currentLiters;
    final updatedFiltered = _filteredTank.copyWith(
      currentLiters: previous + breakdown.totalLiters,
      updatedAt: now,
    );
    final actualDelta = updatedFiltered.currentLiters - previous;
    if (actualDelta <= 0) return;

    final log = TankLog(
      id: _uuid.v4(),
      tankId: TankId.filteredWater,
      movementType: TankMovementType.manualAdjust,
      deltaLiters: actualDelta,
      resultingLiters: updatedFiltered.currentLiters,
      referenceOrderId: referenceOrderId,
      notes: notes,
      createdAt: now,
    );
    await _repository.saveTankUpdatesWithLogs(
      tanks: [updatedFiltered],
      logs: [log],
    );
    await _enqueueTankLogIfConnected(log);
  }

  // --- Clientes ---

  Customer? customerById(String? id) {
    if (id == null) return null;
    for (final c in _customers) {
      if (c.id == id) return c;
    }
    return null;
  }

  List<Customer> searchCustomers(String query) {
    final normalized = query.trim().toLowerCase();
    if (normalized.isEmpty) return _customers;
    return _customers.where((c) {
      return c.name.toLowerCase().contains(normalized) ||
          c.phone.toLowerCase().contains(normalized);
    }).toList();
  }

  Future<Customer> upsertCustomer({
    String? id,
    required String name,
    String phone = '',
    String notes = '',
  }) async {
    final now = DateTime.now();
    final existing = customerById(id);
    final customer = Customer(
      id: existing?.id ?? _uuid.v4(),
      name: name.trim(),
      phone: phone.trim(),
      notes: notes.trim(),
      createdAt: existing?.createdAt ?? now,
      updatedAt: now,
    );
    await _repository.upsertCustomer(customer);
    await _enqueueEventIfConnected('upsert_customer', {
      'id': customer.id,
      'name': customer.name,
      'phone': customer.phone,
      'notes': customer.notes,
    });
    await _reloadAll();
    notifyListeners();
    _triggerBackgroundSync();
    return customer;
  }

  Future<void> mergeCustomers({
    required String sourceCustomerId,
    required String targetCustomerId,
  }) async {
    if (sourceCustomerId == targetCustomerId) return;
    await _repository.mergeCustomers(
      sourceCustomerId: sourceCustomerId,
      targetCustomerId: targetCustomerId,
    );
    await _reloadAll();
    notifyListeners();
  }

  // --- Consultas de Deudas y Custodia ---

  List<OrderItem> pendingDebtItemsForCustomer(String customerId) {
    return _items
        .where((i) => i.customerId == customerId && i.hasPendingDebt)
        .toList();
  }

  double totalDebtForCustomer(String customerId) {
    return pendingDebtItemsForCustomer(customerId).fold<double>(
      0.0,
      (sum, item) => sum + PricingService.debtAmountBs(item, _settings),
    );
  }

  List<OrderItem> get allPendingDebtItems =>
      _items.where((i) => i.hasPendingDebt).toList();

  List<OrderItem> get allPendingDeliveryItems =>
      _items.where((i) => i.hasPendingDelivery).toList();

  /// Botellones físicamente en custodia en el local (mostrados en Dashboard).
  List<OrderItem> get custodyItems =>
      _items.where((i) => i.isCurrentlyInCustody).toList();

  // --- Registro de Ventas y Checkout Unificado ---

  Future<SaleOrder> registerSale({
    required List<DraftOrderLine> lines,
    required List<DraftPaymentInput> paymentInputs,
    String? customerId,
    List<String> settledDebtItemIds = const [],
    String notes = '',
  }) async {
    final requiresCustomer =
        lines.any((l) => l.status.requiresCustomer) ||
        settledDebtItemIds.isNotEmpty;
    if (requiresCustomer && (customerId == null || customerId.isEmpty)) {
      throw ArgumentError(
        'Se requiere seleccionar un cliente para estados especiales o liquidación de deudas.',
      );
    }

    final now = DateTime.now();
    final orderId = _uuid.v4();
    final rate = _settings.exchangeRateBs;

    final createdItems = <OrderItem>[];
    var currentOrderPaidBs = 0.0;

    for (final line in lines) {
      if (line.quantity <= 0) continue;
      final unitUsd = PricingService.unitPriceUsd(line.product, _settings);
      final unitBs = PricingService.unitPriceBs(line.product, _settings);
      final isPaid = line.status.isPaidInitially;
      final isDelivered = line.status.isDeliveredInitially;

      if (isPaid) {
        currentOrderPaidBs += unitBs * line.quantity;
      }

      createdItems.add(
        OrderItem(
          id: _uuid.v4(),
          orderId: orderId,
          customerId: customerId,
          product: line.product,
          quantity: line.quantity,
          status: line.status,
          unitPriceBs: unitBs,
          unitPriceUsd: unitUsd,
          exchangeRateAtSale: rate,
          isPaid: isPaid,
          isDelivered: isDelivered,
          jugIsFilled: line.jugIsFilled,
          photoPath: line.status.hasPhysicalCustody ? line.photoPath : null,
          createdAt: now,
          updatedAt: now,
          paidAt: isPaid ? now : null,
          deliveredAt: isDelivered ? now : null,
        ),
      );
    }

    // Suma de deudas previas anexadas respetando la política vigente.
    var settledDebtBs = 0.0;
    for (final debtId in settledDebtItemIds) {
      final debtItem = _items.where((i) => i.id == debtId).firstOrNull;
      if (debtItem != null && debtItem.hasPendingDebt) {
        settledDebtBs += PricingService.debtAmountBs(debtItem, _settings);
      }
    }

    final totalChargedBs = currentOrderPaidBs + settledDebtBs;

    final payments = paymentInputs
        .where((p) => p.receivedBs > 0 || (p.receivedUsd ?? 0) > 0)
        .map(
          (p) => OrderPayment(
            id: _uuid.v4(),
            orderId: orderId,
            method: p.method,
            expectedBs: p.expectedBs,
            receivedBs: p.receivedBs,
            receivedUsd: p.receivedUsd,
            exchangeRateUsed: rate,
            createdAt: now,
          ),
        )
        .toList();

    final order = SaleOrder(
      id: orderId,
      customerId: customerId,
      exchangeRateUsed: rate,
      totalChargedBs: totalChargedBs,
      settledDebtAmountBs: settledDebtBs,
      notes: notes.trim(),
      createdAt: now,
      updatedAt: now,
    );

    await _repository.saveSaleTransaction(
      order: order,
      items: createdItems,
      payments: payments,
      settledDebtItemIds: settledDebtItemIds,
      settledAt: now,
    );

    if (isCloudConnected) {
      await _enqueueOrderAndPayments(order, createdItems, payments);
      for (final debtId in settledDebtItemIds) {
        await _enqueueEventIfConnected('settle_item', {
          'item_id': debtId,
          'also_deliver': false,
        });
      }
    }

    final dispensedItems = createdItems
        .where(TankInventoryService.itemConsumesWaterAtCreation)
        .toList();
    if (dispensedItems.isNotEmpty) {
      await _deductFilteredWaterForItems(
        items: dispensedItems,
        referenceOrderId: orderId,
        now: now,
        notes: 'Venta en mostrador',
      );
    }

    await _reloadAll();
    notifyListeners();
    _triggerBackgroundSync();
    return order;
  }

  // --- Liquidación y Garbage Collection de Fotos ---

  /// Marca un envase/ítem como entregado y PURGA su foto local si existía.
  Future<void> markItemDelivered(String itemId) async {
    final item = _items.where((i) => i.id == itemId).firstOrNull;
    if (item == null || item.isDelivered) return;

    final photoToDelete = item.photoPath;
    final now = DateTime.now();
    final updated = item.copyWith(
      isDelivered: true,
      deliveredAt: now,
      updatedAt: now,
      clearPhotoPath: true,
    );

    await _repository.updateOrderItem(updated);
    await _enqueueOrderItemIfConnected(
      updated,
      deleteCloudPhoto: item.status.hasPhysicalCustody,
    );
    if (TankInventoryService.itemConsumesWaterOnDelivery(item)) {
      await _deductFilteredWaterForItems(
        items: [item],
        referenceOrderId: item.orderId,
        now: now,
        notes: 'Entrega de pendiente (${item.product.shortLabel})',
      );
    }
    await _mediaService.deleteCustodyPhoto(photoToDelete);
    await _reloadAll();
    notifyListeners();
    _triggerBackgroundSync();
  }

  /// Entrega total o parcial de un grupo de botellones pendientes.
  ///
  /// - Si [deliveredQuantity] >= `item.quantity`, ejecuta entrega total y purga la foto.
  /// - Si `1 <= deliveredQuantity < item.quantity`, reduce el grupo pendiente restante
  ///   (reemplazando su foto y borrando la anterior si [newRemainingPhotoPath] se provee)
  ///   y crea el registro entregado, descontando solo las unidades entregadas si faltaba
  ///   descontar agua del Tanque 2.
  Future<void> deliverOrderItemPartial({
    required String itemId,
    required int deliveredQuantity,
    String? newRemainingPhotoPath,
  }) async {
    final item = _items.where((i) => i.id == itemId).firstOrNull;
    if (item == null || item.isDelivered) return;
    if (deliveredQuantity <= 0) return;

    if (deliveredQuantity >= item.quantity) {
      await markItemDelivered(itemId);
      return;
    }

    final now = DateTime.now();
    final remainingQty = item.quantity - deliveredQuantity;
    final oldPhoto = item.photoPath;
    final hasNewPhoto =
        newRemainingPhotoPath != null && newRemainingPhotoPath.isNotEmpty;

    final updatedRemaining = item.copyWith(
      quantity: remainingQty,
      photoPath: hasNewPhoto ? newRemainingPhotoPath : item.photoPath,
      updatedAt: now,
    );
    final deliveredPart = item.copyWith(
      id: _uuid.v4(),
      quantity: deliveredQuantity,
      isDelivered: true,
      deliveredAt: now,
      clearPhotoPath: true,
      updatedAt: now,
    );

    await _repository.updateOrderItem(updatedRemaining);
    await _repository.insertOrderItem(deliveredPart);
    await _enqueueOrderItemIfConnected(updatedRemaining);
    await _enqueueOrderItemIfConnected(deliveredPart);

    if (TankInventoryService.itemConsumesWaterOnDelivery(item)) {
      await _deductFilteredWaterForItems(
        items: [deliveredPart],
        referenceOrderId: item.orderId,
        now: now,
        notes: 'Entrega parcial ($deliveredQuantity/${item.quantity} ${item.product.shortLabel})',
      );
    }

    if (hasNewPhoto && oldPhoto != null && oldPhoto != newRemainingPhotoPath) {
      await _mediaService.deleteCustodyPhoto(oldPhoto);
    }

    await _reloadAll();
    notifyListeners();
    _triggerBackgroundSync();
  }

  /// Reagrupa un ítem pendiente en varios subgrupos (ej. 7 -> [3, 3, 1]) sin alterar
  /// pagos ni consumo de agua acumulado.
  Future<void> splitOrderItem({
    required String itemId,
    required List<int> groupQuantities,
  }) async {
    final item = _items.where((i) => i.id == itemId).firstOrNull;
    if (item == null) return;
    final validGroups = groupQuantities.where((q) => q > 0).toList();
    if (validGroups.length < 2) return;
    final total = validGroups.fold<int>(0, (sum, q) => sum + q);
    if (total != item.quantity) {
      throw ArgumentError('La suma de los grupos ($total) debe ser igual a ${item.quantity}.');
    }

    final now = DateTime.now();
    final updatedPrimary = item.copyWith(
      quantity: validGroups.first,
      updatedAt: now,
    );
    await _repository.updateOrderItem(updatedPrimary);
    await _enqueueOrderItemIfConnected(updatedPrimary);
    for (var i = 1; i < validGroups.length; i++) {
      final splitItem = item.copyWith(
        id: _uuid.v4(),
        quantity: validGroups[i],
        clearPhotoPath: true,
        updatedAt: now,
      );
      await _repository.insertOrderItem(splitItem);
      await _enqueueOrderItemIfConnected(splitItem);
    }
    await _reloadAll();
    notifyListeners();
    _triggerBackgroundSync();
  }

  /// Fusiona varios ítems pendientes compatibles (mismo cliente, producto y estado)
  /// en [primaryItemId], sumando sus cantidades sin alterar pagos ni inventario de agua.
  Future<void> mergeOrderItems({
    required String primaryItemId,
    required List<String> mergeItemIds,
  }) async {
    final primary = _items.where((i) => i.id == primaryItemId).firstOrNull;
    if (primary == null) return;

    final toMerge = _items
        .where(
          (i) =>
              i.id != primary.id &&
              mergeItemIds.contains(i.id) &&
              i.customerId == primary.customerId &&
              i.product == primary.product &&
              i.status == primary.status &&
              i.isPaid == primary.isPaid &&
              i.isDelivered == primary.isDelivered &&
              i.jugIsFilled == primary.jugIsFilled,
        )
        .toList();
    if (toMerge.isEmpty) return;

    final now = DateTime.now();
    final totalQty =
        primary.quantity + toMerge.fold<int>(0, (sum, i) => sum + i.quantity);
    String? keptPhoto = primary.photoPath;
    final photosToDelete = <String>[];

    for (final other in toMerge) {
      if ((keptPhoto == null || keptPhoto.isEmpty) &&
          other.photoPath != null &&
          other.photoPath!.isNotEmpty) {
        keptPhoto = other.photoPath;
      } else if (other.photoPath != null &&
          other.photoPath!.isNotEmpty &&
          other.photoPath != keptPhoto) {
        photosToDelete.add(other.photoPath!);
      }
    }

    final updatedPrimary = primary.copyWith(
      quantity: totalQty,
      photoPath: keptPhoto,
      updatedAt: now,
    );
    await _repository.updateOrderItem(updatedPrimary);
    await _enqueueOrderItemIfConnected(updatedPrimary);
    for (final other in toMerge) {
      await _repository.deleteOrderItem(other.id);
      await _enqueueEventIfConnected('delete_debt_item', {
        'item_id': other.id,
        'reason': 'merged_into_${primary.id}',
      });
    }
    for (final path in photosToDelete) {
      await _mediaService.deleteCustodyPhoto(path);
    }

    await _reloadAll();
    notifyListeners();
    _triggerBackgroundSync();
  }

  /// Cambia el estado especial de un ítem pendiente (por ejemplo de Fiado a
  /// Envase en local pagado/sin pagar o cambiar entre Vacío y Lleno), aplicando
  /// automáticamente las implicaciones de pago, foto y Tanque 2 (Agua Filtrada).
  Future<void> changePendingItemStatus({
    required String itemId,
    required OrderItemStatus newStatus,
    bool? newJugIsFilled,
    PaymentMethod? paymentMethodIfBecomingPaid,
    double? receivedBsOverride,
    double? receivedUsd,
  }) async {
    final item = _items.where((i) => i.id == itemId).firstOrNull;
    if (item == null) return;

    final now = DateTime.now();
    final hadConsumedWater =
        item.isDelivered || TankInventoryService.itemConsumesWaterAtCreation(item);

    final newIsPaid = newStatus.isPaidInitially;
    final newIsDelivered = newStatus.isDeliveredInitially;
    final supportsFillChoice =
        newStatus == OrderItemStatus.paidJugAtStore ||
        newStatus == OrderItemStatus.unpaidJugAtStore;
    final effectiveFilled = supportsFillChoice
        ? (newJugIsFilled ??
              item.jugIsFilled ??
              (newStatus == OrderItemStatus.paidJugAtStore))
        : null;

    final shouldClearPhoto = !newStatus.hasPhysicalCustody || newIsDelivered;
    final photoToDelete = shouldClearPhoto ? item.photoPath : null;

    final updatedItem = item.copyWith(
      status: newStatus,
      isPaid: newIsPaid,
      paidAt: newIsPaid ? (item.paidAt ?? now) : null,
      clearPaidAt: !newIsPaid,
      isDelivered: newIsDelivered,
      deliveredAt: newIsDelivered ? (item.deliveredAt ?? now) : null,
      clearDeliveredAt: !newIsDelivered,
      jugIsFilled: effectiveFilled,
      clearJugIsFilled: !supportsFillChoice,
      clearPhotoPath: shouldClearPhoto,
      updatedAt: now,
    );

    final willConsumeWater =
        updatedItem.isDelivered ||
        TankInventoryService.itemConsumesWaterAtCreation(updatedItem);

    if (!item.isPaid && newIsPaid) {
      if (paymentMethodIfBecomingPaid == null) {
        throw ArgumentError(
          'Debes indicar el método de pago al cambiar un pendiente a estado pagado.',
        );
      }
      final expectedBs = PricingService.debtAmountBs(item, _settings);
      final actualBs =
          receivedBsOverride ??
          (paymentMethodIfBecomingPaid == PaymentMethod.cashUsd &&
                  receivedUsd != null
              ? PricingService.usdToBs(receivedUsd, _settings.exchangeRateBs)
              : expectedBs);
      final orderId = _uuid.v4();
      final settlementOrder = SaleOrder(
        id: orderId,
        customerId: item.customerId,
        exchangeRateUsed: _settings.exchangeRateBs,
        totalChargedBs: expectedBs,
        settledDebtAmountBs: expectedBs,
        notes: 'Cambio de estado a ${newStatus.shortLabel}',
        createdAt: now,
        updatedAt: now,
      );
      final payment = OrderPayment(
        id: _uuid.v4(),
        orderId: orderId,
        method: paymentMethodIfBecomingPaid,
        expectedBs: expectedBs,
        receivedBs: actualBs,
        receivedUsd: receivedUsd,
        exchangeRateUsed: _settings.exchangeRateBs,
        createdAt: now,
      );
      await _repository.settleDebtItem(
        updatedItem: updatedItem,
        settlementOrder: settlementOrder,
        payment: payment,
      );
      if (isCloudConnected) {
        await _enqueueOrderItemIfConnected(
          updatedItem,
          deleteCloudPhoto: shouldClearPhoto && item.status.hasPhysicalCustody,
        );
        await _enqueueOrderAndPayments(settlementOrder, const [], [payment]);
      }
    } else {
      await _repository.updateOrderItem(updatedItem);
      await _enqueueOrderItemIfConnected(
        updatedItem,
        deleteCloudPhoto: shouldClearPhoto && item.status.hasPhysicalCustody,
      );
    }

    if (!hadConsumedWater && willConsumeWater) {
      await _deductFilteredWaterForItems(
        items: [updatedItem],
        referenceOrderId: item.orderId,
        now: now,
        notes: 'Cambio de estado a ${newStatus.shortLabel}',
      );
    } else if (hadConsumedWater && !willConsumeWater) {
      await _restoreFilteredWaterForItems(
        items: [item],
        referenceOrderId: item.orderId,
        now: now,
        notes: 'Devolución a tanque por cambio de estado (${newStatus.shortLabel})',
      );
    }

    if (shouldClearPhoto) {
      await _mediaService.deleteCustodyPhoto(photoToDelete);
    }

    await _reloadAll();
    notifyListeners();
    _triggerBackgroundSync();
  }

  /// Elimina una recarga/deuda anotada por error, devolviendo el agua al Tanque 2
  /// si ya había sido descontada y eliminando su foto local si existía.
  Future<void> deletePendingDebtItem(String itemId) async {
    final item = _items.where((i) => i.id == itemId).firstOrNull;
    if (item == null) return;

    final now = DateTime.now();
    final hadConsumedWater =
        item.isDelivered || TankInventoryService.itemConsumesWaterAtCreation(item);

    if (hadConsumedWater) {
      await _restoreFilteredWaterForItems(
        items: [item],
        referenceOrderId: item.orderId,
        now: now,
        notes: 'Eliminación de deuda por error (${item.product.shortLabel})',
      );
    }

    await _mediaService.deleteCustodyPhoto(item.photoPath);
    await _repository.deleteOrderItem(itemId);
    await _enqueueEventIfConnected('delete_debt_item', {
      'item_id': itemId,
      'product_code': item.product.code,
      'quantity': item.quantity,
      if (item.status.hasPhysicalCustody && _cloudSession?.storeId != null)
        'delete_photo_object_path': '${_cloudSession!.storeId}/$itemId.jpg',
    });
    await _reloadAll();
    notifyListeners();
    _triggerBackgroundSync();
  }

  /// Cobra un ítem pendiente de pago (y opcionalmente lo marca entregado + borra foto).
  Future<void> settlePendingItem({
    required String itemId,
    required PaymentMethod method,
    double? receivedBsOverride,
    double? receivedUsd,
    bool alsoMarkDelivered = false,
  }) async {
    final item = _items.where((i) => i.id == itemId).firstOrNull;
    if (item == null) return;

    final now = DateTime.now();
    final expectedBs = PricingService.debtAmountBs(item, _settings);
    final actualBs =
        receivedBsOverride ??
        (method == PaymentMethod.cashUsd && receivedUsd != null
            ? PricingService.usdToBs(receivedUsd, _settings.exchangeRateBs)
            : expectedBs);

    final photoToDelete = alsoMarkDelivered ? item.photoPath : null;
    final updatedItem = item.copyWith(
      isPaid: true,
      paidAt: now,
      isDelivered: alsoMarkDelivered ? true : item.isDelivered,
      deliveredAt: alsoMarkDelivered ? now : item.deliveredAt,
      clearPhotoPath: alsoMarkDelivered,
      updatedAt: now,
    );

    final orderId = _uuid.v4();
    final settlementOrder = SaleOrder(
      id: orderId,
      customerId: item.customerId,
      exchangeRateUsed: _settings.exchangeRateBs,
      totalChargedBs: expectedBs,
      settledDebtAmountBs: expectedBs,
      notes: 'Cobro de pendiente',
      createdAt: now,
      updatedAt: now,
    );

    final payment = OrderPayment(
      id: _uuid.v4(),
      orderId: orderId,
      method: method,
      expectedBs: expectedBs,
      receivedBs: actualBs,
      receivedUsd: receivedUsd,
      exchangeRateUsed: _settings.exchangeRateBs,
      createdAt: now,
    );

    await _repository.settleDebtItem(
      updatedItem: updatedItem,
      settlementOrder: settlementOrder,
      payment: payment,
    );

    if (isCloudConnected) {
      await _enqueueEventIfConnected('settle_item', {
        'item_id': item.id,
        'also_deliver': alsoMarkDelivered,
        if (alsoMarkDelivered && item.status.hasPhysicalCustody)
          'delete_photo_object_path': '${_cloudSession!.storeId}/${item.id}.jpg',
      });
      await _enqueueOrderAndPayments(settlementOrder, const [], [payment]);
    }

    if (alsoMarkDelivered &&
        !item.isDelivered &&
        TankInventoryService.itemConsumesWaterOnDelivery(item)) {
      await _deductFilteredWaterForItems(
        items: [item],
        referenceOrderId: item.orderId,
        now: now,
        notes: 'Entrega y cobro (${item.product.shortLabel})',
      );
    }

    if (alsoMarkDelivered) {
      await _mediaService.deleteCustodyPhoto(photoToDelete);
    }

    await _reloadAll();
    notifyListeners();
    _triggerBackgroundSync();
  }

  // --- Agregación de Reportes (Fechas Locales) ---

  ReportSummary buildReportSummary({required bool weekly, DateTime? referenceDate}) {
    final now = referenceDate ?? DateTime.now();
    final startOfToday = DateTime(now.year, now.month, now.day);
    final fromDate = weekly
        ? startOfToday.subtract(const Duration(days: 6))
        : startOfToday;
    final endExclusive = startOfToday.add(const Duration(days: 1));

    final periodPayments = _payments.where(
      (p) => !p.createdAt.isBefore(fromDate) && p.createdAt.isBefore(endExclusive),
    );
    final periodItems = _items.where(
      (i) => !i.createdAt.isBefore(fromDate) && i.createdAt.isBefore(endExclusive),
    );

    final revenueByMethod = <PaymentMethod, double>{
      for (final m in PaymentMethod.values) m: 0.0,
    };
    var totalRevenueBs = 0.0;
    var totalUsdReceived = 0.0;

    for (final payment in periodPayments) {
      revenueByMethod[payment.method] =
          (revenueByMethod[payment.method] ?? 0.0) + payment.receivedBs;
      totalRevenueBs += payment.receivedBs;
      if (payment.method == PaymentMethod.cashUsd) {
        totalUsdReceived += payment.receivedUsd ?? 0.0;
      }
    }

    var unitsCash = 0;
    var unitsCreditUnpaid = 0;
    var unitsPaidUndelivered = 0;

    for (final item in periodItems) {
      if (item.isPaid && item.isDelivered) {
        unitsCash += item.quantity;
      } else if (!item.isPaid) {
        unitsCreditUnpaid += item.quantity;
      } else if (item.isPaid && !item.isDelivered) {
        unitsPaidUndelivered += item.quantity;
      }
    }

    final totalActiveDebtBs = allPendingDebtItems.fold<double>(
      0.0,
      (sum, item) => sum + PricingService.debtAmountBs(item, _settings),
    );
    final activePendingCount = _items.where((i) => i.isPending).length;

    return ReportSummary(
      periodLabel: weekly ? 'Semanal (7 días)' : 'Diario',
      fromDate: fromDate,
      toDate: startOfToday,
      revenueByMethodBs: revenueByMethod,
      totalUsdReceived: totalUsdReceived,
      totalRevenueBs: totalRevenueBs,
      unitsSoldCash: unitsCash,
      unitsCreditUnpaid: unitsCreditUnpaid,
      unitsPaidUndelivered: unitsPaidUndelivered,
      totalActiveDebtBs: totalActiveDebtBs,
      activePendingCount: activePendingCount,
      tankLevels: _tankLevels,
    );
  }

  // --- Fase 2: Nube, Autenticación, Multilocal y Sincronización Offline-First ---

  Future<void> _enqueueEventIfConnected(
    String eventType,
    Map<String, dynamic> payload,
  ) async {
    if (!isCloudConnected) return;
    await _repository.enqueueOutboxEvent(
      SyncOutboxEvent(
        id: _uuid.v4(),
        eventType: eventType,
        payload: payload,
        createdAt: DateTime.now(),
      ),
    );
  }

  Future<void> _enqueueTankLogIfConnected(TankLog log) async {
    await _enqueueEventIfConnected('tank_log', {
      'id': log.id,
      'tank_id': log.tankId.code,
      'movement_type': log.movementType.code,
      'delta_liters': log.deltaLiters,
      'waste_liters': log.wasteLiters,
      'resulting_liters': log.resultingLiters,
      'reference_order_id': log.referenceOrderId,
      'notes': log.notes,
      'client_created_at': log.createdAt.toUtc().toIso8601String(),
    });
  }

  Future<void> _enqueueOrderItemIfConnected(
    OrderItem item, {
    bool deleteCloudPhoto = false,
  }) async {
    if (!isCloudConnected) return;
    final storeId = _cloudSession?.storeId;
    final hasLocalPhoto =
        item.photoPath != null &&
        item.photoPath!.isNotEmpty &&
        !item.isDelivered &&
        item.status.hasPhysicalCustody;
    await _enqueueEventIfConnected('upsert_order_item', {
      'id': item.id,
      'order_id': item.orderId,
      'customer_id': item.customerId,
      'product_code': item.product.code,
      'quantity': item.quantity,
      'status': item.status.code,
      'unit_price_bs': item.unitPriceBs,
      'unit_price_usd': item.unitPriceUsd,
      'exchange_rate_at_sale': item.exchangeRateAtSale,
      'is_paid': item.isPaid,
      'is_delivered': item.isDelivered,
      'jug_is_filled': item.jugIsFilled,
      'photo_object_path': (hasLocalPhoto && storeId != null)
          ? '$storeId/${item.id}.jpg'
          : null,
      'local_photo_path': hasLocalPhoto ? item.photoPath : null,
      if (deleteCloudPhoto && storeId != null)
        'delete_photo_object_path': '$storeId/${item.id}.jpg',
      'client_created_at': item.createdAt.toUtc().toIso8601String(),
      'paid_at': item.paidAt?.toUtc().toIso8601String(),
      'delivered_at': item.deliveredAt?.toUtc().toIso8601String(),
    });
  }

  Future<void> _enqueueOrderAndPayments(
    SaleOrder order,
    List<OrderItem> items,
    List<OrderPayment> payments,
  ) async {
    await _enqueueEventIfConnected('create_order', {
      'id': order.id,
      'customer_id': order.customerId,
      'exchange_rate_used': order.exchangeRateUsed,
      'total_charged_bs': order.totalChargedBs,
      'settled_debt_amount_bs': order.settledDebtAmountBs,
      'notes': order.notes,
      'client_created_at': order.createdAt.toUtc().toIso8601String(),
    });
    for (final item in items) {
      await _enqueueOrderItemIfConnected(item);
    }
    for (final payment in payments) {
      await _enqueueEventIfConnected('create_payment', {
        'id': payment.id,
        'order_id': payment.orderId,
        'method': payment.method.code,
        'expected_bs': payment.expectedBs,
        'received_bs': payment.receivedBs,
        'received_usd': payment.receivedUsd,
        'exchange_rate_used': payment.exchangeRateUsed,
        'client_created_at': payment.createdAt.toUtc().toIso8601String(),
      });
    }
  }

  void _triggerBackgroundSync() {
    if (!isCloudConnected || _isSyncingCloud) return;
    unawaited(syncWithCloud());
  }

  Future<void> signUpCloud({
    required String supabaseUrl,
    required String supabaseAnonKey,
    required String email,
    required String username,
    required String displayName,
    required String password,
  }) async {
    final session = await _cloudClient.signUp(
      supabaseUrl: supabaseUrl,
      supabaseAnonKey: supabaseAnonKey,
      email: email,
      username: username,
      displayName: displayName,
      password: password,
    );
    await _repository.saveCloudSession(session);
    await _reloadAll();
    notifyListeners();
  }

  Future<void> signInCloud({
    required String supabaseUrl,
    required String supabaseAnonKey,
    required String identifier,
    required String password,
  }) async {
    final session = await _cloudClient.signInWithIdentifier(
      supabaseUrl: supabaseUrl,
      supabaseAnonKey: supabaseAnonKey,
      identifier: identifier,
      password: password,
    );
    await _repository.saveCloudSession(session);
    await _reloadAll();
    notifyListeners();
    if (session.hasActiveStore) {
      await syncWithCloud();
      await refreshStoreMembers();
      unawaited(connectRealtimeIfNeeded());
    }
  }

  Future<void> createCloudStore(String storeName) async {
    final current = _cloudSession;
    if (current == null || !current.isAuthenticated) {
      throw const CloudApiException('Debes iniciar sesión primero.');
    }
    var updated = await _cloudClient.createStore(
      session: current,
      storeName: storeName,
    );
    // Si el dispositivo está vacío (sin clientes ni ventas locales), ya no hace falta
    // mostrar el banner de migración inicial.
    if (!hasLocalDataToMigrate) {
      updated = updated.copyWith(initialUploadDone: true);
    }
    await _repository.saveCloudSession(updated);
    // Sembramos de inmediato la configuración local real del dueño en el nuevo local
    // para que la nube no conserve valores por defecto (ej. tasa 60 Bs. / $0.75).
    _realtimeService?.suppressLocalEcho(const Duration(seconds: 5));
    unawaited(() async {
      try {
        await _cloudClient.updateStoreSettings(
          session: updated,
          settings: _settings,
        );
        await _cloudClient.updateTankConfig(session: updated, tank: _rawTank);
        await _cloudClient.updateTankConfig(
          session: updated,
          tank: _filteredTank,
        );
      } catch (_) {}
    }());
    await _reloadAll();
    notifyListeners();
    await refreshStoreMembers();
    unawaited(connectRealtimeIfNeeded());
  }

  Future<void> joinCloudStore(String inviteCode) async {
    final current = _cloudSession;
    if (current == null || !current.isAuthenticated) {
      throw const CloudApiException('Debes iniciar sesión primero.');
    }
    final updated = await _cloudClient.joinStoreByInvite(
      session: current,
      code: inviteCode,
    );
    await _repository.saveCloudSession(updated);
    await _reloadAll();
    notifyListeners();
    await syncWithCloud();
    await refreshStoreMembers();
    unawaited(connectRealtimeIfNeeded());
  }

  /// Sube el historial y configuración local actual del teléfono al local en la nube
  /// (migración inicial 0 pérdidas al activar la Fase 2).
  Future<SyncRunResult> uploadInitialLocalDataToCloud() async {
    final session = _cloudSession;
    if (session == null || !session.hasActiveStore) {
      return const SyncRunResult(errorMessage: 'Sin local activo en la nube.');
    }

    if (session.isAdmin) {
      String? qrObj;
      final localQr = _settings.pagoMovilQrPath;
      if (localQr != null && localQr.isNotEmpty && File(localQr).existsSync()) {
        final bytes = await File(localQr).readAsBytes();
        final candidate = '${session.storeId}/qr.png';
        final uploaded = await _cloudClient.uploadStorageBytes(
          session: session,
          bucket: 'pago_movil_qr',
          objectPath: candidate,
          bytes: bytes,
          contentType: 'image/png',
        );
        if (uploaded) qrObj = candidate;
      }
      await _cloudClient.updateStoreSettings(
        session: session,
        settings: _settings,
        allowOperatorDeleteDebt: session.allowOperatorDeleteDebt,
        qrObjectPath: qrObj,
      );
      await _cloudClient.updateTankConfig(session: session, tank: _rawTank);
      await _cloudClient.updateTankConfig(
        session: session,
        tank: _filteredTank,
      );
    }

    await _syncService.enqueueInitialLocalSnapshot(session: session);
    final result = await syncWithCloud();
    if (result.isSuccess && _cloudSession != null) {
      await _repository.saveCloudSession(
        _cloudSession!.copyWith(initialUploadDone: true),
      );
      await _reloadAll();
      notifyListeners();
    }
    return result;
  }

  Future<void> connectRealtimeIfNeeded() async {
    final session = _cloudSession;
    if (!enableRealtime || session == null || !session.hasActiveStore) return;
    await _realtimeService?.connect(session);
  }

  Future<void> pauseRealtime() async {
    await _realtimeService?.disconnect();
  }

  void _handleRealtimeRemoteChange(String tableName) {
    if (!isCloudConnected || _isSyncingCloud || _isUpdatingQr) return;
    unawaited(_syncFromRealtime(tableName));
  }

  Future<void> _syncFromRealtime(String tableName) async {
    if (tableName == 'store_members' ||
        tableName == 'store_ownership_transfers') {
      await refreshStoreMembers();
      if (tableName == 'store_ownership_transfers' &&
          _pendingOwnershipTransfer != null &&
          _pendingOwnershipTransfer!.toUserId == _cloudSession?.userId) {
        remoteUpdateNoticeNotifier.value =
            'Tienes una solicitud pendiente (15 min) para asumir como Superadministrador.';
      }
      return;
    }

    final result = await syncWithCloud(fromRealtime: true);
    if (result.membershipRevoked) return;
    if (result.isSuccess &&
        (result.pulledCount > 0 ||
            tableName == 'stores' ||
            tableName == 'tanks')) {
      final label = switch (tableName) {
        'stores' => 'Configuración del local actualizada desde la nube.',
        'tanks' => 'Nivel de tanques actualizado desde otro dispositivo.',
        _ => 'Datos actualizados desde el local.',
      };
      remoteUpdateNoticeNotifier.value = label;
    }
  }

  Future<SyncRunResult> syncWithCloud({bool fromRealtime = false}) async {
    if (!isCloudConnected) {
      return const SyncRunResult(errorMessage: 'Modo local activo.');
    }
    if (_isSyncingCloud || _isUpdatingQr) {
      return const SyncRunResult();
    }
    _isSyncingCloud = true;
    _lastSyncError = null;
    if (!fromRealtime) {
      notifyListeners();
    }

    try {
      if (!fromRealtime && _pendingSyncCount > 0) {
        _realtimeService?.suppressLocalEcho();
      }
      final result = await _syncService.syncNow();
      if (result.membershipRevoked) {
        await _handleMembershipRevoked();
        return result;
      }
      _lastSyncError = result.errorMessage;
      await _reloadAll();
      if (_cloudSession != null && _realtimeService?.isConnected == true) {
        unawaited(_realtimeService?.connect(_cloudSession!));
      }
      return result;
    } finally {
      _isSyncingCloud = false;
      notifyListeners();
    }
  }

  Future<void> _handleMembershipRevoked() async {
    await _realtimeService?.disconnect();
    final current = _cloudSession;
    await _purgeLocalMediaFiles();
    await _repository.wipeLocalStoreData(keepDevicePreferences: true);
    if (current != null && current.isAuthenticated) {
      await _repository.saveCloudSession(
        current.copyWith(clearStore: true, updatedAt: DateTime.now()),
      );
    } else {
      await _repository.clearCloudSession();
    }
    _storeMembers = const [];
    _pendingOwnershipTransfer = null;
    _lastSyncError = null;
    await _reloadAll();
    notifyListeners();
    remoteUpdateNoticeNotifier.value =
        'Tu acceso al local fue revocado; se limpiaron los datos locales por seguridad.';
  }

  Future<void> _purgeLocalMediaFiles() async {
    try {
      final docDir = await getApplicationDocumentsDirectory();
      for (final folder in const ['custody_photos', 'pago_movil']) {
        final dir = Directory(p.join(docDir.path, folder));
        if (await dir.exists()) {
          await for (final entity in dir.list()) {
            if (entity is File) {
              try {
                await entity.delete();
              } catch (_) {}
            }
          }
        }
      }
    } catch (_) {
      // En entornos de prueba sin path_provider no bloquea la limpieza en repositorio.
    }
  }

  Future<StoreInviteInfo> createStoreInvite({
    CloudRole role = CloudRole.operator,
  }) async {
    final session = _cloudSession;
    if (session == null || !session.isAdmin) {
      throw const CloudApiException(
        'Solo el administrador puede generar invitaciones.',
      );
    }
    return _cloudClient.createInvite(session: session, role: role);
  }

  Future<void> refreshStoreMembers() async {
    final session = _cloudSession;
    if (session == null || !session.hasActiveStore) return;
    try {
      final currentRole = await _cloudClient.fetchCurrentUserRole(session);
      if (currentRole == null) {
        await _handleMembershipRevoked();
        return;
      }
      var activeSession = session;
      if (currentRole != session.role) {
        activeSession = session.copyWith(
          role: currentRole,
          updatedAt: DateTime.now(),
        );
        await _repository.saveCloudSession(activeSession);
        _cloudSession = activeSession;
      }

      _storeMembers = await _cloudClient.fetchStoreMembers(activeSession);
      if (activeSession.isAdmin) {
        final rawTransfer = await _cloudClient.fetchPendingOwnershipTransfer(
          activeSession,
        );
        if (rawTransfer != null) {
          final fromMember = _storeMembers
              .where((m) => m.userId == rawTransfer.fromUserId)
              .firstOrNull;
          final toMember = _storeMembers
              .where((m) => m.userId == rawTransfer.toUserId)
              .firstOrNull;
          _pendingOwnershipTransfer = OwnershipTransferInfo(
            id: rawTransfer.id,
            storeId: rawTransfer.storeId,
            fromUserId: rawTransfer.fromUserId,
            toUserId: rawTransfer.toUserId,
            status: rawTransfer.status,
            expiresAt: rawTransfer.expiresAt,
            fromUsername: fromMember?.username,
            toUsername: toMember?.username,
          );
        } else {
          _pendingOwnershipTransfer = null;
        }
      } else {
        _pendingOwnershipTransfer = null;
      }
      notifyListeners();
    } catch (_) {}
  }

  Future<void> removeStoreMember(String targetUserId) async {
    final session = _cloudSession;
    if (session == null || !session.isAdmin) {
      throw const CloudApiException('No tienes permisos para expulsar miembros.');
    }
    await _cloudClient.removeStoreMember(
      session: session,
      targetUserId: targetUserId,
    );
    await refreshStoreMembers();
  }

  Future<void> updateStoreMemberRole({
    required String targetUserId,
    required CloudRole newRole,
  }) async {
    final session = _cloudSession;
    if (session == null || !session.isSuperAdmin) {
      throw const CloudApiException(
        'Solo el Superadministrador puede cambiar roles.',
      );
    }
    await _cloudClient.updateStoreMemberRole(
      session: session,
      targetUserId: targetUserId,
      newRole: newRole,
    );
    await refreshStoreMembers();
  }

  /// Inicia el traspaso seguro de Superadministrador (expira en 15 minutos)
  /// validando primero la contraseña actual del dueño.
  Future<OwnershipTransferInfo> requestOwnershipTransfer({
    required String targetUserId,
    required String currentPassword,
  }) async {
    final session = _cloudSession;
    if (session == null || !session.isSuperAdmin) {
      throw const CloudApiException(
        'Solo el Superadministrador puede iniciar un traspaso de propiedad.',
      );
    }
    final refreshed = await _cloudClient.verifyPasswordReauth(
      session: session,
      password: currentPassword,
    );
    await _repository.saveCloudSession(refreshed);
    _cloudSession = refreshed;

    final transfer = await _cloudClient.requestOwnershipTransfer(
      session: refreshed,
      targetUserId: targetUserId,
    );
    await refreshStoreMembers();
    return transfer;
  }

  /// Acepta una solicitud vigente de Superadministrador validando primero la
  /// contraseña actual del Administrador receptor.
  Future<void> acceptOwnershipTransfer({
    required String transferId,
    required String currentPassword,
  }) async {
    final session = _cloudSession;
    if (session == null || !session.isAdmin) {
      throw const CloudApiException(
        'Solo un Administrador del local puede aceptar el traspaso.',
      );
    }
    final refreshed = await _cloudClient.verifyPasswordReauth(
      session: session,
      password: currentPassword,
    );
    await _repository.saveCloudSession(refreshed);

    await _cloudClient.acceptOwnershipTransfer(
      session: refreshed,
      transferId: transferId,
    );
    final promoted = refreshed.copyWith(
      role: CloudRole.superadmin,
      updatedAt: DateTime.now(),
    );
    await _repository.saveCloudSession(promoted);
    _pendingOwnershipTransfer = null;
    await _reloadAll();
    notifyListeners();
    await refreshStoreMembers();
  }

  Future<void> cancelOwnershipTransfer(String transferId) async {
    final session = _cloudSession;
    if (session == null || !session.isAdmin) return;
    await _cloudClient.cancelOwnershipTransfer(
      session: session,
      transferId: transferId,
    );
    _pendingOwnershipTransfer = null;
    notifyListeners();
    await refreshStoreMembers();
  }

  Future<void> setAllowOperatorDeleteDebt(bool allow) async {
    final session = _cloudSession;
    if (session == null || !session.isAdmin) return;
    await _cloudClient.updateStoreSettings(
      session: session,
      settings: _settings,
      allowOperatorDeleteDebt: allow,
    );
    await _repository.saveCloudSession(
      session.copyWith(allowOperatorDeleteDebt: allow),
    );
    await _reloadAll();
    notifyListeners();
  }

  /// Cierra la sesión de nube.
  ///
  /// Regla de seguridad: si el usuario es **Operador**, siempre se purgan los datos
  /// locales del negocio (sin opción de conservarlos). Si es **Admin / Superadmin**,
  /// puede elegir si limpiar este teléfono o conservar copia local.
  Future<void> signOutCloud({bool wipeLocalData = false}) async {
    await _realtimeService?.disconnect();
    final isOperator =
        _cloudSession?.hasActiveStore == true &&
        _cloudSession?.role == CloudRole.operator;
    final mustWipe = isOperator || wipeLocalData;

    final url = _cloudSession?.supabaseUrl ?? SupabaseCloudClient.defaultUrl;
    final key =
        _cloudSession?.supabaseAnonKey ?? SupabaseCloudClient.defaultAnonKey;

    if (mustWipe) {
      await _purgeLocalMediaFiles();
      await _repository.wipeLocalStoreData(keepDevicePreferences: true);
    }

    await _repository.clearCloudSession();
    // Conserva URL/AnonKey para no tener que volver a pegarlas si vuelve a entrar.
    if (url.isNotEmpty && key.isNotEmpty) {
      await _repository.saveCloudSession(
        CloudSession(supabaseUrl: url, supabaseAnonKey: key),
      );
    }
    _storeMembers = const [];
    _pendingOwnershipTransfer = null;
    _lastSyncError = null;
    await _reloadAll();
    notifyListeners();
  }
}
