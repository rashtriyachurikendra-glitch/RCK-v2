alter table public.churi_work_orders
  add column order_kind text not null default 'party' check (order_kind in ('party','stock')),
  add column stock_target text check (stock_target in ('colored_toda','converted_katta','finished_product'));
alter table public.churi_work_orders alter column party_name drop not null;
alter table public.churi_work_orders alter column design drop not null;
alter table public.churi_work_orders drop constraint churi_work_orders_party_name_check;
alter table public.churi_work_orders drop constraint churi_work_orders_design_check;
alter table public.churi_work_orders add constraint churi_work_orders_kind_fields_check check (
  (order_kind='party' and btrim(coalesce(party_name,''))<>'' and btrim(coalesce(design,''))<>'' and stock_target is null)
  or (order_kind='stock' and party_name is null and stock_target is not null
    and ((stock_target='finished_product' and design_id is not null) or (stock_target<>'finished_product' and design_id is null)))
);

alter table public.churi_work_order_lines
  add column initial_stage text not null default 'order_received',
  add column initial_unit text not null default '12-Churi Dibbi';
alter table public.churi_work_order_lines drop constraint churi_work_order_lines_package_type_check;
alter table public.churi_work_order_lines add constraint churi_work_order_lines_package_type_check
  check (package_type in ('12-Churi Dibbi','Lunchbox','Toda','Katta'));
alter table public.churi_work_order_lines add constraint churi_work_order_lines_initial_stage_check
  check (initial_stage in ('order_received','colored_received','received_in_godown','finished_received'));
alter table public.churi_work_order_lines add constraint churi_work_order_lines_initial_unit_check
  check (initial_unit in ('12-Churi Dibbi','Lunchbox','Toda','Katta'));
update public.churi_work_order_lines set initial_unit=package_type where initial_stage='order_received';
create function public.set_churi_work_order_initial_unit()
returns trigger language plpgsql set search_path = '' as $$
begin
  if new.initial_stage='order_received' then new.initial_unit:=new.package_type; end if;
  return new;
end;
$$;
create trigger churi_work_order_initial_unit_before_insert
  before insert on public.churi_work_order_lines for each row execute function public.set_churi_work_order_initial_unit();

create table public.churi_finished_stock (
  id bigint generated always as identity primary key,
  bangle_type text not null check (bangle_type in ('Panali','Chaupela')),
  design_id bigint references public.designs(id) on delete set null,
  design_name text not null check (btrim(design_name)<>''),
  size text not null check (btrim(size)<>''),
  color text not null check (btrim(color)<>''),
  quantity numeric(18,6) not null check (quantity>0),
  unit text not null check (unit in ('12-Churi Dibbi','Lunchbox')),
  received_date date not null default current_date,
  note text not null default '',
  created_at timestamptz not null default now()
);
create unique index churi_finished_stock_variant_idx on public.churi_finished_stock
  (bangle_type,lower(design_name),lower(size),lower(color),unit);

create table public.churi_stock_transfers (
  id bigint generated always as identity primary key,
  order_line_id bigint not null references public.churi_work_order_lines(id) on delete cascade,
  source_stage text not null check (source_stage in ('colored_received','received_in_godown','finished_received')),
  source_quantity numeric(18,6) not null check (source_quantity>0),
  source_unit text not null check (source_unit in ('12-Churi Dibbi','Lunchbox','Toda','Katta')),
  inventory_quantity numeric(18,6) not null check (inventory_quantity>0),
  inventory_unit text not null check (inventory_unit in ('Toda','Katta','12-Churi Dibbi','Lunchbox')),
  moved_at date not null default current_date,
  note text not null default '',
  created_at timestamptz not null default now()
);
create index churi_stock_transfers_line_stage_idx on public.churi_stock_transfers(order_line_id,source_stage);

alter table public.churi_finished_stock enable row level security;
alter table public.churi_finished_stock force row level security;
create policy churi_finished_stock_staff on public.churi_finished_stock for all to authenticated
  using ((select private.is_staff())) with check ((select private.is_staff()));
