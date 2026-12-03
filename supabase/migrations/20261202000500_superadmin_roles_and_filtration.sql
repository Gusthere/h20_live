-- ============================================================================
-- H2O Live — v2.2.0:
--   • Rendimiento configurable de filtración Cruda -> Filtrada (50% por defecto)
--   • Jerarquía de 3 roles: superadmin (Dueño) -> admin -> operator
--   • Expulsión y cambio de rol con auditoría en audit_logs
--   • Traspaso seguro de propiedad (solo a un admin activo, expira en 15 min)
-- Migración estrictamente aditiva e idempotente.
-- ============================================================================

-- 1. Columna aditiva de rendimiento de filtración en stores (50% = se pierde la mitad)
alter table public.stores
  add column if not exists filtration_yield_percent integer not null default 50;

do $$
begin
  if not exists (
    select 1 from pg_constraint where conname = 'stores_filtration_yield_percent_check'
  ) then
    alter table public.stores
      add constraint stores_filtration_yield_percent_check
      check (filtration_yield_percent between 10 and 100);
  end if;
end $$;

-- 2. Ampliar roles de store_members a ('superadmin', 'admin', 'operator')
do $$
declare
  c_name text;
begin
  for c_name in
    select conname
    from pg_constraint
    where conrelid = 'public.store_members'::regclass
      and contype = 'c'
      and pg_get_constraintdef(oid) ilike '%role%'
  loop
    execute format('alter table public.store_members drop constraint if exists %I', c_name);
  end loop;

  alter table public.store_members
    add constraint store_members_role_check
    check (role in ('superadmin', 'admin', 'operator'));
end $$;

-- Promover automáticamente al dueño actual de cada local existente a 'superadmin'
update public.store_members sm
set role = 'superadmin',
    updated_at = now()
from public.stores s
where sm.store_id = s.id
  and sm.user_id = s.owner_user_id
  and sm.role <> 'superadmin';

-- 3. Helpers RLS actualizados (superadmin hereda todos los permisos de admin)
create or replace function public.is_store_superadmin(p_store_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
    from public.store_members sm
    where sm.store_id = p_store_id
      and sm.user_id = auth.uid()
      and sm.role = 'superadmin'
  );
$$;

create or replace function public.is_store_admin(p_store_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
    from public.store_members sm
    where sm.store_id = p_store_id
      and sm.user_id = auth.uid()
      and sm.role in ('superadmin', 'admin')
  );
$$;

-- Actualizar política de eliminación en store_members:
-- superadmin puede expulsar a cualquiera (excepto a sí mismo); admin solo a operator
drop policy if exists "store_members_delete_admin" on public.store_members;
create policy "store_members_delete_admin"
  on public.store_members for delete
  using (
    user_id <> auth.uid()
    and (
      public.is_store_superadmin(store_id)
      or (public.is_store_admin(store_id) and role = 'operator')
    )
  );

-- Al crear un nuevo local, el creador nace como 'superadmin'
create or replace function public.create_store_with_admin(p_store_name text)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user_id uuid := auth.uid();
  v_store_id uuid;
  v_name text := trim(coalesce(p_store_name, ''));
begin
  if v_user_id is null then
    raise exception 'No autenticado';
  end if;
  if v_name = '' then
    v_name := 'Mi Local H2O Live';
  end if;

  insert into public.stores (name, owner_user_id)
  values (v_name, v_user_id)
  returning id into v_store_id;

  insert into public.store_members (store_id, user_id, role)
  values (v_store_id, v_user_id, 'superadmin');

  insert into public.tanks (store_id, id, usable_capacity_liters, current_liters, low_alert_percent)
  values
    (v_store_id, 'raw_water', 1000.0, 800.0, 10),
    (v_store_id, 'filtered_water', 1000.0, 800.0, 10);

  insert into public.audit_logs (store_id, actor_user_id, action, entity_type, entity_id, details)
  values (
    v_store_id,
    v_user_id,
    'STORE_CREATED',
    'store',
    v_store_id::text,
    jsonb_build_object('name', v_name, 'role', 'superadmin')
  );

  return v_store_id;
end;
$$;

-- 4. Tabla de solicitudes de traspaso de Superadministrador (expira en 15 minutos)
create table if not exists public.store_ownership_transfers (
  id uuid primary key default gen_random_uuid(),
  store_id uuid not null references public.stores(id) on delete cascade,
  from_user_id uuid not null references public.profiles(id) on delete cascade,
  to_user_id uuid not null references public.profiles(id) on delete cascade,
  status text not null default 'pending'
    check (status in ('pending', 'accepted', 'cancelled', 'expired')),
  expires_at timestamptz not null default (now() + interval '15 minutes'),
  created_at timestamptz not null default now(),
  resolved_at timestamptz
);

create index if not exists idx_ownership_transfers_store_status
  on public.store_ownership_transfers (store_id, status, expires_at desc);

alter table public.store_ownership_transfers enable row level security;

