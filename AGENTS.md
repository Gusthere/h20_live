# AGENTS.md — H2O Live
Aplicación móvil POS *offline-first* en Flutter para gestionar venta y recarga de agua en
mostrador (mercado venezolano). Optimizada para operar con una sola mano en menos de 5
segundos por venta estándar, tolerante a fallos de conexión y preparada para evolucionar a
sincronización en la nube (Fase 2).

## Stack y estructura
- Flutter 3.50+ / Dart 3.14+ con `material_ui` (Material 3) y estado reactivo mediante
  `ChangeNotifier` (`AppState`), sin frameworks pesados de estado.
- Persistencia local-first en SQLite (`sqflite`) tras la interfaz `AppRepository`
  (`SqliteAppRepository` en producción, `InMemoryAppRepository` en pruebas).
- Estructura en `lib/`:
  - `app/` (`app.dart`, `app_state.dart`, `app_theme.dart`): tema claro/oscuro, tokens `H2oColors`, raíz y estado central.
  - `models/`: `product.dart`, `app_settings.dart`, `customer.dart`, `order.dart`, `tank.dart`, `tank_levels.dart`, `venezuelan_banks.dart`, `cloud_sync.dart`.
  - `data/`: `app_repository.dart`, `sqlite_repository.dart`, `in_memory_repository.dart`, `help_content.dart`.
  - `services/`: `pricing_service.dart`, `tank_inventory_service.dart`, `water_circle_detector.dart`, `exchange_rate_service.dart`, `media_service.dart`, `whatsapp_service.dart`, `floating_bubble_service.dart`, `app_update_service.dart`, `supabase_cloud_client.dart`, `supabase_realtime_service.dart`, `sync_service.dart`.
  - `widgets/`: `cylindrical_tank.dart`, `pago_movil_modal.dart`, `customer_autocomplete.dart`, `report_charts.dart`, `h2o_logo_icon.dart`, `app_update_dialog.dart`, `onboarding_tour_dialog.dart`, `coach_mark_tour.dart`.
  - `screens/`: `home_shell.dart`, `dashboard_screen.dart`, `tank_photo_measure_screen.dart`, `pos_screen.dart`, `pending_screen.dart`, `reports_screen.dart`, `settings_screen.dart`, `cloud_sync_screen.dart`.
- Procesamiento 100% local en dispositivo para QR (`google_mlkit_barcode_scanning` + `image`),
  medición proyectiva de tanques (`camera` + `sensors_plus` + `WaterCircleDetector`)
  y compresión/purga de fotografías de custodia (`image_picker` + `path_provider`).

## Convenciones
- Todos los textos de la interfaz, mensajes de WhatsApp y comentarios de dominio van en español.
- Prioridad en velocidad de mostrador: el flujo estándar es en bolívares y con un único método
  de pago; opciones complejas (USD, pagos divididos, estados especiales y cámara) van en
  secciones colapsables para no entorpecer ventas rápidas.
- Diseño limpio, legible y responsive para pantallas móviles angostas (probar a ~360–412 px de
  ancho evitando `RenderFlex overflow`). Usar siempre los tokens semánticos de `AppTheme` / `H2oColors`
  para mantener coherencia en modo claro y oscuro sin colores hex sueltos en las pantallas.
- Reglas de negocio puras (precios, redondeo, valoración de deudas, tolerancia de efectivo)
  viven en `PricingService`, desacopladas de la UI y cubiertas por pruebas unitarias.

## Datos
- Base de datos SQLite local `h2o_live.db` (v9) con tablas: `settings`, `tanks`, `tank_logs`, `tank_levels`,
  `customers`, `orders`, `order_items`, `order_payments`, `cloud_session` y `sync_outbox`.
- Todas las entidades transaccionales usan **UUID v4** como clave primaria y marcas de tiempo
  `created_at` / `updated_at` para compatibilidad directa con sincronización en la nube (Fase 2).
- Si modificas el esquema de `h2o_live.db`, incrementa `_dbVersion` y añade migración en
  `onUpgrade` para no perder datos locales del operador.
- Las fotografías de envases en custodia se guardan en `<appDocDir>/custody_photos/` y el QR
  recortado en `<appDocDir>/pago_movil/`.

## Reglas críticas del negocio (fácil equivocarse)
- **Precios proporcionales y tarifas fijas:** Recargas 20 L (100%), 15 L (75%), 10 L (50%) y
  5 L (25%) se calculan desde el precio base USD de 20 L × tasa activa. Botella 1 L (50 Bs.),
  Envase + Recarga (9,000 Bs.) y Solo Envase (0 Bs. por definir) son tarifas fijas en Bs.
  independientes de la tasa del dólar.
- **Redondeo superior:** Por defecto redondea hacia arriba al múltiplo de 5 Bs. (ej. 37 → 40),
  aplicando un epsilon (`1e-9`) para evitar saltos por error de punto flotante (ej. `35.00000001`
  debe quedar en 35).
- **Política de fiados:** Respeta siempre `settings.debtRatePolicy`: en `historical` se cobra
  el monto en Bs. guardado el día del fiado; en `currentRate` se recalcula con la tasa vigente
  solo para productos indexados a USD (tarifas fijas en Bs. conservan su monto histórico).
- **Tolerancia en efectivo:** En cobros en efectivo Bs. permitir editar el monto recibido con
  tolerancia configurable (±10 Bs. por defecto) sin marcar deuda ni romper el cuadre.