grant select,insert,update,delete on public.churi_finished_stock to authenticated;
grant usage,select on sequence public.churi_finished_stock_id_seq to authenticated;

alter table public.churi_stock_transfers enable row level security;
alter table public.churi_stock_transfers force row level security;
create policy churi_stock_transfers_staff on public.churi_stock_transfers for all to authenticated
  using ((select private.is_staff())) with check ((select private.is_staff()));
grant select,insert,update,delete on public.churi_stock_transfers to authenticated;
grant usage,select on sequence public.churi_stock_transfers_id_seq to authenticated;

create function public.create_churi_stock_order(
  p_stock_target text,p_bangle_type text,p_design_id bigint,p_order_date date,p_note text,p_lines jsonb
)
returns bigint language plpgsql security invoker set search_path = '' as $$
declare v_order_id bigint;v_design public.designs%rowtype;v_line record;v_stage text;v_unit text;v_factor numeric;
begin
  if not (select private.is_staff()) then raise exception 'Not a workshop staff member.'; end if;
  if p_stock_target not in ('colored_toda','converted_katta','finished_product') then raise exception 'Choose what stock this batch will produce.'; end if;
  if p_bangle_type not in ('Panali','Chaupela') then raise exception 'Choose Panali or Chaupela.'; end if;
  if p_order_date is null then raise exception 'Choose the batch date.'; end if;
  if p_stock_target='finished_product' then
    select * into v_design from public.designs where id=p_design_id;
    if v_design.id is null then raise exception 'Choose a saved design for finished stock.'; end if;
  elsif p_design_id is not null then raise exception 'A design is only needed for finished stock.';
  end if;
  if jsonb_typeof(p_lines)<>'array' or jsonb_array_length(p_lines)=0 then raise exception 'Add at least one color and size.'; end if;
  if exists(select 1 from jsonb_to_recordset(p_lines) as x(size text,color text,quantity numeric,unit text)
    where btrim(coalesce(x.size,''))='' or btrim(coalesce(x.color,''))='' or coalesce(x.quantity,0)<=0) then raise exception 'Each row needs a color, size, and positive quantity.'; end if;
  if p_stock_target='colored_toda' and exists(select 1 from jsonb_to_recordset(p_lines) as x(size text,color text,quantity numeric,unit text) where x.unit<>'Toda') then raise exception 'Colored Churi stock is entered in Toda.'; end if;
  if p_stock_target='converted_katta' and exists(select 1 from jsonb_to_recordset(p_lines) as x(size text,color text,quantity numeric,unit text) where x.unit<>'Katta') then raise exception 'Converted stock is entered in Katta.'; end if;
  if p_stock_target='finished_product' and exists(select 1 from jsonb_to_recordset(p_lines) as x(size text,color text,quantity numeric,unit text) where x.unit not in ('12-Churi Dibbi','Lunchbox')) then raise exception 'Finished stock must use Dibbi or Lunchbox.'; end if;
  if (select count(*) from jsonb_to_recordset(p_lines) as x(size text,color text,quantity numeric,unit text)) <>
     (select count(distinct lower(btrim(x.size))||'|'||lower(btrim(x.color))||'|'||x.unit) from jsonb_to_recordset(p_lines) as x(size text,color text,quantity numeric,unit text)) then raise exception 'Each color, size, and unit combination can appear only once.'; end if;
  v_stage:=case p_stock_target when 'colored_toda' then 'colored_received' when 'converted_katta' then 'received_in_godown' else 'finished_received' end;
  insert into public.churi_work_orders(order_kind,stock_target,party_name,design,design_id,bangle_type,order_description,order_date)
    values('stock',p_stock_target,null,case when p_stock_target='finished_product' then v_design.name else null end,p_design_id,p_bangle_type,coalesce(p_note,''),p_order_date)
    returning id into v_order_id;
  for v_line in select * from jsonb_to_recordset(p_lines) as x(size text,color text,quantity numeric,unit text) loop
    v_unit:=v_line.unit;
    v_factor:=case v_unit when '12-Churi Dibbi' then 12 when 'Lunchbox' then 72 when 'Toda' then 298 when 'Katta' then 164 end;
    insert into public.churi_work_order_lines(order_id,size,color,ordered_toda,ordered_quantity,package_type,initial_stage,initial_unit)
      values(v_order_id,btrim(v_line.size),btrim(v_line.color),v_line.quantity*v_factor/298,v_line.quantity,v_unit,v_stage,v_unit);
  end loop;
  return v_order_id;
