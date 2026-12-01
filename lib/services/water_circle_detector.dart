import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// Resultado normalizado de la detección automática del menisco circular del agua.
///
/// - `centerX`, `centerY`: coordenadas normalizadas `[0.0, 1.0]` respecto al ancho y alto de la imagen.
/// - `radiusNormalized`: radio normalizado respecto a `min(width, height)` (independiente de la relación de aspecto).
class DetectedWaterCircle {
  const DetectedWaterCircle({
    required this.centerX,
    required this.centerY,
    required this.radiusNormalized,
    required this.confidence,
  });

  final double centerX;
  final double centerY;
  final double radiusNormalized;
  final double confidence;
}

/// Detector ligero 100% local en Dart puro (`package:image`) para pre-ajustar
/// automáticamente el aro sobre el espejo de agua iluminado por la linterna.
class WaterCircleDetector {
  const WaterCircleDetector._();

  static DetectedWaterCircle detect(Uint8List imageBytes) {
    const fallback = DetectedWaterCircle(
      centerX: 0.5,
      centerY: 0.45,
      radiusNormalized: 0.28,
      confidence: 0.0,
    );

    final decoded = img.decodeImage(imageBytes);
    if (decoded == null) return fallback;

    final oriented = img.bakeOrientation(decoded);
    const targetWidth = 180;
    final resized = oriented.width > targetWidth
        ? img.copyResize(oriented, width: targetWidth)
        : oriented;

    final w = resized.width;
    final h = resized.height;
    final minDim = math.min(w, h).toDouble();
    if (minDim < 32) return fallback;

    // 1. Mapa de luminancia suavizada (0..255).
    final lum = Float64List(w * h);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final px = resized.getPixel(x, y);
        lum[y * w + x] = 0.299 * px.r + 0.587 * px.g + 0.114 * px.b;
      }
    }

    // 2. Magnitud de gradiente (Sobel ligero) para detectar el contorno del menisco.
    final grad = Float64List(w * h);
    for (var y = 1; y < h - 1; y++) {
      for (var x = 1; x < w - 1; x++) {
        final gx =
            -lum[(y - 1) * w + (x - 1)] +
            lum[(y - 1) * w + (x + 1)] -
            2 * lum[y * w + (x - 1)] +
            2 * lum[y * w + (x + 1)] -
            lum[(y + 1) * w + (x - 1)] +
            lum[(y + 1) * w + (x + 1)];
        final gy =
            -lum[(y - 1) * w + (x - 1)] -
            2 * lum[(y - 1) * w + x] -
            lum[(y - 1) * w + (x + 1)] +
            lum[(y + 1) * w + (x - 1)] +
            2 * lum[(y + 1) * w + x] +
            lum[(y + 1) * w + (x + 1)];
        grad[y * w + x] = math.sqrt(gx * gx + gy * gy);
      }
    }

    // 3. Búsqueda gruesa + fina de círculo (cx, cy, r) en la zona central del tanque.
    // Se muestrean 24 ángulos alrededor de cada candidato, priorizando contraste borde + interior más brillante.
    const angles = 24;
    final cosTable = List<double>.generate(
      angles,
      (i) => math.cos((2 * math.pi * i) / angles),
    );
    final sinTable = List<double>.generate(
      angles,
      (i) => math.sin((2 * math.pi * i) / angles),
    );

    double scoreCandidate(double cx, double cy, double r) {
      var edgeSum = 0.0;
      var contrastSum = 0.0;
      var valid = 0;
      for (var i = 0; i < angles; i++) {
        final ex = (cx + r * cosTable[i]).round();
        final ey = (cy + r * sinTable[i]).round();
        if (ex <= 1 || ex >= w - 2 || ey <= 1 || ey >= h - 2) continue;

        final ix = (cx + (r * 0.84) * cosTable[i]).round().clamp(1, w - 2);
        final iy = (cy + (r * 0.84) * sinTable[i]).round().clamp(1, h - 2);
        final ox = (cx + (r * 1.14) * cosTable[i]).round().clamp(1, w - 2);
        final oy = (cy + (r * 1.14) * sinTable[i]).round().clamp(1, h - 2);

        edgeSum += grad[ey * w + ex];
        final innerMinusOuter = lum[iy * w + ix] - lum[oy * w + ox];
        if (innerMinusOuter > 0) {
          contrastSum += innerMinusOuter;
        }
        valid++;
      }
      if (valid < 16) return -1.0;
      return (edgeSum / valid) * 0.65 + (contrastSum / valid) * 1.35;
    }

    var bestScore = -1.0;
    var bestCx = w * 0.5;
    var bestCy = h * 0.45;
    var bestR = minDim * 0.28;

    // Pasada gruesa
    final minR = (minDim * 0.14).round();
    final maxR = (minDim * 0.48).round();
    for (var cy = (h * 0.25).round(); cy <= (h * 0.68).round(); cy += 6) {
      for (var cx = (w * 0.30).round(); cx <= (w * 0.70).round(); cx += 6) {
        for (var r = minR; r <= maxR; r += 4) {
          final score = scoreCandidate(cx.toDouble(), cy.toDouble(), r.toDouble());
          if (score > bestScore) {
            bestScore = score;
            bestCx = cx.toDouble();
            bestCy = cy.toDouble();
            bestR = r.toDouble();
          }
        }
      }
    }

    // Pasada fina alrededor del mejor candidato
    final refCx = bestCx.round();
    final refCy = bestCy.round();
    final refR = bestR.round();
    for (var cy = refCy - 6; cy <= refCy + 6; cy += 2) {
      for (var cx = refCx - 6; cx <= refCx + 6; cx += 2) {
        for (var r = math.max(minR, refR - 4); r <= math.min(maxR, refR + 4); r += 1) {
          final score = scoreCandidate(cx.toDouble(), cy.toDouble(), r.toDouble());
          if (score > bestScore) {
            bestScore = score;
            bestCx = cx.toDouble();
            bestCy = cy.toDouble();
            bestR = r.toDouble();
          }
        }
      }
    }

    if (bestScore <= 15.0) return fallback;

    return DetectedWaterCircle(
      centerX: (bestCx / w).clamp(0.15, 0.85),
      centerY: (bestCy / h).clamp(0.15, 0.85),
      radiusNormalized: (bestR / minDim).clamp(0.10, 0.50),
      confidence: (bestScore / 120.0).clamp(0.0, 1.0),
    );
  }
}
