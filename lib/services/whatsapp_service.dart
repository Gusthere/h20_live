import 'dart:io';
import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/app_settings.dart';
import '../models/customer.dart';
import '../models/order.dart';
import '../models/product.dart';
import '../models/tank_levels.dart';
import 'pricing_service.dart';

/// Resumen agregado de operaciones para reportes diarios o semanales.
class ReportSummary {
  const ReportSummary({
    required this.periodLabel,
    required this.fromDate,
    required this.toDate,
    required this.revenueByMethodBs,
    required this.totalUsdReceived,
    required this.totalRevenueBs,
    required this.unitsSoldCash,
    required this.unitsCreditUnpaid,
    required this.unitsPaidUndelivered,
    required this.totalActiveDebtBs,
    required this.activePendingCount,
    required this.tankLevels,
  });

  final String periodLabel;
  final DateTime fromDate;
  final DateTime toDate;
  final Map<PaymentMethod, double> revenueByMethodBs;
  final double totalUsdReceived;
  final double totalRevenueBs;
  final int unitsSoldCash;
  final int unitsCreditUnpaid;
  final int unitsPaidUndelivered;
  final double totalActiveDebtBs;
  final int activePendingCount;
  final TankLevels tankLevels;
}

/// Generador y lanzador de reportes y recordatorios individuales para WhatsApp (§2.6).
class WhatsAppService {
  const WhatsAppService._();

  static final DateFormat _dateFormat = DateFormat('dd/MM/yyyy');

  /// Formatea el texto del reporte diario o semanal listo para WhatsApp.
  static String buildGeneralReportText({
    required ReportSummary summary,
    required AppSettings settings,
  }) {
    final buffer = StringBuffer()
      ..writeln('💧 *H2O Live — Reporte ${summary.periodLabel}*')
      ..writeln(
        '📅 ${_dateFormat.format(summary.fromDate)}'
        '${_isSameDay(summary.fromDate, summary.toDate) ? '' : ' al ${_dateFormat.format(summary.toDate)}'}',
      )
      ..writeln('💱 Tasa activa: ${PricingService.formatBs(settings.exchangeRateBs)} / \$')
      ..writeln('')
      ..writeln('💰 *Ingresos Recaudados*')
      ..writeln(
        '• Total: *${PricingService.formatBs(summary.totalRevenueBs)}*',
      );

    for (final method in PaymentMethod.values) {
      final amount = summary.revenueByMethodBs[method] ?? 0.0;
      if (method == PaymentMethod.cashUsd && summary.totalUsdReceived > 0) {
        buffer.writeln(
          '  - ${method.label}: ${PricingService.formatUsd(summary.totalUsdReceived)} '
          '(${PricingService.formatBs(amount)})',
        );
      } else {
        buffer.writeln(
          '  - ${method.label}: ${PricingService.formatBs(amount)}',
        );
      }
    }

    buffer
      ..writeln('')
      ..writeln('🧴 *Volumen y Estado de Botellones*')
      ..writeln('• Al contado: ${summary.unitsSoldCash} uds.')
      ..writeln('• Fiados sin pagar: ${summary.unitsCreditUnpaid} uds.')
      ..writeln('• Pagados sin entregar: ${summary.unitsPaidUndelivered} uds.')
      ..writeln('')
      ..writeln('🛢️ *Nivel de Tanques*')
      ..writeln(
        '• Tanque 1 (Agua cruda): ${summary.tankLevels.rawWaterPercent}%'
        '${summary.tankLevels.isRawLow ? ' ⚠️ BAJO' : ''}',
      )
      ..writeln(
        '• Tanque 2 (Agua filtrada): ${summary.tankLevels.filteredWaterPercent}%'
        '${summary.tankLevels.isFilteredLow ? ' ⚠️ BAJO' : ''}',
      )
      ..writeln('')
      ..writeln(
        '📋 *Pendientes Activos:* ${summary.activePendingCount} '
        '(Por cobrar: ${PricingService.formatBs(summary.totalActiveDebtBs)})',
      );

    return buffer.toString().trim();
  }

