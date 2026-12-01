---
name: git-commit-unico
description: Registra todos los archivos modificados y sin seguimiento (untracked) del repositorio Git en un único commit cohesivo bajo una sola funcionalidad o entrega, siguiendo el formato "TIPO(Modulo): Descripcion". Úsalo cuando el usuario pida subir o commitear todo junto como una sola funcionalidad, tarea o cambio único.
---

# Commit Único por Funcionalidad Completa

Tu objetivo es consolidar **todos** los cambios pendientes del directorio de trabajo (modificados, eliminados y archivos nuevos sin seguimiento) en **un solo commit** claro y bien redactado, sin dividirlo en múltiples commits.

## Paso 1: Inspección del estado actual
1. Ejecuta `git status --porcelain` para verificar que existan cambios pendientes. Si el árbol de trabajo está limpio, infórmalo y detente.
2. Ejecuta `git diff` (y `git diff --cached` si hay archivos en staging) junto con una lectura rápida de los archivos nuevos (*untracked*) para comprender el propósito global de la funcionalidad o entrega completa.
3. Revisa `git log -n 5 --oneline` para mantener coherencia con los nombres de módulos usados en el historial del repositorio.

## Paso 2: Validación de seguridad antes de preparar archivos
* **Exclusión de archivos sensibles:** Revisa la lista completa de archivos antes de hacer `git add`. Nunca incluyas archivos de entorno (`.env`), llaves privadas, credenciales, dumps de base de datos ni carpetas de dependencias (`vendor/`, `node_modules/`).
* Si detectas alguno de estos archivos sin ignorar en `.gitignore`, añádelo de forma selectiva excluyendo el archivo sensible y advierte al usuario.

## Paso 3: Construcción del mensaje único
Analiza el conjunto de cambios como una unidad y redacta un único mensaje siguiendo estrictamente este formato:

`TIPO(Modulo): Descripcion`

### Reglas del formato:
1. **TIPO (en MAYÚSCULAS, elige el dominante del cambio global):**
   * `FEAT`: Nueva funcionalidad completa (o conjunto de cambios orientados a una nueva característica).
   * `FIX`: Corrección de un fallo o conjunto de ajustes para resolver un problema.
   * `REFACTOR`: Reestructuración interna sin alterar el comportamiento funcional.
   * `STYLE`: Cambios visuales, de diseño o formato sin impacto lógico.
   * `DOCS`: Actualización de documentación.
   * `CHORE`: Mantenimiento, configuración, dependencias o build.
   * `TEST`: Pruebas automatizadas.
   * `PERF`: Optimización de rendimiento.
2. **Modulo (PascalCase o nombre claro del área principal afectada):**
   * Si toca varias capas de una misma función (ej. modelo, controlador y vista de ventas), usa el dominio principal: `(Ventas)`, `(Tanques)`, `(Auth)`, `(Inventario)`.
   * Si abarca todo el sistema transversalmente, usa `(Core)`, `(App)` o `(General)`.
3. **Descripcion:**
   * En español, en imperativo o presente directo, resumiendo el objetivo principal de toda la entrega.
   * Primera letra en minúscula tras los dos puntos y el espacio, sin punto final (máximo ~72 caracteres en la primera línea).
   * *Opcional (solo si la funcionalidad es muy grande):* Puedes añadir un cuerpo breve tras una línea en blanco con 2 a 4 viñetas resumiendo los componentes clave incluidos.

### Ejemplos válidos:
* `FEAT(Tanques): implementa flujo completo de registro y cálculo de nivel`
* `FIX(Ventas): resuelve inconsistencias en cierre de caja y descuentos`
* `FEAT(UI): actualiza paleta de colores y componentes base de la aplicación`

## Paso 4: Ejecución del commit
1. Prepara todos los archivos válidos con `git add -A` (o agregando explícitamente los archivos seguros si había alguno sensible que excluir).
2. Ejecuta `git commit -m "TIPO(Modulo): Descripcion"` (o incluyendo `-m` adicional si agregaste cuerpo descriptivo).
3. Ejecuta `git status` para confirmar que no quedaron cambios sin registrar y muestra al usuario el hash del commit, el mensaje generado y la cantidad de archivos incluidos.
4. **No ejecutes `git push`** a menos que el usuario lo haya pedido explícitamente.