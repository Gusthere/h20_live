import 'package:material_ui/material_ui.dart';

import '../app/app_theme.dart';

/// Gráfico interactivo de tanque cilíndrico vertical (tipo torre).
///
/// En modo interactivo permite arrastrar verticalmente el nivel del líquido
/// en incrementos de 5% (0% a 100%), muestra tooltip en vivo de litros y %
/// durante el arrastre y alerta visual cuando <= [lowAlertPercent].
class CylindricalTankWidget extends StatefulWidget {
  const CylindricalTankWidget({
    super.key,
    required this.title,
    required this.subtitle,
    required this.percent,
    required this.baseWaterColor,
    this.lowAlertPercent = 10,
    this.litersLabel,
    this.estimatedRefills20L,
    this.onChanged,
    this.onTapTank,
    this.enableDirectDrag = true,
    this.showStepControls = true,
    this.height = 190,
    this.width = 110,
    this.compact = false,
  });

  final String title;
  final String subtitle;
  final int percent;
  final Color baseWaterColor;
  final int lowAlertPercent;
  final String? litersLabel;
  final int? estimatedRefills20L;
  final ValueChanged<int>? onChanged;
  final VoidCallback? onTapTank;
  final bool enableDirectDrag;
  final bool showStepControls;
  final double height;
  final double width;
  final bool compact;

  @override
  State<CylindricalTankWidget> createState() => _CylindricalTankWidgetState();
}

class _CylindricalTankWidgetState extends State<CylindricalTankWidget> {
  bool _isDragging = false;

  bool get _isLow => widget.percent <= widget.lowAlertPercent;