drop policy if exists "ownership_transfers_admin_select" on public.store_ownership_transfers;
create policy "ownership_transfers_admin_select"
  on public.store_ownership_transfers for select
  using (public.is_store_admin(store_id));

grant select on table public.store_ownership_transfers to authenticated;
grant all on table public.store_ownership_transfers to service_role;

-- 5. RPCs de gestión de equipo y traspaso seguro de propiedad

create or replace function public.remove_store_member(
  p_store_id uuid,
  p_target_user_id uuid
)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_actor uuid := auth.uid();
  v_target_role text;
begin
  if v_actor is null then
    raise exception 'No autenticado';
  end if;
  if p_target_user_id = v_actor then
    raise exception 'No puedes expulsarte a ti mismo del local.';
  end if;

  select role into v_target_role
  from public.store_members
  where store_id = p_store_id and user_id = p_target_user_id;

  if v_target_role is null then
    raise exception 'El miembro no pertenece a este local.';
  end if;
  if v_target_role = 'superadmin' then
    raise exception 'No se puede expulsar al Superadministrador del local.';
  end if;
  if v_target_role = 'admin' and not public.is_store_superadmin(p_store_id) then
    raise exception 'Solo el Superadministrador puede expulsar a otro Administrador.';
  end if;
  if not public.is_store_admin(p_store_id) then
    raise exception 'No tienes permisos para expulsar miembros.';
  end if;

  delete from public.store_members
  where store_id = p_store_id and user_id = p_target_user_id;

  update public.store_ownership_transfers
  set status = 'cancelled', resolved_at = now()
  where store_id = p_store_id
    and status = 'pending'
    and (to_user_id = p_target_user_id or from_user_id = p_target_user_id);

  insert into public.audit_logs (store_id, actor_user_id, action, entity_type, entity_id, details)
  values (
    p_store_id,
    v_actor,
    'MEMBER_REMOVED',
    'store_member',
    p_target_user_id::text,
    jsonb_build_object('previous_role', v_target_role)
  );

  return true;
end;
$$;

grant execute on function public.remove_store_member(uuid, uuid) to authenticated;

create or replace function public.update_store_member_role(
  p_store_id uuid,
  p_target_user_id uuid,
  p_new_role text
)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_actor uuid := auth.uid();
  v_prev_role text;
begin
  if not public.is_store_superadmin(p_store_id) then
    raise exception 'Solo el Superadministrador puede cambiar roles.';
  end if;
  if p_target_user_id = v_actor then
    raise exception 'Para dejar tu rol de Superadministrador debes usar el traspaso de propiedad.';
  end if;
  if p_new_role not in ('admin', 'operator') then
    raise exception 'Rol destino inválido.';
  end if;

  select role into v_prev_role
  from public.store_members
  where store_id = p_store_id and user_id = p_target_user_id;

  if v_prev_role is null then
    raise exception 'El miembro no pertenece a este local.';
  end if;

  update public.store_members
  set role = p_new_role, updated_at = now()
  where store_id = p_store_id and user_id = p_target_user_id;

  if p_new_role <> 'admin' then
    update public.store_ownership_transfers
    set status = 'cancelled', resolved_at = now()
    where store_id = p_store_id
      and status = 'pending'
      and to_user_id = p_target_user_id;
  end if;

  insert into public.audit_logs (store_id, actor_user_id, action, entity_type, entity_id, details)
  values (
    p_store_id,
    v_actor,
    'MEMBER_ROLE_UPDATED',
    'store_member',
    p_target_user_id::text,
    jsonb_build_object('previous_role', v_prev_role, 'new_role', p_new_role)
  );

  return true;
end;
$$;

grant execute on function public.update_store_member_role(uuid, uuid, text) to authenticated;

