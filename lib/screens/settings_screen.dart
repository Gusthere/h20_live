import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../app/app_state.dart';
import '../models/app_settings.dart';
import '../services/pricing_service.dart';

/// Configuración de precios base, tasa BCV/manual, redondeo,
/// política de cobro de fiados y datos/QR de Pago Móvil (§2.1, §2.2, §2.3, §2.4).
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.appState});

  final AppState appState;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final TextEditingController _base20LUsdCtrl;
  late final TextEditingController _bottle1LBsCtrl;
  late final TextEditingController _jugWithRefillCtrl;
  late final TextEditingController _jugOnlyCtrl;
  late final TextEditingController _exchangeRateCtrl;
  late final TextEditingController _roundingMultCtrl;
  late final TextEditingController _cashToleranceCtrl;
  late final TextEditingController _bankCtrl;
  late final TextEditingController _phoneCtrl;
  late final TextEditingController _idCtrl;

  late bool _isManualRate;
  late bool _roundingEnabled;
  late DebtRatePolicy _debtRatePolicy;
  bool _isProcessingQr = false;

  @override
  void initState() {
    super.initState();
    final s = widget.appState.settings;
    _base20LUsdCtrl = TextEditingController(
      text: s.baseRefill20LUsd.toStringAsFixed(2),
    );
    _bottle1LBsCtrl = TextEditingController(
      text: s.bottle1LBs.toStringAsFixed(0),
    );
    _jugWithRefillCtrl = TextEditingController(
      text: s.jugWithRefill20LBs.toStringAsFixed(0),
    );
    _jugOnlyCtrl = TextEditingController(
      text: s.jugOnly20LBs.toStringAsFixed(0),
    );
    _exchangeRateCtrl = TextEditingController(
      text: s.exchangeRateBs.toStringAsFixed(2),
    );
    _roundingMultCtrl = TextEditingController(
      text: s.roundingMultiple.toString(),
    );
    _cashToleranceCtrl = TextEditingController(
      text: s.cashToleranceBs.toStringAsFixed(0),
    );
    _bankCtrl = TextEditingController(text: s.pagoMovilBank);
    _phoneCtrl = TextEditingController(text: s.pagoMovilPhone);
    _idCtrl = TextEditingController(text: s.pagoMovilId);

    _isManualRate = s.isManualRateOverride;
    _roundingEnabled = s.roundingEnabled;
    _debtRatePolicy = s.debtRatePolicy;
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
    _bankCtrl.dispose();
    _phoneCtrl.dispose();
    _idCtrl.dispose();
    super.dispose();
  }

  double _parseDouble(TextEditingController ctrl, double fallback) =>
      double.tryParse(ctrl.text.trim().replaceAll(',', '.')) ?? fallback;

  int _parseInt(TextEditingController ctrl, int fallback) =>
      int.tryParse(ctrl.text.trim()) ?? fallback;

  Future<void> _saveAll() async {
    final current = widget.appState.settings;
    final updated = current.copyWith(
      baseRefill20LUsd: _parseDouble(
        _base20LUsdCtrl,
        current.baseRefill20LUsd,
      ).clamp(0.01, 1000.0),
      bottle1LBs: _parseDouble(
        _bottle1LBsCtrl,
        current.bottle1LBs,
      ).clamp(0.0, 1000000.0),
      jugWithRefill20LBs: _parseDouble(
        _jugWithRefillCtrl,
        current.jugWithRefill20LBs,
      ).clamp(0.0, 10000000.0),
      jugOnly20LBs: _parseDouble(
        _jugOnlyCtrl,
        current.jugOnly20LBs,
      ).clamp(0.0, 10000000.0),
      exchangeRateBs: _parseDouble(
        _exchangeRateCtrl,
        current.exchangeRateBs,
      ).clamp(0.01, 1000000.0),
      isManualRateOverride: _isManualRate,
      roundingEnabled: _roundingEnabled,
      roundingMultiple: _parseInt(
        _roundingMultCtrl,
        current.roundingMultiple,
      ).clamp(1, 1000),
      debtRatePolicy: _debtRatePolicy,
      cashToleranceBs: _parseDouble(
        _cashToleranceCtrl,
        current.cashToleranceBs,
      ).clamp(0.0, 1000.0),
      pagoMovilBank: _bankCtrl.text.trim(),
      pagoMovilPhone: _phoneCtrl.text.trim(),
      pagoMovilId: _idCtrl.text.trim(),
    );

    await widget.appState.updateSettings(updated);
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
    );
    if (!mounted) return;
    setState(() {
      _isManualRate = widget.appState.settings.isManualRateOverride;
      _exchangeRateCtrl.text = widget.appState.settings.exchangeRateBs
          .toStringAsFixed(2);
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? 'Tasa BCV actualizada: ${PricingService.formatBs(widget.appState.settings.exchangeRateBs)}'
              : 'No se pudo consultar la API; se conserva la tasa en caché.',
        ),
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

  @override
  Widget build(BuildContext context) {
    final qrPath = widget.appState.settings.pagoMovilQrPath;
    final hasQr =
        qrPath != null && qrPath.isNotEmpty && File(qrPath).existsSync();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Configuración'),
        actions: [
          TextButton.icon(
            onPressed: _saveAll,
            icon: const Icon(Icons.save_outlined),
            label: const Text('Guardar'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          const _SectionHeader('Tasa de cambio (BCV / Manual)'),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _exchangeRateCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  onChanged: (_) {
                    if (!_isManualRate) {
                      setState(() => _isManualRate = true);
                    }
                  },
                  decoration: const InputDecoration(
                    labelText: 'Tasa Bs. por 1 USD',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.tonalIcon(
                onPressed: widget.appState.isSyncingRate
                    ? null
                    : _refreshRateApi,
                icon: const Icon(Icons.sync),
                label: const Text('BCV API'),
              ),
            ],
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Anulación manual (Override)'),
            subtitle: const Text(
              'Evita sobrescribir la tasa automáticamente al iniciar la app',
            ),
            value: _isManualRate,
            onChanged: (v) => setState(() => _isManualRate = v),
          ),

          const Divider(height: 24),
          const _SectionHeader('Precios base del catálogo'),
          TextField(
            controller: _base20LUsdCtrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Recarga 20 L (Precio Base en USD)',
              helperText: '15L = 75%, 10L = 50%, 5L = 25% automáticamente',
              prefixText: '\$ ',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _bottle1LBsCtrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Botella 1 L (Tarifa plana en Bs.)',
              suffixText: 'Bs.',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _jugWithRefillCtrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Envase 20 L + Recarga (Bs.)',
              suffixText: 'Bs.',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _jugOnlyCtrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Solo Envase 20 L sin recarga (0 = Por definir)',
              suffixText: 'Bs.',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),

          const Divider(height: 24),
          const _SectionHeader('Redondeo, fiados y efectivo'),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Redondeo superior en Bs.'),
            subtitle: const Text(
              'Ej. con múltiplo 5: 37 Bs. → 40 Bs.',
            ),
            value: _roundingEnabled,
            onChanged: (v) => setState(() => _roundingEnabled = v),
          ),
          if (_roundingEnabled) ...[
            TextField(
              controller: _roundingMultCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Múltiplo de redondeo (Bs.)',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 12),
          ],
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Cobrar fiados a tasa actual'),
            subtitle: Text(
              _debtRatePolicy == DebtRatePolicy.currentRate
                  ? 'Activo: recalcula los fiados USD usando la tasa vigente.'
                  : 'Inactivo: cobra el monto histórico exacto en Bs. del día del fiado.',
            ),
            value: _debtRatePolicy == DebtRatePolicy.currentRate,
            onChanged: (useCurrent) => setState(() {
              _debtRatePolicy = useCurrent
                  ? DebtRatePolicy.currentRate
                  : DebtRatePolicy.historical;
            }),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _cashToleranceCtrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Tolerancia en efectivo (± Bs.)',
              helperText: 'Acepta diferencias menores por falta de sencillo',
              suffixText: 'Bs.',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),

          const Divider(height: 24),
          const _SectionHeader('Pago Móvil y QR con recorte automático'),
          TextField(
            controller: _bankCtrl,
            decoration: const InputDecoration(
              labelText: 'Banco (ej. Banesco 0134 / BDV 0102)',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _phoneCtrl,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(
              labelText: 'Teléfono Pago Móvil',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _idCtrl,
            decoration: const InputDecoration(
              labelText: 'Cédula / RIF',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _isProcessingQr ? null : _pickAndCropQr,
                  icon: _isProcessingQr
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.qr_code_scanner),
                  label: Text(
                    hasQr
                        ? 'Cambiar imagen QR (Auto-Crop)'
                        : 'Subir captura QR (Auto-Crop)',
                  ),
                ),
              ),
              if (hasQr) ...[
                const SizedBox(width: 8),
                IconButton(
                  tooltip: 'Eliminar QR',
                  onPressed: () async {
                    await widget.appState.removePagoMovilQr();
                    setState(() {});
                  },
                  icon: const Icon(Icons.delete_outline, color: Colors.red),
                ),
              ],
            ],
          ),
          if (hasQr) ...[
            const SizedBox(height: 12),
            Center(
              child: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.black26),
                ),
                child: Image.file(
                  File(qrPath),
                  width: 160,
                  height: 160,
                  fit: BoxFit.contain,
                ),
              ),
            ),
          ],
          const SizedBox(height: 24),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: FilledButton(
              onPressed: _saveAll,
              child: const Text(
                'Guardar Configuración',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.title);
  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Text(
        title,
        style: Theme.of(context).textTheme.titleMedium?.copyWith(
          fontWeight: FontWeight.w800,
          color: const Color(0xFF01579B),
        ),
      ),
    );
  }
}
