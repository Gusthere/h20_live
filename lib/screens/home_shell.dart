import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../app/app_state.dart';
import '../app/app_theme.dart';
import '../services/app_update_service.dart';
import '../services/floating_bubble_service.dart';
import '../utils/number_formatting.dart';
import '../widgets/app_update_dialog.dart';
import '../widgets/h2o_logo_icon.dart';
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

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    FloatingBubbleService.setOpenPosHandler(() {
      if (!mounted) return;
      // Cierra cualquier pantalla encima (ej. Configuración) y lleva directo a Mostrador.
      Navigator.of(context).popUntil((route) => route.isFirst);
      setState(() => _selectedIndex = 1);
    });
    _checkUpdatesSilently();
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
    WidgetsBinding.instance.removeObserver(this);
    FloatingBubbleService.hideBubble();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      FloatingBubbleService.hideBubble();
      widget.appState.checkDailyExchangeRateIfNeeded();
    } else if (state == AppLifecycleState.paused) {
      if (widget.appState.settings.floatingBubbleEnabled) {
        FloatingBubbleService.showBubble();
      }
    }
  }

  Future<void> _showQuickRateDialog() async {
    final settings = widget.appState.settings;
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
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: const [ThousandsSeparatorInputFormatter()],
              decoration: const InputDecoration(
                labelText: 'Tasa manual (Bs. por 1 USD)',
                border: OutlineInputBorder(),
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
            onPressed: () => Navigator.of(ctx).pop('manual'),
            child: const Text('Guardar manual'),
          ),
        ],
      ),
    );

    if (action == 'api') {
      await widget.appState.refreshExchangeRateFromApi(
        clearManualOverride: true,
        forceFetch: true,
      );
    } else if (action == 'manual') {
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
        final tokens = H2oColors.of(context);

        return Scaffold(
          appBar: AppBar(
            title: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                H2oLogoIcon(size: 24, color: tokens.primary),
                const SizedBox(width: 9),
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
                padding: const EdgeInsets.only(right: 4),
                child: ActionChip(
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
                          size: 16,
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
              IconButton(
                tooltip: 'Configuración',
                icon: const Icon(Icons.settings_outlined),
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
