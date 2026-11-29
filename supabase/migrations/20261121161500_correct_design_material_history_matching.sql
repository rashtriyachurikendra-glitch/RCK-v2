-- Correct the material-history lookup when this migration follows an earlier
-- deployment of the catalog migration with an unqualified JSON array alias.
do $$
declare
  v_definition text;
begin
  select pg_get_functiondef('public.save_design(bigint,jsonb)'::regprocedure)
    into v_definition;
  v_definition := replace(v_definition, 'and value->>''material_catalog_id''', 'and old_item.value->>''material_catalog_id''');
  v_definition := replace(v_definition, 'where lower(btrim(value->>''material_name''))', 'where lower(btrim(old_item.value->>''material_name''))');
  execute v_definition;
end;
$$;
