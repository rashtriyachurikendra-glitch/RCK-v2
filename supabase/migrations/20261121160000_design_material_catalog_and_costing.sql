create table public.costing_material_catalog (
  id bigint generated always as identity primary key,
  name text not null,
  purchase_unit text not null check (purchase_unit in ('kg', 'sheet')),
  unit_price numeric(18, 6) not null check (unit_price >= 0),
  pieces_per_unit numeric(18, 6) not null check (pieces_per_unit > 0),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint costing_material_catalog_name_not_blank check (btrim(name) <> '')
);

create unique index costing_material_catalog_name_lower_idx
  on public.costing_material_catalog (lower(btrim(name)));

alter table public.costing_material_catalog enable row level security;
alter table public.costing_material_catalog force row level security;

create policy costing_material_catalog_select
  on public.costing_material_catalog for select to authenticated
  using ((select private.is_staff()));
create policy costing_material_catalog_insert
  on public.costing_material_catalog for insert to authenticated
  with check ((select private.is_staff()));
create policy costing_material_catalog_update
  on public.costing_material_catalog for update to authenticated
  using ((select private.is_staff())) with check ((select private.is_staff()));

grant select, insert, update on public.costing_material_catalog to authenticated;
grant usage, select on sequence public.costing_material_catalog_id_seq to authenticated;

alter table public.design_materials
  add column material_catalog_id bigint references public.costing_material_catalog (id) on delete set null,
  add column purchase_unit text not null default 'kg' check (purchase_unit in ('kg', 'sheet')),
  add column unit_price numeric(18, 6) not null default 0 check (unit_price >= 0),
  add column pieces_per_unit numeric(18, 6) not null default 1 check (pieces_per_unit > 0),
  add column quantity_per_bangle numeric(18, 6) not null default 0 check (quantity_per_bangle >= 0);

create index design_materials_catalog_id_idx
  on public.design_materials (material_catalog_id);

create or replace function public.save_design(p_design_id bigint, p_model jsonb)
returns bigint
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_id bigint;
  v_name text;
  v_old jsonb;
  v_model jsonb;
  v_key text;
  v_label text;
  v_old_value numeric;
  v_new_value numeric;
  v_mat jsonb;
  v_old_mat jsonb;
  v_materials jsonb := '[]'::jsonb;
  v_material_total numeric := 0;
  v_catalog_id bigint;
  v_material_name text;
  v_purchase_unit text;
  v_unit_price numeric;
  v_pieces_per_unit numeric;
  v_quantity_per_bangle numeric;
  v_cost_per_bangle numeric;
  v_derived_cost numeric;
