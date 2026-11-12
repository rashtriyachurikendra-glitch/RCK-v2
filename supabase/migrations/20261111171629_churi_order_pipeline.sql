create table public.churi_work_orders (
  id bigint generated always as identity primary key,
  party_name text not null check (btrim(party_name) <> ''),
  design text not null check (btrim(design) <> ''),
  bangle_type text not null check (bangle_type in ('Panali','Chaupela')),
  order_description text not null default '',
  order_date date not null default current_date,
  created_at timestamptz not null default now()
);

create table public.churi_work_order_lines (
  id bigint generated always as identity primary key,
  order_id bigint not null references public.churi_work_orders(id) on delete cascade,
  size text not null check (btrim(size) <> ''),
  color text not null check (btrim(color) <> ''),
  ordered_toda numeric(18,6) not null check (ordered_toda > 0),
  created_at timestamptz not null default now()
);
create index churi_work_order_lines_order_idx on public.churi_work_order_lines(order_id);

create table public.churi_stage_movements (
  id bigint generated always as identity primary key,
  order_line_id bigint not null references public.churi_work_order_lines(id) on delete cascade,
  from_stage text not null check (from_stage in ('order_received','bought_from_stock','colored','received_in_godown','sent_for_designing','finished_received')),
  to_stage text not null check (to_stage in ('bought_from_stock','colored','received_in_godown','sent_for_designing','finished_received','out_for_delivery')),
  quantity_toda numeric(18,6) not null check (quantity_toda > 0),
  wear_toda numeric(18,6) not null default 0 check (wear_toda >= 0),
  moved_at date not null default current_date,
  materials jsonb not null default '[]'::jsonb check (jsonb_typeof(materials) = 'array'),
  note text not null default '',
  created_at timestamptz not null default now(),
  check (wear_toda <= quantity_toda)
);
create index churi_stage_movements_line_idx on public.churi_stage_movements(order_line_id,created_at);

create table public.churi_advance_stock (
  id bigint generated always as identity primary key,
  bangle_type text not null check (bangle_type in ('Panali','Chaupela')),
  size text not null check (btrim(size) <> ''),
  color text not null check (btrim(color) <> ''),
  quantity numeric(18,6) not null check (quantity > 0),
  unit text not null check (unit in ('Toda','Katta')),
  received_date date not null default current_date,
  note text not null default '',
  created_at timestamptz not null default now()
);
create index churi_advance_stock_variant_idx on public.churi_advance_stock(bangle_type,lower(size),lower(color));

do $$ declare t text; begin
  foreach t in array array['churi_work_orders','churi_work_order_lines','churi_stage_movements','churi_advance_stock'] loop
    execute format('alter table public.%I enable row level security',t);
    execute format('alter table public.%I force row level security',t);
    execute format('create policy %I on public.%I for all to authenticated using ((select private.is_staff())) with check ((select private.is_staff()))',t||'_staff',t);
  end loop;
end $$;
grant select,insert,update,delete on public.churi_work_orders,public.churi_work_order_lines,public.churi_stage_movements,public.churi_advance_stock to authenticated;
grant usage,select on sequence public.churi_work_orders_id_seq,public.churi_work_order_lines_id_seq,public.churi_stage_movements_id_seq,public.churi_advance_stock_id_seq to authenticated;

create function public.create_churi_work_order(
  p_party_name text,p_design text,p_bangle_type text,p_order_description text,p_order_date date,p_lines jsonb
)
returns bigint language plpgsql security invoker set search_path = '' as $$
declare v_order_id bigint; v_line record;
begin
  if not (select private.is_staff()) then raise exception 'Not a workshop staff member.'; end if;
  if btrim(coalesce(p_party_name,''))='' or btrim(coalesce(p_design,''))='' then raise exception 'Enter the party name and design.'; end if;
  if p_bangle_type not in ('Panali','Chaupela') then raise exception 'Select Panali or Chaupela.'; end if;
  if p_order_date is null then raise exception 'Choose the order date.'; end if;
  if jsonb_typeof(p_lines)<>'array' or jsonb_array_length(p_lines)=0 then raise exception 'Add at least one size and colour combination.'; end if;
  if exists(select 1 from jsonb_to_recordset(p_lines) as x(size text,color text,ordered_toda numeric) where btrim(coalesce(x.size,''))='' or btrim(coalesce(x.color,''))='' or coalesce(x.ordered_toda,0)<=0) then raise exception 'Every size and colour combination needs a positive Toda quantity.'; end if;
  if (select count(*) from jsonb_to_recordset(p_lines) as x(size text,color text,ordered_toda numeric)) <>
     (select count(distinct lower(btrim(x.size))||'|'||lower(btrim(x.color))) from jsonb_to_recordset(p_lines) as x(size text,color text,ordered_toda numeric))
     then raise exception 'A size and colour combination can only appear once per order.'; end if;
  insert into public.churi_work_orders(party_name,design,bangle_type,order_description,order_date)
    values(btrim(p_party_name),btrim(p_design),p_bangle_type,coalesce(p_order_description,''),p_order_date) returning id into v_order_id;
  for v_line in select * from jsonb_to_recordset(p_lines) as x(size text,color text,ordered_toda numeric) loop
    insert into public.churi_work_order_lines(order_id,size,color,ordered_toda) values(v_order_id,btrim(v_line.size),btrim(v_line.color),v_line.ordered_toda);
  end loop;
  return v_order_id;
