import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../app/app_state.dart';
import '../app/app_theme.dart';
import '../services/app_update_service.dart';
import '../services/floating_bubble_service.dart';
import '../utils/number_formatting.dart';
import '../widgets/app_update_dialog.dart';
import '../widgets/coach_mark_tour.dart';
import '../widgets/h2o_logo_icon.dart';
import '../widgets/onboarding_tour_dialog.dart';
import 'cloud_sync_screen.dart';
import 'dashboard_screen.dart';
import 'pending_screen.dart';
import 'pos_screen.dart';
import 'reports_screen.dart';
import 'settings_screen.dart';

/// Contenedor principal con navegación inferior pensada para pulgar / una mano.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.appState});

  final AppState appState;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  int _selectedIndex = 1; // Inicia directo en Mostrador (POS) para agilidad.
  DateTime? _pausedAt;
  bool _startupModalPrompted = false;
  final ScreenGuideController _guideController = ScreenGuideController();
  final GlobalKey _rateChipKey = GlobalKey();
  bool _wasCloudOffline = false;
  bool _showCloudReconnected = false;
  Timer? _reconnectedHideTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _wasCloudOffline = widget.appState.isCloudOfflineOrPending;
    widget.appState.addListener(_onAppStateChanged);
    widget.appState.remoteUpdateNoticeNotifier.addListener(
      _onRemoteUpdateNotice,
    );
    FloatingBubbleService.setOpenPosHandler(() {
      if (!mounted) return;
      // Cierra cualquier pantalla encima (ej. Configuración) y lleva directo a Mostrador.
      Navigator.of(context).popUntil((route) => route.isFirst);
      setState(() => _selectedIndex = 1);
    });
    _checkUpdatesSilently();
  }

  void _onAppStateChanged() {
    if (!mounted || widget.appState.isLoading) return;
    final connected = widget.appState.isCloudConnected;
    final offlineOrPending = widget.appState.isCloudOfflineOrPending;

    if (!connected) {
      _reconnectedHideTimer?.cancel();
      if (_wasCloudOffline || _showCloudReconnected) {
        setState(() {
          _wasCloudOffline = false;
          _showCloudReconnected = false;
        });
      }
      return;
    }

    if (offlineOrPending) {
      _reconnectedHideTimer?.cancel();
      final newlyOffline = !_wasCloudOffline;
      if (newlyOffline || _showCloudReconnected) {
        setState(() {
          _wasCloudOffline = true;
          _showCloudReconnected = false;
        });
      }
      if (newlyOffline && ModalRoute.of(context)?.isCurrent == true) {
        _showDiscreteNotice(
          'Sin conexión a la nube · Los cambios se guardan en este teléfono.',
        );
      }
    } else if (_wasCloudOffline) {
      // Pasó de desconectado/pendiente a conectado y sincronizado: mostrar verde breve y ocultar.
      _reconnectedHideTimer?.cancel();
      setState(() {
        _wasCloudOffline = false;
        _showCloudReconnected = true;
      });
      if (ModalRoute.of(context)?.isCurrent == true) {
        _showDiscreteNotice('Conexión restablecida · Datos sincronizados.');
      }
      _reconnectedHideTimer = Timer(const Duration(milliseconds: 3500), () {
        if (mounted) {
          setState(() => _showCloudReconnected = false);
        }
      });
    }
  }

  void _showDiscreteNotice(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(milliseconds: 2600),
        ),
      );
  }

  void _onRemoteUpdateNotice() {
    final msg = widget.appState.remoteUpdateNoticeNotifier.value;
    if (msg == null || !mounted) return;
    widget.appState.remoteUpdateNoticeNotifier.value = null;
    // No interrumpir si el usuario tiene un modal/pantalla encima (ej. cobrando una venta).
    if (ModalRoute.of(context)?.isCurrent != true) return;
    _showDiscreteNotice(msg);
  }

  Future<void> _checkUpdatesSilently() async {
    bool isAndroid = false;
    try {
      isAndroid = Platform.isAndroid;
    } catch (_) {}
    if (!isAndroid) return;

    await AppUpdateService.cleanupOldApks();
    final installed = await AppUpdateService.getInstalledVersion();
    final update = await AppUpdateService.checkForUpdate();
    if (update == null || !mounted) return;

    await showAppUpdateDialog(
      context,
      info: update,
      mandatory: update.isMandatoryFor(installed.buildNumber),
    );
  }

  @override
  void dispose() {
    _reconnectedHideTimer?.cancel();
    widget.appState.removeListener(_onAppStateChanged);
    widget.appState.remoteUpdateNoticeNotifier.removeListener(
      _onRemoteUpdateNotice,
    );
    WidgetsBinding.instance.removeObserver(this);
    FloatingBubbleService.hideBubble();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      FloatingBubbleService.hideBubble();
      widget.appState.checkDailyExchangeRateIfNeeded();
      if (widget.appState.isCloudConnected) {
        widget.appState.connectRealtimeIfNeeded();
        final pausedAt = _pausedAt;
        // Solo forzamos pull de respaldo si estuvo fuera ≥ 5 minutos
        // (cambios breves como Galería o WhatsApp no disparan recargas innecesarias).
        if (pausedAt != null &&
            DateTime.now().difference(pausedAt) >= const Duration(minutes: 5)) {
          widget.appState.syncWithCloud();
        }
      }
      _pausedAt = null;
    } else if (state == AppLifecycleState.paused) {
      _pausedAt = DateTime.now();
      widget.appState.pauseRealtime();
      if (widget.appState.settings.floatingBubbleEnabled) {
        FloatingBubbleService.showBubble();
      }
    }
  }

  Future<void> _showQuickRateDialog() async {
    final settings = widget.appState.settings;
    final canEditManual = widget.appState.isStoreAdmin;
    final ctrl = TextEditingController(
      text: NumberFormatting.formatInput(
        settings.exchangeRateBs,
        fixedDecimals: true,
      ),
    );

    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Tasa de Cambio'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              settings.isManualRateOverride
                  ? 'Modo actual: Manual (Override)'
                  : 'Modo actual: Automático BCV (con caché offline)',
              style: Theme.of(ctx).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: ctrl,
              enabled: canEditManual,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: const [ThousandsSeparatorInputFormatter()],
              decoration: InputDecoration(
                labelText: 'Tasa manual (Bs. por 1 USD)',
                helperText: canEditManual
                    ? null
                    : 'Solo el administrador del local puede fijar tasa manual.',
                border: const OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop('api'),
            child: const Text('Actualizar BCV'),
          ),
          FilledButton(
            onPressed: canEditManual
                ? () => Navigator.of(ctx).pop('manual')
                : null,
            child: const Text('Guardar manual'),
          ),
        ],
      ),
    );

    if (action == 'api') {
      await widget.appState.refreshExchangeRateFromApi(
        clearManualOverride: canEditManual,
        forceFetch: true,
      );
    } else if (action == 'manual' && canEditManual) {
      final parsed = NumberFormatting.parseDouble(ctrl.text);
      if (parsed != null && parsed > 0) {
        await widget.appState.setManualExchangeRate(parsed);
      }
    }
    ctrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.appState,
      builder: (context, _) {
        if (widget.appState.isLoading) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }

        final settings = widget.appState.settings;
        final pendingBadgeCount =
            widget.appState.allPendingDebtItems.length +
            widget.appState.allPendingDeliveryItems.length;

        final activeScreen = switch (_selectedIndex) {
          0 => DashboardScreen(
            appState: widget.appState,
            onGoToPos: () => setState(() => _selectedIndex = 1),
            guideController: _guideController,
          ),
          1 => PosScreen(
            appState: widget.appState,
            guideController: _guideController,
            rateChipKey: _rateChipKey,
          ),
          2 => PendingScreen(
            appState: widget.appState,
            guideController: _guideController,
          ),
          _ => ReportsScreen(
            appState: widget.appState,
            guideController: _guideController,
          ),
        };

        final titles = ['Inicio', 'Mostrador', 'Pendientes', 'Reportes'];
        final tokens = H2oColors.of(context);

        if (!_startupModalPrompted) {
          if (widget.appState.shouldAutoShowOnboarding) {
            _startupModalPrompted = true;
            WidgetsBinding.instance.addPostFrameCallback((_) async {
              if (!mounted) return;
              await showOnboardingTourDialog(context);
              await widget.appState.markOnboardingSeen();
            });
          } else if (widget.appState.shouldAutoShowWhatsNew) {
            _startupModalPrompted = true;
            WidgetsBinding.instance.addPostFrameCallback((_) async {
              if (!mounted) return;
              await showWhatsNewDialog(context);
              await widget.appState.markWhatsNewSeen();
            });
          }
        }

        final isOfflineCloud = widget.appState.isCloudOfflineOrPending;
        final pendingSync = widget.appState.pendingSyncCount;
        final isConnected = widget.appState.isCloudConnected;
        final cloudSubtitle = !isConnected
            ? 'Modo local'
            : isOfflineCloud
            ? (pendingSync > 0
                  ? '$pendingSync pendiente${pendingSync == 1 ? '' : 's'} · Sin conexión'
                  : 'Sin conexión a la nube')
            : 'Sincronizado · ${widget.appState.cloudSession?.storeName ?? 'Local'}';

        return Scaffold(
          appBar: AppBar(
            titleSpacing: 14,
            title: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                H2oLogoIcon(size: 22, color: tokens.primary),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    titles[_selectedIndex],
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            bottom: PreferredSize(
              preferredSize: const Size.fromHeight(1),
              child: Divider(height: 1, color: tokens.border),
            ),
            actions: [
              // Chip de tasa de cambio interactivo (API BCV / Override manual)
              Padding(
                padding: const EdgeInsets.only(right: 2),
                child: ActionChip(
                  key: _rateChipKey,
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  labelPadding: const EdgeInsets.only(right: 4),
                  backgroundColor: tokens.refillTint,
                  side: BorderSide(color: tokens.border),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                  ),
                  avatar: widget.appState.isSyncingRate
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(
                          settings.isManualRateOverride
                              ? Icons.edit_outlined
                              : Icons.currency_exchange,
                          size: 15,
                          color: tokens.primary,
                        ),
                  label: Text(
                    '${NumberFormatting.formatInput(settings.exchangeRateBs, fixedDecimals: true)} Bs.',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 12,
                      color: tokens.ink,
                    ),
                  ),
                  onPressed: _showQuickRateDialog,
                ),
              ),
              // Nube dinámica: solo aparece en rojo si falta conexión/pendientes
              // y pasa brevemente a verde al reconectar antes de volver a ocultarse.
              _DynamicCloudAlertButton(
                appState: widget.appState,
                showOfflineRed: isOfflineCloud,
                showReconnectedGreen: _showCloudReconnected,
              ),
              // Menú agrupado (Guía interactiva, Nube y Configuración) para dejar
              // el nombre de la pantalla siempre legible al 100%.
              PopupMenuButton<String>(
                key: const Key('btn_appbar_menu'),
                tooltip: 'Menú',
                icon: const Icon(Icons.more_vert_rounded),
                onSelected: (value) {
                  if (value == 'guide') {
                    _guideController.start();
                  } else if (value == 'cloud') {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            CloudSyncScreen(appState: widget.appState),
                      ),
                    );
                  } else if (value == 'settings') {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            SettingsScreen(appState: widget.appState),
                      ),
                    );
                  }
                },
                itemBuilder: (ctx) => [
                  PopupMenuItem<String>(
                    key: const Key('menu_item_guide'),
                    value: 'guide',
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      leading: Icon(
                        Icons.help_outline_rounded,
                        color: tokens.primary,
                      ),
                      title: const Text(
                        'Guía interactiva',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: const Text('Recorrido botón por botón'),
                    ),
                  ),
                  PopupMenuItem<String>(
                    key: const Key('menu_item_cloud'),
                    value: 'cloud',
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      leading: Icon(
                        !isConnected
                            ? Icons.cloud_off_outlined
                            : isOfflineCloud
                            ? Icons.cloud_off_rounded
                            : Icons.cloud_done_outlined,
                        color: !isConnected
                            ? tokens.muted
                            : isOfflineCloud
                            ? tokens.danger
                            : tokens.success,
                      ),
                      title: const Text(
                        'Nube y Multiusuario',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        cloudSubtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  PopupMenuItem<String>(
                    key: const Key('menu_item_settings'),
                    value: 'settings',
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      leading: Icon(
                        Icons.settings_outlined,
                        color: tokens.ink,
                      ),
                      title: const Text(
                        'Configuración',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: const Text('Precios, tanques y Pago Móvil'),
                    ),
                  ),
                ],
              ),
            ],
          ),
          body: activeScreen,
          bottomNavigationBar: NavigationBar(
            selectedIndex: _selectedIndex,
            onDestinationSelected: (idx) =>
                setState(() => _selectedIndex = idx),
            destinations: [
              const NavigationDestination(
                icon: Icon(Icons.dashboard_outlined),
                selectedIcon: Icon(Icons.dashboard),
                label: 'Inicio',
              ),
              const NavigationDestination(
                icon: Icon(Icons.point_of_sale_outlined),
                selectedIcon: Icon(Icons.point_of_sale),
                label: 'Vender',
              ),
              NavigationDestination(
                icon: Badge(
                  isLabelVisible: pendingBadgeCount > 0,
                  label: Text('$pendingBadgeCount'),
                  child: const Icon(Icons.pending_actions_outlined),
                ),
                selectedIcon: Badge(
                  isLabelVisible: pendingBadgeCount > 0,
                  label: Text('$pendingBadgeCount'),
                  child: const Icon(Icons.pending_actions),
                ),
                label: 'Pendientes',
              ),
              const NavigationDestination(
                icon: Icon(Icons.bar_chart_outlined),
                selectedIcon: Icon(Icons.bar_chart),
                label: 'Reportes',
              ),
            ],
          ),
        );
      },
    );
  }
}