  void _handleLocalY(double localY, double tankHeight) {
    if (widget.onChanged == null) return;
    // Margen vertical para las elipses superior e inferior del cilindro.
    const capMargin = 16.0;
    final usableHeight = (tankHeight - capMargin * 2).clamp(1.0, tankHeight);
    final normalized = 1.0 - ((localY - capMargin) / usableHeight);
    final rawPercent = (normalized.clamp(0.0, 1.0) * 100).round();
    final snapped = ((rawPercent / 5).round() * 5).clamp(0, 100);
    if (snapped != widget.percent) {
      widget.onChanged!(snapped);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = H2oColors.of(context);
    final activeColor = _isLow ? tokens.danger : widget.baseWaterColor;
    final interactive = widget.onChanged != null;

    Widget tankDrawing = SizedBox(
      width: widget.width,
      height: widget.height,
      child: Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [
          CustomPaint(
            size: Size(widget.width, widget.height),
            painter: _CylinderTankPainter(
              fillRatio: widget.percent.clamp(0, 100) / 100.0,
              waterColor: activeColor,
              isLow: _isLow,
            ),
          ),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: EdgeInsets.symmetric(
                  horizontal: widget.compact ? 6 : 10,
                  vertical: widget.compact ? 2 : 4,
                ),
                decoration: BoxDecoration(
                  color: tokens.card.withValues(alpha: 0.92),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: _isLow
                        ? tokens.danger
                        : activeColor.withValues(alpha: 0.45),
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '${widget.percent}%',
                      style: TextStyle(
                        fontSize: widget.compact ? 13 : 18,
                        fontWeight: FontWeight.w800,
                        color: _isLow ? tokens.danger : tokens.ink,
                        height: 1.1,
                      ),
                    ),
                    if (widget.litersLabel != null && !widget.compact)
                      Text(
                        widget.litersLabel!,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: _isLow ? tokens.danger : tokens.muted,
                        ),
                      ),
                  ],
                ),
              ),
              if (widget.estimatedRefills20L != null &&
                  widget.estimatedRefills20L! >= 1 &&
                  !widget.compact) ...[
                const SizedBox(height: 5),
                Semantics(
                  label:
                      'Aproximadamente ${widget.estimatedRefills20L} recargas de 20 litros',
                  excludeSemantics: true,
                  child: Container(
                    key: const Key('badge_filtered_refills_estimate'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: tokens.card.withValues(alpha: 0.90),
                      borderRadius: BorderRadius.circular(99),
                      border: Border.all(
                        color: _isLow
                            ? tokens.danger.withValues(alpha: 0.55)
                            : activeColor.withValues(alpha: 0.45),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.local_drink_outlined,
                          size: 11.5,
                          color: _isLow ? tokens.danger : tokens.primary,
                        ),
                        const SizedBox(width: 3),
                        Text(
                          '≈ ${widget.estimatedRefills20L}',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            color: _isLow ? tokens.danger : tokens.ink,
                            height: 1.1,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              if (_isLow && !widget.compact) ...[
                const SizedBox(height: 4),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.danger,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Text(
                    'NIVEL BAJO',
                    style: TextStyle(
                      fontSize: 9,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                      letterSpacing: 0.4,
                    ),
                  ),
                ),
              ],
            ],
          ),
          if (_isDragging && widget.enableDirectDrag)
            Positioned(
              top: -14,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: tokens.ink,
                  borderRadius: BorderRadius.circular(12),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.2),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Text(
                  widget.litersLabel != null
                      ? '${widget.litersLabel} · ${widget.percent}%'
                      : '${widget.percent}%',
                  style: TextStyle(
                    color: tokens.card,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
        ],
      ),
    );

    if (interactive && widget.enableDirectDrag) {
      tankDrawing = GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (details) =>
            _handleLocalY(details.localPosition.dy, widget.height),
        onVerticalDragStart: (details) {
          setState(() => _isDragging = true);
          _handleLocalY(details.localPosition.dy, widget.height);
        },
        onVerticalDragUpdate: (details) =>
            _handleLocalY(details.localPosition.dy, widget.height),
        onVerticalDragEnd: (_) => setState(() => _isDragging = false),
        onVerticalDragCancel: () => setState(() => _isDragging = false),
        child: tankDrawing,
      );
    } else if (widget.onTapTank != null) {
      tankDrawing = GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTapTank,
        child: tankDrawing,
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.title.isNotEmpty)
          Text(
            widget.title,
            textAlign: TextAlign.center,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
              fontSize: widget.compact ? 12 : 14,
            ),
          ),
        if (!widget.compact && widget.subtitle.isNotEmpty)
          Text(
            widget.subtitle,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              fontSize: 11,
            ),
          ),
        SizedBox(height: widget.compact ? 4 : 8),
        tankDrawing,
        if (interactive && widget.showStepControls && !widget.compact) ...[
          const SizedBox(height: 6),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _StepChip(
                icon: Icons.remove,
                onTap: () => widget.onChanged!((widget.percent - 5).clamp(0, 100)),
              ),
              const SizedBox(width: 6),
              Text(
                widget.enableDirectDrag ? 'Arrastra' : 'Toca',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: 6),
              _StepChip(
                icon: Icons.add,
                onTap: () => widget.onChanged!((widget.percent + 5).clamp(0, 100)),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

class _StepChip extends StatelessWidget {
  const _StepChip({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          shape: BoxShape.circle,
        ),
        child: Icon(icon, size: 16),
      ),
    );
  }
}

class _CylinderTankPainter extends CustomPainter {
  const _CylinderTankPainter({
    required this.fillRatio,
    required this.waterColor,
    required this.isLow,
  });

  final double fillRatio;
  final Color waterColor;
  final bool isLow;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final capHeight = (h * 0.11).clamp(10.0, 20.0);
    final bodyTop = capHeight / 2 + 4;
    final bodyBottom = h - capHeight / 2 - 4;
    final bodyHeight = (bodyBottom - bodyTop).clamp(10.0, h);
    final left = 6.0;
    final right = w - 6.0;
    final cylWidth = right - left;

