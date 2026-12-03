# MEMORY.md — H2O Live
Memoria del proyecto entre sesiones. Máximo ~50 líneas: resume o elimina lo que ya no aporte.

## Estado actual
- **`v2.2.1` (`2.2.1+5`, `com.h2olive.app`)** implementada en rama `feat/v2.2.1-ux-polish-coachmark` sobre `v2.2.0` (`develop`).
- Pulido UX `v2.2.1`:
  - Barra superior limpia en `HomeShell` (título completo + chip de tasa + menú `⋮` con *Guía interactiva*, *Nube* y *Configuración*) + indicador dinámico de nube roja si falta conexión/pendientes que pasa brevemente a verde al reconectar y se vuelve a ocultar.
  - Indicador compacto `[icono] ≈ N` de recargas de 20 L integrado dentro del cilindro de Tanque 2 debajo de `% / L`, ocultándose automáticamente cuando queda `< 1` recarga.
  - Ayuda contextual interactiva estilo spotlight/coach-mark (`coach_mark_tour.dart`, cero dependencias extra) paso a paso en las 6 pantallas; tour general en instalación nueva vs. «Novedades de versión» (`lastSeenGuideVersion`, SQLite v9) al actualizar.

## Decisiones (y por qué)
- `sqflite` detrás de `AppRepository` + `InMemoryAppRepository`: arquitectura offline-first con UUID v4 y SQLite v9 (`last_seen_guide_version` aditiva) preservando datos locales.
- `ChangeNotifier` (`AppState`) + cliente REST/WebSocket propio sobre `package:http` y `dart:io`: evita dependencias pesadas y mantiene APK ligero.
- Traspaso de `SUPERADMIN`: destino `ADMIN` activo + contraseña emisor + confirmación `@usuario` + aceptación con contraseña del receptor en **15 min máximo** + `audit_logs`.
- Rendimiento de filtración Cruda → Filtrada: 50% por defecto (configurable `10–100%`) sincronizado en `stores.filtration_yield_percent`.
- Cierre seguro de sesión: borrado obligatorio local (y ante expulsión remota) para `OPERATOR`; para `ADMIN`/`SUPERADMIN` pregunta si conservar copia o limpiar.
- Regla de releases (`.agents/skills/release-h2o/SKILL.md`): actualizar `help_content.dart` (`onboardingSteps`, `releaseHighlights`) y `CoachMarkStep` antes de cada tag `vX.Y.Z`.

## Aprendizajes y errores a evitar
- El binario `flutter` está en `/usr/bin/flutter`; ejecutar `flutter`, `adb` y `git` de escritura con `BypassSandbox: true`.
- En este equipo (7.6 GiB RAM), mantener `android/gradle.properties` acotado (`-Xmx1536m`, `kotlin.daemon.jvmargs=-Xmx768m`, `org.gradle.daemon=false`, `workers.max=2`).
- En pantallas angostas (360 px), mantener máximo 2 acciones fijas en el AppBar (tasa + `⋮`) para que el título (`Mostrador`, `Pendientes`) nunca se trunque.
- Repo `Gusthere/h20_live` es público con Ruleset en `master`/`develop`: trabajar en `feat/...`, abrir PR a `develop`, luego PR a `master` y etiquetar `vX.Y.Z`.
- En APK `--release`, conservar `android/app/proguard-rules.pro` para ML Kit (QR).
- Supabase CI/CD: Session Pooler IPv4 (`--remote="$SUPABASE_DB_URL"` + `--yes`), `GRANT` explícitos a `authenticated`/`service_role`, y nunca pisar en Pull la tasa BCV reciente ni preferencias locales del dispositivo (tema, burbuja, calibración, `hasSeenOnboarding`, `lastSeenGuideVersion`).

## Próximos pasos
- Publicar `v2.2.1` (`feat/v2.2.1-ux-polish-coachmark` → PR `develop` → PR `master` → tag `v2.2.1`).
- **`v2.3.0` (Etapa 2.4):** Integrar Firebase (FCM) para registrar `store_members.fcm_token` y enviar notificaciones Push remotas al Admin/Superadmin cuando Agua Cruda baje del umbral.
