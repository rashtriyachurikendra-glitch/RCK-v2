create table public.churi_bangle_types (
  name text primary key check (btrim(name) <> ''),
  can_buy_precolored boolean not null default false,
  price_per_toda numeric(18,4) not null default 0 check (price_per_toda >= 0),
  created_at timestamptz not null default now()
);

insert into public.churi_bangle_types(name, can_buy_precolored)
values ('Panali', false), ('Chaupela', false)
on conflict (name) do nothing;
update public.churi_bangle_types t set price_per_toda=p.value
from public.global_prices p where p.key=lower(t.name)||'_toda';

alter table public.churi_bangle_types enable row level security;
alter table public.churi_bangle_types force row level security;
create policy churi_bangle_types_read_staff on public.churi_bangle_types
  for select to authenticated using ((select private.is_staff()));
create policy churi_bangle_types_insert_owner on public.churi_bangle_types
  for insert to authenticated with check (exists (
    select 1 from public.staff s where s.user_id = (select auth.uid()) and s.role = 'owner'
  ));
create policy churi_bangle_types_update_owner on public.churi_bangle_types
  for update to authenticated using (exists (
    select 1 from public.staff s where s.user_id = (select auth.uid()) and s.role = 'owner'
  )) with check (exists (
    select 1 from public.staff s where s.user_id = (select auth.uid()) and s.role = 'owner'
  ));
create policy churi_bangle_types_delete_owner on public.churi_bangle_types
  for delete to authenticated using (exists (
    select 1 from public.staff s where s.user_id = (select auth.uid()) and s.role = 'owner'
  ));
grant select, insert, update, delete on public.churi_bangle_types to authenticated;

alter table public.designs drop constraint designs_bangle_type_check;
alter table public.churi_work_orders drop constraint churi_work_orders_bangle_type_check;
alter table public.churi_order_groups drop constraint churi_order_groups_bangle_type_check;
alter table public.churi_purchase_orders drop constraint churi_purchase_orders_bangle_type_check;
alter table public.churi_advance_stock drop constraint churi_advance_stock_bangle_type_check;
alter table public.churi_finished_stock drop constraint churi_finished_stock_bangle_type_check;
alter table public.designs add constraint designs_bangle_type_fkey foreign key (bangle_type)
  references public.churi_bangle_types(name) on update cascade on delete restrict;
alter table public.churi_work_orders add constraint churi_work_orders_bangle_type_fkey foreign key (bangle_type)
  references public.churi_bangle_types(name) on update cascade on delete restrict;
alter table public.churi_order_groups add constraint churi_order_groups_bangle_type_fkey foreign key (bangle_type)
  references public.churi_bangle_types(name) on update cascade on delete restrict;
alter table public.churi_purchase_orders add constraint churi_purchase_orders_bangle_type_fkey foreign key (bangle_type)
  references public.churi_bangle_types(name) on update cascade on delete restrict;
alter table public.churi_advance_stock add constraint churi_advance_stock_bangle_type_fkey foreign key (bangle_type)
  references public.churi_bangle_types(name) on update cascade on delete restrict;
alter table public.churi_finished_stock add constraint churi_finished_stock_bangle_type_fkey foreign key (bangle_type)
  references public.churi_bangle_types(name) on update cascade on delete restrict;

alter table public.churi_work_orders
  add column bangle_precolored boolean not null default false;

create table public.churi_workflow_parcha_entries (
  id bigint generated always as identity primary key,
  movement_id bigint not null unique references public.churi_workflow_movements(id) on delete cascade,
  order_line_id bigint not null references public.churi_work_order_lines(id) on delete cascade,
  size text not null,
  color text not null check (btrim(color) <> ''),
  parcha_toda numeric(18,6) not null check (parcha_toda > 0),
  parcha_date date not null,
  created_at timestamptz not null default now()
);
create index churi_workflow_parcha_line_date_idx
  on public.churi_workflow_parcha_entries(order_line_id, parcha_date desc);
