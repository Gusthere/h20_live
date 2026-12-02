-- ============================================================================
-- H2O Live — Fase 2: Políticas RLS, RPCs de Auth/Multilocal/Sync y Storage
-- ============================================================================

-- 1. Funciones helper SECURITY DEFINER (evitan recursión RLS)
create or replace function public.is_store_member(p_store_id uuid)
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
      and sm.role = 'admin'
  );
$$;

create or replace function public.can_delete_debt(p_store_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select
    public.is_store_admin(p_store_id)
    or exists (
      select 1
      from public.stores s
      join public.store_members sm on sm.store_id = s.id
      where s.id = p_store_id
        and sm.user_id = auth.uid()
        and s.allow_operator_delete_debt = true
    );
$$;

-- 2. Habilitar RLS en todas las tablas de negocio
alter table public.profiles enable row level security;
alter table public.stores enable row level security;
alter table public.store_members enable row level security;
alter table public.store_invites enable row level security;
alter table public.tanks enable row level security;
alter table public.tank_logs enable row level security;
alter table public.customers enable row level security;
alter table public.orders enable row level security;
alter table public.order_items enable row level security;
alter table public.order_payments enable row level security;
alter table public.audit_logs enable row level security;

-- Políticas de profiles (propio usuario o compañeros del mismo local)
create policy "profiles_select_self_or_coworker"
  on public.profiles for select
  using (
    id = auth.uid()
    or exists (
      select 1
      from public.store_members my_m
      join public.store_members other_m on other_m.store_id = my_m.store_id
      where my_m.user_id = auth.uid()
        and other_m.user_id = profiles.id
    )
  );

create policy "profiles_update_self"
  on public.profiles for update
  using (id = auth.uid())
  with check (id = auth.uid());

-- Políticas de stores (miembros leen; solo admin actualiza configuración comercial)
create policy "stores_select_members"
  on public.stores for select
  using (public.is_store_member(id));

create policy "stores_update_admin"
  on public.stores for update
  using (public.is_store_admin(id))
  with check (public.is_store_admin(id));

-- Políticas de store_members (miembros ven; cada usuario actualiza su fcm_token; admin gestiona roles/expulsión)
create policy "store_members_select_members"
  on public.store_members for select
  using (public.is_store_member(store_id));

create policy "store_members_update_self_or_admin"
  on public.store_members for update
  using (user_id = auth.uid() or public.is_store_admin(store_id))
  with check (user_id = auth.uid() or public.is_store_admin(store_id));

create policy "store_members_delete_admin"
  on public.store_members for delete
  using (public.is_store_admin(store_id) and user_id <> auth.uid());

-- Políticas de store_invites (solo admin del local)
create policy "store_invites_admin_all"
  on public.store_invites for all
  using (public.is_store_admin(store_id))
  with check (public.is_store_admin(store_id));

-- Políticas de tanks y tank_logs (miembros del local)
create policy "tanks_member_select"
  on public.tanks for select
  using (public.is_store_member(store_id));

create policy "tanks_member_update"
  on public.tanks for update
  using (public.is_store_member(store_id))
  with check (public.is_store_member(store_id));

create policy "tank_logs_member_select"
  on public.tank_logs for select
  using (public.is_store_member(store_id));

create policy "tank_logs_member_insert"
  on public.tank_logs for insert
  with check (public.is_store_member(store_id));

-- Políticas de customers, orders, order_items, order_payments
create policy "customers_member_all"
  on public.customers for all
  using (public.is_store_member(store_id))
  with check (public.is_store_member(store_id));

create policy "orders_member_select"
  on public.orders for select
  using (public.is_store_member(store_id));

create policy "orders_member_insert"
  on public.orders for insert
  with check (public.is_store_member(store_id));

create policy "order_items_member_select"
  on public.order_items for select
  using (public.is_store_member(store_id));

create policy "order_items_member_insert"
  on public.order_items for insert
  with check (public.is_store_member(store_id));

create policy "order_items_member_update"
  on public.order_items for update
  using (public.is_store_member(store_id))
  with check (
    public.is_store_member(store_id)
    and (deleted_at is null or public.can_delete_debt(store_id))
  );

create policy "order_payments_member_select"
  on public.order_payments for select
  using (public.is_store_member(store_id));

create policy "order_payments_member_insert"
  on public.order_payments for insert
  with check (public.is_store_member(store_id));

-- Políticas de audit_logs (solo admin lee auditoría; inserción controlada por miembros/RPC)
create policy "audit_logs_admin_select"
  on public.audit_logs for select
  using (public.is_store_admin(store_id));

create policy "audit_logs_member_insert"
  on public.audit_logs for insert
  with check (public.is_store_member(store_id));

-- ============================================================================
-- 3. RPCs seguras: Login por correo o username, Multilocal e Invitaciones
-- ============================================================================

-- Resuelve correo a partir de correo o nombre de usuario (permite login flexible)
create or replace function public.resolve_login_email(p_identifier text)
returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  clean text;
  found_email text;
begin
  clean := lower(trim(coalesce(p_identifier, '')));
  if clean = '' then
    return null;
  end if;
  if position('@' in clean) > 1 then
    return clean;
  end if;

  select email into found_email
  from public.profiles
  where username = clean
  limit 1;

  return found_email;
end;
$$;

grant execute on function public.resolve_login_email(text) to anon, authenticated;

-- Crea un nuevo local con el usuario actual como ADMIN y sus 2 tanques de 1.000 L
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
  values (v_store_id, v_user_id, 'admin');

  insert into public.tanks (store_id, id, usable_capacity_liters, current_liters, low_alert_percent)
  values
    (v_store_id, 'raw_water', 1000.0, 800.0, 10),
    (v_store_id, 'filtered_water', 1000.0, 800.0, 10);

  insert into public.audit_logs (store_id, actor_user_id, action, entity_type, entity_id, details)
  values (v_store_id, v_user_id, 'STORE_CREATED', 'store', v_store_id::text, jsonb_build_object('name', v_name));

  return v_store_id;
end;
$$;

grant execute on function public.create_store_with_admin(text) to authenticated;

-- Genera código corto de invitación de 6 caracteres (solo admin, expira en 24h)
create or replace function public.create_store_invite(
  p_store_id uuid,
  p_role text default 'operator'
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user_id uuid := auth.uid();
  v_alphabet text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  v_code text := '';
  v_idx integer;
  v_expires timestamptz := now() + interval '24 hours';
begin
  if not public.is_store_admin(p_store_id) then
    raise exception 'Solo el administrador del local puede generar invitaciones.';
  end if;
  if p_role not in ('admin', 'operator') then
    raise exception 'Rol inválido';
  end if;

  for i in 1..6 loop
    v_idx := floor(random() * length(v_alphabet) + 1)::int;
    v_code := v_code || substr(v_alphabet, v_idx, 1);
  end loop;

  insert into public.store_invites (store_id, code, role, created_by_user_id, expires_at)
  values (p_store_id, v_code, p_role, v_user_id, v_expires);

  insert into public.audit_logs (store_id, actor_user_id, action, entity_type, entity_id, details)
  values (p_store_id, v_user_id, 'INVITE_CREATED', 'store_invite', v_code, jsonb_build_object('role', p_role));

  return jsonb_build_object(
    'code', v_code,
    'role', p_role,
    'expires_at', v_expires
  );
end;
$$;

grant execute on function public.create_store_invite(uuid, text) to authenticated;

-- Une al usuario actual a un local usando un código de invitación vigente
create or replace function public.join_store_by_invite(p_code text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user_id uuid := auth.uid();
  v_clean_code text := upper(trim(coalesce(p_code, '')));
  v_invite record;
  v_store_name text;
begin
  if v_user_id is null then
    raise exception 'No autenticado';
  end if;

  select * into v_invite
  from public.store_invites
  where code = v_clean_code
    and used_at is null
    and revoked_at is null
    and expires_at > now()
  limit 1;

  if v_invite is null then
    raise exception 'Código de invitación inválido, expirado o ya utilizado.';
  end if;

  insert into public.store_members (store_id, user_id, role)
  values (v_invite.store_id, v_user_id, v_invite.role)
  on conflict (store_id, user_id) do update
    set role = excluded.role, updated_at = now();

  update public.store_invites
  set used_by_user_id = v_user_id, used_at = now()
  where id = v_invite.id;

  select name into v_store_name from public.stores where id = v_invite.store_id;

  insert into public.audit_logs (store_id, actor_user_id, action, entity_type, entity_id, details)
  values (
    v_invite.store_id,
    v_user_id,
    'MEMBER_JOINED',
    'store_member',
    v_user_id::text,
    jsonb_build_object('role', v_invite.role, 'code', v_clean_code)
  );

  return jsonb_build_object(
    'store_id', v_invite.store_id,
    'store_name', v_store_name,
    'role', v_invite.role
  );
end;
$$;

grant execute on function public.join_store_by_invite(text) to authenticated;

-- ============================================================================
-- 4. RPCs de Sincronización Offline-First (Idempotente + Reloj de Servidor)
-- ============================================================================

create or replace function public.sync_push_batch(
  p_store_id uuid,
  p_client_now timestamptz,
  p_events jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_user_id uuid := auth.uid();
  v_now timestamptz := now();
  v_drift integer := extract(epoch from (v_now - coalesce(p_client_now, v_now)))::int;
  v_event jsonb;
  v_type text;
  v_payload jsonb;
  v_applied integer := 0;
  v_conflicts jsonb := '[]'::jsonb;
  v_raw_was_low boolean := false;
  v_raw_now_low boolean := false;
  v_raw_tank record;
  v_existing_item record;
  v_delta numeric;
  v_new_liters numeric;
begin
  if not public.is_store_member(p_store_id) then
    raise exception 'No perteneces a este local.';
  end if;

  -- Auditoría automática si el teléfono presenta un desfase de reloj > 5 minutos
  if abs(v_drift) > 300 then
    insert into public.audit_logs (store_id, actor_user_id, action, entity_type, details)
    values (
      p_store_id,
      v_user_id,
      'CLOCK_DRIFT_WARNING',
      'sync_batch',
      jsonb_build_object(
        'client_now', p_client_now,
        'server_now', v_now,
        'clock_drift_seconds', v_drift
      )
    );
  end if;

  -- Estado inicial de Agua Cruda para detectar transición al rango de riesgo
  select * into v_raw_tank
  from public.tanks
  where store_id = p_store_id and id = 'raw_water';

  if v_raw_tank is not null and v_raw_tank.usable_capacity_liters > 0 then
    v_raw_was_low := ((v_raw_tank.current_liters / v_raw_tank.usable_capacity_liters) * 100.0)
      <= v_raw_tank.low_alert_percent;
  end if;

  for v_event in select * from jsonb_array_elements(coalesce(p_events, '[]'::jsonb)) loop
    v_type := v_event ->> 'type';
    v_payload := coalesce(v_event -> 'payload', '{}'::jsonb);

    if v_type = 'upsert_customer' then
      insert into public.customers (id, store_id, name, phone, notes, created_by_user_id, updated_at)
      values (
        (v_payload ->> 'id')::uuid,
        p_store_id,
        coalesce(v_payload ->> 'name', 'Cliente'),
        coalesce(v_payload ->> 'phone', ''),
        coalesce(v_payload ->> 'notes', ''),
        v_user_id,
        v_now
      )
      on conflict (id) do update
        set name = excluded.name,
            phone = excluded.phone,
            notes = excluded.notes,
            updated_at = v_now
      where public.customers.store_id = p_store_id;
      v_applied := v_applied + 1;

    elsif v_type = 'create_order' then
      insert into public.orders (
        id, store_id, customer_id, exchange_rate_used, total_charged_bs,
        settled_debt_amount_bs, notes, created_by_user_id,
        client_created_at, server_received_at, clock_drift_seconds, synced_offline
      )
      values (
        (v_payload ->> 'id')::uuid,
        p_store_id,
        nullif(v_payload ->> 'customer_id', '')::uuid,
        coalesce((v_payload ->> 'exchange_rate_used')::numeric, 60.0),
        coalesce((v_payload ->> 'total_charged_bs')::numeric, 0.0),
        coalesce((v_payload ->> 'settled_debt_amount_bs')::numeric, 0.0),
        coalesce(v_payload ->> 'notes', ''),
        v_user_id,
        coalesce((v_payload ->> 'client_created_at')::timestamptz, v_now),
        v_now,
        v_drift,
        abs(extract(epoch from (v_now - coalesce((v_payload ->> 'client_created_at')::timestamptz, v_now)))) > 120
      )
      on conflict (id) do nothing;
      v_applied := v_applied + 1;

    elsif v_type = 'upsert_order_item' then
      insert into public.order_items (
        id, store_id, order_id, customer_id, product_code, quantity, status,
        unit_price_bs, unit_price_usd, exchange_rate_at_sale,
        is_paid, is_delivered, jug_is_filled, photo_object_path,
        created_by_user_id, client_created_at, server_received_at,
        paid_at, delivered_at, updated_at
      )
      values (
        (v_payload ->> 'id')::uuid,
        p_store_id,
        (v_payload ->> 'order_id')::uuid,
        nullif(v_payload ->> 'customer_id', '')::uuid,
        coalesce(v_payload ->> 'product_code', 'refill20L'),
        greatest(coalesce((v_payload ->> 'quantity')::int, 1), 1),
        coalesce(v_payload ->> 'status', 'deliveredPaid'),
        coalesce((v_payload ->> 'unit_price_bs')::numeric, 0.0),
        nullif(v_payload ->> 'unit_price_usd', '')::numeric,
        coalesce((v_payload ->> 'exchange_rate_at_sale')::numeric, 60.0),
        coalesce((v_payload ->> 'is_paid')::boolean, true),
        coalesce((v_payload ->> 'is_delivered')::boolean, true),
        (v_payload ->> 'jug_is_filled')::boolean,
        nullif(v_payload ->> 'photo_object_path', ''),
        v_user_id,
        coalesce((v_payload ->> 'client_created_at')::timestamptz, v_now),
        v_now,
        nullif(v_payload ->> 'paid_at', '')::timestamptz,
        nullif(v_payload ->> 'delivered_at', '')::timestamptz,
        v_now
      )
      on conflict (id) do update
        set quantity = excluded.quantity,
            status = excluded.status,
            is_paid = excluded.is_paid,
            is_delivered = excluded.is_delivered,
            jug_is_filled = excluded.jug_is_filled,
            photo_object_path = excluded.photo_object_path,
            paid_at = coalesce(public.order_items.paid_at, excluded.paid_at),
            delivered_at = coalesce(public.order_items.delivered_at, excluded.delivered_at),
            version = public.order_items.version + 1,
            updated_at = v_now
      where public.order_items.store_id = p_store_id;
      v_applied := v_applied + 1;

    elsif v_type = 'settle_item' then
      select * into v_existing_item
      from public.order_items
      where id = (v_payload ->> 'item_id')::uuid and store_id = p_store_id;

      if v_existing_item is not null and v_existing_item.is_paid = true then
        v_conflicts := v_conflicts || jsonb_build_object(
          'event_type', 'settle_item',
          'item_id', v_existing_item.id,
          'reason', 'already_settled'
        );
      elsif v_existing_item is not null then
        update public.order_items
        set is_paid = true,
            paid_at = v_now,
            is_delivered = coalesce((v_payload ->> 'also_deliver')::boolean, is_delivered),
            delivered_at = case
              when coalesce((v_payload ->> 'also_deliver')::boolean, false) then coalesce(delivered_at, v_now)
              else delivered_at
            end,
            photo_object_path = case
              when coalesce((v_payload ->> 'also_deliver')::boolean, false) then null
              else photo_object_path
            end,
            version = version + 1,
            updated_at = v_now
        where id = v_existing_item.id and store_id = p_store_id;
        v_applied := v_applied + 1;
      end if;

    elsif v_type = 'create_payment' then
      insert into public.order_payments (
        id, store_id, order_id, method, expected_bs, received_bs,
        received_usd, exchange_rate_used, created_by_user_id,
        client_created_at, server_received_at
      )
      values (
        (v_payload ->> 'id')::uuid,
        p_store_id,
        (v_payload ->> 'order_id')::uuid,
        coalesce(v_payload ->> 'method', 'cashBs'),
        coalesce((v_payload ->> 'expected_bs')::numeric, 0.0),
        coalesce((v_payload ->> 'received_bs')::numeric, 0.0),
        nullif(v_payload ->> 'received_usd', '')::numeric,
        coalesce((v_payload ->> 'exchange_rate_used')::numeric, 60.0),
        v_user_id,
        coalesce((v_payload ->> 'client_created_at')::timestamptz, v_now),
        v_now
      )
      on conflict (id) do nothing;
      v_applied := v_applied + 1;

    elsif v_type = 'delete_debt_item' then
      if not public.can_delete_debt(p_store_id) then
        v_conflicts := v_conflicts || jsonb_build_object(
          'event_type', 'delete_debt_item',
          'item_id', v_payload ->> 'item_id',
          'reason', 'forbidden_operator'
        );
      else
        update public.order_items
        set deleted_at = v_now,
            deleted_by_user_id = v_user_id,
            photo_object_path = null,
            version = version + 1,
            updated_at = v_now
        where id = (v_payload ->> 'item_id')::uuid
          and store_id = p_store_id
          and deleted_at is null;

        insert into public.audit_logs (store_id, actor_user_id, action, entity_type, entity_id, details)
        values (
          p_store_id,
          v_user_id,
          'DEBT_DELETED',
          'order_item',
          v_payload ->> 'item_id',
          v_payload
        );
        v_applied := v_applied + 1;
      end if;

    elsif v_type = 'tank_log' then
      -- Inserción idempotente de movimiento de tanque; solo aplica delta si es nuevo
      insert into public.tank_logs (
        id, store_id, tank_id, movement_type, delta_liters, waste_liters,
        resulting_liters, reference_order_id, notes, created_by_user_id,
        client_created_at, server_received_at, synced_offline
      )
      values (
        (v_payload ->> 'id')::uuid,
        p_store_id,
        coalesce(v_payload ->> 'tank_id', 'filtered_water'),
        coalesce(v_payload ->> 'movement_type', 'MANUAL_ADJUST'),
        coalesce((v_payload ->> 'delta_liters')::numeric, 0.0),
        coalesce((v_payload ->> 'waste_liters')::numeric, 0.0),
        coalesce((v_payload ->> 'resulting_liters')::numeric, 0.0),
        nullif(v_payload ->> 'reference_order_id', '')::uuid,
        coalesce(v_payload ->> 'notes', ''),
        v_user_id,
        coalesce((v_payload ->> 'client_created_at')::timestamptz, v_now),
        v_now,
        abs(extract(epoch from (v_now - coalesce((v_payload ->> 'client_created_at')::timestamptz, v_now)))) > 120
      )
      on conflict (id) do nothing;

      if found then
        if (v_payload ->> 'movement_type') = 'PHOTO_AUDIT' then
          update public.tanks
          set current_liters = least(
                greatest(coalesce((v_payload ->> 'resulting_liters')::numeric, current_liters), 0),
                usable_capacity_liters
              ),
              updated_at = v_now
          where store_id = p_store_id and id = coalesce(v_payload ->> 'tank_id', 'filtered_water');
        else
          v_delta := coalesce((v_payload ->> 'delta_liters')::numeric, 0.0);
          update public.tanks
          set current_liters = least(greatest(current_liters + v_delta, 0), usable_capacity_liters),
              updated_at = v_now
          where store_id = p_store_id and id = coalesce(v_payload ->> 'tank_id', 'filtered_water');
        end if;
      end if;
      v_applied := v_applied + 1;
    end if;
  end loop;

  -- Verifica si Tanque 1 (Agua Cruda) cruzó a rango de riesgo para alertar al ADMIN vía FCM
  select * into v_raw_tank
  from public.tanks
  where store_id = p_store_id and id = 'raw_water';

  if v_raw_tank is not null and v_raw_tank.usable_capacity_liters > 0 then
    v_raw_now_low := ((v_raw_tank.current_liters / v_raw_tank.usable_capacity_liters) * 100.0)
      <= v_raw_tank.low_alert_percent;
  end if;

  return jsonb_build_object(
    'server_time', v_now,
    'clock_drift_seconds', v_drift,
    'applied_count', v_applied,
    'conflicts', v_conflicts,
    'trigger_raw_low_alert', (not v_raw_was_low and v_raw_now_low),
    'raw_tank_liters', coalesce(v_raw_tank.current_liters, 0),
    'raw_tank_percent', case
      when v_raw_tank is not null and v_raw_tank.usable_capacity_liters > 0
      then round((v_raw_tank.current_liters / v_raw_tank.usable_capacity_liters) * 100.0)
      else 0
    end
  );
end;
$$;

grant execute on function public.sync_push_batch(uuid, timestamptz, jsonb) to authenticated;

-- Descarga incremental de cambios desde p_since (en 1 sola petición)
create or replace function public.sync_pull_changes(
  p_store_id uuid,
  p_since timestamptz default '1970-01-01T00:00:00Z'::timestamptz
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_since timestamptz := coalesce(p_since, '1970-01-01T00:00:00Z'::timestamptz);
  v_now timestamptz := now();
begin
  if not public.is_store_member(p_store_id) then
    raise exception 'No perteneces a este local.';
  end if;

  return jsonb_build_object(
    'server_time', v_now,
    'store', (
      select to_jsonb(s) from public.stores s where s.id = p_store_id
    ),
    'tanks', coalesce((
      select jsonb_agg(to_jsonb(t)) from public.tanks t where t.store_id = p_store_id
    ), '[]'::jsonb),
    'tank_logs', coalesce((
      select jsonb_agg(to_jsonb(tl) order by tl.server_received_at desc)
      from public.tank_logs tl
      where tl.store_id = p_store_id and tl.server_received_at > v_since
    ), '[]'::jsonb),
    'customers', coalesce((
      select jsonb_agg(to_jsonb(c))
      from public.customers c
      where c.store_id = p_store_id and c.updated_at > v_since
    ), '[]'::jsonb),
    'orders', coalesce((
      select jsonb_agg(to_jsonb(o))
      from public.orders o
      where o.store_id = p_store_id and o.updated_at > v_since
    ), '[]'::jsonb),
    'order_items', coalesce((
      select jsonb_agg(to_jsonb(oi))
      from public.order_items oi
      where oi.store_id = p_store_id and oi.updated_at > v_since
    ), '[]'::jsonb),
    'order_payments', coalesce((
      select jsonb_agg(to_jsonb(op))
      from public.order_payments op
      where op.store_id = p_store_id and op.server_received_at > v_since
    ), '[]'::jsonb)
  );
end;
$$;

grant execute on function public.sync_pull_changes(uuid, timestamptz) to authenticated;

-- ============================================================================
-- 5. Buckets privados de Supabase Storage (Fotos de custodia compartidas + QR)
-- ============================================================================

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values
  ('custody_photos', 'custody_photos', false, 2097152, array['image/jpeg', 'image/webp', 'image/png']),
  ('pago_movil_qr', 'pago_movil_qr', false, 1048576, array['image/png', 'image/jpeg', 'image/webp'])
on conflict (id) do nothing;

-- Fotos de custodia: miembros del local <store_id>/... pueden ver, subir y borrar (GC al entregar)
create policy "custody_photos_member_select"
  on storage.objects for select
  using (
    bucket_id = 'custody_photos'
    and public.is_store_member((storage.foldername(name))[1]::uuid)
  );

create policy "custody_photos_member_insert"
  on storage.objects for insert
  with check (
    bucket_id = 'custody_photos'
    and public.is_store_member((storage.foldername(name))[1]::uuid)
  );

create policy "custody_photos_member_delete"
  on storage.objects for delete
  using (
    bucket_id = 'custody_photos'
    and public.is_store_member((storage.foldername(name))[1]::uuid)
  );

-- QR de Pago Móvil: todos los miembros del local leen; solo ADMIN sube/actualiza/elimina
create policy "pago_movil_qr_member_select"
  on storage.objects for select
  using (
    bucket_id = 'pago_movil_qr'
    and public.is_store_member((storage.foldername(name))[1]::uuid)
  );

create policy "pago_movil_qr_admin_write"
  on storage.objects for insert
  with check (
    bucket_id = 'pago_movil_qr'
    and public.is_store_admin((storage.foldername(name))[1]::uuid)
  );

create policy "pago_movil_qr_admin_update"
  on storage.objects for update
  using (
    bucket_id = 'pago_movil_qr'
    and public.is_store_admin((storage.foldername(name))[1]::uuid)
  );

create policy "pago_movil_qr_admin_delete"
  on storage.objects for delete
  using (
    bucket_id = 'pago_movil_qr'
    and public.is_store_admin((storage.foldername(name))[1]::uuid)
  );
