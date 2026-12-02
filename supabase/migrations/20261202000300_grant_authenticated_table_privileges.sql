-- ============================================================================
-- H2O Live — Fase 2: Permisos de tabla para roles PostgREST (authenticated / service_role),
-- relación store_members -> profiles y política UPDATE para upsert de fotos de custodia.
-- Migración estrictamente aditiva e idempotente.
-- ============================================================================

-- 1. Acceso al esquema public
grant usage on schema public to anon, authenticated, service_role;

-- 2. Permisos explícitos por tabla para role `authenticated`
--    (El aislamiento multi-local y las restricciones Admin/Operador siguen
--     aplicándose estrictamente mediante las políticas RLS ya activas.)
grant select, update on table public.profiles to authenticated;
grant select, update on table public.stores to authenticated;
grant select, update, delete on table public.store_members to authenticated;
grant select, insert, update, delete on table public.store_invites to authenticated;
grant select, update on table public.tanks to authenticated;
grant select, insert on table public.tank_logs to authenticated;
grant select, insert, update, delete on table public.customers to authenticated;
grant select, insert on table public.orders to authenticated;
grant select, insert, update on table public.order_items to authenticated;
grant select, insert on table public.order_payments to authenticated;
grant select, insert on table public.audit_logs to authenticated;

-- 3. Permisos completos para `service_role` (Edge Function sync-push / alertas FCM)
grant all on all tables in schema public to service_role;
grant all on all sequences in schema public to service_role;

-- 4. Clave foránea explícita store_members.user_id -> public.profiles(id)
--    para habilitar el join PostgREST `store_members?select=...,profiles(...)`
do $$
begin
  if not exists (
    select 1 from pg_constraint where conname = 'store_members_user_id_profiles_fkey'
  ) then
    alter table public.store_members
      add constraint store_members_user_id_profiles_fkey
      foreign key (user_id) references public.profiles(id) on delete cascade;
  end if;
end $$;

-- 5. Política UPDATE en bucket `custody_photos` para soportar `x-upsert: true`
drop policy if exists "custody_photos_member_update" on storage.objects;
create policy "custody_photos_member_update"
  on storage.objects for update
  using (
    bucket_id = 'custody_photos'
    and public.is_store_member((storage.foldername(name))[1]::uuid)
  );
