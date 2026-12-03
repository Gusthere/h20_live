import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../app/app_theme.dart';

/// Controlador liviano para que la barra superior dispare la guía interactiva
/// de la pestaña actualmente visible sin acoplar `GlobalKey`s entre pantallas.
class ScreenGuideController {
  VoidCallback? _launcher;

  void bind(VoidCallback launcher) => _launcher = launcher;

  void unbind(VoidCallback launcher) {
    if (_launcher == launcher) _launcher = null;
  }

  void start() => _launcher?.call();
}

/// Paso individual de un recorrido interactivo tipo spotlight (coach-mark).
class CoachMarkStep {
  const CoachMarkStep({
    required this.targetKey,
    required this.title,
    required this.description,
    required this.icon,
    this.borderRadius = 14.0,
    this.padding = const EdgeInsets.all(6),
  });

  final GlobalKey targetKey;
  final String title;
  final String description;
  final IconData icon;
  final double borderRadius;
  final EdgeInsets padding;
}

/// Lanza un recorrido guiado interactivo botón por botón sobre la pantalla actual.
///
/// Oscurece el resto de la pantalla dejando recortado e iluminado el widget
/// correspondiente a cada paso, hace scroll automático si el control está fuera
/// de vista y muestra una burbuja de diálogo con flecha (Atrás / Siguiente / Saltar).
Future<void> showCoachMarkTour(
  BuildContext context, {
  required List<CoachMarkStep> steps,
  String? sectionTitle,
}) async {
  // Filtra solo pasos cuyos widgets existen actualmente en el árbol (ej. según rol/estado).
  final activeSteps = steps
      .where((s) => s.targetKey.currentContext != null)
      .toList(growable: false);
  if (activeSteps.isEmpty) return;

  await showGeneralDialog<void>(
    context: context,
    barrierDismissible: false,
    barrierLabel: 'Guía interactiva',
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 200),
    pageBuilder: (ctx, animation, secondaryAnimation) {
      return _CoachMarkOverlay(
        steps: activeSteps,
        sectionTitle: sectionTitle,
      );
    },
    transitionBuilder: (ctx, animation, secondaryAnimation, child) {
      return FadeTransition(opacity: animation, child: child);
    },
  );
}

class _CoachMarkOverlay extends StatefulWidget {
  const _CoachMarkOverlay({
    required this.steps,
    this.sectionTitle,
  });

  final List<CoachMarkStep> steps;
  final String? sectionTitle;

  @override
  State<_CoachMarkOverlay> createState() => _CoachMarkOverlayState();
}

