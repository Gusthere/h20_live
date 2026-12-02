import 'dart:io';

import 'package:flutter/services.dart';

/// Puente ligero hacia las notificaciones locales nativas de Android
/// (`NotificationManager`) para alertar cuando el Tanque 2 (Agua Filtrada)
/// entra en rango de riesgo (`<= lowAlertPercent`).
class TankNotificationService {
  const TankNotificationService._();

  static const MethodChannel _channel = MethodChannel(
    'h2o_live/notifications',
  );

  static bool get _isAndroid {
    try {
      return Platform.isAndroid;
    } catch (_) {
      return false;
    }
  }

  static Future<void> requestPermissionIfNeeded() async {
    if (!_isAndroid) return;
    try {
      await _channel.invokeMethod<void>('requestNotificationPermission');
    } catch (_) {}
  }

  static Future<void> notifyFilteredTankLow({
    required int percent,
    required double liters,
    required int thresholdPercent,
  }) async {
    if (!_isAndroid) return;
    try {
      await _channel.invokeMethod<void>('showTankLowNotification', {
        'percent': percent,
        'liters': liters.round(),
        'thresholdPercent': thresholdPercent,
      });
    } catch (_) {}
  }
}