end;
$$;
revoke all on function public.create_churi_stock_order(text,text,bigint,date,text,jsonb) from public,anon;
grant execute on function public.create_churi_stock_order(text,text,bigint,date,text,jsonb) to authenticated;

create function public.transfer_churi_work_order_stock(
  p_order_line_id bigint,p_source_stage text,p_inventory_quantity numeric,p_inventory_unit text,p_moved_at date,p_note text default ''
)
returns bigint language plpgsql security invoker set search_path = '' as $$
declare
  v_line public.churi_work_order_lines%rowtype;v_order public.churi_work_orders%rowtype;v_design_name text;
  v_source_unit text;v_source_factor numeric;v_inventory_factor numeric;v_source_quantity numeric;
  v_initial_bangles numeric:=0;v_incoming_bangles numeric:=0;v_outgoing_bangles numeric:=0;v_transferred_bangles numeric:=0;v_available numeric;v_id bigint;
begin
  if not (select private.is_staff()) then raise exception 'Not a workshop staff member.'; end if;
  select * into v_line from public.churi_work_order_lines where id=p_order_line_id for update;
  if v_line.id is null then raise exception 'Order line not found.'; end if;
  select * into v_order from public.churi_work_orders where id=v_line.order_id;
  if p_source_stage not in ('colored_received','received_in_godown','finished_received') then raise exception 'Stock can only be added from a received stage.'; end if;
  v_source_unit:=case when v_line.initial_stage=p_source_stage then v_line.initial_unit else case p_source_stage when 'colored_received' then 'Toda' when 'received_in_godown' then 'Katta' when 'finished_received' then 'Katta' end end;
  v_source_factor:=case v_source_unit when '12-Churi Dibbi' then 12 when 'Lunchbox' then 72 when 'Toda' then 298 when 'Katta' then 164 end;
  v_inventory_factor:=case p_inventory_unit when '12-Churi Dibbi' then 12 when 'Lunchbox' then 72 when 'Toda' then 298 when 'Katta' then 164 end;
  if p_source_stage='colored_received' and p_inventory_unit<>'Toda' then raise exception 'Colored Churi is stored in Toda.'; end if;
  if p_source_stage='received_in_godown' and p_inventory_unit<>'Katta' then raise exception 'Converted Churi is stored in Katta.'; end if;
  if p_source_stage='finished_received' and p_inventory_unit not in ('Katta','12-Churi Dibbi','Lunchbox') then raise exception 'Finished stock must be stored as Katta, Dibbi, or Lunchbox.'; end if;
  if v_source_unit in ('12-Churi Dibbi','Lunchbox') and p_inventory_unit<>v_source_unit then raise exception 'Finished batch package unit must match the received package unit.'; end if;
  if v_source_factor is null or v_inventory_factor is null or p_inventory_quantity is null or p_inventory_quantity<=0 then raise exception 'Enter a positive stock quantity and valid unit.'; end if;
  if p_inventory_unit in ('Toda','Katta','12-Churi Dibbi','Lunchbox') and p_inventory_quantity<>trunc(p_inventory_quantity) then raise exception 'Stock quantity must be a whole Toda, Katta, Dibbi, or Lunchbox.'; end if;
  if p_moved_at is null then raise exception 'Choose the inventory date.'; end if;
  v_source_quantity:=p_inventory_quantity*v_inventory_factor/v_source_factor;
  if v_line.initial_stage=p_source_stage then v_initial_bangles:=v_line.ordered_quantity*v_source_factor; end if;
  select coalesce(sum(m.to_quantity*case m.to_unit when '12-Churi Dibbi' then 12 when 'Lunchbox' then 72 when 'Toda' then 298 when 'Katta' then 164 end),0)
    into v_incoming_bangles from public.churi_workflow_movements m where m.order_line_id=p_order_line_id and m.to_stage=p_source_stage;
  select coalesce(sum(m.from_quantity*case m.from_unit when '12-Churi Dibbi' then 12 when 'Lunchbox' then 72 when 'Toda' then 298 when 'Katta' then 164 end),0)
    into v_outgoing_bangles from public.churi_workflow_movements m where m.order_line_id=p_order_line_id and m.from_stage=p_source_stage;
  select coalesce(sum(t.source_quantity*case t.source_unit when '12-Churi Dibbi' then 12 when 'Lunchbox' then 72 when 'Toda' then 298 when 'Katta' then 164 end),0)
    into v_transferred_bangles from public.churi_stock_transfers t where t.order_line_id=p_order_line_id and t.source_stage=p_source_stage;
  v_available:=v_initial_bangles+v_incoming_bangles-v_outgoing_bangles-v_transferred_bangles;
  if v_source_quantity*v_source_factor>v_available+0.000001 then raise exception 'Stock transfer exceeds the available quantity at this stage.'; end if;
  if p_inventory_unit in ('Toda','Katta') then
    insert into public.churi_advance_stock(bangle_type,size,color,quantity,unit,received_date,note)
    values(v_order.bangle_type,v_line.size,v_line.color,p_inventory_quantity,p_inventory_unit,p_moved_at,coalesce(p_note,''));
  elsif p_inventory_unit in ('12-Churi Dibbi','Lunchbox') then
    if v_order.design_id is null then raise exception 'Choose a saved design before adding finished goods to inventory.'; end if;
    select name into v_design_name from public.designs where id=v_order.design_id;
    insert into public.churi_finished_stock(bangle_type,design_id,design_name,size,color,quantity,unit,received_date,note)
    values(v_order.bangle_type,v_order.design_id,v_design_name,v_line.size,v_line.color,p_inventory_quantity,p_inventory_unit,p_moved_at,coalesce(p_note,''))
    on conflict (bangle_type,lower(design_name),lower(size),lower(color),unit)
    do update set quantity=public.churi_finished_stock.quantity+excluded.quantity,received_date=excluded.received_date,note=excluded.note;
  end if;
  insert into public.churi_stock_transfers(order_line_id,source_stage,source_quantity,source_unit,inventory_quantity,inventory_unit,moved_at,note)
  values(p_order_line_id,p_source_stage,v_source_quantity,v_source_unit,p_inventory_quantity,p_inventory_unit,p_moved_at,coalesce(p_note,'')) returning id into v_id;
  return v_id;
end;
$$;
revoke all on function public.transfer_churi_work_order_stock(bigint,text,numeric,text,date,text) from public,anon;
grant execute on function public.transfer_churi_work_order_stock(bigint,text,numeric,text,date,text) to authenticated;

create or replace function public.clear_workshop_orders_and_inventory()
returns void language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null or not exists (select 1 from public.staff where user_id=auth.uid() and role='owner') then
    raise exception 'Only the workshop owner can clear orders and inventory.';
  end if;
  delete from public.churi_work_orders where true;
  delete from public.churi_order_groups where true;
  delete from public.churi_purchase_orders where true;
  delete from public.coloring_batches where true;
  delete from public.churi_advance_stock where true;
  delete from public.churi_finished_stock where true;
  delete from public.inventory_transactions where true;
  delete from public.inventory_sheet_batches where true;
  delete from public.inventory_rhinestone_items where true;
end;
$$;
revoke all on function public.clear_workshop_orders_and_inventory() from public,anon;
grant execute on function public.clear_workshop_orders_and_inventory() to authenticated;
