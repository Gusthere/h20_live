import 'package:material_ui/material_ui.dart';

import '../app/app_theme.dart';
import '../data/help_content.dart';

/// Muestra el tour guiado de bienvenida de **H2O Live** (instalación nueva
/// o consulta manual desde Configuración).
///
/// Sigue los lineamientos de UX móvil: siempre permite saltar (`Saltar`),
/// retroceder (`Atrás`), usar botones en lugar de solo deslizamiento, y mantiene
/// alto contraste en modo claro y oscuro usando tokens `H2oColors`.
Future<void> showOnboardingTourDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    barrierDismissible: true,
    builder: (_) => const _OnboardingTourDialog(),
  );
}

/// Muestra un resumen conciso de novedades cuando un usuario existente actualiza
/// la aplicación a una versión con cambios que influyen en el uso o flujo.
Future<void> showWhatsNewDialog(BuildContext context) {
  if (!H2oHelpContent.hasReleaseHighlights) return Future.value();
  return showDialog<void>(
    context: context,
    barrierDismissible: true,
    builder: (_) => const _WhatsNewDialog(),
  );
}

class _OnboardingTourDialog extends StatefulWidget {
  const _OnboardingTourDialog();

  @override
  State<_OnboardingTourDialog> createState() => _OnboardingTourDialogState();
}

class _OnboardingTourDialogState extends State<_OnboardingTourDialog> {
  final PageController _pageController = PageController();
  int _currentIndex = 0;

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _goToPage(int index) {
    _pageController.animateToPage(
      index,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = H2oColors.of(context);
    final steps = H2oHelpContent.onboardingSteps;
    final isLast = _currentIndex == steps.length - 1;
    final media = MediaQuery.of(context);
    final maxDialogHeight = (media.size.height * 0.76).clamp(360.0, 560.0);

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: tokens.border),
      ),
      backgroundColor: tokens.card,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 440, maxHeight: maxDialogHeight),
        child: SafeArea(
          top: false,
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Cabecera con versión de guía y botón Saltar (libertad de usuario)
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: tokens.refillTint,
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Text(
                          'Guía rápida · ${H2oHelpContent.currentGuideVersion}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: tokens.primary,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    TextButton(
                      key: const Key('btn_onboarding_skip'),
                      onPressed: () => Navigator.of(context).pop(),
                      style: TextButton.styleFrom(
                        minimumSize: const Size(48, 44),
                      ),
                      child: const Text('Saltar'),
                    ),
                  ],
                ),
                const SizedBox(height: 6),

                // Contenido deslizable con alternativa por botones
                Expanded(
                  child: PageView.builder(
                    controller: _pageController,
                    itemCount: steps.length,
                    onPageChanged: (idx) => setState(() => _currentIndex = idx),
                    itemBuilder: (context, index) {
                      final step = steps[index];
                      return SingleChildScrollView(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Center(
                              child: Container(
                                width: 64,
                                height: 64,
                                decoration: BoxDecoration(
                                  color: tokens.refillTint,
                                  borderRadius: BorderRadius.circular(18),
                                  border: Border.all(
                                    color: tokens.primary.withValues(
                                      alpha: 0.25,
                                    ),
                                  ),
                                ),
                                child: ExcludeSemantics(
                                  child: Icon(
                                    step.icon,
                                    size: 32,
                                    color: tokens.primary,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 16),
                            Text(
                              step.title,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 19,
                                fontWeight: FontWeight.w900,
                                color: tokens.ink,
                                height: 1.2,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              step.summary,
                              style: TextStyle(
                                fontSize: 13.5,
                                height: 1.45,
                                color: tokens.muted,
                              ),
                            ),
                            const SizedBox(height: 14),
                            for (final point in step.highlights)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 10),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Padding(
                                      padding: const EdgeInsets.only(top: 2),
                                      child: ExcludeSemantics(
                                        child: Icon(
                                          Icons.check_circle_outline_rounded,
                                          size: 18,
                                          color: tokens.primary,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        point,
                                        style: TextStyle(
                                          fontSize: 13.5,
                                          height: 1.4,
                                          color: tokens.ink,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 12),

                // Indicadores de progreso
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (var i = 0; i < steps.length; i++)
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 220),
                        curve: Curves.easeOutCubic,
                        margin: const EdgeInsets.symmetric(horizontal: 4),
                        width: i == _currentIndex ? 22 : 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: i == _currentIndex
                              ? tokens.primary
                              : tokens.border,
                          borderRadius: BorderRadius.circular(99),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 16),

                // Controles inferiores (objetivo táctil >= 48dp)
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    if (_currentIndex > 0) ...[
                      Expanded(
                        child: SizedBox(
                          height: 48,
                          child: OutlinedButton(
                            key: const Key('btn_onboarding_back'),
                            onPressed: () => _goToPage(_currentIndex - 1),
                            child: const Text('Atrás'),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                    ],
                    Expanded(
                      flex: 2,
                      child: SizedBox(
                        height: 48,
                        child: FilledButton(
                          key: const Key('btn_onboarding_next'),
                          onPressed: () {
                            if (isLast) {
                              Navigator.of(context).pop();
                            } else {
                              _goToPage(_currentIndex + 1);
                            }
                          },
                          child: Text(isLast ? 'Empezar a usar' : 'Siguiente'),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _WhatsNewDialog extends StatelessWidget {
  const _WhatsNewDialog();

  @override
  Widget build(BuildContext context) {
    final tokens = H2oColors.of(context);
    final items = H2oHelpContent.releaseHighlights;
    final media = MediaQuery.of(context);
    final maxDialogHeight = (media.size.height * 0.76).clamp(320.0, 560.0);

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: tokens.border),
      ),
      backgroundColor: tokens.card,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 440, maxHeight: maxDialogHeight),
        child: SafeArea(
          top: false,
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: tokens.refillTint,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: ExcludeSemantics(
                        child: Icon(
                          Icons.auto_awesome_rounded,
                          color: tokens.primary,
                          size: 20,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Novedades en ${H2oHelpContent.currentGuideVersion}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 16.5,
                              fontWeight: FontWeight.w900,
                              color: tokens.ink,
                            ),
                          ),
                          Text(
                            'Cambios recientes en el uso de la app',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              color: tokens.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final item in items)
                          Container(
                            margin: const EdgeInsets.only(bottom: 10),
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: tokens.inputFill,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: tokens.border),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  width: 32,
                                  height: 32,
                                  decoration: BoxDecoration(
                                    color: tokens.refillTint,
                                    borderRadius: BorderRadius.circular(9),
                                  ),
                                  child: ExcludeSemantics(
                                    child: Icon(
                                      item.icon,
                                      size: 17,
                                      color: tokens.primary,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        item.title,
                                        style: TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w800,
                                          color: tokens.ink,
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        item.description,
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          height: 1.4,
                                          color: tokens.muted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  height: 48,
                  child: FilledButton(
                    key: const Key('btn_whats_new_accept'),
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Entendido'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