begin
  if not (select private.is_staff()) then
    raise exception 'Not a workshop staff member.';
  end if;

  v_name := btrim(coalesce(p_model->>'name', ''));
  if v_name = '' then raise exception 'Design name cannot be empty.'; end if;
  if coalesce(p_model->>'design_type', '') not in ('Rhinestone Sheet Design', 'Hand Made Design') then
    raise exception 'Unknown design type.';
  end if;
  if not exists (select 1 from public.churi_bangle_types where name = p_model->>'bangle_type') then
    raise exception 'Choose a bangle type.';
  end if;

  if p_model->>'design_type' = 'Rhinestone Sheet Design' then
    for v_mat in select item.value from jsonb_array_elements(coalesce(p_model->'materials', '[]'::jsonb)) as item(value) loop
      v_material_name := btrim(coalesce(v_mat->>'material_name', ''));
      v_purchase_unit := lower(coalesce(v_mat->>'purchase_unit', ''));
      v_unit_price := coalesce((v_mat->>'unit_price')::numeric, (v_mat->>'price')::numeric, 0);
      v_pieces_per_unit := coalesce((v_mat->>'pieces_per_unit')::numeric, (v_mat->>'sample_units')::numeric, 0);
      v_quantity_per_bangle := coalesce((v_mat->>'quantity_per_bangle')::numeric, (v_mat->>'usage')::numeric, 0);
      v_catalog_id := nullif(v_mat->>'material_catalog_id', '')::bigint;

      if v_material_name = '' then raise exception 'Each design material needs a name.'; end if;
      if v_purchase_unit not in ('kg', 'sheet') then raise exception 'Material purchase unit must be kg or sheet.'; end if;
      if v_unit_price < 0 then raise exception 'Material price cannot be negative.'; end if;
      if v_pieces_per_unit <= 0 then raise exception 'Pieces per kg or sheet must be greater than zero.'; end if;
      if v_quantity_per_bangle < 0 then raise exception 'Material quantity per bangle cannot be negative.'; end if;
      if v_catalog_id is not null and not exists (
        select 1 from public.costing_material_catalog where id = v_catalog_id
      ) then
        raise exception 'A selected material is no longer available in the material catalog.';
      end if;

      v_cost_per_bangle := v_unit_price * v_quantity_per_bangle / v_pieces_per_unit;
      v_derived_cost := v_cost_per_bangle * 164;
      v_material_total := v_material_total + v_derived_cost;
      v_materials := v_materials || jsonb_build_array(
        v_mat || jsonb_build_object(
          'material_catalog_id', v_catalog_id,
          'material_name', v_material_name,
          'purchase_unit', v_purchase_unit,
          'unit_price', v_unit_price,
          'pieces_per_unit', v_pieces_per_unit,
          'quantity_per_bangle', v_quantity_per_bangle,
          'cost_per_bangle', v_cost_per_bangle,
          'derived_cost', v_derived_cost,
          'cost_method', 'Per ' || v_purchase_unit,
          'price', v_unit_price,
          'usage', v_quantity_per_bangle,
          'units_per_bangle', v_quantity_per_bangle,
          'price_per_kg', case when v_purchase_unit = 'kg' then v_unit_price else 0 end,
          'sample_units', v_pieces_per_unit,
          'sample_weight_g', 0,
          'weight_20_units_g', 0
        )
      );
    end loop;
    v_model := p_model || jsonb_build_object('materials', v_materials, 'material_total', v_material_total);
  else
    v_model := p_model;
  end if;

  if p_design_id is null then
    insert into public.designs(name, design_type, bangle_type, model)
    values(v_name, v_model->>'design_type', v_model->>'bangle_type', v_model)
    returning id into v_id;
  else
    select model into v_old from public.designs where id = p_design_id;
    if v_old is null then raise exception 'Design not found.'; end if;

    for v_key, v_label in select * from (values
      ('katta_price','Katta price'),('sheet_material_cost_per_bangle','Material cost per bangle'),
      ('making_cost','Making / designing cost'),('colouring_cost','Colouring cost'),
      ('other_expenses','Other expenses'),('dibbi_packing','12-Churi dibbi packing'),
      ('lunchbox_packing','Lunchbox packing'),('dhekedari_cost','Thekedari cost'),
      ('karigari_cost','Karigari cost')) as fields(key,label)
    loop
      v_old_value := coalesce((v_old->>v_key)::numeric, 0);
      v_new_value := coalesce((v_model->>v_key)::numeric, 0);
      if abs(v_old_value - v_new_value) > 0.000000001 then
        insert into public.price_history(design_id, design_name, field_name, previous_value, new_value)
        values(p_design_id, v_name, v_label, v_old_value, v_new_value);
      end if;
    end loop;

    for v_mat in select item.value from jsonb_array_elements(coalesce(v_model->'materials', '[]'::jsonb)) as item(value) loop
      select old_item.value into v_old_mat
      from jsonb_array_elements(coalesce(v_old->'materials', '[]'::jsonb)) as old_item(value)
      where (v_mat->>'material_catalog_id') is not null
        and old_item.value->>'material_catalog_id' = v_mat->>'material_catalog_id'
      limit 1;
      if v_old_mat is null then
        select old_item.value into v_old_mat
        from jsonb_array_elements(coalesce(v_old->'materials', '[]'::jsonb)) as old_item(value)
        where lower(btrim(old_item.value->>'material_name')) = lower(btrim(v_mat->>'material_name'))
        limit 1;
      end if;
      if v_old_mat is not null and abs(coalesce((v_old_mat->>'derived_cost')::numeric, 0)-coalesce((v_mat->>'derived_cost')::numeric, 0)) > 0.000000001 then
        insert into public.price_history(design_id, design_name, field_name, previous_value, new_value)
        values(p_design_id, v_name, 'Material: ' || btrim(v_mat->>'material_name') || ' (cost per Katta)',
          coalesce((v_old_mat->>'derived_cost')::numeric, 0), coalesce((v_mat->>'derived_cost')::numeric, 0));
      end if;
    end loop;

    update public.designs
    set name = v_name, design_type = v_model->>'design_type', bangle_type = v_model->>'bangle_type', model = v_model, updated_at = now()
    where id = p_design_id;
    v_id := p_design_id;
    delete from public.design_materials where design_id = v_id;
  end if;

  for v_mat in select item.value from jsonb_array_elements(coalesce(v_model->'materials', '[]'::jsonb)) as item(value) loop
    insert into public.design_materials(
      design_id, material_name, cost_method, price, usage, derived_cost, units_per_bangle,
      weight_20_units_g, price_per_kg, cost_per_bangle, sample_units, sample_weight_g,
      material_catalog_id, purchase_unit, unit_price, pieces_per_unit, quantity_per_bangle
    ) values (
      v_id,
      btrim(v_mat->>'material_name'),
      'Per ' || (v_mat->>'purchase_unit'),
      coalesce((v_mat->>'unit_price')::numeric, 0),
      coalesce((v_mat->>'quantity_per_bangle')::numeric, 0),
      coalesce((v_mat->>'derived_cost')::numeric, 0),
      coalesce((v_mat->>'quantity_per_bangle')::numeric, 0),
      0,
      case when v_mat->>'purchase_unit' = 'kg' then coalesce((v_mat->>'unit_price')::numeric, 0) else 0 end,
      coalesce((v_mat->>'cost_per_bangle')::numeric, 0),
      coalesce((v_mat->>'pieces_per_unit')::numeric, 1),
      0,
      nullif(v_mat->>'material_catalog_id', '')::bigint,
      v_mat->>'purchase_unit',
      coalesce((v_mat->>'unit_price')::numeric, 0),
      coalesce((v_mat->>'pieces_per_unit')::numeric, 1),
      coalesce((v_mat->>'quantity_per_bangle')::numeric, 0)
    );
  end loop;
  return v_id;
end;
$$;

revoke all on function public.save_design(bigint, jsonb) from public, anon;
grant execute on function public.save_design(bigint, jsonb) to authenticated;
