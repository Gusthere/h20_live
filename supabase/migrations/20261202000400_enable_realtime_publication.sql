-- ============================================================================
-- H2O Live — Fase 2 (v2.1): Habilita publicación Supabase Realtime para las
-- tablas de negocio del local (notificaciones WebSocket multi-dispositivo).
-- Migración estrictamente aditiva e idempotente; RLS existente sigue aplicando.
-- ============================================================================

do $$
declare
  tbl text;
  tables_to_add text[] := array[
    'stores',
    'tanks',
    'customers',
    'orders',
    'order_items',
    'order_payments'
  ];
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