  /// Formatea el aviso predeterminado por WhatsApp para informar al cliente
  /// que sus botellones dejados en el local ya están llenos y listos para retirar.
  static String buildJugReadyForPickupMessage({
    required Customer? customer,
    required OrderItem item,
  }) {
    final greeting = (customer != null && customer.name.trim().isNotEmpty)
        ? 'Hola *${customer.name.trim()}* 👋'
        : 'Hola 👋';
    final jugWord = item.quantity == 1 ? 'botellón' : 'botellones';
    final verb = item.quantity == 1
        ? 'ya está *lleno y listo*'
        : 'ya están *llenos y listos*';
    return '$greeting\n'
        'Te avisamos desde *H2O Live* que tu pedido de '
        '*${item.quantity} $jugWord (${item.product.shortLabel})* '
        '$verb para retirar en el local. 💧';
  }

  /// Formatea el estado de cuenta individual de un cliente para recordatorio por WhatsApp.
  static String buildCustomerDebtMessage({
    required Customer customer,
    required List<OrderItem> debtItems,
    required AppSettings settings,
    required bool includePagoMovil,
  }) {
    final buffer = StringBuffer()
      ..writeln('Hola *${customer.name}* 👋')
      ..writeln('Te compartimos tu estado de cuenta pendiente en *H2O Live*:')
      ..writeln('');

    var totalBs = 0.0;
    for (final item in debtItems) {
      final itemAmount = PricingService.debtAmountBs(item, settings);
      totalBs += itemAmount;
      buffer.writeln(
        '• ${_dateFormat.format(item.createdAt)} — '
        '${item.quantity}x ${item.product.displayName}: '
        '${PricingService.formatBs(itemAmount)}',
      );
    }

    buffer
      ..writeln('')
      ..writeln('💵 *Total a pagar: ${PricingService.formatBs(totalBs)}*');

    if (includePagoMovil && settings.hasPagoMovilConfigured) {
      buffer
        ..writeln('')
        ..writeln('📲 *Datos para Pago Móvil:*');
      if (settings.pagoMovilBankDisplay.isNotEmpty) {
        buffer.writeln('• Banco: ${settings.pagoMovilBankDisplay}');
      }
      if (settings.pagoMovilPhone.trim().isNotEmpty) {
        buffer.writeln('• Teléfono: ${settings.pagoMovilPhone.trim()}');
      }
      if (settings.pagoMovilIdDisplay.isNotEmpty) {
        buffer.writeln('• Cédula / RIF: ${settings.pagoMovilIdDisplay}');
      }
    }

    buffer
      ..writeln('')
      ..writeln('¡Muchas gracias por tu preferencia! 💧');

    return buffer.toString().trim();
  }

  /// Comparte la tarjeta gráfica (PNG) junto con el resumen de texto (ideal para WhatsApp).
  static Future<void> shareGeneralReport({
    required String summaryText,
    Uint8List? cardImageBytes,
  }) async {
    if (cardImageBytes != null && cardImageBytes.isNotEmpty) {
      final tempDir = await getTemporaryDirectory();
      final file = File(
        p.join(
          tempDir.path,
          'h2o_reporte_${DateTime.now().millisecondsSinceEpoch}.png',
        ),
      );
      await file.writeAsBytes(cardImageBytes, flush: true);
      await Share.shareXFiles([XFile(file.path)], text: summaryText);
      return;
    }
    await Share.share(summaryText);
  }

  /// Abre WhatsApp con el mensaje prellenado para el cliente (o comparte si no está disponible).
  static Future<void> sendToWhatsApp({
    required String message,
    String? rawPhone,
  }) async {
    final digits = (rawPhone ?? '').replaceAll(RegExp(r'[^0-9]'), '');
    final normalizedPhone = _normalizeVenezuelaPhone(digits);
    final encoded = Uri.encodeComponent(message);
    final uri = normalizedPhone.isNotEmpty
        ? Uri.parse('https://wa.me/$normalizedPhone?text=$encoded')
        : Uri.parse('https://wa.me/?text=$encoded');

    try {
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      if (!launched) {
        await Share.share(message);
      }
    } catch (_) {
      await Share.share(message);
    }
  }

  static String _normalizeVenezuelaPhone(String digits) {
    if (digits.isEmpty) return '';
    if (digits.startsWith('0') && digits.length == 11) {
      return '58${digits.substring(1)}';
    }
    if (digits.length == 10 && digits.startsWith('4')) {
      return '58$digits';
    }
    return digits;
  }

  static bool _isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;
}
