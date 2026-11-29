import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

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
                    const Icon(Icons.qr_code_2, size: 28, color: Color(0xFF0277BD)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Datos de Pago Móvil',
                        style: Theme.of(ctx).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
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
                        icon: const Icon(Icons.copy_rounded),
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
                      color: const Color(0xFFE1F5FE),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: const Color(0xFF0288D1)),
                    ),
                    child: Column(
                      children: [
                        const Text(
                          'MONTO EXACTO A TRANSFERIR',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.8,
                            color: Color(0xFF01579B),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          PricingService.formatBs(amountBs),
                          style: const TextStyle(
                            fontSize: 30,
                            fontWeight: FontWeight.w900,
                            color: Color(0xFF01579B),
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
                      color: Theme.of(ctx).colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Text(
                      'Aún no has configurado tus datos bancarios ni tu QR. '
                      'Ve a Configuración (ícono de engranaje) para guardarlos.',
                      textAlign: TextAlign.center,
                    ),
                  )
                else ...[
                  if (hasQr) ...[
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: Colors.black87, width: 2),
                        boxShadow: const [
                          BoxShadow(
                            color: Colors.black12,
                            blurRadius: 10,
                            offset: Offset(0, 4),
                          ),
                        ],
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
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: SelectableText(
              value,
              textAlign: TextAlign.end,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
