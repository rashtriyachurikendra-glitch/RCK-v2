-- Preserve the assigned design's material snapshot for later market purchases.
do $$
declare
  v_definition text;
  v_old text := $old$select * into v_design_material from public.design_materials
  where design_id=v_order.design_id and material_catalog_id=p_material_catalog_id;
  if v_design_material.id is null then raise exception 'Choose a material saved on this design.'; end if;$old$;
  v_new text := $new$if not exists(
    select 1 from jsonb_array_elements(coalesce(v_assignment.material_estimates,'[]'::jsonb)) as saved(value)
    where nullif(saved.value->>'material_catalog_id','')::bigint=p_material_catalog_id
  ) then raise exception 'Choose a material saved on this assignment.'; end if;$new$;
begin
  select pg_get_functiondef('public.record_churi_karigar_market_purchase(bigint,bigint,numeric,numeric,date,text)'::regprocedure)
  into v_definition;
  if position(v_old in v_definition)=0 then
    raise exception 'Could not find the market purchase design-material validation to replace.';
  end if;
  execute replace(v_definition,v_old,v_new);
end;
$$;

-- If the latest Katta receipt is edited or undone, the assignment can become
-- open again; clear its completion marker before the replacement movement runs.
create or replace function public.reset_karigar_completion_after_delivery_delete()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
begin
  update public.churi_karigar_assignments
  set completed_at=null
  where id=old.assignment_id;
  return old;
end;
$$;

create trigger churi_karigar_delivery_reopen_after_delete
after delete on public.churi_karigar_deliveries
for each row execute function public.reset_karigar_completion_after_delivery_delete();

revoke all on function public.reset_karigar_completion_after_delivery_delete() from public,anon;