class _CoachMarkOverlayState extends State<_CoachMarkOverlay> {
  int _index = 0;
  Rect? _targetRect;
  bool _isScrolling = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _focusCurrentStep());
  }

  Future<void> _focusCurrentStep() async {
    if (!mounted) return;
    final step = widget.steps[_index];
    final targetCtx = step.targetKey.currentContext;
    if (targetCtx == null) {
      _close();
      return;
    }

    final reducedMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    setState(() => _isScrolling = true);

    try {
      // Si el widget vive dentro de un Scrollable (ej. ListView), lo centramos en pantalla.
      final scrollable = Scrollable.maybeOf(targetCtx);
      if (scrollable != null) {
        await Scrollable.ensureVisible(
          targetCtx,
          alignment: 0.35,
          duration: reducedMotion
              ? Duration.zero
              : const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
        );
      }
    } catch (_) {}

    if (!mounted) return;
    final rect = _computeTargetRect(step);
    setState(() {
      _targetRect = rect;
      _isScrolling = false;
    });
  }

  Rect? _computeTargetRect(CoachMarkStep step) {
    final targetCtx = step.targetKey.currentContext;
    if (targetCtx == null) return null;
    final renderObject = targetCtx.findRenderObject();
    if (renderObject is! RenderBox || !renderObject.hasSize) return null;

    final offset = renderObject.localToGlobal(Offset.zero);
    final raw = offset & renderObject.size;
    return Rect.fromLTRB(
      raw.left - step.padding.left,
      raw.top - step.padding.top,
      raw.right + step.padding.right,
      raw.bottom + step.padding.bottom,
    );
  }

  void _next() {
    if (_index + 1 >= widget.steps.length) {
      _close();
      return;
    }
    setState(() => _index++);
    _focusCurrentStep();
  }

  void _back() {
    if (_index <= 0) return;
    setState(() => _index--);
    _focusCurrentStep();
  }

  void _close() {
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = H2oColors.of(context);
    final media = MediaQuery.of(context);
    final size = media.size;
    final safeTop = media.padding.top;
    final safeBottom = media.padding.bottom;
    final step = widget.steps[_index];
    final isLast = _index == widget.steps.length - 1;
    final reducedMotion = media.disableAnimations;

    final rect = _targetRect ?? _computeTargetRect(step);

    // Determinar si la burbuja va debajo o arriba del elemento iluminado
    const bubbleHorizontalMargin = 16.0;
    const arrowHeight = 10.0;
    const gapToTarget = 10.0;
    final maxBubbleWidth = math.min(size.width - bubbleHorizontalMargin * 2, 380.0);

    bool placeBelow = true;
    double? topPos;
    double? bottomPos;
    double arrowCenterX = size.width / 2;

    if (rect != null) {
      final spaceBelow = size.height - safeBottom - rect.bottom;
      final spaceAbove = rect.top - safeTop;
      placeBelow = spaceBelow >= 210 || spaceBelow >= spaceAbove;
      arrowCenterX = rect.center.dx.clamp(
        bubbleHorizontalMargin + 28.0,
        size.width - bubbleHorizontalMargin - 28.0,
      );
      if (placeBelow) {
        topPos = (rect.bottom + gapToTarget).clamp(
          safeTop + 12.0,
          size.height - safeBottom - 160.0,
        );
      } else {
        bottomPos = (size.height - rect.top + gapToTarget).clamp(
          safeBottom + 12.0,
          size.height - safeTop - 160.0,
        );
      }
    } else {
      topPos = safeTop + 80;
    }

    final bubbleLeft = ((size.width - maxBubbleWidth) / 2).clamp(
      bubbleHorizontalMargin,
      size.width - maxBubbleWidth - bubbleHorizontalMargin,
    );
    final localArrowX = (arrowCenterX - bubbleLeft).clamp(24.0, maxBubbleWidth - 24.0);

    final availableBubbleHeight = rect == null
        ? size.height * 0.5
        : placeBelow
        ? (size.height - safeBottom - (topPos ?? 0) - 14).clamp(150.0, 340.0)
        : ((size.height - (bottomPos ?? 0)) - safeTop - 14).clamp(150.0, 340.0);

    return Material(
      type: MaterialType.transparency,
      child: Stack(
        children: [
          // Fondo oscurecido con recorte iluminado del botón objetivo
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _isScrolling ? null : _next,
              child: TweenAnimationBuilder<Rect?>(
                tween: RectTween(begin: rect, end: rect),
                duration: reducedMotion
                    ? Duration.zero
                    : const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                builder: (context, animatedRect, _) {
                  return CustomPaint(
                    size: size,
                    painter: _SpotlightScrimPainter(
                      holeRect: animatedRect,
                      borderRadius: step.borderRadius,
                      highlightColor: tokens.primary,
                      scrimColor: Colors.black.withValues(alpha: 0.72),
                    ),
                  );
                },
              ),
            ),
          ),

          // Burbuja de diálogo con flecha apuntando al control iluminado
          Positioned(
            left: bubbleLeft,
            width: maxBubbleWidth,
            top: topPos,
            bottom: bottomPos,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (rect != null && placeBelow)
                  SizedBox(
                    height: arrowHeight,
                    child: CustomPaint(
                      painter: _BubbleArrowPainter(
                        centerX: localArrowX,
                        pointingUp: true,
                        fillColor: tokens.card,
                        borderColor: tokens.primary.withValues(alpha: 0.55),
                      ),
                    ),
                  ),
                ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: availableBubbleHeight),
                  child: Container(
                    decoration: BoxDecoration(
                      color: tokens.card,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: tokens.primary.withValues(alpha: 0.55),
                        width: 1.4,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.32),
                          blurRadius: 18,
                          offset: const Offset(0, 8),
                        ),
                      ],
                    ),
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(16, 12, 14, 14),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Cabecera: icono + contador Paso X de N + Saltar
                          Row(
                            children: [
                              Container(
                                width: 32,
                                height: 32,
                                decoration: BoxDecoration(
                                  color: tokens.refillTint,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: ExcludeSemantics(
                                  child: Icon(
                                    step.icon,
                                    size: 18,
                                    color: tokens.primary,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  widget.sectionTitle != null
                                      ? '${widget.sectionTitle} · ${_index + 1}/${widget.steps.length}'
                                      : 'Paso ${_index + 1} de ${widget.steps.length}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                    color: tokens.primary,
                                  ),
                                ),
                              ),
                              TextButton(
                                key: const Key('btn_coachmark_skip'),
                                onPressed: _close,
                                style: TextButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                  minimumSize: const Size(48, 36),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                  ),
                                ),
                                child: const Text('Saltar'),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            step.title,
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w900,
                              color: tokens.ink,
                              height: 1.25,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            step.description,
                            style: TextStyle(
                              fontSize: 13.5,
                              height: 1.4,
                              color: tokens.muted,
                            ),
                          ),
                          const SizedBox(height: 14),
                          Row(
                            children: [
                              if (_index > 0) ...[
                                OutlinedButton(
                                  key: const Key('btn_coachmark_back'),
                                  onPressed: _isScrolling ? null : _back,
                                  style: OutlinedButton.styleFrom(
                                    minimumSize: const Size(76, 44),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                    ),
                                  ),
                                  child: const Text('Atrás'),
                                ),
                                const SizedBox(width: 8),
                              ],
                              Expanded(
                                child: FilledButton(
                                  key: const Key('btn_coachmark_next'),
                                  onPressed: _isScrolling ? null : _next,
                                  style: FilledButton.styleFrom(
                                    minimumSize: const Size(0, 44),
                                  ),
                                  child: Text(isLast ? 'Entendido' : 'Siguiente'),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (rect != null && !placeBelow)
                  SizedBox(
                    height: arrowHeight,
                    child: CustomPaint(
                      painter: _BubbleArrowPainter(
                        centerX: localArrowX,
                        pointingUp: false,
                        fillColor: tokens.card,
                        borderColor: tokens.primary.withValues(alpha: 0.55),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SpotlightScrimPainter extends CustomPainter {
  const _SpotlightScrimPainter({
    required this.holeRect,
    required this.borderRadius,
    required this.highlightColor,
    required this.scrimColor,
  });

  final Rect? holeRect;
  final double borderRadius;
  final Color highlightColor;
  final Color scrimColor;

  @override
  void paint(Canvas canvas, Size size) {
    final fullPath = Path()..addRect(Offset.zero & size);
    if (holeRect == null) {
      canvas.drawPath(fullPath, Paint()..color = scrimColor);
      return;
    }

    final rrect = RRect.fromRectAndRadius(
      holeRect!,
      Radius.circular(borderRadius),
    );
    final holePath = Path()..addRRect(rrect);
    final overlayPath = Path.combine(
      PathOperation.difference,
      fullPath,
      holePath,
    );

    canvas.drawPath(overlayPath, Paint()..color = scrimColor);

    // Halo exterior sutil y borde brillante sobre el botón destacado
    canvas.drawRRect(
      rrect.inflate(3),
      Paint()
        ..color = highlightColor.withValues(alpha: 0.28)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5,
    );
    canvas.drawRRect(
      rrect,
      Paint()
        ..color = highlightColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2,
    );
  }

  @override
  bool shouldRepaint(covariant _SpotlightScrimPainter oldDelegate) {
    return oldDelegate.holeRect != holeRect ||
        oldDelegate.borderRadius != borderRadius ||
        oldDelegate.highlightColor != highlightColor ||
        oldDelegate.scrimColor != scrimColor;
  }
}

class _BubbleArrowPainter extends CustomPainter {
  const _BubbleArrowPainter({
    required this.centerX,
    required this.pointingUp,
    required this.fillColor,
    required this.borderColor,
  });

  final double centerX;
  final bool pointingUp;
  final Color fillColor;
  final Color borderColor;

  @override
  void paint(Canvas canvas, Size size) {
    const halfWidth = 9.0;
    final path = Path();
    if (pointingUp) {
      path
        ..moveTo(centerX - halfWidth, size.height)
        ..lineTo(centerX, 0)
        ..lineTo(centerX + halfWidth, size.height)
        ..close();
    } else {
      path
        ..moveTo(centerX - halfWidth, 0)
        ..lineTo(centerX, size.height)
        ..lineTo(centerX + halfWidth, 0)
        ..close();
    }

    canvas.drawPath(path, Paint()..color = fillColor);

    final strokePath = Path();
    if (pointingUp) {
      strokePath
        ..moveTo(centerX - halfWidth, size.height)
        ..lineTo(centerX, 0)
        ..lineTo(centerX + halfWidth, size.height);
    } else {
      strokePath
        ..moveTo(centerX - halfWidth, 0)
        ..lineTo(centerX, size.height)
        ..lineTo(centerX + halfWidth, 0);
    }
    canvas.drawPath(
      strokePath,
      Paint()
        ..color = borderColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4,
    );
  }

  @override
  bool shouldRepaint(covariant _BubbleArrowPainter oldDelegate) {
    return oldDelegate.centerX != centerX ||
        oldDelegate.pointingUp != pointingUp ||
        oldDelegate.fillColor != fillColor ||
        oldDelegate.borderColor != borderColor;
  }
}