class _DynamicCloudAlertButton extends StatelessWidget {
  const _DynamicCloudAlertButton({
    required this.appState,
    required this.showOfflineRed,
    required this.showReconnectedGreen,
  });

  final AppState appState;
  final bool showOfflineRed;
  final bool showReconnectedGreen;

  @override
  Widget build(BuildContext context) {
    final tokens = H2oColors.of(context);
    final visible = showOfflineRed || showReconnectedGreen;
    final pending = appState.pendingSyncCount;

    return AnimatedSize(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      child: visible
          ? IconButton(
              key: Key(
                showOfflineRed
                    ? 'btn_cloud_alert_offline'
                    : 'btn_cloud_alert_reconnected',
              ),
              tooltip: showOfflineRed
                  ? (pending > 0
                        ? 'Sin conexión ($pending pendientes por subir)'
                        : 'Sin conexión a la nube')
                  : 'Conexión restablecida · Sincronizado',
              visualDensity: VisualDensity.compact,
              icon: AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                child: showOfflineRed
                    ? (pending > 0
                          ? Badge(
                              key: const ValueKey('cloud_red_badge'),
                              backgroundColor: tokens.danger,
                              label: Text('$pending'),
                              child: Icon(
                                Icons.cloud_off_rounded,
                                size: 21,
                                color: tokens.danger,
                              ),
                            )
                          : Icon(
                              Icons.cloud_off_rounded,
                              key: const ValueKey('cloud_red'),
                              size: 21,
                              color: tokens.danger,
                            ))
                    : Icon(
                        Icons.cloud_done_rounded,
                        key: const ValueKey('cloud_green'),
                        size: 21,
                        color: tokens.success,
                      ),
              ),
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => CloudSyncScreen(appState: appState),
                  ),
                );
              },
            )
          : const SizedBox.shrink(),
    );
  }
}
