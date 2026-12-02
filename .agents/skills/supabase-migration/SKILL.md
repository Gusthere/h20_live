---
name: supabase-migration
description: Diseña y valida migraciones SQL seguras para Supabase en el monorepo de H2O Live (supabase/migrations/), garantizando cambios aditivos, aislamiento multi-local por store_id con RLS, marcas de tiempo de servidor y compatibilidad con clientes offline. Úsalo al crear o modificar tablas, políticas RLS o funciones en Supabase.
---

# Migraciones Seguras de Supabase (H2O Live — Fase 2)

Tu objetivo es evolucionar el esquema PostgreSQL en `supabase/migrations/` sin romper teléfonos que aún operan offline con versiones anteriores de la app.

## Reglas obligatorias
1. **Siempre aditivas:** nunca elimines ni renombres columnas usadas por la versión anterior en un mismo release. Agrega columnas con `DEFAULT` o `NULL` permitido y depreca en una versión posterior.
2. **Claves primarias UUID v4:** todas las tablas transaccionales (`stores`, `customers`, `orders`, `order_items`, `order_payments`, `tank_logs`) deben usar `uuid primary key` compatible con la idempotencia offline (`ON CONFLICT (id) DO NOTHING`).
3. **Aislamiento multi-local con RLS:**
   - Toda tabla de negocio debe incluir `store_id uuid not null references public.stores(id)`.
   - Habilita siempre `alter table ... enable row level security;`.
   - Define políticas explícitas `SELECT`, `INSERT`, `UPDATE`, `DELETE` verificando pertenencia en `public.store_members` (`auth.uid() = user_id`), y restringe operaciones de configuración/invitaciones a `role = 'admin'`.
4. **Integridad de fechas y auditoría:**
   - Las tablas transaccionales deben conservar `client_created_at timestamptz not null` y sellar `server_received_at timestamptz not null default now()` junto con `created_by_user_id uuid references auth.users(id)`.
5. **Nomenclatura de archivos:**
   - Guardar cada migración en `supabase/migrations/YYYYMMDDHHMMSS_descripcion_corta.sql` en minúsculas con guiones bajos.

## Verificación antes de entregar
- Revisa que no existan secretos, contraseñas ni datos reales en el SQL.
- Confirma que si el cambio exige una nueva columna en SQLite local (`h2o_live.db`), también se haya incrementado `_dbVersion` con migración en `onUpgrade`.
- Sugiere probar primero la migración en la rama `develop` (entorno Staging) antes de pasarla a `main` (Producción).