    // Fondo del cilindro vacío.
    final bgBodyRect = Rect.fromLTRB(left, bodyTop, right, bodyBottom);
    final shellBgPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: [
          const Color(0xFFE3EEF5),
          const Color(0xFFF6FAFC),
          const Color(0xFFD6E4EE),
        ],
      ).createShader(bgBodyRect);

    final shellPath = Path()
      ..moveTo(left, bodyTop)
      ..lineTo(left, bodyBottom)
      ..arcTo(
        Rect.fromCenter(
          center: Offset(w / 2, bodyBottom),
          width: cylWidth,
          height: capHeight,
        ),
        3.14159,
        -3.14159,
        false,
      )
      ..lineTo(right, bodyTop)
      ..close();
    canvas.drawPath(shellPath, shellBgPaint);

    // Agua interior según el nivel.
    if (fillRatio > 0) {
      final waterTop = bodyBottom - (bodyHeight * fillRatio);
      final waterRect = Rect.fromLTRB(left, waterTop, right, bodyBottom);
      final waterPaint = Paint()
        ..shader = LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [
            waterColor.withValues(alpha: 0.92),
            Color.lerp(waterColor, Colors.white, 0.28)!,
            waterColor.withValues(alpha: 0.85),
          ],
        ).createShader(waterRect);

      final waterPath = Path()
        ..moveTo(left, waterTop)
        ..lineTo(left, bodyBottom)
        ..arcTo(
          Rect.fromCenter(
            center: Offset(w / 2, bodyBottom),
            width: cylWidth,
            height: capHeight,
          ),
          3.14159,
          -3.14159,
          false,
        )
        ..lineTo(right, waterTop)
        ..close();

      canvas.drawPath(waterPath, waterPaint);

      // Superficie superior del líquido (menisco elíptico).
      final meniscusRect = Rect.fromCenter(
        center: Offset(w / 2, waterTop),
        width: cylWidth,
        height: capHeight * 0.85,
      );
      canvas.drawOval(
        meniscusRect,
        Paint()..color = Color.lerp(waterColor, Colors.white, 0.35)!,
      );
      canvas.drawOval(
        meniscusRect,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = waterColor.withValues(alpha: 0.7),
      );
    }

    // Líneas guía de 25%, 50%, 75%.
    final tickPaint = Paint()
      ..color = Colors.black.withValues(alpha: 0.16)
      ..strokeWidth = 1;
    for (final mark in [0.25, 0.5, 0.75]) {
      final y = bodyBottom - bodyHeight * mark;
      canvas.drawLine(Offset(left + 4, y), Offset(left + 12, y), tickPaint);
      canvas.drawLine(Offset(right - 12, y), Offset(right - 4, y), tickPaint);
    }

    // Borde del cilindro y tapa superior.
    final borderPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = isLow ? 2.2 : 1.8
      ..color = isLow ? const Color(0xFFD9534F) : const Color(0xFF4F7590);

    canvas.drawLine(Offset(left, bodyTop), Offset(left, bodyBottom), borderPaint);
    canvas.drawLine(
      Offset(right, bodyTop),
      Offset(right, bodyBottom),
      borderPaint,
    );
    canvas.drawArc(
      Rect.fromCenter(
        center: Offset(w / 2, bodyBottom),
        width: cylWidth,
        height: capHeight,
      ),
      0,
      3.14159,
      false,
      borderPaint,
    );

    final topCapRect = Rect.fromCenter(
      center: Offset(w / 2, bodyTop),
      width: cylWidth,
      height: capHeight,
    );
    canvas.drawOval(
      topCapRect,
      Paint()..color = const Color(0xFFEDF4F8).withValues(alpha: 0.85),
    );
    canvas.drawOval(topCapRect, borderPaint);
  }

  @override
  bool shouldRepaint(covariant _CylinderTankPainter oldDelegate) {
    return oldDelegate.fillRatio != fillRatio ||
        oldDelegate.waterColor != waterColor ||
        oldDelegate.isLow != isLow;
  }
}