end;
$$;

create function public.move_churi_order_stage(
  p_order_line_id bigint,p_to_stage text,p_quantity_toda numeric,p_wear_toda numeric,p_moved_at date,p_materials jsonb default '[]'::jsonb,p_note text default ''
)
returns bigint language plpgsql security invoker set search_path = '' as $$
declare
  v_line public.churi_work_order_lines%rowtype;
  v_stages text[] := array['order_received','bought_from_stock','colored','received_in_godown','sent_for_designing','finished_received','out_for_delivery'];
  v_target_index integer; v_from_stage text; v_available numeric; v_incoming numeric; v_outgoing numeric; v_id bigint;
begin
  if not (select private.is_staff()) then raise exception 'Not a workshop staff member.'; end if;
  select * into v_line from public.churi_work_order_lines where id=p_order_line_id for update;
  if v_line.id is null then raise exception 'Order line not found.'; end if;
  v_target_index:=array_position(v_stages,p_to_stage);
  if v_target_index is null or v_target_index<2 then raise exception 'Select the next order stage.'; end if;
  v_from_stage:=v_stages[v_target_index-1];
  select coalesce(sum(quantity_toda-wear_toda),0) into v_incoming from public.churi_stage_movements where order_line_id=p_order_line_id and to_stage=v_from_stage;
  select coalesce(sum(quantity_toda),0) into v_outgoing from public.churi_stage_movements where order_line_id=p_order_line_id and from_stage=v_from_stage;
  v_available:=case when v_from_stage='order_received' then v_line.ordered_toda else v_incoming end-v_outgoing;
  if coalesce(p_quantity_toda,0)<=0 or p_quantity_toda>v_available+0.000000001 then raise exception 'Move quantity must be positive and cannot exceed available Toda at this stage.'; end if;
  if coalesce(p_wear_toda,0)<0 or p_wear_toda>p_quantity_toda then raise exception 'Wear and tear must be between zero and the moved quantity.'; end if;
  if p_moved_at is null then raise exception 'Choose the movement date.'; end if;
  if p_to_stage='sent_for_designing' and (p_materials is null or jsonb_typeof(p_materials)<>'array') then raise exception 'Designing materials must be a list.'; end if;
  insert into public.churi_stage_movements(order_line_id,from_stage,to_stage,quantity_toda,wear_toda,moved_at,materials,note)
  values(p_order_line_id,v_from_stage,p_to_stage,p_quantity_toda,coalesce(p_wear_toda,0),p_moved_at,coalesce(p_materials,'[]'::jsonb),coalesce(p_note,'')) returning id into v_id;
  return v_id;
end;
$$;

create function public.add_churi_advance_stock(
  p_bangle_type text,p_size text,p_color text,p_quantity numeric,p_unit text,p_received_date date,p_note text default ''
)
returns bigint language plpgsql security invoker set search_path = '' as $$
declare v_id bigint;
begin
  if not (select private.is_staff()) then raise exception 'Not a workshop staff member.'; end if;
  if p_bangle_type not in ('Panali','Chaupela') or btrim(coalesce(p_size,''))='' or btrim(coalesce(p_color,''))='' then raise exception 'Enter the Churi type, size, and colour.'; end if;
  if coalesce(p_quantity,0)<=0 or p_unit not in ('Toda','Katta') then raise exception 'Enter a positive quantity and valid unit.'; end if;
  if p_received_date is null then raise exception 'Choose the stock date.'; end if;
  insert into public.churi_advance_stock(bangle_type,size,color,quantity,unit,received_date,note) values(p_bangle_type,btrim(p_size),btrim(p_color),p_quantity,p_unit,p_received_date,coalesce(p_note,'')) returning id into v_id;
  return v_id;
end;
$$;

revoke all on function public.create_churi_work_order(text,text,text,text,date,jsonb) from public,anon;
revoke all on function public.move_churi_order_stage(bigint,text,numeric,numeric,date,jsonb,text) from public,anon;
revoke all on function public.add_churi_advance_stock(text,text,text,numeric,text,date,text) from public,anon;
grant execute on function public.create_churi_work_order(text,text,text,text,date,jsonb) to authenticated;
grant execute on function public.move_churi_order_stage(bigint,text,numeric,numeric,date,jsonb,text) to authenticated;
grant execute on function public.add_churi_advance_stock(text,text,text,numeric,text,date,text) to authenticated;
