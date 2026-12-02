import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../app/app_state.dart';
import '../app/app_theme.dart';
import '../data/help_content.dart';
import '../services/app_update_service.dart';
import '../services/floating_bubble_service.dart';
import '../utils/number_formatting.dart';
import '../widgets/app_update_dialog.dart';
import '../widgets/h2o_logo_icon.dart';
import '../widgets/onboarding_tour_dialog.dart';
import '../widgets/screen_help_sheet.dart';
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
  bool _onboardingPrompted = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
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

  void _onRemoteUpdateNotice() {
    final msg = widget.appState.remoteUpdateNoticeNotifier.value;
    if (msg == null || !mounted) return;
    widget.appState.remoteUpdateNoticeNotifier.value = null;
    // No interrumpir si el usuario tiene un modal/pantalla encima (ej. cobrando una venta).
    if (ModalRoute.of(context)?.isCurrent != true) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(milliseconds: 2400),
      ),
    );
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
          ),
          1 => PosScreen(appState: widget.appState),
          2 => PendingScreen(appState: widget.appState),
          _ => ReportsScreen(appState: widget.appState),
        };

        final titles = ['Inicio', 'Mostrador', 'Pendientes', 'Reportes'];
        final activeHelpScreen = switch (_selectedIndex) {
          0 => HelpScreenId.dashboard,
          1 => HelpScreenId.pos,
          2 => HelpScreenId.pending,
          _ => HelpScreenId.reports,
        };
        final tokens = H2oColors.of(context);

        if (!_onboardingPrompted && widget.appState.shouldAutoShowOnboarding) {
          _onboardingPrompted = true;
          WidgetsBinding.instance.addPostFrameCallback((_) async {
            if (!mounted) return;
            await showOnboardingTourDialog(context);
            await widget.appState.markOnboardingSeen();
          });
        }

        return Scaffold(
          appBar: AppBar(
            titleSpacing: 12,
            title: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                H2oLogoIcon(size: 22, color: tokens.primary),
                const SizedBox(width: 7),
                Flexible(
                  child: Text(
                    titles[_selectedIndex],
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
                      fontSize: 11.5,
                      color: tokens.ink,
                    ),
                  ),
                  onPressed: _showQuickRateDialog,
                ),
              ),
              // Indicador sutil de sincronización en la nube
              _CloudStatusButton(appState: widget.appState),
              IconButton(
                key: const Key('btn_screen_help'),
                tooltip: 'Ayuda de esta pantalla',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.help_outline_rounded, size: 21),
                onPressed: () => showScreenHelpSheet(
                  context,
                  screenId: activeHelpScreen,
                ),
              ),
              IconButton(
                tooltip: 'Configuración',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.settings_outlined, size: 21),
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          SettingsScreen(appState: widget.appState),
                    ),
                  );
                },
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

class _CloudStatusButton extends StatelessWidget {
  const _CloudStatusButton({required this.appState});

  final AppState appState;

  @override
  Widget build(BuildContext context) {
    final tokens = H2oColors.of(context);
    final session = appState.cloudSession;
    final pending = appState.pendingSyncCount;

    final String tooltip;
    final Widget icon;

    if (appState.isSyncingCloud) {
      tooltip = 'Sincronizando con la nube...';
      icon = const SizedBox(
        width: 18,
        height: 18,
        child: CircularProgressIndicator(strokeWidth: 2),
      );
    } else if (!appState.isCloudConnected) {
      tooltip = 'Nube y multiusuario (modo local)';
      icon = Icon(Icons.cloud_off_outlined, size: 21, color: tokens.muted);
    } else if (pending > 0) {
      tooltip = 'Pendientes por sincronizar ($pending)';
      icon = Badge(
        label: Text('$pending'),
        child: Icon(
          Icons.cloud_upload_outlined,
          size: 21,
          color: tokens.warningBorder,
        ),
      );
    } else {
      tooltip = 'Sincronizado · ${session?.storeName ?? 'Nube'}';
      icon = Icon(Icons.cloud_done_outlined, size: 21, color: tokens.success);
    }

    return IconButton(
      key: const Key('btn_cloud_sync'),
      tooltip: tooltip,
      visualDensity: VisualDensity.compact,
      icon: icon,
      onPressed: () {
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => CloudSyncScreen(appState: appState),
          ),
        );
      },
    );
  }
}
