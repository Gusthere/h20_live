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
- SQLite v6 (migración aditiva preservando datos): tablas `tanks` (capacidad útil 1.000 L, `0%` = corte de succión, `calib_r_min`/`calib_r_max`) y `tank_logs` (9 columnas); `settings.bottle_rinse_waste_ml` (500 ml por defecto, solo en recargas de botellón, no en botella 1 L ni solo envase); transferencia Cruda → Filtrada es 1:1 sin merma; estados diferidos (`paidJugToBring` y `unpaidJugAtStore` vacío) descuentan al entregar.
- Sistema visual en `app_theme.dart`: tokens `H2oColors` claro/oscuro; `NumberFormatting` / `ThousandsSeparatorInputFormatter` (miles `.`, decimales `,`) en todos los inputs numéricos; burbuja flotante nativa Kotlin `WindowManager`.

## Aprendizajes y errores a evitar
- El binario `flutter` está en `PATH` (`/usr/bin/flutter`); ejecutar comandos `flutter`, `adb` y `git commit` con `BypassSandbox: true` por acceso a `~/.pub-cache` y USB.
- En este equipo (7.6 GiB RAM), `android/gradle.properties` debe mantenerse acotado (`-Xmx1536m`, `kotlin.daemon.jvmargs=-Xmx768m`, `org.gradle.daemon=false`, `workers.max=2`) para evitar cierres por OOM al compilar para Android.
- En pantallas móviles angostas (~412 px), colocar los dos `CylindricalTankWidget` dentro de `Expanded` para evitar `RenderFlex overflow`.
- Hot Restart (`R`) por stdin en tareas en segundo plano no surte efecto en `ABR LX3`; al terminar cambios de código, relanzar automáticamente `flutter run -d AQFSUT5122000673 --no-pub` (cerrando la sesión previa) y avisar al usuario que ya se recargó.
- En APK `--release`, `android/app/proguard-rules.pro` es obligatorio para que R8 no rompa ML Kit Barcode Scanning (QR). `HomeShell` observa `AppLifecycleState.resumed` para actualizar la tasa BCV al cambiar de día.

## Próximos pasos
- Etapa 2.1 lista: CI/CD (`ci.yml`, `release.yml`), firma Release por `key.properties`/GitHub Secrets, Auto-Updater in-app (`Gusthere/h20_live`, repo público) y skills `release-h2o` + `supabase-migration`.
- Etapa 2.2 lista: backend Supabase en monorepo (`supabase/migrations/` con esquema multi-local, RLS, login correo/username, `sync_push_batch`/`sync_pull_changes`, Storage privado para fotos/QR; Edge Functions `sync-push` con FCM y `health`; workflows `supabase-deploy.yml` y `supabase-keepalive.yml`).
- Siguiente etapa (2.3): migración SQLite v6→v7 (`sync_outbox`), `SyncService`, pantalla de Login/Local/Invitaciones y subida inicial de datos locales a la nube.
