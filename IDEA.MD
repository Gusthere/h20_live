# Especificación del Sistema: Gestión de Venta y Recarga de Agua

## 1. Rol del Agente
Actúa como un **Arquitecto de Software y Desarrollador Mobile Senior** especializado en **Flutter**, arquitectura *offline-first* (local-first) con futura sincronización en la nube, y sistemas de punto de venta (POS) ultrarrápidos adaptados al mercado venezolano. Tu objetivo es diseñar y construir una aplicación móvil intuitiva para mostrador, optimizada para operar con una sola mano, tolerante a fallos de conexión y preparada para gestionar multimoneda, redondeo dinámico, entregas parciales, cobro unificado de deudas previas, custodia física con respaldo fotográfico, exhibición rápida de datos de Pago Móvil con QR recortado automáticamente y reportes gráficos e individuales.

---

## 2. Reglas de Negocio

### 2.1. Catálogo de Productos y Precios Base
* **Precio Base de Referencia:** La recarga estándar de **20 L** tiene un precio base de **$0.70 USD** (configurable).
* **Precios Proporcionales (Recargas):** Calculados dinámicamente a partir del precio base de 20 L:
  * **Botellón 20 L:** $100\%$ del precio base ($0.70).
  * **Botellón 15 L:** $75\%$ del precio base ($3/4$).
  * **Botellón 10 L:** $50\%$ del precio base ($1/2$).
  * **Botellón 5 L:** $25\%$ del precio base ($1/4$).
* **Botella de 1 L (Tarifa Plana):** Monto fijo en bolívares (actualmente **50 Bs.**), independiente de la tasa del dólar (configurable).
* **Venta de Envases (Botellones Físicos):**
  * **Envase 20 L + Recarga:** Precio fijo actual de **9,000 Bs.** (configurable).
  * **Solo Envase 20 L (sin recarga):** Monto fijo en bolívares establecido como `0 Bs. (Por definir)` por defecto, editable desde la configuración del sistema.

### 2.2. Tasa de Cambio (API + Respaldo Manual) y Redondeo
* **Obtención Automática por API (Predeterminada):** El sistema debe consultar automáticamente la tasa oficial del dólar (BCV / API pública de tasa de cambio en Venezuela, ej. DolarApi / PyDolarVenezuela) y almacenar en caché local el último valor válido obtenido para operar sin conexión.
* **Anulación Manual (Override):** Debe existir una opción en ajustes/cabecera para editar manualmente la tasa del día en caso de caída de la API, falta de internet o necesidad operativa.
* **Regla de Redondeo:** El monto calculado en bolívares se redondea por defecto al **múltiplo de 5 superior** (ej. 37 Bs. $\rightarrow$ 40 Bs.). Configurable (permitir cambiar el múltiplo o desactivar el redondeo).

### 2.3. Carrito Mixto, Cobro Unificado y Modal de Pago Móvil
* **Múltiples presentaciones por orden:** Una misma transacción debe permitir combinar distintos productos y tamaños (ej. 2 recargas de 20 L + 1 de 10 L + 1 botella de 1 L).
* **Integración de Deuda Previa en la Pasarela de Pago (Checkout Unificado):**
  * Cuando se selecciona o identifica a un cliente que posee **fiados o botellones sin pagar pendientes**, la pantalla/pasarela de cobro debe detectar automáticamente su saldo pendiente y mostrar un banner o selector rápido para **anexar sus deudas previas (todas o seleccionadas) a la cuenta actual**.
  * El sistema sumará el costo de los botellones del momento más el monto de los fiados seleccionados (respetando la política configurada de tasa histórica vs. tasa actual), calculando un **único total consolidado** y marcando las deudas anexadas como pagadas al cerrar la venta.
* **Flujo Rápido Predeterminado:** Por defecto, el sistema asume cobro en **Bolívares (Bs.)** y **un único método de pago** (Efectivo, Pago Móvil o Punto de Venta) para registrar ventas estándar en menos de 5 segundos.
* **Modal de Datos de Pago Móvil (Acceso Rápido en Ventas):**
  * En la pantalla de registro de ventas debe existir un botón discreto y accesible que abra un **modal informativo** con los datos bancarios configurados para recibir Pago Móvil (Banco, Teléfono, Cédula/RIF y el monto exacto a transferir de la orden actual).
  * Si hay una imagen QR registrada en configuración, se mostrará centrada y con alto contraste dentro del modal para que el cliente pueda escanearla directamente desde el mostrador.