- **Cliente obligatorio:** Cualquier ítem en estado especial (2 al 5) o checkout con deudas
  anexadas exige un cliente asociado; el autocompletado debe mantener debounce de 300–400 ms.
- **Garbage Collection de fotos:** Al marcar entregado cualquier botellón en custodia, eliminar
  siempre el archivo físico local y limpiar `photo_path`. Nunca dejar fotos huérfanas.
- **WhatsApp de deuda individual:** Antes de abrir WhatsApp, mostrar siempre el diálogo
  *"¿Deseas anexar los datos de Pago Móvil al mensaje?"*.
- **Fechas de reportes:** Calcular cierres diarios y semanales siempre con fecha local del
  dispositivo (`DateTime(now.year, now.month, now.day)`), nunca recortando cadenas UTC; al
  sincronizar desde la nube, reconstruir `createdAt` desde `client_created_at` (reservando
  `server_received_at` para auditoría y cursor incremental).
- **Offline-first:** La consulta a la API BCV (`ve.dolarapi.com`) nunca debe bloquear el inicio
  ni las ventas; ante fallo o modo manual (`isManualRateOverride`), operar con la tasa local.
- **Inventario híbrido de doble tanque:** `raw_water` (Tanque 1) y `filtered_water` (Tanque 2)
  tienen capacidad útil independiente (por defecto `1.000 L`, `0%` operativo = corte de succión)
  y calibración proyectiva 1/r de 2 puntos (`calib_r_min`, `calib_r_max`). El traspaso Cruda → Filtrada
  aplica rendimiento de filtración configurable (`filtrationYieldPercent`, por defecto `50%`: 200 L cruda →
  100 L filtrada + 100 L rechazo) y Tanque 2 muestra estimación de recargas 20 L disponibles. Las ventas
  descuentan automáticamente de Agua Filtrada litros netos + merma de enjuague en ml (`bottleRinseWasteMl`,
  solo en botellones, nunca en botella 1 L ni solo envase); estados diferidos (`paidJugToBring` y
  `unpaidJugAtStore` vacío) descuentan al entregar. Las fotos temporales de medición de tanques se
  eliminan siempre al confirmar, repetir o cancelar.
- **Roles multiusuario y cierre seguro:** Jerarquía `superadmin` → `admin` → `operator`. El creador
  del local es `superadmin`, puede expulsar a cualquier miembro, cambiar roles `operator ↔ admin` y
  traspasar la propiedad únicamente a un `admin` activo mediante doble autenticación por contraseña +
  confirmación textual de `@usuario` + ventana máxima de aceptación de 15 minutos. Al cerrar sesión o ser
  expulsado remotamente, un `operator` borra obligatoriamente todos los datos comerciales locales y fotos
  del dispositivo (conservando solo tema, burbuja y guía vista).
- **Ayuda actualizada en cada release:** Antes de publicar cualquier versión `vX.Y.Z`, revisar y
  actualizar `lib/data/help_content.dart` (`onboardingSteps` para instalación nueva, `releaseHighlights`
  para novedades en actualizaciones) y los pasos interactivos `CoachMarkStep` por pantalla.

## Forma de trabajar
- Haz solo lo que se pide: no añadas funcionalidades fuera del alcance acordado.
- Cambios pequeños, modulares y enfocados; no reescribas pantallas o servicios que ya funcionan.
- Mantén siempre los tests actualizados al tocar reglas de negocio o flujos críticos.
- Al terminar, resume qué has cambiado, cómo se verificó y cualquier decisión que deba revisar.

## Memoria
- Al empezar, lee `MEMORY.md` para conocer el estado del proyecto y las decisiones tomadas.
- Al terminar una tarea, actualízalo: estado actual, decisiones importantes (con su porqué) y
  errores a evitar.
- Mantenlo breve (máximo ~50 líneas): resume o elimina lo que ya no aporte.
- Si algo se convierte en una regla permanente, propón moverlo a `AGENTS.md` en lugar de
  dejarlo en la memoria.
- No guardes nunca datos sensibles (claves, tokens, datos bancarios reales ni datos personales).

## Límites
- ✅ Siempre: respetar las reglas de precios/redondeo, garbage collection de fotos y flujo offline-first.
- ✅ Siempre: mantener los textos de la interfaz en español y actualizar `MEMORY.md` al terminar cada tarea.
- ✅ Siempre: ejecutar `flutter analyze` y `flutter test` antes de dar una tarea por cerrada.
- ⚠️ Pregunta antes: agregar dependencias nuevas en `pubspec.yaml`, cambiar el esquema SQLite o iniciar integración de Fase 2 (nube/Supabase).
- 🚫 Nunca: bloquear el inicio o cobro por falta de internet, enviar imágenes QR a servicios externos para recorte ni añadir sensores IoT / impresoras térmicas fuera del alcance.

## Verificación
- Análisis estático: `flutter analyze --no-pub` (debe terminar con 0 errores y 0 advertencias).
- Pruebas automáticas: `flutter test --no-pub` (`pricing_service_test.dart`, `app_state_test.dart`, `widget_test.dart`).
- En dispositivo Android: probar venta rápida (<5s), arrastre de tanques, foto de custodia + purga al entregar, recorte automático de QR con captura bancaria y envío de reporte/deuda por WhatsApp.
- Para reiniciar datos en pruebas locales en teléfono: Ajustes de Android → Aplicaciones → H2O Live → Almacenamiento → Borrar datos.