alter table public.churi_workflow_parcha_entries enable row level security;
alter table public.churi_workflow_parcha_entries force row level security;
create policy churi_workflow_parcha_staff on public.churi_workflow_parcha_entries
  for all to authenticated using ((select private.is_staff()))
  with check ((select private.is_staff()));
grant select, insert, update, delete on public.churi_workflow_parcha_entries to authenticated;
grant usage, select on sequence public.churi_workflow_parcha_entries_id_seq to authenticated;

create or replace function public.save_design(p_design_id bigint, p_model jsonb)
returns bigint language plpgsql security invoker set search_path = '' as $$
declare
  v_id bigint; v_name text; v_old jsonb; v_key text; v_label text;
  v_old_value numeric; v_new_value numeric; v_mat jsonb; v_old_mat jsonb;
begin
  if not (select private.is_staff()) then raise exception 'Not a workshop staff member.'; end if;
  v_name := btrim(coalesce(p_model->>'name', ''));
  if v_name = '' then raise exception 'Design name cannot be empty.'; end if;
  if coalesce(p_model->>'design_type', '') not in ('Rhinestone Sheet Design', 'Hand Made Design') then raise exception 'Unknown design type.'; end if;
  if not exists (select 1 from public.churi_bangle_types where name = p_model->>'bangle_type') then raise exception 'Choose a bangle type.'; end if;
  if p_design_id is null then
    insert into public.designs(name, design_type, bangle_type, model)
    values(v_name, p_model->>'design_type', p_model->>'bangle_type', p_model) returning id into v_id;
  else
    select model into v_old from public.designs where id = p_design_id;
    if v_old is null then raise exception 'Design not found.'; end if;
    for v_key, v_label in select * from (values
      ('katta_price','Katta price'),('sheet_material_cost_per_bangle','Material cost per bangle'),
      ('making_cost','Making / designing cost'),('colouring_cost','Colouring cost'),
      ('other_expenses','Other expenses'),('dibbi_packing','12-Churi dibbi packing'),
      ('lunchbox_packing','Lunchbox packing'),('dhekedari_cost','Dhekedari cost'),
      ('karigari_cost','Karigari cost')) as fields(key,label)
    loop
      v_old_value := coalesce((v_old->>v_key)::numeric,0);
      v_new_value := coalesce((p_model->>v_key)::numeric,0);
      if abs(v_old_value-v_new_value)>0.000000001 then
        insert into public.price_history(design_id,design_name,field_name,previous_value,new_value)
        values(p_design_id,v_name,v_label,v_old_value,v_new_value);
      end if;
    end loop;
    for v_mat in select value from jsonb_array_elements(coalesce(p_model->'materials','[]'::jsonb)) loop
      select value into v_old_mat from jsonb_array_elements(coalesce(v_old->'materials','[]'::jsonb)) as value
      where lower(btrim(value->>'material_name'))=lower(btrim(v_mat->>'material_name')) limit 1;
      if v_old_mat is not null and abs(coalesce((v_old_mat->>'derived_cost')::numeric,0)-coalesce((v_mat->>'derived_cost')::numeric,0))>0.000000001 then
        insert into public.price_history(design_id,design_name,field_name,previous_value,new_value)
        values(p_design_id,v_name,'Material: '||btrim(v_mat->>'material_name')||' (cost per Katta)',
          coalesce((v_old_mat->>'derived_cost')::numeric,0),coalesce((v_mat->>'derived_cost')::numeric,0));
      end if;
    end loop;
    update public.designs set name=v_name,design_type=p_model->>'design_type',
      bangle_type=p_model->>'bangle_type',model=p_model,updated_at=now() where id=p_design_id;
    v_id := p_design_id;
    delete from public.design_materials where design_id=v_id;
  end if;
  for v_mat in select value from jsonb_array_elements(coalesce(p_model->'materials','[]'::jsonb)) loop
    insert into public.design_materials(
      design_id,material_name,cost_method,price,usage,derived_cost,units_per_bangle,
      weight_20_units_g,price_per_kg,cost_per_bangle,sample_units,sample_weight_g
    ) values (
      v_id,btrim(v_mat->>'material_name'),'Per kg',
      coalesce((v_mat->>'price_per_kg')::numeric,(v_mat->>'price')::numeric,0),
      coalesce((v_mat->>'usage')::numeric,0),coalesce((v_mat->>'derived_cost')::numeric,0),
      coalesce((v_mat->>'units_per_bangle')::numeric,0),
      coalesce((v_mat->>'sample_weight_g')::numeric,(v_mat->>'weight_20_units_g')::numeric,0),
      coalesce((v_mat->>'price_per_kg')::numeric,(v_mat->>'price')::numeric,0),
      coalesce((v_mat->>'cost_per_bangle')::numeric,0),coalesce((v_mat->>'sample_units')::numeric,20),
      coalesce((v_mat->>'sample_weight_g')::numeric,(v_mat->>'weight_20_units_g')::numeric,0));
  end loop;
  return v_id;
