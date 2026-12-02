# MEMORY.md — H2O Live
Memoria del proyecto entre sesiones. Máximo ~50 líneas: resume o elimina lo que ya no aporte.

## Estado actual
- v1 con **inventario híbrido de doble tanque** implementada y verificada (`flutter analyze` limpio, pruebas pasando).
- Módulos listos: Dashboard (tanques independientes `raw_water` / `filtered_water` de 1.000 L útiles por defecto, alertas ≤10% con notificación nativa Android en Tanque 2, recarga visual Calle/Cisterna, filtrado 1:1 visual, historial `tank_logs`, cámara guiada 1.0x + linterna + burbuja ±2° + auto-detección circular + calibración única compartida 1/r, galería de custodia con entrega parcial/cambio de estado/cobro con ajuste efectivo), POS rápido (reagrupación de botellones, Vacío/Lleno en pagado/sin pagar en local), Pendientes/Clientes (conteo por botellones fiados, eliminar deuda por error), Reportes y Configuración.

## Decisiones (y por qué)
- `sqflite` detrás de `AppRepository` + `InMemoryAppRepository`: permite Fase 1 100% offline con UUIDs y timestamps listos para Supabase (Fase 2), y tests rápidos sin dependencias nativas.
- `ChangeNotifier` (`AppState`) en lugar de gestores externos: mantiene la arquitectura ligera, fácil de seguir y con menos dependencias.
- `HomeShell` abre por defecto en la pestaña Mostrador (`Vender`): reduce toques para registrar ventas estándar en <5 segundos.
- Procesamiento 100% local: `google_mlkit_barcode_scanning` + `image` para auto-crop QR (quiet zone 12%) y `WaterCircleDetector` (`package:image`) + `camera` + `sensors_plus` para medición proyectiva de tanques sin servicios externos; fotos temporales de tanques se borran siempre al confirmar o cancelar.
- Se usa `package:material_ui/material_ui.dart` acorde a la plantilla Flutter 3.50 / Dart 3.14 del proyecto.
- SQLite v7 (migración aditiva preservando datos): tablas `tanks`/`tank_logs` (v6) + `cloud_session` y `sync_outbox` (v7) para sincronización multi-dispositivo offline-first sin dependencias pesadas (cliente REST sobre `package:http`).
- Sistema visual en `app_theme.dart`: tokens `H2oColors` claro/oscuro; `NumberFormatting` / `ThousandsSeparatorInputFormatter` (miles `.`, decimales `,`) en todos los inputs numéricos; burbuja flotante nativa Kotlin `WindowManager`.

## Aprendizajes y errores a evitar
- El binario `flutter` está en `PATH` (`/usr/bin/flutter`); ejecutar comandos `flutter`, `adb` y `git commit` con `BypassSandbox: true` por acceso a `~/.pub-cache` y USB.
- En este equipo (7.6 GiB RAM), `android/gradle.properties` debe mantenerse acotado (`-Xmx1536m`, `kotlin.daemon.jvmargs=-Xmx768m`, `org.gradle.daemon=false`, `workers.max=2`) para evitar cierres por OOM al compilar para Android.
- En pantallas móviles angostas (~412 px), colocar los dos `CylindricalTankWidget` dentro de `Expanded` para evitar `RenderFlex overflow`.
- Repo `Gusthere/h20_live` es **público** con Ruleset en `master`/`develop`: nunca empujar directo a esas ramas; trabajar en `feat/...` y abrir PR a `develop`.
- Hot Restart (`R`) por stdin en tareas en segundo plano no surte efecto en `ABR LX3`; al terminar cambios de código, relanzar automáticamente `flutter run -d AQFSUT5122000673 --no-pub` (cerrando la sesión previa) y avisar al usuario que ya se recargó.
- En APK `--release`, `android/app/proguard-rules.pro` es obligatorio para que R8 no rompa ML Kit Barcode Scanning (QR). `HomeShell` observa `AppLifecycleState.resumed` para actualizar la tasa BCV y sincronizar con la nube si hay sesión activa.
- Supabase en producción/staging: usar Session Pooler IPv4 (`--remote="$SUPABASE_DB_URL"` + `--yes` en CLI v3), `GRANT` explícitos de tabla a `authenticated`/`service_role`, y nunca sobrescribir en Pull la tasa BCV reciente con valores viejos/default ni borrar tema, burbuja o calibración fotográfica local.

## Próximos pasos
- `v2.1.0` (`2.1.0+3`, `com.h2olive.app`): Realtime WebSocket (`SupabaseRealtimeService` sin SDKs extra + publicación SQL), restauración completa de configuración/tanques/`jugIsFilled` tras reinstalación, reportes Diario vs Semanal por `client_created_at`, QR sin condición de carrera y bloqueo visual de Configuración para Operador.
- Siguiente etapa (`v2.2.0` / Etapa 2.4): integrar Firebase (FCM) para registrar `store_members.fcm_token` y enviar Push remota al Admin cuando Agua Cruda baje del umbral.
