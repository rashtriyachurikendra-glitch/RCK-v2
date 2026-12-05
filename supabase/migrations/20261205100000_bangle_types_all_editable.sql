-- Every bangle type works the same way.
--
-- Panali and Chaupela were the original types and kept their Toda price in
-- Global prices (panali_toda, chaupela_toda) instead of on the type. Because
-- of that the app showed their price read-only and would not delete them.
-- Now every type keeps its own Toda price, and any type can be renamed or
-- deleted. A type that is still used by a design, an order or stock cannot be
-- deleted (the existing foreign keys refuse it); a rename carries through to
-- every row that uses the type.

-- 1. Move the two Global prices onto the types. A Global price above zero was
--    the one the app actually used, so it wins.
update public.churi_bangle_types t
set price_per_toda = g.value
from public.global_prices g
where g.key = lower(t.name) || '_toda' and g.value > 0;

delete from public.global_prices where key in ('panali_toda', 'chaupela_toda');

-- 2. Katta cost reads the type's own Toda price.
create or replace function private.churi_katta_unit_cost(p_bangle_type text)
returns numeric language sql stable security definer set search_path = '' as $function$
  select coalesce((select t.price_per_toda from public.churi_bangle_types t where t.name = p_bangle_type), 0) * 41 / 74.5
    + coalesce((select g.value from public.global_prices g where g.key = 'colouring'), 0)
$function$;

-- 3. Toda price changes keep appearing in Price history.
create or replace function public.log_churi_bangle_type_price_change()
returns trigger language plpgsql security definer set search_path = '' as $function$
begin
  if new.price_per_toda is distinct from old.price_per_toda then
    insert into public.global_update_history(global_key, old_value, new_value, affected_count)
    values (new.name || ' Toda price', old.price_per_toda, new.price_per_toda, 0);
  end if;
  return new;
end;
$function$;
drop trigger if exists churi_bangle_type_price_history on public.churi_bangle_types;
create trigger churi_bangle_type_price_history after update of price_per_toda on public.churi_bangle_types
for each row execute function public.log_churi_bangle_type_price_change();

-- 4. The two oldest order functions still only accepted Panali or Chaupela.
--    Accept any saved bangle type instead.
do $$
declare
  v_sig regprocedure;
  v_def text;
begin
  foreach v_sig in array array['public.create_churi_order(text,text,text,numeric,text,text)'::regprocedure,
                               'public.create_churi_work_order(text,text,text,text,date,jsonb)'::regprocedure] loop
    v_def := pg_get_functiondef(v_sig);
    v_def := replace(v_def, $q$if p_bangle_type not in ('Panali', 'Chaupela') then
    raise exception 'Select Panali or Chaupela.';$q$,
      $q$if not exists (select 1 from public.churi_bangle_types where name = p_bangle_type) then
    raise exception 'Select a saved bangle type.';$q$);
    v_def := replace(v_def, $q$if p_bangle_type not in ('Panali','Chaupela') then raise exception 'Select Panali or Chaupela.'; end if;$q$,
      $q$if not exists (select 1 from public.churi_bangle_types where name = p_bangle_type) then raise exception 'Select a saved bangle type.'; end if;$q$);
    execute v_def;
  end loop;
end $$;
