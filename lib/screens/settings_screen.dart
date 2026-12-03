import 'dart:io';

import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../app/app_state.dart';
import '../app/app_theme.dart';
import '../models/app_settings.dart';
import '../models/tank.dart';
import '../models/venezuelan_banks.dart';
import '../services/app_update_service.dart';
import '../services/floating_bubble_service.dart';
import '../services/pricing_service.dart';
import '../utils/number_formatting.dart';
import '../widgets/app_update_dialog.dart';
import '../widgets/coach_mark_tour.dart';
import '../widgets/onboarding_tour_dialog.dart';
import 'cloud_sync_screen.dart';

/// Configuración organizada en 4 tarjetas limpias (Tasa, Precios, Cobro y Pago Móvil)
/// con soporte completo para modo claro y oscuro.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.appState});

  final AppState appState;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final GlobalKey _appearanceGuideKey = GlobalKey();
  final GlobalKey _rateGuideKey = GlobalKey();
  final GlobalKey _tanksGuideKey = GlobalKey();
  final GlobalKey _pagoMovilGuideKey = GlobalKey();
  final GlobalKey _saveBtnGuideKey = GlobalKey();

  late final TextEditingController _base20LUsdCtrl;
  late final TextEditingController _bottle1LBsCtrl;
  late final TextEditingController _jugWithRefillCtrl;
  late final TextEditingController _jugOnlyCtrl;
  late final TextEditingController _exchangeRateCtrl;
  late final TextEditingController _roundingMultCtrl;
  late final TextEditingController _cashToleranceCtrl;
  late final TextEditingController _rawTankCapCtrl;
  late final TextEditingController _rawTankAlertCtrl;
  late final TextEditingController _filteredTankCapCtrl;
  late final TextEditingController _filteredTankAlertCtrl;
  late final TextEditingController _rinseWasteMlCtrl;
  late final TextEditingController _filtrationYieldCtrl;
  late final TextEditingController _phoneCtrl;
  late final TextEditingController _idNumberCtrl;

  late String _selectedBankCode;
  late PagoMovilDocType _selectedDocType;
  late bool _isManualRate;
  late bool _roundingEnabled;
  late bool _cashToleranceEnabled;
  late bool _floatingBubbleEnabled;
  late DebtRatePolicy _debtRatePolicy;
  late AppThemePreference _themePreference;
  bool _isProcessingQr = false;
  bool _isCheckingUpdate = false;
  InstalledAppVersion _installedVersion = const InstalledAppVersion(
    versionName: '1.0.0',
    buildNumber: 1,
  );

  @override
  void initState() {
    super.initState();
    final s = widget.appState.settings;
    _base20LUsdCtrl = TextEditingController(
      text: NumberFormatting.formatInput(
        s.baseRefill20LUsd,
        fixedDecimals: true,
      ),
    );
    _bottle1LBsCtrl = TextEditingController(
      text: NumberFormatting.formatInput(s.bottle1LBs, maxDecimals: 0),
    );
    _jugWithRefillCtrl = TextEditingController(
      text: NumberFormatting.formatInput(
        s.jugWithRefill20LBs,
        maxDecimals: 0,
      ),
    );
    _jugOnlyCtrl = TextEditingController(
      text: NumberFormatting.formatInput(s.jugOnly20LBs, maxDecimals: 0),
    );
    _exchangeRateCtrl = TextEditingController(
      text: NumberFormatting.formatInput(
        s.exchangeRateBs,
        fixedDecimals: true,
      ),
    );
    _roundingMultCtrl = TextEditingController(
      text: NumberFormatting.formatInput(
        s.roundingMultiple.toDouble(),
        maxDecimals: 0,
      ),
    );
    _cashToleranceCtrl = TextEditingController(
      text: NumberFormatting.formatInput(s.cashToleranceBs, maxDecimals: 0),
    );
    final rawTank = widget.appState.rawTank;
    final filteredTank = widget.appState.filteredTank;
    _rawTankCapCtrl = TextEditingController(
      text: NumberFormatting.formatInput(
        rawTank.usableCapacityLiters,
        maxDecimals: 0,
      ),
    );
    _rawTankAlertCtrl = TextEditingController(
      text: NumberFormatting.formatInput(
        rawTank.lowAlertPercent.toDouble(),
        maxDecimals: 0,
      ),
    );
    _filteredTankCapCtrl = TextEditingController(
      text: NumberFormatting.formatInput(
        filteredTank.usableCapacityLiters,
        maxDecimals: 0,
      ),
    );
    _filteredTankAlertCtrl = TextEditingController(
      text: NumberFormatting.formatInput(
        filteredTank.lowAlertPercent.toDouble(),
        maxDecimals: 0,
      ),
    );
    _rinseWasteMlCtrl = TextEditingController(
      text: NumberFormatting.formatInput(
        s.bottleRinseWasteMl.toDouble(),
        maxDecimals: 0,
      ),
    );
    _filtrationYieldCtrl = TextEditingController(
      text: NumberFormatting.formatInput(
        s.filtrationYieldPercent.toDouble(),
        maxDecimals: 0,
      ),
    );
    _phoneCtrl = TextEditingController(text: s.pagoMovilPhone);
    _idNumberCtrl = TextEditingController(text: s.pagoMovilIdNumber);

    _selectedBankCode =
        VenezuelanBanks.findByCode(s.pagoMovilBankCode)?.code ?? '';
    _selectedDocType =
        PagoMovilDocType.fromCode(s.pagoMovilDocType) ?? PagoMovilDocType.v;
    _isManualRate = s.isManualRateOverride;
    _roundingEnabled = s.roundingEnabled;
    _cashToleranceEnabled = s.cashToleranceEnabled;
    _floatingBubbleEnabled = s.floatingBubbleEnabled;
    _debtRatePolicy = s.debtRatePolicy;
    _themePreference = s.themePreference;
    _loadInstalledVersion();
  }

  Future<void> _loadInstalledVersion() async {
    final version = await AppUpdateService.getInstalledVersion();
    if (mounted) setState(() => _installedVersion = version);
  }

  Future<void> _checkForUpdatesManually() async {
    if (_isCheckingUpdate) return;
    setState(() => _isCheckingUpdate = true);
    try {
      final update = await AppUpdateService.checkForUpdate();
      if (!mounted) return;
      if (update != null) {
        await showAppUpdateDialog(
          context,
          info: update,
          mandatory: update.isMandatoryFor(_installedVersion.buildNumber),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Ya tienes la última versión disponible (v${_installedVersion.versionName}).',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isCheckingUpdate = false);
    }
  }

  @override
  void dispose() {
    _base20LUsdCtrl.dispose();
    _bottle1LBsCtrl.dispose();
    _jugWithRefillCtrl.dispose();
    _jugOnlyCtrl.dispose();
    _exchangeRateCtrl.dispose();
    _roundingMultCtrl.dispose();
    _cashToleranceCtrl.dispose();
    _rawTankCapCtrl.dispose();
    _rawTankAlertCtrl.dispose();
    _filteredTankCapCtrl.dispose();
    _filteredTankAlertCtrl.dispose();
    _rinseWasteMlCtrl.dispose();
    _filtrationYieldCtrl.dispose();
    _phoneCtrl.dispose();
    _idNumberCtrl.dispose();
    super.dispose();
  }

  double? _tryParseDouble(String? raw) => NumberFormatting.parseDouble(raw);

  String? _validatePositiveDouble(String? value, String label) {
    final parsed = _tryParseDouble(value);
    if (parsed == null) return 'Número inválido';
    if (parsed <= 0) return '$label debe ser > 0';
    return null;
  }

  String? _validateNonNegativeDouble(String? value, String label) {
    final parsed = _tryParseDouble(value);
    if (parsed == null) return 'Número inválido';
    if (parsed < 0) return '$label debe ser ≥ 0';
    return null;
  }

  String? _validateRoundingMultiple(String? value) {
    final parsed = NumberFormatting.parseInt(value);
    if (parsed == null) return 'Entero inválido';
    if (parsed < 1 || parsed > 1000) return 'Entre 1 y 1.000';
    return null;
  }

  String? _validateAlertPercent(String? value) {
    final parsed = NumberFormatting.parseInt(value);
    if (parsed == null) return 'Entero inválido';
    if (parsed < 1 || parsed > 50) return 'Entre 1% y 50%';
    return null;
  }

  String? _validateRinseWasteMl(String? value) {
    final parsed = NumberFormatting.parseInt(value);
    if (parsed == null) return 'Entero inválido';
    if (parsed < 0 || parsed > 5000) return 'Entre 0 y 5.000 ml';
    return null;
  }

  String? _validateFiltrationYield(String? value) {
    final parsed = NumberFormatting.parseInt(value);
    if (parsed == null) return 'Entero inválido';
    if (parsed < 10 || parsed > 100) return 'Entre 10% y 100%';
    return null;
  }

  Future<void> _toggleFloatingBubble(bool enabled) async {
    if (enabled) {
      final hasPerm = await FloatingBubbleService.hasPermission();
      if (!hasPerm) {
        await FloatingBubbleService.requestPermission();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Activa el permiso "Mostrar sobre otras aplicaciones" para H2O Live.',
              ),
            ),
          );
        }
      }
    } else {
      await FloatingBubbleService.hideBubble();
    }

    if (!mounted) return;
    setState(() => _floatingBubbleEnabled = enabled);
    await widget.appState.updateSettings(
      widget.appState.settings.copyWith(floatingBubbleEnabled: enabled),
    );
  }

  Future<void> _saveAll() async {
    if (!widget.appState.isStoreAdmin) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Solo el administrador del local puede modificar precios, tasa manual o Pago Móvil.',
          ),
        ),
      );
      return;
    }
    final form = _formKey.currentState;
    if (form == null || !form.validate()) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Revisa los campos marcados antes de guardar.'),
        ),
      );
      return;
    }

    final current = widget.appState.settings;
    final switchedFromManualToApi =
        current.isManualRateOverride && !_isManualRate;
    final cleanIdNumber = _idNumberCtrl.text.trim();
    final updated = current.copyWith(
      baseRefill20LUsd: _tryParseDouble(_base20LUsdCtrl.text)!,
      bottle1LBs: _tryParseDouble(_bottle1LBsCtrl.text)!,
      jugWithRefill20LBs: _tryParseDouble(_jugWithRefillCtrl.text)!,
      jugOnly20LBs: _tryParseDouble(_jugOnlyCtrl.text)!,
      exchangeRateBs: _tryParseDouble(_exchangeRateCtrl.text)!,
      isManualRateOverride: _isManualRate,
      roundingEnabled: _roundingEnabled,
      roundingMultiple: _roundingEnabled
          ? NumberFormatting.parseInt(_roundingMultCtrl.text)!
          : current.roundingMultiple,
      debtRatePolicy: _debtRatePolicy,
      cashToleranceEnabled: _cashToleranceEnabled,
      cashToleranceBs: _cashToleranceEnabled
          ? _tryParseDouble(_cashToleranceCtrl.text)!
          : current.cashToleranceBs,
      bottleRinseWasteMl: NumberFormatting.parseInt(_rinseWasteMlCtrl.text)!,
      filtrationYieldPercent:
          NumberFormatting.parseInt(_filtrationYieldCtrl.text)!,
      floatingBubbleEnabled: _floatingBubbleEnabled,
      pagoMovilBankCode: _selectedBankCode,
      pagoMovilPhone: _phoneCtrl.text.trim(),
      pagoMovilDocType: cleanIdNumber.isEmpty ? '' : _selectedDocType.code,
      pagoMovilIdNumber: cleanIdNumber,
      themePreference: _themePreference,
    );

    await widget.appState.updateSettings(updated);
    await widget.appState.updateTankConfig(
      tankId: TankId.rawWater,
      usableCapacityLiters: _tryParseDouble(_rawTankCapCtrl.text)!,
      lowAlertPercent: NumberFormatting.parseInt(_rawTankAlertCtrl.text)!,
    );
    await widget.appState.updateTankConfig(
      tankId: TankId.filteredWater,
      usableCapacityLiters: _tryParseDouble(_filteredTankCapCtrl.text)!,
      lowAlertPercent: NumberFormatting.parseInt(_filteredTankAlertCtrl.text)!,
    );
    if (switchedFromManualToApi) {
      // Al pasar de modo manual a API, sincroniza la tasa inmediatamente.
      widget.appState.refreshExchangeRateFromApi(
        clearManualOverride: true,
        forceFetch: true,
      );
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Configuración guardada')),
      );
      Navigator.of(context).pop();
    }
  }

  Future<void> _refreshRateApi() async {
    final ok = await widget.appState.refreshExchangeRateFromApi(
      clearManualOverride: true,
      forceFetch: true,
    );
    if (!mounted) return;
    setState(() {
      _isManualRate = widget.appState.settings.isManualRateOverride;
      _exchangeRateCtrl.text = NumberFormatting.formatInput(
        widget.appState.settings.exchangeRateBs,
        fixedDecimals: true,
      );
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? 'Tasa BCV actualizada: ${PricingService.formatBs(widget.appState.settings.exchangeRateBs)}'
              : 'Sin conexión; se mantiene la tasa en caché.',
        ),
      ),
    );
  }

  Future<void> _confirmResetCalibration() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Borrar calibración fotográfica'),
        content: const Text(
          'Se borrarán los puntos 0% y 100% compartidos por ambos tanques. La próxima vez que uses "Medir con foto" podrás calibrarlos nuevamente.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Borrar'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await widget.appState.clearTankPhotoCalibration();
    if (!mounted) return;
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Calibración fotográfica borrada para ambos tanques.'),
      ),
    );
  }

  Future<void> _pickAndCropQr() async {
    if (_isProcessingQr) return;
    setState(() => _isProcessingQr = true);
    try {
      final result = await widget.appState.updatePagoMovilQrFromGallery();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result.isSuccess
                ? 'Código QR detectado y recortado automáticamente.'
                : (result.errorMessage ?? 'No se detectó un QR válido.'),
          ),
        ),
      );
      setState(() {});
    } finally {
      if (mounted) setState(() => _isProcessingQr = false);
    }
  }

  void _launchGuide() {
    if (!mounted) return;
    showCoachMarkTour(
      context,
      sectionTitle: 'Configuración',
      steps: [
        CoachMarkStep(
          targetKey: _appearanceGuideKey,
          icon: Icons.palette_outlined,
          title: 'Preferencias de tu teléfono',
          description:
              'Tema (Sistema/Claro/Oscuro) y Burbuja flotante son solo de este teléfono y funcionan para cualquier rol.',
        ),
        CoachMarkStep(
          targetKey: _rateGuideKey,
          icon: Icons.currency_exchange_rounded,
          title: 'Tasa, precios y reglas',
          description:
              'Los Administradores pueden fijar tasa manual, precio base de 20 L, redondeo y política de fiados. Para Operadores es solo lectura.',
        ),
        CoachMarkStep(
          targetKey: _tanksGuideKey,
          icon: Icons.water_drop_outlined,
          title: 'Tanques, enjuague y filtración',
          description:
              'Define la capacidad útil de ambos tanques, la merma por enjuague (ml) y el rendimiento de filtración (50% por defecto).',
        ),
        CoachMarkStep(
          targetKey: _pagoMovilGuideKey,
          icon: Icons.qr_code_2_rounded,
          title: 'Pago Móvil y recorte QR local',
          description:
              'Al subir una captura bancaria, la app detecta y recorta el código QR 100% en tu teléfono y lo comparte con todo el local.',
        ),
        CoachMarkStep(
          targetKey: _saveBtnGuideKey,
          icon: Icons.check_rounded,
          title: 'Guardar cambios',
          description:
              'Confirma aquí todos los ajustes comerciales para aplicarlos y sincronizarlos con el resto del equipo.',
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = H2oColors.of(context);
    final isAdmin = widget.appState.isStoreAdmin;
    final cloudSession = widget.appState.cloudSession;
    final pendingSync = widget.appState.pendingSyncCount;
    final qrPath = widget.appState.settings.pagoMovilQrPath;
    final hasQr =
        qrPath != null && qrPath.isNotEmpty && File(qrPath).existsSync();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Configuración'),
        actions: [
          IconButton(
            key: const Key('btn_settings_help'),
            tooltip: 'Guía interactiva de Configuración',
            icon: const Icon(Icons.help_outline_rounded),
            onPressed: _launchGuide,
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Divider(height: 1, color: tokens.border),
        ),
      ),
      body: Form(
        key: _formKey,
        autovalidateMode: AutovalidateMode.onUserInteraction,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          children: [
            if (!isAdmin) ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: tokens.warningBg,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: tokens.warningBorder),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.lock_outline_rounded,
                      size: 18,
                      color: tokens.warningBorder,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Modo Operador: puedes cambiar tema y burbuja flotante, pero precios, redondeo, tasa manual y Pago Móvil son solo lectura.',
                        style: TextStyle(fontSize: 12, color: tokens.ink),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
            ],
            // 0. Apariencia y Acceso Rápido (Sistema / Claro / Oscuro + Burbuja flotante)
            _SettingsCard(
              key: _appearanceGuideKey,
              icon: Icons.palette_outlined,
              title: 'Apariencia y acceso rápido',
              subtitle: 'Se aplica y guarda al instante',
              child: Column(
                children: [
                  SizedBox(
                    width: double.infinity,
                    child: SegmentedButton<AppThemePreference>(
                      key: const Key('segmented_theme_mode'),
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(
                          value: AppThemePreference.system,
                          label: Text('Sistema', maxLines: 1),
                          icon: Icon(Icons.brightness_auto_rounded, size: 17),
                        ),
                        ButtonSegment(
                          value: AppThemePreference.light,
                          label: Text('Claro', maxLines: 1),
                          icon: Icon(Icons.light_mode_outlined, size: 17),
                        ),
                        ButtonSegment(
                          value: AppThemePreference.dark,
                          label: Text('Oscuro', maxLines: 1),
                          icon: Icon(Icons.dark_mode_outlined, size: 17),
                        ),
                      ],
                      selected: {_themePreference},
                      onSelectionChanged: (selected) {
                        final next = selected.first;
                        setState(() => _themePreference = next);
                        widget.appState.setThemePreference(next);
                      },
                    ),
                  ),
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 10),
                    child: Divider(),
                  ),
                  _CleanSwitchRow(
                    title: 'Burbuja flotante de mostrador',
                    subtitle:
                        'Flota sobre otras apps al salir para volver rápido a Vender',
                    value: _floatingBubbleEnabled,
                    onChanged: _toggleFloatingBubble,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // 1. Tasa de Cambio
            _SettingsCard(
              key: _rateGuideKey,
              icon: Icons.currency_exchange_rounded,
              title: 'Tasa de cambio',
              subtitle: widget.appState.settings.rateUpdatedAt != null
                  ? 'Última actualización: ${DateFormat('dd/MM/yyyy HH:mm').format(widget.appState.settings.rateUpdatedAt!)}'
                  : 'BCV automático con respaldo manual offline',
              readOnlyBadge: !isAdmin,
              child: Column(
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: _exchangeRateCtrl,
                          enabled: isAdmin,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          inputFormatters: const [
                            ThousandsSeparatorInputFormatter(),
                          ],
                          validator: (v) =>
                              _validatePositiveDouble(v, 'La tasa'),
                          onChanged: (_) {
                            if (!_isManualRate) {
                              setState(() => _isManualRate = true);
                            }
                          },
                          decoration: const InputDecoration(
                            labelText: 'Bs. por 1 USD',
                            suffixText: 'Bs.',
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      SizedBox(
                        height: 46,
                        child: FilledButton.tonalIcon(
                          onPressed: (!isAdmin || widget.appState.isSyncingRate)
                              ? null
                              : _refreshRateApi,
                          icon: const Icon(Icons.sync_rounded, size: 18),
                          label: const Text('BCV'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  _CleanSwitchRow(
                    title: 'Mantener tasa manual',
                    subtitle: 'No sobrescribir con BCV al abrir la app',
                    value: _isManualRate,
                    onChanged: isAdmin
                        ? (v) => setState(() => _isManualRate = v)
                        : null,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // 2. Precios del Catálogo (grilla compacta 2x2)
            _SettingsCard(
              icon: Icons.sell_outlined,
              title: 'Precios del catálogo',
              subtitle: '15 L (75%), 10 L (50%) y 5 L (25%) se calculan solos',
              readOnlyBadge: !isAdmin,
              child: Column(
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: _base20LUsdCtrl,
                          enabled: isAdmin,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          inputFormatters: const [
                            ThousandsSeparatorInputFormatter(),
                          ],
                          validator: (v) =>
                              _validatePositiveDouble(v, 'Recarga 20 L'),
                          decoration: const InputDecoration(
                            labelText: 'Recarga 20 L',
                            prefixText: '\$ ',
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextFormField(
                          controller: _bottle1LBsCtrl,
                          enabled: isAdmin,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          inputFormatters: const [
                            ThousandsSeparatorInputFormatter(),
                          ],
                          validator: (v) =>
                              _validateNonNegativeDouble(v, 'Botella 1 L'),
                          decoration: const InputDecoration(
                            labelText: 'Botella 1 L',
                            suffixText: 'Bs.',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: _jugWithRefillCtrl,
                          enabled: isAdmin,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          inputFormatters: const [
                            ThousandsSeparatorInputFormatter(),
                          ],
                          validator: (v) => _validateNonNegativeDouble(
                            v,
                            'Envase + Recarga',
                          ),
                          decoration: const InputDecoration(
                            labelText: 'Envase + 20 L',
                            suffixText: 'Bs.',
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextFormField(
                          controller: _jugOnlyCtrl,
                          enabled: isAdmin,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          inputFormatters: const [
                            ThousandsSeparatorInputFormatter(),
                          ],
                          validator: (v) =>
                              _validateNonNegativeDouble(v, 'Solo Envase'),
                          decoration: const InputDecoration(
                            labelText: 'Solo Envase',
                            hintText: '0 = Por definir',
                            suffixText: 'Bs.',
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // 3. Reglas de Cobro
            _SettingsCard(
              icon: Icons.tune_rounded,
              title: 'Reglas de cobro',
              subtitle: 'Redondeo, política de fiados y sencillo en efectivo',
              readOnlyBadge: !isAdmin,
              child: Column(
                children: [
                  _CleanSwitchRow(
                    title: 'Redondeo superior en Bs.',
                    subtitle: 'Ej. múltiplo 5: 37 Bs. → 40 Bs.',
                    value: _roundingEnabled,
                    onChanged: isAdmin
                        ? (v) => setState(() => _roundingEnabled = v)
                        : null,
                  ),
                  if (_roundingEnabled) ...[
                    const SizedBox(height: 8),
                    TextFormField(
                      controller: _roundingMultCtrl,
                      enabled: isAdmin,
                      keyboardType: TextInputType.number,
                      inputFormatters: const [
                        ThousandsSeparatorInputFormatter(allowDecimal: false),
                      ],
                      validator: _validateRoundingMultiple,
                      decoration: const InputDecoration(
                        labelText: 'Múltiplo de redondeo',
                        suffixText: 'Bs.',
                      ),
                    ),
                  ],
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 10),
                    child: Divider(),
                  ),
                  _CleanSwitchRow(
                    title: 'Limitar faltante en efectivo',
                    subtitle: 'Si pagan de más siempre se permite',
                    value: _cashToleranceEnabled,
                    onChanged: isAdmin
                        ? (v) => setState(() => _cashToleranceEnabled = v)
                        : null,
                  ),
                  if (_cashToleranceEnabled) ...[
                    const SizedBox(height: 8),
                    TextFormField(
                      controller: _cashToleranceCtrl,
                      enabled: isAdmin,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      inputFormatters: const [
                        ThousandsSeparatorInputFormatter(),
                      ],
                      validator: (v) =>
                          _validateNonNegativeDouble(v, 'Margen de faltante'),
                      decoration: const InputDecoration(
                        labelText: 'Margen máximo de faltante',
                        suffixText: 'Bs.',
                      ),
                    ),
                  ],
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 10),
                    child: Divider(),
                  ),
                  _CleanSwitchRow(
                    title: 'Fiados a tasa actual',
                    subtitle: _debtRatePolicy == DebtRatePolicy.currentRate
                        ? 'Recalcula recargas fiadas con la tasa vigente'
                        : 'Cobra el monto histórico en Bs. del día del fiado',
                    value: _debtRatePolicy == DebtRatePolicy.currentRate,
                    onChanged: isAdmin
                        ? (useCurrent) => setState(() {
                            _debtRatePolicy = useCurrent
                                ? DebtRatePolicy.currentRate
                                : DebtRatePolicy.historical;
                          })
                        : null,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // 4. Tanques y mermas
            _SettingsCard(
              key: _tanksGuideKey,
              icon: Icons.water_drop_outlined,
              title: 'Tanques y mermas',
              subtitle:
                  'Capacidad útil (0% = corte de succión) y enjuague por botellón',
              readOnlyBadge: !isAdmin,
              child: Column(
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: 3,
                        child: TextFormField(
                          controller: _rawTankCapCtrl,
                          enabled: isAdmin,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          inputFormatters: const [
                            ThousandsSeparatorInputFormatter(),
                          ],
                          validator: (v) =>
                              _validatePositiveDouble(v, 'Tanque 1'),
                          decoration: const InputDecoration(
                            labelText: 'Tanque 1 (Cruda)',
                            suffixText: 'L',
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 2,
                        child: TextFormField(
                          controller: _rawTankAlertCtrl,
                          enabled: isAdmin,
                          keyboardType: TextInputType.number,
                          inputFormatters: const [
                            ThousandsSeparatorInputFormatter(
                              allowDecimal: false,
                            ),
                          ],
                          validator: _validateAlertPercent,
                          decoration: const InputDecoration(
                            labelText: 'Alerta ≤',
                            suffixText: '%',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: 3,
                        child: TextFormField(
                          controller: _filteredTankCapCtrl,
                          enabled: isAdmin,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          inputFormatters: const [
                            ThousandsSeparatorInputFormatter(),
                          ],
                          validator: (v) =>
                              _validatePositiveDouble(v, 'Tanque 2'),
                          decoration: const InputDecoration(
                            labelText: 'Tanque 2 (Filtrada)',
                            suffixText: 'L',
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 2,
                        child: TextFormField(
                          controller: _filteredTankAlertCtrl,
                          enabled: isAdmin,
                          keyboardType: TextInputType.number,
                          inputFormatters: const [
                            ThousandsSeparatorInputFormatter(
                              allowDecimal: false,
                            ),
                          ],
                          validator: _validateAlertPercent,
                          decoration: const InputDecoration(
                            labelText: 'Alerta ≤',
                            suffixText: '%',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    key: const Key('field_rinse_waste_ml'),
                    controller: _rinseWasteMlCtrl,
                    enabled: isAdmin,
                    keyboardType: TextInputType.number,
                    inputFormatters: const [
                      ThousandsSeparatorInputFormatter(allowDecimal: false),
                    ],
                    validator: _validateRinseWasteMl,
                    decoration: const InputDecoration(
                      labelText: 'Merma de enjuague por botellón',
                      helperText:
                          'Se descuenta de Agua Filtrada en recargas (no en botella 1 L)',
                      suffixText: 'ml',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    key: const Key('field_filtration_yield_percent'),
                    controller: _filtrationYieldCtrl,
                    enabled: isAdmin,
                    keyboardType: TextInputType.number,
                    inputFormatters: const [
                      ThousandsSeparatorInputFormatter(allowDecimal: false),
                    ],
                    validator: _validateFiltrationYield,
                    decoration: const InputDecoration(
                      labelText: 'Rendimiento de filtración (Cruda → Filtrada)',
                      helperText:
                          '50% = se pierde la mitad (200 L cruda → 100 L filtrada)',
                      suffixText: '%',
                    ),
                  ),
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 10),
                    child: Divider(),
                  ),
                  _TankCalibrationRow(
                    tank: widget.appState.rawTank,
                    onReset: _confirmResetCalibration,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // 5. Pago Móvil y QR
            _SettingsCard(
              key: _pagoMovilGuideKey,
              icon: Icons.qr_code_2_rounded,
              title: 'Pago Móvil y QR',
              subtitle: 'Se muestran en mostrador y recordatorios de WhatsApp',
              readOnlyBadge: !isAdmin,
              child: Column(
                children: [
                  DropdownButtonFormField<String>(
                    key: const Key('dropdown_pago_movil_bank'),
                    initialValue: _selectedBankCode,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Banco'),
                    items: [
                      const DropdownMenuItem<String>(
                        value: '',
                        child: Text('Sin seleccionar'),
                      ),
                      for (final bank in VenezuelanBanks.all)
                        DropdownMenuItem<String>(
                          value: bank.code,
                          child: Text(
                            bank.displayLabel,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: isAdmin
                        ? (value) {
                            setState(() => _selectedBankCode = value ?? '');
                          }
                        : null,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    key: const Key('field_pago_movil_phone'),
                    controller: _phoneCtrl,
                    enabled: isAdmin,
                    keyboardType: TextInputType.phone,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(11),
                    ],
                    validator: VenezuelanBanks.validatePhone,
                    decoration: const InputDecoration(
                      labelText: 'Teléfono',
                      hintText: '04141234567',
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 88,
                        child: DropdownButtonFormField<PagoMovilDocType>(
                          key: const Key('dropdown_pago_movil_doc_type'),
                          initialValue: _selectedDocType,
                          decoration: const InputDecoration(labelText: 'Tipo'),
                          items: PagoMovilDocType.values
                              .map(
                                (doc) => DropdownMenuItem(
                                  value: doc,
                                  child: Text(doc.label),
                                ),
                              )
                              .toList(),
                          onChanged: isAdmin
                              ? (value) {
                                  if (value != null) {
                                    setState(() => _selectedDocType = value);
                                    _formKey.currentState?.validate();
                                  }
                                }
                              : null,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextFormField(
                          key: const Key('field_pago_movil_id_number'),
                          controller: _idNumberCtrl,
                          enabled: isAdmin,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                            LengthLimitingTextInputFormatter(12),
                          ],
                          validator: (v) =>
                              VenezuelanBanks.validateDocumentNumber(
                                rawNumber: v,
                                docType: _selectedDocType,
                              ),
                          decoration: const InputDecoration(
                            labelText: 'Número de documento',
                            hintText: 'Solo números',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: (!isAdmin || _isProcessingQr)
                              ? null
                              : _pickAndCropQr,
                          icon: _isProcessingQr
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.qr_code_scanner_rounded),
                          label: Text(
                            hasQr
                                ? 'Cambiar QR (Auto-Crop)'
                                : 'Subir captura QR',
                          ),
                        ),
                      ),
                      if (hasQr) ...[
                        const SizedBox(width: 8),
                        IconButton.outlined(
                          tooltip: 'Eliminar QR',
                          onPressed: !isAdmin
                              ? null
                              : () async {
                                  await widget.appState.removePagoMovilQr();
                                  setState(() {});
                                },
                          icon: Icon(
                            Icons.delete_outline_rounded,
                            color: tokens.danger,
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (hasQr) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: tokens.border),
                      ),
                      child: Image.file(
                        File(qrPath),
                        width: 148,
                        height: 148,
                        fit: BoxFit.contain,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 14),

            // 6. Nube y multiusuario
            _SettingsCard(
              icon: Icons.cloud_sync_outlined,
              title: 'Nube y multiusuario',
              subtitle: cloudSession == null
                  ? 'Modo local · vincula tu cuenta para sincronizar dispositivos'
                  : cloudSession.hasActiveStore
                  ? '${cloudSession.storeName} · ${cloudSession.role.label} · ${pendingSync > 0 ? '$pendingSync por subir' : 'Al día'}'
                  : 'Sesión activa (@${cloudSession.username}) · falta vincular local',
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.tonalIcon(
                  key: const Key('btn_open_cloud_sync'),
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            CloudSyncScreen(appState: widget.appState),
                      ),
                    );
                  },
                  icon: Icon(
                    widget.appState.isCloudConnected
                        ? Icons.cloud_done_outlined
                        : Icons.cloud_upload_outlined,
                    size: 18,
                  ),
                  label: Text(
                    widget.appState.isCloudConnected
                        ? 'Gestionar nube y equipo'
                        : 'Conectar a la nube',
                  ),
                ),
              ),
            ),
            const SizedBox(height: 14),

            // 7. Aplicación y actualizaciones
            _SettingsCard(
              icon: Icons.system_update_rounded,
              title: 'Aplicación y actualizaciones',
              subtitle:
                  'Versión instalada: v${_installedVersion.versionName} (build ${_installedVersion.buildNumber})',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  OutlinedButton.icon(
                    onPressed:
                        _isCheckingUpdate ? null : _checkForUpdatesManually,
                    icon: _isCheckingUpdate
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.refresh_rounded, size: 18),
                    label: Text(
                      _isCheckingUpdate
                          ? 'Buscando actualizaciones...'
                          : 'Buscar actualizaciones',
                    ),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    key: const Key('btn_reopen_onboarding_tour'),
                    onPressed: () => showOnboardingTourDialog(context),
                    icon: const Icon(Icons.menu_book_outlined, size: 18),
                    label: const Text('Ver guía rápida de bienvenida'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: tokens.card,
          border: Border(top: BorderSide(color: tokens.border)),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
            child: SizedBox(
              key: _saveBtnGuideKey,
              width: double.infinity,
              height: 48,
              child: FilledButton.icon(
                key: const Key('btn_save_settings'),
                onPressed: isAdmin ? _saveAll : null,
                icon: Icon(
                  isAdmin ? Icons.check_rounded : Icons.lock_outline_rounded,
                  size: 20,
                ),
                label: Text(
                  isAdmin
                      ? 'Guardar cambios'
                      : 'Solo lectura (requiere Admin)',
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SettingsCard extends StatelessWidget {
  const _SettingsCard({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.child,
    this.readOnlyBadge = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Widget child;
  final bool readOnlyBadge;

  @override
  Widget build(BuildContext context) {
    final tokens = H2oColors.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: tokens.refillTint,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(icon, size: 19, color: tokens.primary),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              title,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                                color: tokens.ink,
                              ),
                            ),
                          ),
                          if (readOnlyBadge) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: tokens.neutralTint,
                                borderRadius: BorderRadius.circular(99),
                                border: Border.all(color: tokens.border),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.lock_outline_rounded,
                                    size: 11,
                                    color: tokens.muted,
                                  ),
                                  const SizedBox(width: 3),
                                  Text(
                                    'Solo lectura',
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w700,
                                      color: tokens.muted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                      Text(
                        subtitle,
                        style: TextStyle(fontSize: 12, color: tokens.muted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Opacity(
              opacity: readOnlyBadge ? 0.72 : 1.0,
              child: child,
            ),
          ],
        ),
      ),
    );
  }
}

class _TankCalibrationRow extends StatelessWidget {
  const _TankCalibrationRow({
    required this.tank,
    required this.onReset,
  });

  final TankEntity tank;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    final tokens = H2oColors.of(context);
    final hasAny = tank.calibRMin != null || tank.calibRMax != null;
    final statusText = tank.isPhotoCalibrated
        ? 'Calibrado (0% y 100%)'
        : tank.calibRMin != null
            ? 'Solo 0% guardado (falta 100%)'
            : tank.calibRMax != null
                ? 'Solo 100% guardado (falta 0%)'
                : 'Sin calibrar';

    return Row(
      children: [
        Icon(
          tank.isPhotoCalibrated
              ? Icons.verified_outlined
              : Icons.camera_alt_outlined,
          size: 18,
          color: tank.isPhotoCalibrated ? tokens.success : tokens.muted,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Calibración por foto (ambos tanques)',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: tokens.ink,
                ),
              ),
              Text(
                statusText,
                style: TextStyle(fontSize: 11.5, color: tokens.muted),
              ),
            ],
          ),
        ),
        if (hasAny)
          TextButton(
            onPressed: onReset,
            style: TextButton.styleFrom(
              foregroundColor: tokens.danger,
              visualDensity: VisualDensity.compact,
            ),
            child: const Text('Borrar'),
          ),
      ],
    );
  }
}

class _CleanSwitchRow extends StatelessWidget {
  const _CleanSwitchRow({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final tokens = H2oColors.of(context);
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: tokens.ink,
                ),
              ),
              Text(
                subtitle,
                style: TextStyle(fontSize: 12, color: tokens.muted),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Switch(value: value, onChanged: onChanged),
      ],
    );
  }
}
