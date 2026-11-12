alter table public.churi_work_order_lines drop constraint churi_work_order_lines_color_check;
alter table public.churi_stock_transfers add column color text not null default '';

create table public.churi_stock_color_parcha (
  id bigint generated always as identity primary key,
  order_line_id bigint not null references public.churi_work_order_lines(id) on delete cascade,
  color text not null check (btrim(color)<>''),
  parcha_toda numeric(18,6) not null check (parcha_toda>0 and parcha_toda=trunc(parcha_toda)),
  parcha_date date not null default current_date,
  note text not null default '',
  created_at timestamptz not null default now()
);
create index churi_stock_color_parcha_line_idx on public.churi_stock_color_parcha(order_line_id,lower(color));

create table public.churi_stock_color_receipts (
  id bigint generated always as identity primary key,
  order_line_id bigint not null references public.churi_work_order_lines(id) on delete cascade,
  color text not null check (btrim(color)<>''),
  received_toda numeric(18,6) not null check (received_toda>0 and received_toda=trunc(received_toda)),
  received_date date not null default current_date,
  note text not null default '',
  created_at timestamptz not null default now()
);
create index churi_stock_color_receipts_line_idx on public.churi_stock_color_receipts(order_line_id,lower(color));

alter table public.churi_stock_color_parcha enable row level security;
alter table public.churi_stock_color_parcha force row level security;
create policy churi_stock_color_parcha_staff on public.churi_stock_color_parcha for all to authenticated
  using ((select private.is_staff())) with check ((select private.is_staff()));
grant select,insert,update,delete on public.churi_stock_color_parcha to authenticated;
grant usage,select on sequence public.churi_stock_color_parcha_id_seq to authenticated;

alter table public.churi_stock_color_receipts enable row level security;
alter table public.churi_stock_color_receipts force row level security;
create policy churi_stock_color_receipts_staff on public.churi_stock_color_receipts for all to authenticated
  using ((select private.is_staff())) with check ((select private.is_staff()));
grant select,insert,update,delete on public.churi_stock_color_receipts to authenticated;
grant usage,select on sequence public.churi_stock_color_receipts_id_seq to authenticated;

create or replace function public.create_churi_stock_order(
  p_stock_target text,p_bangle_type text,p_design_id bigint,p_order_date date,p_note text,p_lines jsonb
)
returns bigint language plpgsql security invoker set search_path = '' as $$
declare v_order_id bigint;v_design public.designs%rowtype;v_line record;v_stage text;v_unit text;v_factor numeric;v_color text;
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
  if jsonb_typeof(p_lines)<>'array' or jsonb_array_length(p_lines)=0 then raise exception 'Add at least one size and quantity.'; end if;
  if exists(select 1 from jsonb_to_recordset(p_lines) as x(size text,color text,quantity numeric,unit text)
    where btrim(coalesce(x.size,''))='' or coalesce(x.quantity,0)<=0
      or (p_stock_target<>'colored_toda' and btrim(coalesce(x.color,''))='')) then raise exception 'Every size needs a positive quantity; add color for Katta or finished stock.'; end if;
  if p_stock_target='colored_toda' and exists(select 1 from jsonb_to_recordset(p_lines) as x(size text,color text,quantity numeric,unit text) where x.unit<>'Toda' or x.quantity<>trunc(x.quantity)) then raise exception 'Toda ordered from stock must be entered as a whole quantity.'; end if;
  if p_stock_target='converted_katta' and exists(select 1 from jsonb_to_recordset(p_lines) as x(size text,color text,quantity numeric,unit text) where x.unit<>'Katta' or x.quantity<>trunc(x.quantity)) then raise exception 'Converted stock must be entered in whole Katta.'; end if;
  if p_stock_target='finished_product' and exists(select 1 from jsonb_to_recordset(p_lines) as x(size text,color text,quantity numeric,unit text) where x.unit not in ('12-Churi Dibbi','Lunchbox')) then raise exception 'Finished stock must use Dibbi or Lunchbox.'; end if;
  if (select count(*) from jsonb_to_recordset(p_lines) as x(size text,color text,quantity numeric,unit text)) <>
     (select count(distinct lower(btrim(x.size))||'|'||lower(btrim(x.color))||'|'||x.unit) from jsonb_to_recordset(p_lines) as x(size text,color text,quantity numeric,unit text)) then raise exception 'Each color, size, and unit combination can appear only once.'; end if;
  v_stage:=case p_stock_target when 'colored_toda' then 'bought_from_stock' when 'converted_katta' then 'received_in_godown' else 'finished_received' end;
  insert into public.churi_work_orders(order_kind,stock_target,party_name,design,design_id,bangle_type,order_description,order_date)
    values('stock',p_stock_target,null,case when p_stock_target='finished_product' then v_design.name else null end,p_design_id,p_bangle_type,coalesce(p_note,''),p_order_date)
    returning id into v_order_id;
  for v_line in select * from jsonb_to_recordset(p_lines) as x(size text,color text,quantity numeric,unit text) loop
    v_unit:=v_line.unit;v_color:=case when p_stock_target='colored_toda' then '' else btrim(v_line.color) end;
    v_factor:=case v_unit when '12-Churi Dibbi' then 12 when 'Lunchbox' then 72 when 'Toda' then 298 when 'Katta' then 164 end;
    insert into public.churi_work_order_lines(order_id,size,color,ordered_toda,ordered_quantity,package_type,initial_stage,initial_unit)
      values(v_order_id,btrim(v_line.size),v_color,v_line.quantity*v_factor/298,v_line.quantity,v_unit,v_stage,v_unit);
  end loop;
  return v_order_id;