end;
$$;
revoke all on function public.save_design(bigint,jsonb) from public,anon;
grant execute on function public.save_design(bigint,jsonb) to authenticated;

create or replace function public.create_churi_work_order_matrix(
  p_party_name text,p_design_id bigint,p_order_description text,p_order_date date,p_lines jsonb,p_bangle_precolored boolean
)
returns bigint language plpgsql security invoker set search_path = '' as $$
declare v_order_id bigint; v_design public.designs%rowtype; v_line record; v_bangle_count numeric; v_type public.churi_bangle_types%rowtype;
begin
  if not (select private.is_staff()) then raise exception 'Not a workshop staff member.'; end if;
  if btrim(coalesce(p_party_name,''))='' then raise exception 'Enter the party name.'; end if;
  select * into v_design from public.designs where id=p_design_id;
  if v_design.id is null then raise exception 'Select a saved design.'; end if;
  select * into v_type from public.churi_bangle_types where name=v_design.bangle_type;
  if p_bangle_precolored and not v_type.can_buy_precolored then raise exception 'This bangle type is not configured for pre-colored purchases.'; end if;
  if p_order_date is null then raise exception 'Choose the order date.'; end if;
  if p_lines is null or jsonb_typeof(p_lines)<>'array' or jsonb_array_length(p_lines)=0 then raise exception 'Add at least one colored order row.'; end if;
  if exists(select 1 from jsonb_to_recordset(p_lines) as x(size text,color text,package_type text,quantity numeric)
    where btrim(coalesce(x.size,''))='' or btrim(coalesce(x.color,''))='' or coalesce(x.quantity,0)<0
      or x.package_type not in ('12-Churi Dibbi','Lunchbox')) then raise exception 'Each size and colour quantity must use Dibbi or Lunchbox.'; end if;
  if not exists(select 1 from jsonb_to_recordset(p_lines) as x(size text,color text,package_type text,quantity numeric) where coalesce(x.quantity,0)>0) then raise exception 'Enter a positive quantity for at least one size and colour.'; end if;
  if (select count(*) from jsonb_to_recordset(p_lines) as x(size text,color text,package_type text,quantity numeric) where coalesce(x.quantity,0)>0)<>
     (select count(distinct lower(btrim(x.size))||'|'||lower(btrim(x.color))||'|'||x.package_type) from jsonb_to_recordset(p_lines) as x(size text,color text,package_type text,quantity numeric) where coalesce(x.quantity,0)>0)
    then raise exception 'Each size, colour, and package combination can only appear once.'; end if;
  insert into public.churi_work_orders(party_name,design,bangle_type,order_description,order_date,design_id,bangle_precolored)
  values(btrim(p_party_name),v_design.name,v_design.bangle_type,coalesce(p_order_description,''),p_order_date,p_design_id,p_bangle_precolored)
  returning id into v_order_id;
  for v_line in select * from jsonb_to_recordset(p_lines) as x(size text,color text,package_type text,quantity numeric) where coalesce(x.quantity,0)>0 loop
    v_bangle_count:=case v_line.package_type when '12-Churi Dibbi' then 12 when 'Lunchbox' then 72 else 298 end;
    insert into public.churi_work_order_lines(order_id,size,color,ordered_toda,ordered_quantity,package_type)
    values(v_order_id,btrim(v_line.size),btrim(v_line.color),v_line.quantity*v_bangle_count/298,v_line.quantity,v_line.package_type);
  end loop;
  return v_order_id;
