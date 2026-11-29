# MEMORY.md — H2O Live
Memoria del proyecto entre sesiones. Máximo ~50 líneas: resume o elimina lo que ya no aporte.

## Estado actual
- v1 base (Fase 1 local-first) implementada y verificada (`flutter analyze` limpio, 14/14 tests pasando).
- Módulos listos: Dashboard (tanques cilíndricos con arrastre 5% + alertas ≤20% + galería de custodia), POS rápido (carrito mixto, modal Pago Móvil, checkout unificado con deudas previas, tolerancia efectivo, USD/pagos divididos, estados 1–5 y cámara), Pendientes/Clientes (debounce 350 ms, Merge y recordatorio WhatsApp con confirmación de Pago Móvil), Reportes (gráficas + captura PNG/texto WhatsApp) y Configuración (precios, tasa BCV/manual, redondeo, política de fiados y auto-crop QR).

## Decisiones (y por qué)
- `sqflite` detrás de `AppRepository` + `InMemoryAppRepository`: permite Fase 1 100% offline con UUIDs y timestamps listos para Supabase (Fase 2), y tests rápidos sin dependencias nativas.
- `ChangeNotifier` (`AppState`) en lugar de gestores externos: mantiene la arquitectura ligera, fácil de seguir y con menos dependencias.
- `HomeShell` abre por defecto en la pestaña Mostrador (`Vender`): reduce toques para registrar ventas estándar en <5 segundos.
- `google_mlkit_barcode_scanning` + `image` para auto-crop QR con margen (quiet zone 12%): cumple el procesamiento 100% local sin servicios externos.
- Se usa `package:material_ui/material_ui.dart` acorde a la plantilla Flutter 3.50 / Dart 3.14 del proyecto.
- Pago Móvil en BD (SQLite v2): banco almacenado por código SUDEBAN de 4 dígitos (`pago_movil_bank_code`, mostrado como `(0134) - Banesco`) y documento separado en `pago_movil_doc_type` (`V/E/J/G/P`) + `pago_movil_id_number` (vacíos si no hay número).
- Sistema visual en `app_theme.dart` (basado en `ui-ux-pro-max`): tokens `H2oColors` para modo claro (`#F4F9FC` / `#FFFFFF` / `#0284C7`) y modo oscuro (`#0B1220` / `#131E30` / `#38BDF8`) con selector persistente `Sistema/Claro/Oscuro` (SQLite v3); tasa BCV solo se consulta 1 vez por día local (o al pasar de manual a API) y errores de checkout se muestran inline dentro del modal.

## Aprendizajes y errores a evitar
- El SDK de Flutter está en `/home/gustavoh/.cache/flutter_sdk/bin/flutter`; las dependencias y tests requieren acceso a `~/.pub-cache`.
- En este equipo (7.6 GiB RAM), `android/gradle.properties` debe mantenerse acotado (`-Xmx1536m`, `kotlin.daemon.jvmargs=-Xmx768m`, `org.gradle.daemon=false`, `workers.max=2`) para evitar cierres por OOM al compilar para Android.
- En pantallas móviles angostas (~412 px), colocar los dos `CylindricalTankWidget` dentro de `Expanded` para evitar `RenderFlex overflow`.
- Dart 3.14 exige `prefer_initializing_formals` incluso para campos privados nombrados (`required this._field`).
- Skills locales instaladas en `.agents/skills/`: `/planificar` (planificación previa) y `/ui-ux-pro-max` (sistema de diseño UI/UX con soporte Flutter; no se empaqueta en el APK).
- Hot Restart (`R`) por stdin en tareas en segundo plano no surte efecto en `ABR LX3`; al terminar cambios de código, relanzar automáticamente `flutter run -d AQFSUT5122000673 --no-pub` (cerrando la sesión previa) y avisar al usuario que ya se recargó.

## Próximos pasos
- Probar en teléfono Android real: cámara de custodia, auto-crop QR con capturas reales de bancos venezolanos y lanzamiento de WhatsApp.
- Ajustar textos, colores y ergonomía según pruebas de mostrador con el operador.
- Planificar Fase 2 (sincronización multi-dispositivo con Supabase) cuando la v1 esté validada en uso real.
