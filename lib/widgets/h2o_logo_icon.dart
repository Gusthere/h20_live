import 'package:material_ui/material_ui.dart';

import '../app/app_theme.dart';

/// Ícono vectorial oficial de H2O Live basado en `gota limpia.svg`
/// (`viewBox="0 0 426 559"`), adaptable automáticamente al color del tema.
class H2oLogoIcon extends StatelessWidget {
  const H2oLogoIcon({
    super.key,
    this.size = 24,
    this.color,
  });

  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final resolvedColor = color ?? H2oColors.of(context).primary;
    // Mantiene la relación de aspecto original 426 / 559 del SVG.
    final width = size * (426 / 559);
    return SizedBox(
      width: width,
      height: size,
      child: CustomPaint(
        painter: _H2oLogoPainter(color: resolvedColor),
      ),
    );
  }
}

class _H2oLogoPainter extends CustomPainter {
  const _H2oLogoPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final scaleX = size.width / 426.0;
    final scaleY = size.height / 559.0;

    canvas.save();
    canvas.scale(scaleX, scaleY);

    final path = Path()
      ..fillType = PathFillType.evenOdd
      ..moveTo(214, 0)
      ..cubicTo(215.657, 6.931, 217.214, 16.599, 219.5, 23)
      ..cubicTo(226.938, 43.828, 247.846, 71.46, 259.886, 89.476)
      ..lineTo(326.651, 189.379)
      ..cubicTo(358.484, 237.013, 377.037, 254.969, 388, 311)
      ..cubicTo(392.028, 311.088, 408.598, 310.729, 411, 311.5)
      ..cubicTo(428.657, 317.166, 425.5, 336.366, 425.5, 350.75)
      ..cubicTo(425.5, 353.421, 425.997, 372.595, 425.5, 374)
      ..cubicTo(418.373, 394.128, 400.153, 390.071, 382.5, 391)
      ..cubicTo(379.113, 399.93, 375.574, 411.744, 371.5, 420)
      ..cubicTo(370.178, 422.679, 360.556, 438.169, 360.5, 439)
      ..cubicTo(359.984, 446.726, 377.001, 458.51, 380.5, 466)
      ..cubicTo(382.404, 470.076, 384.362, 475.424, 383.5, 480)
      ..cubicTo(381.899, 488.503, 348.926, 520.213, 341, 521.5)
      ..cubicTo(323.019, 524.419, 307.169, 495.125, 299, 495.5)
      ..cubicTo(297.86, 495.552, 283.806, 503.342, 281, 504.5)
      ..cubicTo(272.925, 507.832, 260.773, 510.429, 252, 513)
      ..cubicTo(251.224, 529.546, 255.871, 552.774, 236, 558.5)
      ..cubicTo(233.578, 559.198, 216.837, 558.5, 213.371, 558.5)
      ..cubicTo(210.731, 558.5, 191.365, 558.988, 190, 558.5)
      ..cubicTo(189.059, 558.164, 181.276, 554.759, 181, 554.5)
      ..cubicTo(174.72, 548.603, 175.628, 522.415, 175, 513.5)
      ..cubicTo(169.139, 511.872, 162.707, 510.411, 157, 508.5)
      ..cubicTo(151.719, 506.732, 132.031, 496.649, 129, 496.5)
      ..cubicTo(116.176, 495.868, 104.943, 524.258, 87, 521.5)
      ..cubicTo(79.349, 520.324, 72.898, 511.854, 67.558, 506.816)
      ..cubicTo(55.459, 495.398, 39.644, 487.728, 44.5, 469)
      ..cubicTo(45.979, 463.294, 65.881, 447.052, 65.5, 439)
      ..cubicTo(65.438, 437.695, 53.209, 416.816, 51.5, 413)
      ..cubicTo(48.367, 406.004, 45.747, 397.771, 43, 390.5)
      ..cubicTo(35.414, 390.238, 14.899, 391.087, 9, 387.5)
      ..cubicTo(-2.017, 380.802, 0.5, 361.681, 0.5, 350.871)
      ..cubicTo(0.5, 339.891, -2.013, 323.229, 8, 315.5)
      ..cubicTo(14.49, 310.491, 30.696, 310.571, 38.5, 310)
      ..cubicTo(41.151, 299.398, 43.822, 283.624, 47.5, 274)
      ..cubicTo(56.484, 250.492, 73.955, 227.817, 87.766, 207.101)
      ..lineTo(161.677, 96.235)
      ..cubicTo(172.293, 80.311, 187.587, 60.483, 196.5, 44)
      ..cubicTo(199.552, 38.357, 204.307, 29.775, 206.5, 24)
      ..cubicTo(208.464, 18.828, 210.257, 2.496, 214, 0)
      ..close()
      // Recorte interior de la gota
      ..moveTo(212, 119.5)
      ..lineTo(148.295, 217.098)
      ..cubicTo(134.137, 238.787, 107.536, 273.888, 99.5, 299)
      ..cubicTo(85.717, 342.072, 96.933, 394.433, 128.99, 426.49)
      ..cubicTo(153.463, 450.963, 192.482, 464.729, 227, 460.5)
      ..cubicTo(258.252, 456.672, 290.585, 438.713, 308.806, 412.899)
      ..cubicTo(332.576, 379.226, 339.123, 335.298, 325.5, 296)
      ..cubicTo(318.774, 276.596, 306.199, 259.818, 295.061, 242.836)
      ..lineTo(254.999, 181.75)
      ..lineTo(216.253, 122.673)
      ..cubicTo(216.132, 122.488, 214.588, 120.02, 214.5, 120)
      ..cubicTo(213.682, 119.81, 212.827, 119.665, 212, 119.5)
      ..close();

    canvas.drawPath(path, Paint()..color = color);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _H2oLogoPainter oldDelegate) =>
      oldDelegate.color != color;
}