end;
$$;
revoke all on function public.create_churi_work_order_matrix(text,bigint,text,date,jsonb,boolean) from public,anon;
grant execute on function public.create_churi_work_order_matrix(text,bigint,text,date,jsonb,boolean) to authenticated;

create or replace function public.create_churi_stock_order(
  p_stock_target text,p_bangle_type text,p_design_id bigint,p_order_date date,p_note text,p_lines jsonb
)
returns bigint language plpgsql security invoker set search_path = '' as $$
declare
  v_order_id bigint; v_design public.designs%rowtype; v_type public.churi_bangle_types%rowtype;
  v_line record; v_precolored boolean; v_color text;
begin
  if not (select private.is_staff()) then raise exception 'Not a workshop staff member.'; end if;
  if p_stock_target not in ('converted_katta','finished_product') then raise exception 'Choose Katta inventory or finished goods.'; end if;
  select * into v_type from public.churi_bangle_types where name=p_bangle_type;
  if v_type.name is null then raise exception 'Choose a valid bangle type.'; end if;
  if p_order_date is null then raise exception 'Choose the batch date.'; end if;
  if p_stock_target='finished_product' then
    select * into v_design from public.designs where id=p_design_id;
    if v_design.id is null then raise exception 'Choose a saved design for finished stock.'; end if;
    if v_design.bangle_type<>p_bangle_type then raise exception 'The saved design uses a different bangle type.'; end if;
  elsif p_design_id is not null then raise exception 'A design is only needed for finished stock.';
  end if;
  if jsonb_typeof(p_lines)<>'array' or jsonb_array_length(p_lines)=0 then raise exception 'Add at least one size, colour, and Toda quantity.'; end if;
  select coalesce((p_lines->0->>'precolored')::boolean,false) into v_precolored;
  if v_precolored and not v_type.can_buy_precolored then raise exception 'This bangle type is not configured for pre-colored purchases.'; end if;
  if exists(select 1 from jsonb_to_recordset(p_lines) as x(size text,color text,quantity numeric,unit text,precolored boolean)
    where btrim(coalesce(x.size,''))='' or btrim(coalesce(x.color,''))='' or coalesce(x.quantity,0)<=0
      or x.unit<>'Toda' or x.quantity<>trunc(x.quantity) or coalesce(x.precolored,false)<>v_precolored)
    then raise exception 'Enter whole Toda quantities by size and colour, with one pre-colored choice for the batch.'; end if;
  if (select count(*) from jsonb_to_recordset(p_lines) as x(size text,color text,quantity numeric,unit text,precolored boolean))<>
     (select count(distinct lower(btrim(x.size))||'|'||lower(btrim(x.color))) from jsonb_to_recordset(p_lines) as x(size text,color text,quantity numeric,unit text,precolored boolean))
    then raise exception 'Each size and colour combination can appear only once.'; end if;
  insert into public.churi_work_orders(order_kind,stock_target,party_name,design,design_id,bangle_type,order_description,order_date,bangle_precolored)
    values('stock',p_stock_target,null,case when p_stock_target='finished_product' then v_design.name else null end,p_design_id,p_bangle_type,coalesce(p_note,''),p_order_date,v_precolored)
    returning id into v_order_id;
  for v_line in select * from jsonb_to_recordset(p_lines) as x(size text,color text,quantity numeric,unit text,precolored boolean) loop
    v_color:=btrim(v_line.color);
    insert into public.churi_work_order_lines(order_id,size,color,ordered_toda,ordered_quantity,package_type,initial_stage,initial_unit)
      values(v_order_id,btrim(v_line.size),v_color,v_line.quantity,v_line.quantity,'Toda','bought_from_stock','Toda');
  end loop;
  return v_order_id;