end;
$$;
revoke all on function public.create_churi_stock_order(text,text,bigint,date,text,jsonb) from public,anon;
grant execute on function public.create_churi_stock_order(text,text,bigint,date,text,jsonb) to authenticated;

create function public.record_churi_stock_color_parcha(
  p_order_line_id bigint,p_color text,p_parcha_toda numeric,p_parcha_date date,p_note text default ''
)
returns bigint language plpgsql security invoker set search_path = '' as $$
declare v_line public.churi_work_order_lines%rowtype;v_order public.churi_work_orders%rowtype;v_sent numeric;v_assigned numeric;v_id bigint;
begin
  if not (select private.is_staff()) then raise exception 'Not a workshop staff member.'; end if;
  select * into v_line from public.churi_work_order_lines where id=p_order_line_id for update;
  select * into v_order from public.churi_work_orders where id=v_line.order_id;
  if v_line.id is null or v_order.order_kind<>'stock' or v_order.stock_target<>'colored_toda' then raise exception 'Select a stock Toda order line.'; end if;
  if btrim(coalesce(p_color,''))='' or p_parcha_date is null then raise exception 'Enter a color and parcha date.'; end if;
  if coalesce(p_parcha_toda,0)<=0 or p_parcha_toda<>trunc(p_parcha_toda) then raise exception 'Parcha quantity must be a positive whole Toda amount.'; end if;
  select coalesce(sum(m.to_quantity) filter(where m.to_stage='sent_for_coloring'),0)-coalesce(sum(m.from_quantity) filter(where m.from_stage='sent_for_coloring'),0)
    into v_sent from public.churi_workflow_movements m where m.order_line_id=p_order_line_id and (m.to_stage='sent_for_coloring' or m.from_stage='sent_for_coloring');
  select coalesce(sum(parcha_toda),0) into v_assigned from public.churi_stock_color_parcha where order_line_id=p_order_line_id;
  if p_parcha_toda>v_sent-v_assigned+0.000001 then raise exception 'Parcha Toda cannot exceed the unassigned quantity sent to coloring.'; end if;
  insert into public.churi_stock_color_parcha(order_line_id,color,parcha_toda,parcha_date,note)
  values(p_order_line_id,btrim(p_color),p_parcha_toda,p_parcha_date,coalesce(p_note,'')) returning id into v_id;
  return v_id;
end;
$$;
revoke all on function public.record_churi_stock_color_parcha(bigint,text,numeric,date,text) from public,anon;
grant execute on function public.record_churi_stock_color_parcha(bigint,text,numeric,date,text) to authenticated;

