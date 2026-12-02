-- ============================================================================
-- H2O Live — Fase 2: Esquema inicial PostgreSQL (Supabase)
-- Cumple reglas de supabase-migration:
--   • Claves primarias UUID v4 compatibles con idempotencia offline-first
--   • Aislamiento multi-local mediante store_id
--   • Doble marca de tiempo: client_created_at + server_received_at (NOW())
--   • Trazabilidad por usuario (created_by_user_id) y auditoría (audit_logs)
-- ============================================================================

create extension if not exists pgcrypto;

-- 1. Perfiles de usuario (permite iniciar sesión por correo o username único)
create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  username text not null unique,
  display_name text not null default '',
  email text not null unique,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint profiles_username_format check (
    username ~ '^[a-z0-9_.-]{3,30}$'
  )
);

-- Trigger automático: crea perfil al registrarse en auth.users
create or replace function public.handle_new_auth_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  raw_username text;
  clean_username text;
  fallback_suffix text;
begin
  raw_username := coalesce(
    new.raw_user_meta_data ->> 'username',
    split_part(coalesce(new.email, ''), '@', 1)
  );
  clean_username := lower(regexp_replace(raw_username, '[^a-zA-Z0-9_.-]', '', 'g'));
  if length(clean_username) < 3 then
    clean_username := 'user_' || substr(replace(new.id::text, '-', ''), 1, 8);
  end if;
  clean_username := left(clean_username, 30);

  if exists (select 1 from public.profiles where username = clean_username) then
    fallback_suffix := substr(replace(new.id::text, '-', ''), 1, 4);
    clean_username := left(clean_username, 25) || '_' || fallback_suffix;
  end if;

  insert into public.profiles (id, username, display_name, email)
  values (
    new.id,
    clean_username,
    coalesce(new.raw_user_meta_data ->> 'display_name', clean_username),
    lower(coalesce(new.email, ''))
  )
  on conflict (id) do nothing;

  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_auth_user();

