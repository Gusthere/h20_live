---
name: release-h2o
description: Prepara una nueva versión (release) de H2O Live validando pruebas, subiendo versión en pubspec.yaml, creando el tag semántico vX.Y.Z y dejando listo el despliegue automático de GitHub Actions (APK firmado + version.json). Úsalo cuando el usuario pida publicar una versión, sacar release o preparar actualización de la app.
---

# Release de H2O Live (CI/CD + Auto-Updater)

Tu objetivo es preparar una versión publicable y segura de **H2O Live** sin romper a los operadores que ya usan la app en campo.

## Paso 1: Actualizar módulos de ayuda y verificar pruebas
1. **Revisión obligatoria de ayuda (`lib/data/help_content.dart` y `CoachMarkStep`):** Antes de subir la versión, revisa `git log` / cambios incluidos en el release y actualiza:
   - `H2oHelpContent.currentGuideVersion` con la nueva versión `vX.Y.Z`.
   - `H2oHelpContent.onboardingSteps` si cambió algún flujo clave para usuarios nuevos.
   - `H2oHelpContent.releaseHighlights` con los cambios que influyen en el uso/flujo para quienes actualizan (o déjalo vacío `const []` si es solo un parche interno sin cambios de flujo).
   - Los pasos interactivos (`CoachMarkStep`) en las pantallas donde se hayan añadido o modificado botones.
2. Ejecuta `git status --porcelain` y confirma que el árbol de trabajo esté limpio (si hay cambios pendientes, haz commit primero o pregúntale al usuario).
3. Verifica la rama actual (`git branch --show-current`): los releases de producción deben salir desde `main` (o `master`) tras haber sido validados en `develop`.
4. Ejecuta obligatoriamente:
   - `flutter analyze --no-pub` (debe terminar con 0 errores y 0 advertencias).
   - `flutter test --no-pub` (100% de las pruebas en verde).
   Si algo falla, detente y corrígelo antes de continuar.

## Paso 2: Bump de versión en `pubspec.yaml`
1. Lee la línea `version: X.Y.Z+N` en `pubspec.yaml`.
2. Incrementa según el tipo de cambio acordado con el usuario:
   - `patch` (`X.Y.(Z+1)`): correcciones de bugs.
   - `minor` (`X.(Y+1).0`): nuevas funcionalidades compatibles.
   - `major` (`(X+1).0.0`): cambios mayores (ej. Fase 2 nube).
   - **Siempre** incrementa el número de build (`+(N+1)`) porque el Auto-Updater (`AppUpdateService`) compara `latestBuild > currentBuild`.
3. Actualiza `MEMORY.md` si corresponde.

## Paso 3: Commit y Tag semántico
1. Crea el commit de versión:
   `git add pubspec.yaml MEMORY.md && git commit -m "CHORE(Release): prepara version vX.Y.Z"`
2. Crea el tag anotado que dispara `.github/workflows/release.yml`:
   `git tag -a vX.Y.Z -m "H2O Live vX.Y.Z"`
3. **Nunca ejecutes `git push` sin autorización explícita.** Informa al usuario que el tag `vX.Y.Z` está listo y que al ejecutar `git push origin <rama> --follow-tags` GitHub Actions compilará el APK firmado, generará `version.json` y publicará la actualización automáticamente para todos los teléfonos.
