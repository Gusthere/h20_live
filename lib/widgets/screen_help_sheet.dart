import 'package:material_ui/material_ui.dart';

import '../app/app_theme.dart';
import '../data/help_content.dart';
import 'onboarding_tour_dialog.dart';

/// Abre la hoja inferior de ayuda contextual para [screenId].
Future<void> showScreenHelpSheet(
  BuildContext context, {
  required HelpScreenId screenId,
}) {
  final guide = H2oHelpContent.forScreen(screenId);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (ctx) => _ScreenHelpSheetBody(guide: guide),
  );
}

class _ScreenHelpSheetBody extends StatelessWidget {
  const _ScreenHelpSheetBody({required this.guide});

  final ScreenHelpGuide guide;

  @override
  Widget build(BuildContext context) {
    final tokens = H2oColors.of(context);
    final maxHeight = MediaQuery.of(context).size.height * 0.82;

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 12, 12),
              child: Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: tokens.refillTint,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: ExcludeSemantics(
                      child: Icon(guide.icon, color: tokens.primary, size: 22),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          guide.title,
                          style: TextStyle(
                            fontSize: 16.5,
                            fontWeight: FontWeight.w900,
                            color: tokens.ink,
                          ),
                        ),
                        Text(
                          guide.subtitle,
                          style: TextStyle(fontSize: 12.5, color: tokens.muted),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Cerrar ayuda',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: tokens.border),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                children: [
                  Text(
                    'Qué puedes hacer aquí',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.2,
                      color: tokens.muted,
                    ),
                  ),
                  const SizedBox(height: 10),
                  for (final item in guide.actions)
                    Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: tokens.neutralTint,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: tokens.border),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(top: 1),
                            child: ExcludeSemantics(
                              child: Icon(
                                item.icon,
                                size: 20,
                                color: tokens.primary,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.title,
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w800,
                                    color: tokens.ink,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  item.description,
                                  style: TextStyle(
                                    fontSize: 13,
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
                  if (guide.proTips.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      'Consejos rápidos',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.2,
                        color: tokens.muted,
                      ),
                    ),
                    const SizedBox(height: 8),
                    for (final tip in guide.proTips)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: ExcludeSemantics(
                                child: Icon(
                                  Icons.tips_and_updates_outlined,
                                  size: 16,
                                  color: tokens.accent,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                tip,
                                style: TextStyle(
                                  fontSize: 13,
                                  height: 1.4,
                                  color: tokens.ink,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: OutlinedButton.icon(
                      key: const Key('btn_reopen_onboarding_from_help'),
                      onPressed: () {
                        final nav = Navigator.of(context);
                        nav.pop();
                        showOnboardingTourDialog(nav.context);
                      },
                      icon: const Icon(Icons.auto_stories_outlined, size: 18),
                      label: const Text('Ver guía rápida de bienvenida'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
