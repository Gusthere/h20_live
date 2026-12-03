import 'package:material_ui/material_ui.dart';

/// Identificador de pantalla para mostrar ayuda contextual específica.
enum HelpScreenId {
  dashboard,
  pos,
  pending,
  reports,
  settings,
  cloudSync,
}

/// Paso individual del tour de bienvenida inicial.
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

/// Elemento informativo dentro de la hoja de ayuda contextual por pantalla.
class HelpTipItem {
  const HelpTipItem({
    required this.icon,
    required this.title,
    required this.description,
  });

  final IconData icon;
  final String title;
  final String description;
}

/// Guía contextual completa de una pantalla específica.
class ScreenHelpGuide {
  const ScreenHelpGuide({
    required this.id,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.actions,
    required this.proTips,
  });

  final HelpScreenId id;
  final IconData icon;
  final String title;
  final String subtitle;
  final List<HelpTipItem> actions;
  final List<String> proTips;
}

/// Contenido centralizado de ayuda de **H2O Live**.
///
/// IMPORTANTE (regla de release-h2o): revisar y actualizar este archivo antes de
/// cada nuevo release `vX.Y.Z` para mantener las guías sincronizadas con la app.
class H2oHelpContent {
  const H2oHelpContent._();

  static const String currentGuideVersion = 'v2.2.0';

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
        'El Tanque 2 muestra cuántas recargas de 20 L puedes despachar con el agua disponible.',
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
      title: 'Nube, tiempo real y roles seguros',
      summary:
          'Conecta varios teléfonos al mismo local manteniendo operación 100% offline-first.',
      highlights: [
        'Superadministrador (dueño) controla el equipo, puede expulsar a cualquiera o transferir el puesto con doble verificación (15 min).',
        'Administrador gestiona precios, Pago Móvil e invita/expulsa Operadores.',
        'Operador registra ventas y tanques en tiempo real; al cerrar sesión sus datos locales se limpian por seguridad.',
      ],
    ),
  ];

  static ScreenHelpGuide forScreen(HelpScreenId id) {
    return switch (id) {
      HelpScreenId.dashboard => const ScreenHelpGuide(
        id: HelpScreenId.dashboard,
        icon: Icons.dashboard_rounded,
        title: 'Ayuda · Inicio y Tanques',
        subtitle: 'Resumen del día, inventario de agua y botellones en custodia.',
        actions: [
          HelpTipItem(
            icon: Icons.touch_app_outlined,
            title: 'Ajustar o medir un tanque',
            description:
                'Toca cualquiera de los dos tanques para arrastrar su nivel o abrir la medición guiada con cámara.',
          ),
          HelpTipItem(
            icon: Icons.swap_horiz_rounded,
            title: 'Filtrar (Tanque 1 → Tanque 2)',
            description:
                'Registra el agua pasada al Tanque 2. Por defecto calcula un 50% de rendimiento (200 L cruda → 100 L filtrada y 100 L rechazo).',
          ),
          HelpTipItem(
            icon: Icons.local_drink_outlined,
            title: 'Estimado de recargas 20 L',
            description:
                'La insignia bajo Agua Filtrada calcula cuántos botellones de 20 L alcanzan incluyendo la merma de enjuague.',
          ),
          HelpTipItem(
            icon: Icons.inventory_2_outlined,
            title: 'Botellones en el local',
            description:
                'Toca cualquier tarjeta de la galería para entregar parcial/totalmente, cobrar o avisar al cliente por WhatsApp.',
          ),
        ],
        proTips: [
          'Desliza hacia abajo en esta pantalla para refrescar la tasa BCV y sincronizar con la nube.',
          'El botón Historial muestra cada recarga, filtración, ajuste manual y descuento automático.',
        ],
      ),
      HelpScreenId.pos => const ScreenHelpGuide(
        id: HelpScreenId.pos,
        icon: Icons.point_of_sale_rounded,
        title: 'Ayuda · Mostrador (POS)',
        subtitle: 'Registro ultrarrápido de ventas, cobros mixtos y estados especiales.',
        actions: [
          HelpTipItem(
            icon: Icons.bolt_rounded,
            title: 'Venta rápida en 3 toques',
            description:
                'Elige el producto, pulsa Cobrar, confirma el método (Punto, Pago Móvil o Efectivo) y listo.',
          ),
          HelpTipItem(
            icon: Icons.qr_code_2_rounded,
            title: 'Mostrar Pago Móvil y QR',
            description:
                'Dentro de Cobrar Orden toca el ícono de QR para enseñar al cliente los datos bancarios y el monto exacto.',
          ),
          HelpTipItem(
            icon: Icons.payments_outlined,
            title: 'Divisas (USD) y pago dividido',
            description:
                'Despliega «Pago en divisas (USD) o mixto» para cobrar en dólares o combinar 2, 3 o más métodos.',
          ),
          HelpTipItem(
            icon: Icons.assignment_late_outlined,
            title: 'Fiados y envases en custodia',
            description:
                'Despliega «Estados especiales, custodia y foto» para anotar fiados, marcar Vacío/Lleno o tomar foto del botellón (requiere cliente).',
          ),
        ],
        proTips: [
          'En efectivo Bs. puedes editar el monto recibido dentro del margen de faltante configurado sin generar deuda.',
          'Si un cliente tiene fiados previos, al seleccionarlo podrás anexarlos y cobrarlos en una sola orden.',
        ],
      ),
      HelpScreenId.pending => const ScreenHelpGuide(
        id: HelpScreenId.pending,
        icon: Icons.pending_actions_rounded,
        title: 'Ayuda · Pendientes y Clientes',
        subtitle: 'Control de fiados por cobrar, entregas y directorio de clientes.',
        actions: [
          HelpTipItem(
            icon: Icons.receipt_long_outlined,
            title: 'Pestaña Fiados',
            description:
                'Pulsa Cobrar para liquidar total o parcialmente. El menú ⋮ permite cambiar estado, dividir en grupos o eliminar por error (según tu permiso).',
          ),
          HelpTipItem(
            icon: Icons.local_shipping_outlined,
            title: 'Pestaña Entregas',
            description:
                'Muestra envases dejados en el local o por traer. Al marcar Entregado, la foto se borra del teléfono y de la nube automáticamente.',
          ),
          HelpTipItem(
            icon: Icons.people_outline_rounded,
            title: 'Pestaña Clientes y WhatsApp',
            description:
                'Consulta el total adeudado por cliente, fusiona perfiles duplicados y envía el estado de cuenta por WhatsApp.',
          ),
        ],
        proTips: [
          'Mantén presionada una tarjeta pendiente y arrástrala sobre otra del mismo cliente y producto para unirlas.',
          'En el menú ⋮ de una entrega puedes avisar por WhatsApp cuando los botellones ya estén llenos y listos.',
        ],
      ),
      HelpScreenId.reports => const ScreenHelpGuide(
        id: HelpScreenId.reports,
        icon: Icons.bar_chart_rounded,
        title: 'Ayuda · Reportes y Cierre',
        subtitle: 'Cierre diario y semanal por método de pago, volumen y deudas.',
        actions: [
          HelpTipItem(
            icon: Icons.calendar_today_outlined,
            title: 'Diario vs Semanal',
            description:
                'Alterna entre Hoy y los últimos 7 días. Los cierres usan siempre la fecha local real de cada venta.',
          ),
          HelpTipItem(
            icon: Icons.pie_chart_outline_rounded,
            title: 'Desglose por método',
            description:
                'Revisa cuánto entró en Efectivo Bs., Pago Móvil, Punto de Venta y Divisas USD.',
          ),
          HelpTipItem(
            icon: Icons.share_outlined,
            title: 'Compartir cierre por WhatsApp',
            description:
                'Genera y envía un resumen formateado del día o la semana directamente al dueño o grupo del negocio.',
          ),
        ],
        proTips: [
          'Las ventas realizadas sin internet conservan su fecha original al sincronizarse con la nube.',
        ],
      ),
      HelpScreenId.settings => const ScreenHelpGuide(
        id: HelpScreenId.settings,
        icon: Icons.settings_outlined,
        title: 'Ayuda · Configuración',
        subtitle: 'Preferencias personales del teléfono y parámetros compartidos del local.',
        actions: [
          HelpTipItem(
            icon: Icons.palette_outlined,
            title: 'Opciones personales (cada teléfono)',
            description:
                'Tema (Sistema/Claro/Oscuro), Burbuja flotante y Calibración de cámara pertenecen solo a tu dispositivo y todos los roles pueden ajustarlos.',
          ),
          HelpTipItem(
            icon: Icons.sell_outlined,
            title: 'Opciones compartidas del local (Solo Admin)',
            description:
                'Tasa manual, precios, redondeo, capacidad de tanques, rendimiento de filtración (%) y Pago Móvil + QR se sincronizan con todo el equipo.',
          ),
          HelpTipItem(
            icon: Icons.system_update_rounded,
            title: 'Actualizaciones automáticas',
            description:
                'Al final puedes verificar nuevas versiones oficiales e instalarlas encima sin perder tus datos.',
          ),
        ],
        proTips: [
          'Si eres Operador, las tarjetas comerciales aparecen marcadas como Solo lectura para evitar cambios accidentales.',
          'Al subir una captura bancaria de Pago Móvil, la app detecta y recorta el código QR 100% en tu teléfono.',
        ],
      ),
      HelpScreenId.cloudSync => const ScreenHelpGuide(
        id: HelpScreenId.cloudSync,
        icon: Icons.cloud_sync_outlined,
        title: 'Ayuda · Nube y Multiusuario',
        subtitle: 'Sincronización en tiempo real, roles y traspaso seguro del local.',
        actions: [
          HelpTipItem(
            icon: Icons.bolt_rounded,
            title: 'Tiempo real + Offline-first',
            description:
                'Si otro teléfono registra una venta o mueve un tanque, se actualiza solo. Sin internet todo se encola y sube al volver la señal.',
          ),
          HelpTipItem(
            icon: Icons.workspace_premium_outlined,
            title: 'Jerarquía de roles',
            description:
                'Superadministrador (dueño) puede expulsar o cambiar rol a cualquiera. Administrador gestiona precios e invita/expulsa Operadores. Operador opera mostrador y tanques.',
          ),
          HelpTipItem(
            icon: Icons.verified_user_outlined,
            title: 'Traspaso seguro de Superadmin (15 min)',
            description:
                'Solo se puede ceder a un Administrador activo validando contraseña + @usuario, y el receptor tiene 15 minutos para aceptar con su propia clave.',
          ),
          HelpTipItem(
            icon: Icons.security_outlined,
            title: 'Protección al cerrar sesión',
            description:
                'Si un Operador cierra sesión o es expulsado, los datos comerciales se borran automáticamente de ese teléfono.',
          ),
        ],
        proTips: [
          'Puedes iniciar sesión tanto con tu correo electrónico como con tu @nombre_de_usuario.',
          'Los códigos de invitación para unir nuevos dispositivos duran 24 horas y se pueden enviar por WhatsApp.',
        ],
      ),
    };
  }
}
