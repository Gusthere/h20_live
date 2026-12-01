---
name: git-commit-agrupado
description: Analiza todos los archivos modificados y sin seguimiento (untracked) en el repositorio Git, los agrupa por funcionalidad puntual y realiza commits atómicos siguiendo el formato "TIPO(Modulo): Descripcion". Úsalo cuando el usuario pida hacer commit, guardar cambios en git o commitear por funcionalidad.
---

# Commits Atómicos Agrupados por Funcionalidad

Tu objetivo es registrar en Git todos los cambios pendientes del directorio de trabajo (modificados, eliminados y archivos nuevos sin seguimiento), agrupándolos lógicamente por **funcionalidad o cambio puntual** en commits separados y limpios.

## Paso 1: Inspección del estado actual
1. Ejecuta `git status --porcelain` para listar todos los archivos modificados y *untracked*. Si no hay cambios pendientes, infórmalo y detente.
2. Ejecuta `git diff` (y `git diff --cached` si ya había algo en staging) para entender el contexto real de cada cambio. Para archivos nuevos (*untracked*), lee brevemente su contenido o propósito.
3. Revisa `git log -n 5 --oneline` para mantener coherencia con los nombres de módulos usados previamente en el proyecto.

## Paso 2: Agrupación lógica
Agrupa los archivos en bloques cohesivos según la **funcionalidad puntual** a la que pertenecen:
* No mezcles cambios de distintas funcionalidades, módulos o tipos en un mismo commit.
* Si un archivo pertenece a una migración, modelo, controlador y vista de una misma característica, agrúpalos juntos.
* Si hay cambios de configuración, estilos globales o refactorizaciones independientes, sepáralos en sus propios commits.
* **Seguridad:** Nunca incluyas archivos sensibles (`.env`, claves privadas, credenciales, dumps de base de datos o carpetas `vendor/`/`node_modules/`). Si detectas alguno sin ignorar, exclúyelo y advierte al usuario.

## Paso 3: Formato obligatorio del mensaje de commit
Cada commit debe seguir estrictamente esta estructura:

`TIPO(Modulo): Descripcion`

### Reglas del formato:
1. **TIPO (siempre en MAYÚSCULAS):**
   * `FEAT`: Nueva funcionalidad o característica.
   * `FIX`: Corrección de un error o bug.
   * `REFACTOR`: Reestructuración de código sin cambiar su comportamiento externo.
   * `STYLE`: Cambios de formato, estilos visuales/CSS o limpieza de código sin afectar lógica.
   * `DOCS`: Cambios en documentación (`README.md`, comentarios, guías).
   * `CHORE`: Tareas de mantenimiento, dependencias, configuración o build.
   * `TEST`: Adición o corrección de pruebas.
   * `PERF`: Mejoras de rendimiento.
2. **Modulo (PascalCase o nombre claro del área afectada):**
   * Ejemplo: `(Auth)`, `(Tanques)`, `(Ventas)`, `(Inventario)`, `(UI)`, `(Database)`, `(API)`.
   * Usa el nombre del módulo o dominio funcional del proyecto donde ocurrió el cambio.
3. **Descripcion:**
   * Escrita en español, en imperativo o presente directo (ej. `agrega cálculo de merma por lavado`, `corrige validación de nivel mínimo`).
   * Primera letra en minúscula tras los dos puntos y el espacio, sin punto final, clara y concisa (máximo ~72 caracteres en la primera línea).

### Ejemplos válidos:
* `FEAT(Tanques): agrega estimación de nivel mediante guía visual`
* `FIX(Ventas): corrige descuento de litros en botellones recargados`
* `REFACTOR(Auth): simplifica validación de tokens en middleware`
* `CHORE(Docker): actualiza variables de entorno del contenedor`

## Paso 4: Ejecución de los commits
1. Si había archivos previamente en el área de preparación (*staging*), ejecuta `git reset` para empezar limpio.
2. Para cada grupo funcional identificado:
   * Añade únicamente los archivos de ese grupo con `git add <ruta1> <ruta2> ...`.
   * Ejecuta `git commit -m "TIPO(Modulo): Descripcion"`.
3. Al finalizar todos los grupos, ejecuta `git status` para confirmar que el árbol de trabajo quedó limpio y muestra al usuario un resumen con los hashes y mensajes de cada commit creado.
4. **No ejecutes `git push`** a menos que el usuario lo haya solicitado explícitamente.