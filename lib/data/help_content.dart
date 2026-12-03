import 'package:material_ui/material_ui.dart';

/// Paso individual del tour de bienvenida inicial (instalación nueva).
class OnboardingStepData {
  const OnboardingStepData({
    required this.icon,
    required this.title,
    required this.summary,
    required this.highlights,
  });

  final IconData icon;
  final String title;
  final String summary;
  final List<String> highlights;
}

/// Elemento del resumen de cambios relevantes al actualizar la aplicación.
class ReleaseHighlightItem {
  const ReleaseHighlightItem({
    required this.icon,
    required this.title,
    required this.description,
  });

  final IconData icon;
  final String title;
  final String description;
}

/// Contenido centralizado de ayuda y novedades de **H2O Live**.
///
/// IMPORTANTE (regla de `release-h2o`): revisar y actualizar este archivo antes
/// de cada nuevo release `vX.Y.Z`:
/// - Actualizar `currentGuideVersion`.
/// - Actualizar `onboardingSteps` si cambió el flujo base para usuarios nuevos.
/// - Colocar en `releaseHighlights` solo los cambios que afecten el uso o flujo
///   de quienes actualizan (dejar vacío `const []` si es un parche interno).
class H2oHelpContent {
  const H2oHelpContent._();

  static const String currentGuideVersion = 'v2.2.1';

  /// Novedades que influyen en el uso al actualizar desde una versión anterior.
  static const List<ReleaseHighlightItem> releaseHighlights = [
    ReleaseHighlightItem(
      icon: Icons.more_vert_rounded,
      title: 'Barra superior más limpia + alerta de conexión',
      description:
          'Ahora Nube, Guía interactiva y Configuración viven en el menú ⋮ para leer siempre el nombre completo de cada pantalla. Si pierdes señal, verás una nube roja arriba que pasa brevemente a verde al reconectar.',
    ),
    ReleaseHighlightItem(
      icon: Icons.touch_app_rounded,
      title: 'Guías interactivas botón por botón',
      description:
          'Al tocar «Guía interactiva» en el menú ⋮ (o el ícono ? en Configuración y Nube), la pantalla te ilumina cada botón paso a paso explicando qué hace.',
    ),
    ReleaseHighlightItem(
      icon: Icons.local_drink_outlined,
      title: 'Recargas estimadas dentro del Tanque 2',
      description:
          'El estimado ≈ de recargas de 20 L ahora aparece integrado dentro del propio cilindro de Agua Filtrada y se oculta automáticamente si queda menos de 1 recarga.',
    ),
  ];

  static bool get hasReleaseHighlights => releaseHighlights.isNotEmpty;

  /// Tour general mostrado solo en instalaciones nuevas (y reabrible en Configuración).
  static const List<OnboardingStepData> onboardingSteps = [
    OnboardingStepData(
      icon: Icons.point_of_sale_rounded,
      title: 'Vende en menos de 5 segundos',
      summary:
          'El Mostrador está diseñado para operar con una sola mano y sin conexión a internet.',
      highlights: [
        'Toca un producto para sumarlo al carrito y pulsa Cobrar.',
        'Los precios de 20 L, 15 L, 10 L y 5 L se calculan solos con la tasa activa y redondeo superior.',
        'Las opciones avanzadas (USD, pago dividido, fiados y foto) están plegadas para no estorbar ventas rápidas.',
      ],
    ),
    OnboardingStepData(
      icon: Icons.water_drop_rounded,
      title: 'Control real de ambos tanques',
      summary:
          'Lleva el nivel exacto de Agua Cruda (Tanque 1) y Agua Filtrada (Tanque 2).',
      highlights: [
        'Cada venta descuenta automáticamente litros netos + merma de enjuague en botellones.',
        'Dentro del Tanque 2 verás ≈ cuántas recargas de 20 L alcanzan con el agua disponible.',
        'Al filtrar (1 → 2), la app descuenta la pérdida de rechazo (50% por defecto, configurable) y puedes medir niveles con foto guiada.',
      ],
    ),
    OnboardingStepData(
      icon: Icons.pending_actions_rounded,
      title: 'Fiados, envases y WhatsApp',
      summary:
          'Nunca pierdas el rastro de una deuda ni de un botellón dejado en el local.',
      highlights: [
        'En Pendientes ves Fiados por cobrar, Entregas con foto de custodia y el directorio de Clientes.',
        'Al marcar un botellón como entregado, la foto se elimina automáticamente para no llenar tu teléfono.',
        'Puedes enviar recordatorios de cuenta por WhatsApp eligiendo si anexar los datos de Pago Móvil.',
      ],
    ),
    OnboardingStepData(
      icon: Icons.cloud_sync_rounded,
      title: 'Nube, tiempo real y guía por pantalla',
      summary:
          'Conecta varios teléfonos al mismo local manteniendo operación 100% offline-first.',
      highlights: [
        'Desde el menú ⋮ superior abres Nube y Multiusuario, Configuración y la Guía interactiva paso a paso de la pantalla actual.',
        'Jerarquía segura: Superadministrador (dueño, traspaso en 15 min), Administrador y Operador.',
        'Si un Operador cierra sesión o es expulsado, los datos comerciales de ese teléfono se limpian automáticamente.',
      ],
    ),
  ];
}
