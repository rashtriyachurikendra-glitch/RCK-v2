-- Save reusable catalog material snapshots for both design categories. For
-- handmade designs, keep the existing manual material adjustment as well.
do $$
declare
  v_definition text;
  v_old_condition text := 'if p_model->>''design_type'' = ''Rhinestone Sheet Design'' then';
  v_new_condition text := 'if p_model->>''design_type'' in (''Rhinestone Sheet Design'', ''Hand Made Design'') then';
  v_old_model_assignment text := 'v_model := p_model || jsonb_build_object(''materials'', v_materials, ''material_total'', v_material_total);';
  v_new_model_assignment text := $replacement$
    v_model := p_model || jsonb_build_object(
      'materials', v_materials,
      'manual_material_total', case when p_model->>'design_type' = 'Hand Made Design'
        then coalesce((p_model->>'manual_material_total')::numeric, (p_model->>'material_total')::numeric, 0)
        else 0 end,
      'material_total', v_material_total + case when p_model->>'design_type' = 'Hand Made Design'
        then coalesce((p_model->>'manual_material_total')::numeric, (p_model->>'material_total')::numeric, 0)
        else 0 end
    );
  $replacement$;
begin
  select pg_get_functiondef('public.save_design(bigint,jsonb)'::regprocedure)
    into v_definition;
  if position(v_old_condition in v_definition) = 0 then
    raise exception 'Expected save_design material condition was not found.';
  end if;
  if position(v_old_model_assignment in v_definition) = 0 then
    raise exception 'Expected save_design model assignment was not found.';
  end if;
  v_definition := replace(v_definition, v_old_condition, v_new_condition);
  v_definition := replace(v_definition, v_old_model_assignment, v_new_model_assignment);
  execute v_definition;
end;
$$;