end;
$$;
revoke all on function public.create_churi_stock_order(text,text,bigint,date,text,jsonb) from public,anon;
grant execute on function public.create_churi_stock_order(text,text,bigint,date,text,jsonb) to authenticated;

create or replace function public.add_churi_advance_stock(
  p_bangle_type text,p_size text,p_color text,p_quantity numeric,p_unit text,p_received_date date,p_note text default ''
)
returns bigint language plpgsql security invoker set search_path = '' as $$
declare v_id bigint;
begin
  if not (select private.is_staff()) then raise exception 'Not a workshop staff member.'; end if;
  if not exists(select 1 from public.churi_bangle_types where name=p_bangle_type) then raise exception 'Choose a valid bangle type.'; end if;
  if btrim(coalesce(p_size,''))='' or btrim(coalesce(p_color,''))='' then raise exception 'Enter the size and colour.'; end if;
  if coalesce(p_quantity,0)<=0 or p_unit not in ('Katta','Toda') then raise exception 'Enter a positive Katta or Toda quantity.'; end if;
  if p_unit='Katta' and p_quantity<>trunc(p_quantity) then raise exception 'Katta quantity must be a whole number.'; end if;
  if p_received_date is null then raise exception 'Choose the received date.'; end if;
  insert into public.churi_advance_stock(bangle_type,size,color,quantity,unit,received_date,note)
  values(p_bangle_type,btrim(p_size),btrim(p_color),p_quantity,p_unit,p_received_date,coalesce(p_note,'')) returning id into v_id;
  return v_id;
end;
$$;
revoke all on function public.add_churi_advance_stock(text,text,text,numeric,text,date,text) from public,anon;
grant execute on function public.add_churi_advance_stock(text,text,text,numeric,text,date,text) to authenticated;

create or replace function public.create_churi_order_group(
  p_bangle_type text,p_order_date date,p_supplier text,p_note text,p_lines jsonb
)
returns bigint language plpgsql security invoker set search_path = '' as $$
declare v_group_id bigint; v_line record;
begin
  if not (select private.is_staff()) then raise exception 'Not a workshop staff member.'; end if;
  if not exists(select 1 from public.churi_bangle_types where name=p_bangle_type) then raise exception 'Select a valid bangle type.'; end if;
  if p_order_date is null then raise exception 'Choose the order date.'; end if;
  if jsonb_typeof(p_lines)<>'array' or jsonb_array_length(p_lines)=0 then raise exception 'Add at least one size and Toda quantity.'; end if;
  if exists(select 1 from jsonb_to_recordset(p_lines) as x(size text,ordered_toda numeric)
    where btrim(coalesce(x.size,''))='' or coalesce(x.ordered_toda,0)<=0 or x.ordered_toda<>trunc(x.ordered_toda))
    then raise exception 'Enter a positive whole Toda quantity for each size.'; end if;
  insert into public.churi_order_groups(bangle_type,supplier,note,order_date)
    values(p_bangle_type,btrim(coalesce(p_supplier,'')),coalesce(p_note,''),p_order_date) returning id into v_group_id;
  for v_line in select * from jsonb_to_recordset(p_lines) as x(size text,ordered_toda numeric) loop
    insert into public.churi_purchase_orders(order_group_id,bangle_type,size,color,ordered_toda,supplier,note,ordered_at)
      values(v_group_id,p_bangle_type,btrim(v_line.size),'',v_line.ordered_toda,btrim(coalesce(p_supplier,'')),coalesce(p_note,''),p_order_date);
  end loop;
  return v_group_id;