create function public.receive_churi_stock_color(
  p_order_line_id bigint,p_color text,p_received_toda numeric,p_received_date date,p_note text default ''
)
returns bigint language plpgsql security invoker set search_path = '' as $$
declare v_line public.churi_work_order_lines%rowtype;v_order public.churi_work_orders%rowtype;v_parcha numeric;v_returned numeric;v_sent numeric;v_id bigint;
begin
  if not (select private.is_staff()) then raise exception 'Not a workshop staff member.'; end if;
  select * into v_line from public.churi_work_order_lines where id=p_order_line_id for update;
  select * into v_order from public.churi_work_orders where id=v_line.order_id;
  if v_line.id is null or v_order.order_kind<>'stock' or v_order.stock_target<>'colored_toda' then raise exception 'Select a stock Toda order line.'; end if;
  if btrim(coalesce(p_color,''))='' or p_received_date is null then raise exception 'Enter a color and received date.'; end if;
  if coalesce(p_received_toda,0)<=0 or p_received_toda<>trunc(p_received_toda) then raise exception 'Received quantity must be a positive whole Toda amount.'; end if;
  select coalesce(sum(parcha_toda),0) into v_parcha from public.churi_stock_color_parcha where order_line_id=p_order_line_id and lower(color)=lower(btrim(p_color));
  select coalesce(sum(received_toda),0) into v_returned from public.churi_stock_color_receipts where order_line_id=p_order_line_id and lower(color)=lower(btrim(p_color));
  if p_received_toda>v_parcha-v_returned+0.000001 then raise exception 'Received Toda cannot exceed the remaining parcha quantity for this color.'; end if;
  select coalesce(sum(m.to_quantity) filter(where m.to_stage='sent_for_coloring'),0)-coalesce(sum(m.from_quantity) filter(where m.from_stage='sent_for_coloring'),0)
    into v_sent from public.churi_workflow_movements m where m.order_line_id=p_order_line_id and (m.to_stage='sent_for_coloring' or m.from_stage='sent_for_coloring');
  if p_received_toda>v_sent+0.000001 then raise exception 'Received quantity cannot exceed what is still at the coloring plant.'; end if;
  insert into public.churi_stock_color_receipts(order_line_id,color,received_toda,received_date,note)
  values(p_order_line_id,btrim(p_color),p_received_toda,p_received_date,coalesce(p_note,''));
  insert into public.churi_workflow_movements(order_line_id,from_stage,to_stage,from_quantity,from_unit,to_quantity,to_unit,wear_quantity,wear_unit,wear_bangles,loss_bangles,moved_at,materials,note)
  values(p_order_line_id,'sent_for_coloring','colored_received',p_received_toda,'Toda',p_received_toda,'Toda',0,'Toda',0,0,p_received_date,'[]'::jsonb,coalesce(p_note,'')) returning id into v_id;
  return v_id;
end;
$$;
revoke all on function public.receive_churi_stock_color(bigint,text,numeric,date,text) from public,anon;
grant execute on function public.receive_churi_stock_color(bigint,text,numeric,date,text) to authenticated;

create function public.transfer_churi_colored_stock_by_color(
  p_order_line_id bigint,p_color text,p_inventory_quantity numeric,p_moved_at date,p_note text default ''
)
returns bigint language plpgsql security invoker set search_path = '' as $$
declare v_line public.churi_work_order_lines%rowtype;v_order public.churi_work_orders%rowtype;v_received numeric;v_transferred numeric;v_id bigint;
begin
  if not (select private.is_staff()) then raise exception 'Not a workshop staff member.'; end if;
  select * into v_line from public.churi_work_order_lines where id=p_order_line_id for update;
  select * into v_order from public.churi_work_orders where id=v_line.order_id;
  if v_line.id is null or v_order.order_kind<>'stock' or v_order.stock_target<>'colored_toda' then raise exception 'Select a stock Toda order line.'; end if;
  if btrim(coalesce(p_color,''))='' then raise exception 'Choose the parcha color for this stock transfer.'; end if;
  if coalesce(p_inventory_quantity,0)<=0 or p_inventory_quantity<>trunc(p_inventory_quantity) then raise exception 'Colored Toda added to stock must be a positive whole amount.'; end if;
  if p_moved_at is null then raise exception 'Choose the inventory date.'; end if;
  select coalesce(sum(received_toda),0) into v_received from public.churi_stock_color_receipts where order_line_id=p_order_line_id and lower(color)=lower(btrim(p_color));
  select coalesce(sum(inventory_quantity),0) into v_transferred from public.churi_stock_transfers where order_line_id=p_order_line_id and source_stage='colored_received' and lower(color)=lower(btrim(p_color));
  if p_inventory_quantity>v_received-v_transferred+0.000001 then raise exception 'Transfer Toda cannot exceed the colored quantity received for this color.'; end if;
  insert into public.churi_advance_stock(bangle_type,size,color,quantity,unit,received_date,note)
  values(v_order.bangle_type,v_line.size,btrim(p_color),p_inventory_quantity,'Toda',p_moved_at,coalesce(p_note,''));
  insert into public.churi_stock_transfers(order_line_id,source_stage,source_quantity,source_unit,inventory_quantity,inventory_unit,moved_at,note,color)
  values(p_order_line_id,'colored_received',p_inventory_quantity,'Toda',p_inventory_quantity,'Toda',p_moved_at,coalesce(p_note,''),btrim(p_color)) returning id into v_id;
  return v_id;
end;
$$;
revoke all on function public.transfer_churi_colored_stock_by_color(bigint,text,numeric,date,text) from public,anon;
grant execute on function public.transfer_churi_colored_stock_by_color(bigint,text,numeric,date,text) to authenticated;
