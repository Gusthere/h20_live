# MEMORY.md — H2O Live
Memoria del proyecto entre sesiones. Máximo ~50 líneas: resume o elimina lo que ya no aporte.

## Estado actual
- **`v2.2.0` (`2.2.0+4`, `com.h2olive.app`)** implementada y verificada (`flutter analyze` limpio, pruebas pasando) en rama `feat/v2.2-operations-superadmin-help`.
- Módulos activos: POS rápido (<5 s), inventario híbrido de doble tanque (con estimación de recargas 20 L en Filtrada, rendimiento de filtración configurable por defecto 50% Cruda → Filtrada, cámara guiada 1/r y alertas locales), Pendientes/Custodia con GC de fotos, Reportes Diario/Semanal por `client_created_at`, Configuración con bloqueo visual para Operador, Nube Supabase Realtime WebSocket, jerarquía de 3 roles (`SUPERADMIN` → `ADMIN` → `OPERATOR`) con traspaso seguro en 15 min, borrado obligatorio local al cerrar sesión/expulsar un `OPERATOR`, y sistema de ayuda (tour de bienvenida + ayuda `?` por pantalla).

## Decisiones (y por qué)
- `sqflite` detrás de `AppRepository` + `InMemoryAppRepository`: arquitectura offline-first con UUID v4, SQLite v8 (`filtration_yield_percent`, `has_seen_onboarding`) y tests rápidos sin dependencias nativas.
- `ChangeNotifier` (`AppState`) + cliente REST/WebSocket propio sobre `package:http` y `dart:io`: evita dependencias pesadas y mantiene APK ligero.
- Traspaso de `SUPERADMIN` con máxima seguridad: exige destino `ADMIN` activo, re-autenticación por contraseña de emisor y receptor, confirmación textual `@usuario`, expiración estricta de **15 minutos** y auditoría inmutable en `audit_logs`.
- Rendimiento de filtración (Cruda → Filtrada): 50% por defecto (configurable `10–100%` en Configuración) y sincronizado en `stores.filtration_yield_percent`.
- Borrado de datos locales al cerrar sesión: obligatorio e ineludible para `OPERATOR` (también ante expulsión remota); para `ADMIN`/`SUPERADMIN` pregunta si conservar copia o limpiar el teléfono.
- Regla de releases (`.agents/skills/release-h2o/SKILL.md`): actualizar siempre `lib/data/help_content.dart` antes de subir versión y etiquetar `vX.Y.Z`.

## Aprendizajes y errores a evitar
- El binario `flutter` está en `/usr/bin/flutter`; ejecutar `flutter`, `adb` y `git` de escritura con `BypassSandbox: true`.
- En este equipo (7.6 GiB RAM), mantener `android/gradle.properties` acotado (`-Xmx1536m`, `kotlin.daemon.jvmargs=-Xmx768m`, `org.gradle.daemon=false`, `workers.max=2`).
- En pantallas móviles angostas (360–412 px), colocar los `CylindricalTankWidget` en `Expanded` y usar `VisualDensity.compact` en AppBar para cero `RenderFlex overflow`.
- Repo `Gusthere/h20_live` es público con Ruleset en `master`/`develop`: trabajar en `feat/...`, abrir PR a `develop`, luego PR a `master` y etiquetar `vX.Y.Z`.
- En APK `--release`, conservar `android/app/proguard-rules.pro` para ML Kit (QR).
- Supabase CI/CD: usar Session Pooler IPv4 (`--remote="$SUPABASE_DB_URL"` + `--yes`), `GRANT` explícitos a `authenticated`/`service_role`, y nunca pisar en Pull la tasa BCV reciente ni preferencias locales del dispositivo (tema, burbuja, calibración, `hasSeenOnboarding`).

## Próximos pasos
- Publicar `v2.2.0` (`feat/v2.2-operations-superadmin-help` → PR `develop` → PR `master` → tag `v2.2.0`, desplegando migración `20261202000500_superadmin_roles_and_filtration.sql` y APK firmado).
- **`v2.3.0` (Etapa 2.4):** Integrar Firebase (FCM) para registrar `store_members.fcm_token` y enviar notificaciones Push remotas al Admin/Superadmin cuando Agua Cruda baje del umbral.
