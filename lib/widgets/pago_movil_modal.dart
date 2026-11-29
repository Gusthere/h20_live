import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app/app_theme.dart';
import '../models/app_settings.dart';
import '../services/pricing_service.dart';

/// Modal informativo de acceso rápido para mostrar los datos de Pago Móvil
/// y el código QR recortado directamente al cliente en el mostrador (§2.3).
Future<void> showPagoMovilModal(
  BuildContext context, {
  required AppSettings settings,
  required double amountBs,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) {
      final tokens = H2oColors.of(ctx);
      final hasQr =
          settings.pagoMovilQrPath != null &&
          settings.pagoMovilQrPath!.isNotEmpty &&
          File(settings.pagoMovilQrPath!).existsSync();

      final bankDisplay = settings.pagoMovilBankDisplay;
      final idDisplay = settings.pagoMovilIdDisplay;

      final copyPayload = [
        if (bankDisplay.isNotEmpty) 'Banco: $bankDisplay',
        if (settings.pagoMovilPhone.trim().isNotEmpty)
          'Teléfono: ${settings.pagoMovilPhone.trim()}',
        if (idDisplay.isNotEmpty) 'Cédula/RIF: $idDisplay',
        if (amountBs > 0) 'Monto: ${PricingService.formatBs(amountBs)}',
      ].join('\n');

      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.qr_code_2_rounded,
                      size: 28,
                      color: tokens.primary,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Datos de Pago Móvil',
                        style: Theme.of(ctx).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: tokens.ink,
                        ),
                      ),
                    ),
                    if (copyPayload.isNotEmpty)
                      IconButton(
                        tooltip: 'Copiar datos',
                        onPressed: () async {
                          await Clipboard.setData(
                            ClipboardData(text: copyPayload),
                          );
                          if (ctx.mounted) {
                            ScaffoldMessenger.of(ctx).showSnackBar(
                              const SnackBar(
                                content: Text('Datos de Pago Móvil copiados'),
                                duration: Duration(seconds: 2),
                              ),
                            );
                          }
                        },
                        icon: Icon(Icons.copy_rounded, color: tokens.ink),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                if (amountBs > 0)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      vertical: 14,
                      horizontal: 16,
                    ),
                    decoration: BoxDecoration(
                      color: tokens.refillTint,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: tokens.primary.withValues(alpha: 0.65),
                        width: 1.4,
                      ),
                    ),
                    child: Column(
                      children: [
                        Text(
                          'MONTO EXACTO A TRANSFERIR',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.8,
                            color: tokens.muted,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          PricingService.formatBs(amountBs),
                          style: TextStyle(
                            fontSize: 30,
                            fontWeight: FontWeight.w900,
                            letterSpacing: -0.5,
                            color: tokens.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 16),
                if (!settings.hasPagoMovilConfigured && !hasQr)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: tokens.neutralTint,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      'Aún no has configurado tus datos bancarios ni tu QR. '
                      'Ve a Configuración (ícono de engranaje) para guardarlos.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: tokens.muted),
                    ),
                  )
                else ...[
                  if (hasQr) ...[
                    // El QR permanece sobre blanco puro para garantizar escaneo rápido.
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: tokens.border, width: 1.5),
                      ),
                      child: Image.file(
                        File(settings.pagoMovilQrPath!),
                        width: 220,
                        height: 220,
                        fit: BoxFit.contain,
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                  _DataRow(
                    label: 'Banco',
                    value: bankDisplay.isEmpty ? 'Sin definir' : bankDisplay,
                  ),
                  _DataRow(
                    label: 'Teléfono',
                    value: settings.pagoMovilPhone.trim().isEmpty
                        ? 'Sin definir'
                        : settings.pagoMovilPhone.trim(),
                  ),
                  _DataRow(
                    label: 'Cédula / RIF',
                    value: idDisplay.isEmpty ? 'Sin definir' : idDisplay,
                  ),
                ],
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () => Navigator.of(ctx).pop(),
                    child: const Text('Cerrar'),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class _DataRow extends StatelessWidget {
  const _DataRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final tokens = H2oColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(fontSize: 14, color: tokens.muted),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: SelectableText(
              value,
              textAlign: TextAlign.end,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: tokens.ink,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