* **Configuración y Detección/Recorte Automático de QR:**
  * Desde el módulo de **Configuración**, el operador podrá registrar/editar los datos de Pago Móvil y subir una imagen (desde galería o captura de pantalla del banco) que contenga su código QR.
  * **Procesamiento Automático:** Al seleccionar la imagen, el sistema debe ejecutar una detección de visión por computadora local (ej. ML Kit Barcode Scanning / detector de bounding box de QR) para **verificar que la imagen efectivamente contenga un código QR válido** y **recortar automáticamente (*auto-crop*)** la imagen alrededor de los límites del código (con un pequeño margen de seguridad o *quiet zone*), descartando el resto de la captura y guardando únicamente el QR limpio. Si no detecta un QR válido, debe alertar al usuario.
* **Casos Excepcionales (Opciones Avanzadas colapsables):**
  * **Pago en Divisas ($):** Posibilidad de registrar cobros en dólares en efectivo (USD).
  * **Pagos Múltiples / Mixtos:** Posibilidad de dividir el pago de una orden entre dos o más métodos (ej. una parte en Efectivo Bs., otra por Pago Móvil o USD).
* **Tolerancia en Efectivo (Monto Variable):** En cobros en efectivo, el operador debe poder editar el **monto real recibido** para aceptar diferencias menores ($\pm 10$ Bs. por falta de sencillo) sin marcar la diferencia como deuda ni generar errores de cuadre.

### 2.4. Ventas Especiales, Custodia Física y Gestión de Clientes
* **Desglose Granular por Cantidad (Ventas Parciales):** Dentro de una misma orden, el operador debe poder asignar estados distintos por cantidad de botellones (ej. de 4 botellones: 2 entregados y pagados, 1 fiado y 1 dejado en el local). Los estados posibles son:
  1. **Entregado y Pagado (Normal):** Venta estándar completada al instante.
  2. **Fiado (Crédito):** El cliente retira el agua/envase, pero queda debiendo el pago.
  3. **Pagado - Envase en Local:** El cliente paga la recarga y deja sus botellones físicamente en el local para retirarlos luego.
  4. **Pagado - Envase por Traer:** El cliente deja pagada la recarga por adelantado sin haber traído aún los botellones físicos.
  5. **Sin Pagar - Envase en Local (Vacío o Lleno):** El cliente deja el botellón en el local (ya sea vacío para recargar luego o ya recargado/lleno) sin haberlo pagado todavía.
* **Identificación Obligatoria de Cliente:** Si la orden incluye cualquier ítem en estado especial (estados 2 al 5), el sistema exige asociar un **Cliente**.
* **Registro Fotográfico, Dashboard y Ciclo de Vida de Imágenes:**
  * Siempre que se registre un envase que queda físicamente en el establecimiento (estados 3 y 5), el sistema debe permitir **tomar una foto con la cámara** (compresión ligera) para identificar visualmente el botellón.
  * **Visibilidad en Pantalla Principal (Dashboard):** El Dashboard / pantalla de inicio debe incluir una sección visual (ej. carrusel o cuadrícula de tarjetas) mostrando las **fotos de los botellones actualmente en el local** junto con el nombre del cliente, cantidad y estado (Pagado o Sin Pagar), permitiendo acceder rápido a su entrega.
  * **Eliminación Automática (Garbage Collection):** Una vez que la orden o compromiso asociado se marque como **Entregado / Completado**, el sistema debe **eliminar automáticamente el archivo de imagen** del almacenamiento local (y del *Storage* en la nube en Fase 2) para evitar saturar la memoria del dispositivo.
* **Política Configurable de Cobro de Fiados:** En los ajustes del sistema debe existir un selector/interruptor (*switch* o *checkbox*) que permita elegir entre:
  * **Cobrar monto histórico:** Se cobra exactamente el monto en bolívares registrado el día en que se anotó el fiado.
  * **Cobrar a tasa actual:** Se recalcula el valor en bolívares usando la tasa del dólar vigente al momento de liquidar la deuda.
* **Autocompletado Inteligente (con Debounce):** Al escribir el nombre del cliente, el campo debe sugerir coincidencias existentes aplicando un *debounce* (300–400 ms) para evitar duplicados y preparar la app para no saturar de consultas la base de datos en la nube.
* **Fusión de Clientes (Merge):** Herramienta para unificar dos perfiles de clientes distintos en uno solo (transfiriendo todo su historial y pendientes activos) cuando se detecta que dos nombres o apodos corresponden a la misma persona.
* **Liquidación Simple:** En la vista de pendientes (o directamente desde la tarjeta del Dashboard), basta con marcar cada compromiso como **Completado / Entregado** (o **Pagado**).

