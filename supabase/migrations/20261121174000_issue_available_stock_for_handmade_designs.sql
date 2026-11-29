-- Both design types may use saved catalog materials. Hand-made work issues
-- reusable workshop stock first; karigar market purchases cover shortages.
do $$
declare
  v_definition text;
  v_old text := $old$if v_design_type='Rhinestone Sheet Design' then$old$;
  v_new text := $new$if v_design_type in ('Rhinestone Sheet Design','Hand Made Design') then$new$;
begin
  select pg_get_functiondef('public.move_churi_work_order_karigar_stage_batch(text,date,jsonb)'::regprocedure)
  into v_definition;
  if position(v_old in v_definition)=0 then
    raise exception 'Could not find the design-type material issue condition to replace.';
  end if;
  execute replace(v_definition,v_old,v_new);
end;
$$;