-- 2. Locales (stores) y configuración comercial compartida del local
create table if not exists public.stores (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  owner_user_id uuid not null references auth.users(id),
  plan_status text not null default 'active' check (plan_status in ('active', 'trial', 'suspended')),
  allow_operator_delete_debt boolean not null default false,

  -- Configuración compartida (espejo de AppSettings local)
  base_refill_20l_usd numeric(10,4) not null default 0.75,
  bottle_1l_bs numeric(12,2) not null default 50.0,
  jug_with_refill_20l_bs numeric(12,2) not null default 9000.0,
  jug_only_20l_bs numeric(12,2) not null default 0.0,
  exchange_rate_bs numeric(12,4) not null default 60.0,
  is_manual_rate_override boolean not null default false,
  rate_updated_at timestamptz,
  rounding_enabled boolean not null default true,
  rounding_multiple integer not null default 5 check (rounding_multiple between 1 and 1000),
  debt_rate_policy text not null default 'historical' check (debt_rate_policy in ('historical', 'currentRate')),
  cash_tolerance_enabled boolean not null default true,
  cash_tolerance_bs numeric(10,2) not null default 10.0,
  bottle_rinse_waste_ml integer not null default 500 check (bottle_rinse_waste_ml between 0 and 5000),

  -- Datos Pago Móvil del local
  pago_movil_bank_code text not null default '',
  pago_movil_phone text not null default '',
  pago_movil_doc_type text not null default '',
  pago_movil_id_number text not null default '',
  pago_movil_qr_object_path text,

  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- 3. Miembros por local (roles admin / operator + token FCM para notificaciones push)
create table if not exists public.store_members (
  store_id uuid not null references public.stores(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  role text not null default 'operator' check (role in ('admin', 'operator')),
  fcm_token text,
  device_label text not null default '',
  joined_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (store_id, user_id)
);

create index if not exists idx_store_members_user on public.store_members (user_id);

-- 4. Invitaciones temporales para unirse al local (código de 6 caracteres)
create table if not exists public.store_invites (
  id uuid primary key default gen_random_uuid(),
  store_id uuid not null references public.stores(id) on delete cascade,
  code text not null unique,
  role text not null default 'operator' check (role in ('admin', 'operator')),
  created_by_user_id uuid not null references auth.users(id),
  expires_at timestamptz not null default (now() + interval '24 hours'),
  used_by_user_id uuid references auth.users(id),
  used_at timestamptz,
  revoked_at timestamptz,
  created_at timestamptz not null default now()
);

create index if not exists idx_store_invites_store on public.store_invites (store_id);

-- 5. Tanques independientes por local (raw_water y filtered_water)
create table if not exists public.tanks (
  store_id uuid not null references public.stores(id) on delete cascade,
  id text not null check (id in ('raw_water', 'filtered_water')),
  usable_capacity_liters numeric(10,2) not null default 1000.0 check (usable_capacity_liters > 0),
  current_liters numeric(10,2) not null default 800.0 check (current_liters >= 0),
  low_alert_percent integer not null default 10 check (low_alert_percent between 1 and 50),
  calib_r_min double precision,
  calib_r_max double precision,
  low_notified_at timestamptz,
  updated_at timestamptz not null default now(),
  primary key (store_id, id)
);

-- 6. Historial de movimientos de tanques (deltas aditivos para evitar conflictos offline)
create table if not exists public.tank_logs (
  id uuid primary key,
  store_id uuid not null references public.stores(id) on delete cascade,
  tank_id text not null check (tank_id in ('raw_water', 'filtered_water')),
  movement_type text not null check (
    movement_type in ('CISCO_REFILL', 'FILTRATION_TRANSFER', 'SALE_DEDUCTION', 'MANUAL_ADJUST', 'PHOTO_AUDIT')
  ),
  delta_liters numeric(10,2) not null,
  waste_liters numeric(10,2) not null default 0.0,
  resulting_liters numeric(10,2) not null,
  reference_order_id uuid,
  notes text not null default '',
  created_by_user_id uuid references auth.users(id),
  client_created_at timestamptz not null,
  server_received_at timestamptz not null default now(),
  synced_offline boolean not null default false
);

create index if not exists idx_tank_logs_store_received
  on public.tank_logs (store_id, server_received_at desc);

-- 7. Clientes del local
create table if not exists public.customers (
  id uuid primary key,
  store_id uuid not null references public.stores(id) on delete cascade,
  name text not null,
  phone text not null default '',
  notes text not null default '',
  created_by_user_id uuid references auth.users(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);

create index if not exists idx_customers_store_updated
  on public.customers (store_id, updated_at desc);

-- 8. Órdenes / Ventas (append-only, con doble marca de tiempo y desfase de reloj)
create table if not exists public.orders (
  id uuid primary key,
  store_id uuid not null references public.stores(id) on delete cascade,
  customer_id uuid references public.customers(id) on delete set null,
  exchange_rate_used numeric(12,4) not null,
  total_charged_bs numeric(14,2) not null default 0.0,
  settled_debt_amount_bs numeric(14,2) not null default 0.0,
  notes text not null default '',
  created_by_user_id uuid references auth.users(id),
  client_created_at timestamptz not null,
  server_received_at timestamptz not null default now(),
  clock_drift_seconds integer not null default 0,
  synced_offline boolean not null default false,
  updated_at timestamptz not null default now()
);

create index if not exists idx_orders_store_received
  on public.orders (store_id, server_received_at desc);

-- 9. Ítems de orden (pendientes, custodia, entregas parciales, cambios de estado y soft-delete)
create table if not exists public.order_items (
  id uuid primary key,
  store_id uuid not null references public.stores(id) on delete cascade,
  order_id uuid not null references public.orders(id) on delete cascade,
  customer_id uuid references public.customers(id) on delete set null,
  product_code text not null,
  quantity integer not null check (quantity > 0),
  status text not null check (
    status in ('deliveredPaid', 'credit', 'paidJugAtStore', 'paidJugToBring', 'unpaidJugAtStore')
  ),
  unit_price_bs numeric(14,2) not null,
  unit_price_usd numeric(10,4),
  exchange_rate_at_sale numeric(12,4) not null,
  is_paid boolean not null default true,
  is_delivered boolean not null default true,
  jug_is_filled boolean,
  photo_object_path text,
  version integer not null default 1,
  created_by_user_id uuid references auth.users(id),
  client_created_at timestamptz not null,
  server_received_at timestamptz not null default now(),
  paid_at timestamptz,
  delivered_at timestamptz,
  updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  deleted_by_user_id uuid references auth.users(id)
);

create index if not exists idx_order_items_store_updated
  on public.order_items (store_id, updated_at desc);

-- 10. Pagos (append-only, inmutables)
create table if not exists public.order_payments (
  id uuid primary key,
  store_id uuid not null references public.stores(id) on delete cascade,
  order_id uuid not null references public.orders(id) on delete cascade,
  method text not null check (method in ('cashBs', 'pagoMovil', 'posCard', 'cashUsd')),
  expected_bs numeric(14,2) not null,
  received_bs numeric(14,2) not null,
  received_usd numeric(12,4),
  exchange_rate_used numeric(12,4) not null,
  created_by_user_id uuid references auth.users(id),
  client_created_at timestamptz not null,
  server_received_at timestamptz not null default now()
);

create index if not exists idx_order_payments_store_received
  on public.order_payments (store_id, server_received_at desc);

-- 11. Bitácora de auditoría (desfase de reloj, borrado de deudas, cambios críticos)
create table if not exists public.audit_logs (
  id uuid primary key default gen_random_uuid(),
  store_id uuid not null references public.stores(id) on delete cascade,
  actor_user_id uuid references auth.users(id),
  action text not null,
  entity_type text not null,
  entity_id text,
  details jsonb not null default '{}'::jsonb,
  server_received_at timestamptz not null default now()
);

create index if not exists idx_audit_logs_store_received
  on public.audit_logs (store_id, server_received_at desc);