create or replace function public.request_ownership_transfer(
  p_store_id uuid,
  p_target_user_id uuid
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_actor uuid := auth.uid();
  v_target_role text;
  v_transfer_id uuid;
  v_expires timestamptz := now() + interval '15 minutes';
begin
  if not public.is_store_superadmin(p_store_id) then
    raise exception 'Solo el Superadministrador actual puede iniciar el traspaso.';
  end if;
  if p_target_user_id = v_actor then
    raise exception 'Debes elegir a otro Administrador del local.';
  end if;

  select role into v_target_role
  from public.store_members
  where store_id = p_store_id and user_id = p_target_user_id;

  if v_target_role is distinct from 'admin' then
    raise exception 'Solo puedes transferir el puesto de Superadministrador a un miembro que ya sea Administrador.';
  end if;

  -- Cancelar solicitudes anteriores pendientes del local
  update public.store_ownership_transfers
  set status = 'cancelled', resolved_at = now()
  where store_id = p_store_id and status = 'pending';

  insert into public.store_ownership_transfers (
    store_id, from_user_id, to_user_id, status, expires_at
  )
  values (
    p_store_id, v_actor, p_target_user_id, 'pending', v_expires
  )
  returning id into v_transfer_id;

  insert into public.audit_logs (store_id, actor_user_id, action, entity_type, entity_id, details)
  values (
    p_store_id,
    v_actor,
    'OWNERSHIP_TRANSFER_REQUESTED',
    'store_ownership_transfer',
    v_transfer_id::text,
    jsonb_build_object('to_user_id', p_target_user_id, 'expires_at', v_expires)
  );

  return jsonb_build_object(
    'id', v_transfer_id,
    'store_id', p_store_id,
    'from_user_id', v_actor,
    'to_user_id', p_target_user_id,
    'status', 'pending',
    'expires_at', v_expires
  );
end;
$$;

grant execute on function public.request_ownership_transfer(uuid, uuid) to authenticated;

create or replace function public.accept_ownership_transfer(p_transfer_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_actor uuid := auth.uid();
  v_t record;
  v_from_role text;
  v_to_role text;
begin
  if v_actor is null then
    raise exception 'No autenticado';
  end if;

  select * into v_t
  from public.store_ownership_transfers
  where id = p_transfer_id
  for update;

  if v_t is null or v_t.status <> 'pending' then
    raise exception 'La solicitud de traspaso no existe o ya fue resuelta.';
  end if;
  if v_t.to_user_id <> v_actor then
    raise exception 'Esta solicitud está dirigida a otro Administrador.';
  end if;
  if v_t.expires_at <= now() then
    update public.store_ownership_transfers
    set status = 'expired', resolved_at = now()
    where id = v_t.id;
    raise exception 'La solicitud de traspaso expiró (límite de 15 minutos).';
  end if;

  select role into v_from_role
  from public.store_members
  where store_id = v_t.store_id and user_id = v_t.from_user_id;

  select role into v_to_role
  from public.store_members
  where store_id = v_t.store_id and user_id = v_t.to_user_id;

  if v_from_role is distinct from 'superadmin' or v_to_role is distinct from 'admin' then
    update public.store_ownership_transfers
    set status = 'cancelled', resolved_at = now()
    where id = v_t.id;
    raise exception 'Los roles cambiaron antes de aceptar el traspaso.';
  end if;

  -- Intercambio atómico: nuevo dueño pasa a superadmin y anterior queda como admin
  update public.store_members
  set role = 'admin', updated_at = now()
  where store_id = v_t.store_id and user_id = v_t.from_user_id;

  update public.store_members
  set role = 'superadmin', updated_at = now()
  where store_id = v_t.store_id and user_id = v_t.to_user_id;

  update public.stores
  set owner_user_id = v_t.to_user_id, updated_at = now()
  where id = v_t.store_id;

  update public.store_ownership_transfers
  set status = 'accepted', resolved_at = now()
  where id = v_t.id;

  insert into public.audit_logs (store_id, actor_user_id, action, entity_type, entity_id, details)
  values (
    v_t.store_id,
    v_actor,
    'OWNERSHIP_TRANSFERRED',
    'store',
    v_t.store_id::text,
    jsonb_build_object(
      'previous_superadmin_id', v_t.from_user_id,
      'new_superadmin_id', v_t.to_user_id,
      'transfer_id', v_t.id
    )
  );

  return jsonb_build_object(
    'store_id', v_t.store_id,
    'new_role', 'superadmin'
  );
end;
$$;

grant execute on function public.accept_ownership_transfer(uuid) to authenticated;

create or replace function public.cancel_ownership_transfer(p_transfer_id uuid)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_actor uuid := auth.uid();
  v_t record;
begin
  if v_actor is null then
    raise exception 'No autenticado';
  end if;

  select * into v_t
  from public.store_ownership_transfers
  where id = p_transfer_id
  for update;

  if v_t is null or v_t.status <> 'pending' then
    return false;
  end if;
  if v_t.from_user_id <> v_actor and v_t.to_user_id <> v_actor then
    raise exception 'No tienes permiso para cancelar esta solicitud.';
  end if;

  update public.store_ownership_transfers
  set status = 'cancelled', resolved_at = now()
  where id = v_t.id;

  insert into public.audit_logs (store_id, actor_user_id, action, entity_type, entity_id, details)
  values (
    v_t.store_id,
    v_actor,
    'OWNERSHIP_TRANSFER_CANCELLED',
    'store_ownership_transfer',
    v_t.id::text,
    jsonb_build_object('cancelled_by', v_actor)
  );

  return true;
end;
$$;

grant execute on function public.cancel_ownership_transfer(uuid) to authenticated;

-- 6. Añadir store_members y store_ownership_transfers a Supabase Realtime
do $$
declare
  tbl text;
  tables_to_add text[] := array['store_members', 'store_ownership_transfers'];
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    foreach tbl in array tables_to_add loop
      if not exists (
        select 1
        from pg_publication_tables
        where pubname = 'supabase_realtime'
          and schemaname = 'public'
          and tablename = tbl
      ) then
        execute format('alter publication supabase_realtime add table public.%I', tbl);
      end if;
    end loop;
  end if;
end $$;
