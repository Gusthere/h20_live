import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app/app_state.dart';
import '../models/app_settings.dart';
import '../models/venezuelan_banks.dart';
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
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();

  late final TextEditingController _base20LUsdCtrl;
  late final TextEditingController _bottle1LBsCtrl;
  late final TextEditingController _jugWithRefillCtrl;
  late final TextEditingController _jugOnlyCtrl;
  late final TextEditingController _exchangeRateCtrl;
  late final TextEditingController _roundingMultCtrl;
  late final TextEditingController _cashToleranceCtrl;
  late final TextEditingController _phoneCtrl;
  late final TextEditingController _idNumberCtrl;

  late String _selectedBankCode;
  late PagoMovilDocType _selectedDocType;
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
    _phoneCtrl = TextEditingController(text: s.pagoMovilPhone);
    _idNumberCtrl = TextEditingController(text: s.pagoMovilIdNumber);

    _selectedBankCode = VenezuelanBanks.findByCode(s.pagoMovilBankCode)?.code ??
        '';
    _selectedDocType =
        PagoMovilDocType.fromCode(s.pagoMovilDocType) ?? PagoMovilDocType.v;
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
    _phoneCtrl.dispose();
    _idNumberCtrl.dispose();
    super.dispose();
  }

  double? _tryParseDouble(String? raw) =>
      double.tryParse((raw ?? '').trim().replaceAll(',', '.'));

  String? _validatePositiveDouble(String? value, String label) {
    final parsed = _tryParseDouble(value);
    if (parsed == null) return 'Ingresa un número válido en $label';
    if (parsed <= 0) return '$label debe ser mayor a 0';
    return null;
  }

  String? _validateNonNegativeDouble(String? value, String label) {
    final parsed = _tryParseDouble(value);
    if (parsed == null) return 'Ingresa un número válido en $label';
    if (parsed < 0) return '$label no puede ser negativo';
    return null;
  }

  String? _validateRoundingMultiple(String? value) {
    final parsed = int.tryParse((value ?? '').trim());
    if (parsed == null) return 'Ingresa un entero válido';
    if (parsed < 1 || parsed > 1000) return 'Debe estar entre 1 y 1000';
    return null;
  }

  Future<void> _saveAll() async {
    final form = _formKey.currentState;
    if (form == null || !form.validate()) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Revisa los campos con error antes de guardar.'),
        ),
      );
      return;
    }

    final current = widget.appState.settings;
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
          ? int.parse(_roundingMultCtrl.text.trim())
          : current.roundingMultiple,
      debtRatePolicy: _debtRatePolicy,
      cashToleranceBs: _tryParseDouble(_cashToleranceCtrl.text)!,
      pagoMovilBankCode: _selectedBankCode,
      pagoMovilPhone: _phoneCtrl.text.trim(),
      pagoMovilDocType: cleanIdNumber.isEmpty ? '' : _selectedDocType.code,
      pagoMovilIdNumber: cleanIdNumber,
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
            key: const Key('btn_save_settings_top'),
            onPressed: _saveAll,
            icon: const Icon(Icons.save_outlined),
            label: const Text('Guardar'),
          ),
        ],
      ),
      body: Form(
        key: _formKey,
        autovalidateMode: AutovalidateMode.onUserInteraction,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          children: [
            const _SectionHeader('Tasa de cambio (BCV / Manual)'),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _exchangeRateCtrl,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    validator: (v) => _validatePositiveDouble(v, 'la tasa'),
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
            TextFormField(
              controller: _base20LUsdCtrl,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              validator: (v) =>
                  _validatePositiveDouble(v, 'el precio base 20 L'),
              decoration: const InputDecoration(
                labelText: 'Recarga 20 L (Precio Base en USD)',
                helperText: '15L = 75%, 10L = 50%, 5L = 25% automáticamente',
                prefixText: '\$ ',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _bottle1LBsCtrl,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              validator: (v) => _validateNonNegativeDouble(v, 'Botella 1 L'),
              decoration: const InputDecoration(
                labelText: 'Botella 1 L (Tarifa plana en Bs.)',
                suffixText: 'Bs.',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _jugWithRefillCtrl,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              validator: (v) =>
                  _validateNonNegativeDouble(v, 'Envase + Recarga'),
              decoration: const InputDecoration(
                labelText: 'Envase 20 L + Recarga (Bs.)',
                suffixText: 'Bs.',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _jugOnlyCtrl,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              validator: (v) => _validateNonNegativeDouble(v, 'Solo Envase'),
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
              TextFormField(
                controller: _roundingMultCtrl,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                validator: _validateRoundingMultiple,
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
            TextFormField(
              controller: _cashToleranceCtrl,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              validator: (v) => _validateNonNegativeDouble(v, 'la tolerancia'),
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
            DropdownButtonFormField<String>(
              key: const Key('dropdown_pago_movil_bank'),
              initialValue: _selectedBankCode,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Banco',
                border: OutlineInputBorder(),
                isDense: true,
              ),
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
              onChanged: (value) {
                setState(() => _selectedBankCode = value ?? '');
              },
            ),
            const SizedBox(height: 12),
            TextFormField(
              key: const Key('field_pago_movil_phone'),
              controller: _phoneCtrl,
              keyboardType: TextInputType.phone,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(11),
              ],
              validator: VenezuelanBanks.validatePhone,
              decoration: const InputDecoration(
                labelText: 'Teléfono Pago Móvil',
                hintText: 'Ej. 04141234567',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 92,
                  child: DropdownButtonFormField<PagoMovilDocType>(
                    key: const Key('dropdown_pago_movil_doc_type'),
                    initialValue: _selectedDocType,
                    decoration: const InputDecoration(
                      labelText: 'Tipo',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: PagoMovilDocType.values
                        .map(
                          (doc) => DropdownMenuItem(
                            value: doc,
                            child: Text(doc.label),
                          ),
                        )
                        .toList(),
                    onChanged: (value) {
                      if (value != null) {
                        setState(() => _selectedDocType = value);
                        _formKey.currentState?.validate();
                      }
                    },
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextFormField(
                    key: const Key('field_pago_movil_id_number'),
                    controller: _idNumberCtrl,
                    keyboardType: TextInputType.number,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(12),
                    ],
                    validator: (v) => VenezuelanBanks.validateDocumentNumber(
                      rawNumber: v,
                      docType: _selectedDocType,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Número de Cédula / RIF',
                      hintText: 'Solo números',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
              ],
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
                key: const Key('btn_save_settings_bottom'),
                onPressed: _saveAll,
                child: const Text(
                  'Guardar Configuración',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ),
          ],
        ),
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