### 2.5. Control Visual e Interactivo de Inventario de Agua (Tanques Cilíndricos)
* **Representación Gráfica Fiel:** Los dos depósitos del local (tanques cilíndricos verticales altos, tipo torre) se deben representar visualmente mediante **dos gráficos de cilindros verticales** lado a lado tanto en el **Dashboard principal** como en la **imagen/tarjeta del reporte de WhatsApp**.
* **Control Deslizable Directo (Drag / Gesture):** En el Dashboard, el operador debe poder **arrastrar el nivel del líquido directamente de arriba hacia abajo** sobre cada cilindro gráfico (en incrementos suaves de $5\%$ en $5\%$ o continuo con ajuste fino) para reflejar con mayor exactitud la altura visual real del agua sin depender de sensores electrónicos.
* **Indicador de Porcentaje y Alerta Visual:** Cada cilindro debe mostrar claramente el **porcentaje de llenado** en su interior o encabezado (ej. $75\%$, $30\%$) y cambiar sutilmente de tonalidad de alerta cuando el nivel sea bajo (ej. $\le 20\%$).
* **Depósitos Monitoreados:**
  1. **Tanque 1:** Agua recibida de la calle (cruda).
  2. **Tanque 2:** Agua filtrada (lista para despacho).

### 2.6. Reportes y Exportación a WhatsApp
* **A. Reporte General (Cierre Diario y Semanal):**
  * Consolidado de operaciones, estado gráfico de los dos tanques cilíndricos y lista de pendientes activos.
  * **Visualización Gráfica (Componentes del Reporte):**
    1. **Gráfica de Ingresos:** Distribución de ganancias recaudadas desglosadas por método de pago (Efectivo Bs., Pago Móvil, Punto de Venta, Divisas USD).
    2. **Gráfica de Volumen / Estado de Botellones:** Comparativa de unidades vendidas al contado vs. fiados aún no pagados vs. pagados aún sin entregar.
    3. **Gráfico de Nivel de Tanques:** Miniatura visual de los dos cilindros con su porcentaje actual de agua cruda y agua filtrada.
  * **Exportación Rápida:** Generación de tarjeta/imagen consolidada con las gráficas y resumen en texto formateado listo para compartir directamente por **WhatsApp**.
* **B. Estado de Cuenta Individual por Cliente (Exportación de Deuda a WhatsApp):**
  * Desde el perfil del cliente o la lista de deudores, debe existir un botón para **exportar/enviar recordatorio de deuda por WhatsApp** correspondiente únicamente a esa persona.
  * El mensaje generado detallará de forma clara y cordial: nombre del cliente, desglose de los botellones/productos adeudados (con fecha y cantidad) y el **monto total a pagar** (calculado según la política vigente de tasa histórica o actual).
  * **Confirmación Previa de Datos Bancarios:** Antes de abrir WhatsApp para enviar el mensaje, el sistema debe mostrar un diálogo/confirmación preguntando: *"¿Deseas anexar los datos de Pago Móvil al mensaje?"*. Si se acepta, el texto copiado/compartido incluirá automáticamente al final los datos configurados (Banco, Teléfono, Cédula/RIF) listos para que el cliente realice la transferencia.

---

## 3. Arquitectura, Alcance y Limitaciones

### 3.1. Estrategia por Fases (Evolución del Almacenamiento)
* **Fase 1 (MVP - Local-First):** Base de datos 100% local en el dispositivo móvil (ej. SQLite / Drift en Flutter) utilizando **UUIDs** como claves primarias y marcas de tiempo (`created_at`, `updated_at`) desde el inicio. Las fotografías de los botellones en custodia y la imagen recortada del QR se almacenan localmente, purgando las fotos de botellones al completarse cada entrega.
* **Fase 2 (Sincronización en la Nube):** Integración con backend en la nube (ej. Supabase con PostgreSQL y Storage) para sincronizar datos, niveles de tanques, configuración de Pago Móvil/QR y fotos temporales de custodia entre **dos o más teléfonos** en tiempo real.

### 3.2. Limitaciones y Restricciones Operativas
* **Sin hardware externo:** No se contemplan sensores IoT (Arduino) para medir los tanques ni impresoras térmicas en esta etapa.
* **Procesamiento local de QR:** La validación y recorte del código QR debe realizarse de forma local en el dispositivo sin depender de servicios externos.
* **Gestión estricta de almacenamiento multimedia:** Ninguna fotografía de botellones en custodia debe persistir tras marcarse como entregada la mercancía asociada.
* **Dependencia de red tolerante:** La falta de conexión a internet nunca debe bloquear el registro de ventas ni el inicio de la app (uso obligatorio de caché local para la tasa de cambio y cola de sincronización para la Fase 2).
* **Prioridad en velocidad de mostrador:** Las opciones complejas (pagos múltiples, pago en USD, desglose de estados especiales y cámara) deben mantenerse accesibles pero ocultas tras un toque extra para no entorpecer una venta rápida estándar.