end;
$$;
revoke all on function public.create_churi_order_group(text,date,text,text,jsonb) from public,anon;
grant execute on function public.create_churi_order_group(text,date,text,text,jsonb) to authenticated;

create or replace function public.move_churi_workflow_stage(
  p_order_line_id bigint,p_to_stage text,p_from_quantity numeric,p_to_quantity numeric,
  p_wear_quantity numeric,p_to_unit text,p_moved_at date,p_materials jsonb default '[]'::jsonb,p_note text default ''
)
returns bigint language plpgsql security invoker set search_path = '' as $$
declare
  v_line public.churi_work_order_lines%rowtype; v_order public.churi_work_orders%rowtype;
  v_stages text[]:=array['order_received','bought_from_stock','sent_for_coloring','colored_received','received_in_godown','sent_for_designing','finished_received','out_for_delivery'];
  v_index integer; v_from_stage text; v_from_unit text; v_to_unit text; v_from_factor numeric; v_to_factor numeric;
  v_incoming_bangles numeric; v_outgoing_bangles numeric; v_available_bangles numeric; v_expected numeric;
  v_total_loss numeric; v_analytics_loss numeric; v_id bigint;
begin
  if not (select private.is_staff()) then raise exception 'Not a workshop staff member.'; end if;
  select * into v_line from public.churi_work_order_lines where id=p_order_line_id for update;
  if v_line.id is null then raise exception 'Order line not found.'; end if;
  select * into v_order from public.churi_work_orders where id=v_line.order_id;
  if v_order.id is null then raise exception 'Order not found.'; end if;
  if v_order.bangle_precolored then
    v_stages:=array_remove(array_remove(v_stages,'sent_for_coloring'),'colored_received');
  end if;
  v_index:=array_position(v_stages,p_to_stage);
  if v_index is null or v_index<2 then raise exception 'Select the next order stage.'; end if;
  v_from_stage:=v_stages[v_index-1];
  v_from_unit:=case when v_from_stage=v_line.initial_stage then v_line.initial_unit else case v_from_stage
    when 'order_received' then v_line.package_type when 'bought_from_stock' then 'Toda'
    when 'sent_for_coloring' then 'Toda' when 'colored_received' then 'Toda'
    when 'received_in_godown' then 'Katta' when 'sent_for_designing' then 'Katta'
    when 'finished_received' then 'Katta' end end;
  v_to_unit:=case p_to_stage when 'bought_from_stock' then 'Toda' when 'sent_for_coloring' then 'Toda'
    when 'colored_received' then 'Toda' when 'received_in_godown' then 'Katta'
    when 'sent_for_designing' then 'Katta' when 'finished_received' then 'Katta'
    when 'out_for_delivery' then p_to_unit end;
  if v_to_unit not in ('12-Churi Dibbi','Lunchbox','Toda','Katta') then raise exception 'Select a valid quantity unit.'; end if;
  if p_to_stage<>'out_for_delivery' and v_to_unit not in ('Toda','Katta') then raise exception 'This stage has a fixed quantity unit.'; end if;
  v_from_factor:=case v_from_unit when '12-Churi Dibbi' then 12 when 'Lunchbox' then 72 when 'Toda' then 298 when 'Katta' then 164 else 0 end;
  v_to_factor:=case v_to_unit when '12-Churi Dibbi' then 12 when 'Lunchbox' then 72 when 'Toda' then 298 when 'Katta' then 164 else 0 end;
  if v_from_factor=0 or v_to_factor=0 then raise exception 'Order stage has an unsupported unit.'; end if;
  if v_from_stage=v_line.initial_stage then v_incoming_bangles:=v_line.ordered_quantity*v_from_factor;
  else
    select coalesce(sum(to_quantity*case to_unit when '12-Churi Dibbi' then 12 when 'Lunchbox' then 72 when 'Toda' then 298 when 'Katta' then 164 end),0)
      into v_incoming_bangles from public.churi_workflow_movements where order_line_id=p_order_line_id and to_stage=v_from_stage;
  end if;
  select coalesce(sum(from_quantity*case from_unit when '12-Churi Dibbi' then 12 when 'Lunchbox' then 72 when 'Toda' then 298 when 'Katta' then 164 end),0)
    into v_outgoing_bangles from public.churi_workflow_movements where order_line_id=p_order_line_id and from_stage=v_from_stage;
  v_available_bangles:=v_incoming_bangles-v_outgoing_bangles;
  if coalesce(p_from_quantity,0)<=0 or p_from_quantity*v_from_factor>v_available_bangles+0.000001 then raise exception 'Source quantity exceeds the available amount at this stage.'; end if;
  if coalesce(p_wear_quantity,0)<0 or p_wear_quantity>p_from_quantity*v_from_factor then raise exception 'Wear and tear cannot exceed the source bangles used.'; end if;
  if p_to_stage in ('bought_from_stock','sent_for_coloring','colored_received','received_in_godown') and coalesce(p_wear_quantity,0)<>0 then raise exception 'Wear and tear is not recorded at this stage.'; end if;
  if coalesce(p_to_quantity,0)<0 then raise exception 'Quantity moved cannot be negative.'; end if;
  v_expected:=(p_from_quantity*v_from_factor-coalesce(p_wear_quantity,0))/v_to_factor;
  if p_to_stage='bought_from_stock' then
    if p_to_quantity<=0 or p_to_quantity<>trunc(p_to_quantity) then raise exception 'Toda bought from stock must be a whole number.'; end if;
  elsif p_to_stage='out_for_delivery' then
    if p_to_quantity<>ceil(v_expected-0.000001) then raise exception 'Delivery quantity is rounded up to the next whole package.'; end if;
  elsif p_to_quantity>v_expected+0.000001 then raise exception 'Quantity moved cannot exceed the potential output after wear and tear.';
  end if;
  if p_moved_at is null then raise exception 'Choose the movement date.'; end if;
  if p_to_stage='sent_for_designing' and (p_materials is null or jsonb_typeof(p_materials)<>'array') then raise exception 'Designing materials must be a list.'; end if;
  if p_to_stage='sent_for_coloring' and btrim(coalesce(v_line.color,''))='' then raise exception 'Enter the color on the order line before preparing its coloring parcha.'; end if;
  v_total_loss:=greatest(0,p_from_quantity*v_from_factor-p_to_quantity*v_to_factor);
  v_analytics_loss:=case when p_to_stage='received_in_godown' then v_total_loss else 0 end;
  insert into public.churi_workflow_movements(order_line_id,from_stage,to_stage,from_quantity,from_unit,to_quantity,to_unit,wear_quantity,wear_unit,wear_bangles,loss_bangles,moved_at,materials,note)
  values(p_order_line_id,v_from_stage,p_to_stage,p_from_quantity,v_from_unit,p_to_quantity,v_to_unit,0,v_from_unit,
    case when p_to_stage='received_in_godown' then v_analytics_loss else coalesce(p_wear_quantity,0) end,
    case when p_to_stage='received_in_godown' then v_analytics_loss else v_total_loss end,
    p_moved_at,coalesce(p_materials,'[]'::jsonb),coalesce(p_note,'')) returning id into v_id;
  if p_to_stage='sent_for_coloring' then
    insert into public.churi_workflow_parcha_entries(movement_id,order_line_id,size,color,parcha_toda,parcha_date)
    values(v_id,p_order_line_id,v_line.size,btrim(v_line.color),p_to_quantity,p_moved_at);
  end if;
  return v_id;
end;
$$;
revoke all on function public.move_churi_workflow_stage(bigint,text,numeric,numeric,numeric,text,date,jsonb,text) from public,anon;
grant execute on function public.move_churi_workflow_stage(bigint,text,numeric,numeric,numeric,text,date,jsonb,text) to authenticated;


