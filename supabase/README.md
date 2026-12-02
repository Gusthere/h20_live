# Backend Supabase — H2O Live (Fase 2)

Esta carpeta contiene el esquema SQL, políticas de seguridad (RLS), RPCs de sincronización y Edge Functions de **H2O Live**.

## Estructura
- `config.toml`: configuración base de Supabase CLI.
- `migrations/`:
  - `20261202000100_fase2_initial_schema.sql`: tablas (`profiles`, `stores`, `store_members`, `store_invites`, `tanks`, `tank_logs`, `customers`, `orders`, `order_items`, `order_payments`, `audit_logs`) con UUID v4, `store_id` y doble timestamp (`client_created_at` + `server_received_at`).
  - `20261202000200_rls_rpc_and_storage.sql`: aislamiento multi-local por RLS, RPCs (`resolve_login_email`, `create_store_with_admin`, `create_store_invite`, `join_store_by_invite`, `sync_push_batch`, `sync_pull_changes`) y buckets privados (`custody_photos`, `pago_movil_qr`).
- `functions/`:
  - `health`: healthcheck y keep-alive del plan gratuito.
  - `sync-push`: sincronización idempotente con reloj oficial del servidor y disparo de alerta Push (FCM) a los administradores cuando **Agua Cruda** baja del límite.

## Configuración única en Supabase + GitHub (Plan Gratuito \$0/mes)
1. Crea tu cuenta gratis en [supabase.com](https://supabase.com) y crea un proyecto (ej. `h2o-live-prod`, región recomendada: `us-east-1`).
   - *(Opcional)* Crea un segundo proyecto `h2o-live-staging` para pruebas desde la rama `develop` (el plan gratuito permite hasta **2 proyectos activos**).
2. En **Supabase Dashboard → Account → Access Tokens**, genera un Personal Access Token (`SUPABASE_ACCESS_TOKEN`).
3. En **GitHub → `Gusthere/h20_live` → Settings → Secrets and variables → Actions**, agrega:
   - `SUPABASE_ACCESS_TOKEN`
   - `SUPABASE_PROD_PROJECT_REF` *(el ID de 20 letras de la URL de tu proyecto)*
   - `SUPABASE_PROD_DB_URL` *(URI del **Session pooler** en puerto **5432** — IPv4 compatible con GitHub Actions — copiado desde Supabase → **Connect → Session pooler**)*
   - *(Opcional para `develop`)* `SUPABASE_STAGING_PROJECT_REF` y `SUPABASE_STAGING_DB_URL`
4. *(Para alertas Push de Agua Cruda al Administrador — Etapa 2.4)* En **Supabase → Edge Functions → Secrets**, agrega:
   - `FCM_SERVICE_ACCOUNT_JSON` *(el JSON de cuenta de servicio de Firebase Cloud Messaging)*.

## Despliegue automático
- Push a **`develop`** con cambios en `supabase/` → aplica migraciones y funciones en **Staging**.
- Push a **`master` / `main`** con cambios en `supabase/` → aplica migraciones y funciones en **Producción** y ejecuta healthcheck automático.
- Cada 3 días `.github/workflows/supabase-keepalive.yml` llama a `/functions/v1/health` para que el proyecto gratuito no se pause.
