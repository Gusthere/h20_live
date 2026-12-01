import 'dart:io';

import 'package:flutter/services.dart';

/// Puente hacia el servicio nativo Android de burbuja flotante (`SYSTEM_ALERT_WINDOW`).
/// En plataformas no Android o pruebas unitarias actúa de forma segura sin lanzar errores.
class FloatingBubbleService {
  const FloatingBubbleService._();

  static const MethodChannel _channel = MethodChannel(
    'h2o_live/floating_bubble',
  );

  static bool get _isAndroid {
    try {
      return Platform.isAndroid;
    } catch (_) {
      return false;
    }
  }

  static void setOpenPosHandler(VoidCallback onOpenPos) {
    if (!_isAndroid) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'openPos') {
        onOpenPos();
      }
    });
  }

  static Future<bool> hasPermission() async {
    if (!_isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('hasPermission') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> requestPermission() async {
    if (!_isAndroid) return;
    try {
      await _channel.invokeMethod<void>('requestPermission');
    } catch (_) {}
  }

  static Future<void> showBubble() async {
    if (!_isAndroid) return;
    try {
      await _channel.invokeMethod<void>('showBubble');
    } catch (_) {}
  }

  static Future<void> hideBubble() async {
    if (!_isAndroid) return;
    try {
      await _channel.invokeMethod<void>('hideBubble');
    } catch (_) {}
  }
}
