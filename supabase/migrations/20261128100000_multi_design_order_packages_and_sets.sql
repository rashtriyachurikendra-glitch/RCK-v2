-- Normalize a customer order into design-specific production lines and reusable
-- package recipes. Existing order and movement rows keep their original units.

create table if not exists public.churi_work_order_packages (
  id bigint generated always as identity primary key,
  order_id bigint not null references public.churi_work_orders(id) on delete cascade,
  recipe_key text not null,
  package_type text not null check (package_type in ('Lunchbox','Set')),
  design_id bigint references public.designs(id) on delete set null,
  size text,
  quantity numeric(18,6) not null check (quantity > 0),
  bangles_per_package numeric(18,6) not null check (bangles_per_package in (12,72)),
  unit_price_snapshot numeric(18,4) not null default 0 check (unit_price_snapshot >= 0),
  line_total_snapshot numeric(18,4) not null default 0 check (line_total_snapshot >= 0),
  created_at timestamptz not null default now(),
  unique(order_id, recipe_key),
  check ((package_type='Lunchbox' and design_id is not null and bangles_per_package=72)
      or (package_type='Set' and design_id is null and btrim(coalesce(size,''))<>'' and bangles_per_package=12))
);

alter table public.churi_work_order_lines
  add column if not exists design_id bigint references public.designs(id) on delete set null,
  add column if not exists design_name_snapshot text,
  add column if not exists bangle_type text references public.churi_bangle_types(name) on update cascade on delete restrict,
  add column if not exists package_id bigint references public.churi_work_order_packages(id) on delete cascade,
  add column if not exists component_bangles_per_package numeric(18,6) not null default 0 check (component_bangles_per_package >= 0);

update public.churi_work_order_lines l
set design_id=o.design_id,
    design_name_snapshot=coalesce(d.name,o.design),
    bangle_type=coalesce(d.bangle_type,o.bangle_type),
    component_bangles_per_package=case l.package_type when '12-Churi Dibbi' then 12 when 'Lunchbox' then 72 else 0 end
from public.churi_work_orders o
left join public.designs d on d.id=o.design_id
where l.order_id=o.id
  and (l.design_id is null or l.design_name_snapshot is null or l.bangle_type is null);

alter table public.churi_work_orders alter column bangle_type drop not null;
alter table public.churi_work_orders drop constraint if exists churi_work_orders_bangle_type_check;
alter table public.churi_work_order_lines drop constraint if exists churi_work_order_lines_package_type_check;
alter table public.churi_work_order_lines add constraint churi_work_order_lines_package_type_check
  check (package_type in ('12-Churi Dibbi','Lunchbox','Set','Toda','Katta'));
alter table public.churi_work_order_lines drop constraint if exists churi_work_order_lines_initial_unit_check;
alter table public.churi_work_order_lines add constraint churi_work_order_lines_initial_unit_check
  check (initial_unit in ('12-Churi Dibbi','Lunchbox','Set','Toda','Katta','Bangle'));

alter table public.churi_workflow_movements drop constraint if exists churi_workflow_movements_from_unit_check;
alter table public.churi_workflow_movements drop constraint if exists churi_workflow_movements_to_unit_check;
alter table public.churi_workflow_movements drop constraint if exists churi_workflow_movements_wear_unit_check;
alter table public.churi_workflow_movements add constraint churi_workflow_movements_from_unit_check
  check (from_unit in ('12-Churi Dibbi','Lunchbox','Set','Toda','Katta'));
alter table public.churi_workflow_movements add constraint churi_workflow_movements_to_unit_check
  check (to_unit in ('12-Churi Dibbi','Lunchbox','Set','Toda','Katta'));
alter table public.churi_workflow_movements add constraint churi_workflow_movements_wear_unit_check
  check (wear_unit in ('12-Churi Dibbi','Lunchbox','Set','Toda','Katta'));
alter table public.churi_workflow_cancellations drop constraint if exists churi_workflow_cancellations_unit_check;
alter table public.churi_workflow_cancellations add constraint churi_workflow_cancellations_unit_check
  check (unit in ('12-Churi Dibbi','Lunchbox','Set','Toda','Katta','Bangle'));
alter table public.churi_workflow_movements drop constraint if exists churi_workflow_movements_from_unit_check;
alter table public.churi_workflow_movements drop constraint if exists churi_workflow_movements_to_unit_check;
alter table public.churi_workflow_movements drop constraint if exists churi_workflow_movements_wear_unit_check;
alter table public.churi_workflow_movements add constraint churi_workflow_movements_from_unit_check
  check (from_unit in ('12-Churi Dibbi','Lunchbox','Set','Toda','Katta','Bangle'));
alter table public.churi_workflow_movements add constraint churi_workflow_movements_to_unit_check
  check (to_unit in ('12-Churi Dibbi','Lunchbox','Set','Toda','Katta','Bangle'));
alter table public.churi_workflow_movements add constraint churi_workflow_movements_wear_unit_check
  check (wear_unit in ('12-Churi Dibbi','Lunchbox','Set','Toda','Katta','Bangle'));
alter table public.churi_workflow_cancellations drop constraint if exists churi_workflow_cancellations_unit_check;
alter table public.churi_workflow_cancellations add constraint churi_workflow_cancellations_unit_check
  check (unit in ('12-Churi Dibbi','Lunchbox','Set','Toda','Katta','Bangle'));

create table if not exists public.churi_work_order_package_deliveries (
  id bigint generated always as identity primary key,
  package_id bigint not null references public.churi_work_order_packages(id) on delete cascade,
  batch_id uuid not null unique,
  quantity numeric(18,6) not null check (quantity > 0),
  delivered_at date not null default current_date,
  note text not null default '',
  created_at timestamptz not null default now()
);
alter table public.churi_work_order_package_deliveries
  add column if not exists inventory_quantity numeric(18,6) not null default 0 check (inventory_quantity>=0);
alter table public.churi_stock_transfers drop constraint if exists churi_stock_transfers_source_unit_check;
alter table public.churi_stock_transfers drop constraint if exists churi_stock_transfers_inventory_unit_check;
alter table public.churi_stock_transfers add constraint churi_stock_transfers_source_unit_check
  check (source_unit in ('12-Churi Dibbi','Lunchbox','Set','Toda','Katta','Bangle'));
alter table public.churi_stock_transfers add constraint churi_stock_transfers_inventory_unit_check
  check (inventory_unit in ('Toda','Katta','12-Churi Dibbi','Lunchbox','Set'));
alter table public.churi_stock_transfers add column if not exists package_id bigint references public.churi_work_order_packages(id) on delete cascade;
create index if not exists churi_work_order_packages_order_idx on public.churi_work_order_packages(order_id,id);
create index if not exists churi_work_order_lines_package_idx on public.churi_work_order_lines(package_id,id);
create index if not exists churi_package_deliveries_package_idx on public.churi_work_order_package_deliveries(package_id,created_at desc);

alter table public.churi_work_order_packages enable row level security;
alter table public.churi_work_order_packages force row level security;
drop policy if exists churi_work_order_packages_staff on public.churi_work_order_packages;
create policy churi_work_order_packages_staff on public.churi_work_order_packages
  for all to authenticated using ((select private.is_staff())) with check ((select private.is_staff()));
grant select,insert,update,delete on public.churi_work_order_packages to authenticated;
grant usage,select on sequence public.churi_work_order_packages_id_seq to authenticated;

alter table public.churi_work_order_package_deliveries enable row level security;
alter table public.churi_work_order_package_deliveries force row level security;
drop policy if exists churi_work_order_package_deliveries_staff on public.churi_work_order_package_deliveries;
create policy churi_work_order_package_deliveries_staff on public.churi_work_order_package_deliveries
  for all to authenticated using ((select private.is_staff())) with check ((select private.is_staff()));
grant select,insert,update,delete on public.churi_work_order_package_deliveries to authenticated;
grant usage,select on sequence public.churi_work_order_package_deliveries_id_seq to authenticated;

create table if not exists public.churi_finished_package_inventory_events (
  id bigint generated always as identity primary key,
  package_id bigint not null references public.churi_work_order_packages(id) on delete cascade,
  quantity_delta numeric(18,6) not null check (quantity_delta<>0),
  event_type text not null check (event_type in ('received','delivered','adjustment')),
  occurred_at date not null default current_date,
  note text not null default '',
  created_at timestamptz not null default now()
);
create index if not exists churi_finished_package_inventory_package_idx
  on public.churi_finished_package_inventory_events(package_id,occurred_at,id);
alter table public.churi_finished_package_inventory_events enable row level security;
alter table public.churi_finished_package_inventory_events force row level security;
drop policy if exists churi_finished_package_inventory_staff on public.churi_finished_package_inventory_events;
create policy churi_finished_package_inventory_staff on public.churi_finished_package_inventory_events
  for all to authenticated using ((select private.is_staff())) with check ((select private.is_staff()));
grant select,insert,update,delete on public.churi_finished_package_inventory_events to authenticated;
grant usage,select on sequence public.churi_finished_package_inventory_events_id_seq to authenticated;

create or replace function public.set_churi_work_order_line_design_snapshot()
returns trigger language plpgsql set search_path = '' as $function$
declare v_order public.churi_work_orders%rowtype; v_design public.designs%rowtype;
begin
  select * into v_order from public.churi_work_orders where id=new.order_id;
  if new.design_id is null then new.design_id:=v_order.design_id; end if;
  if new.design_id is not null then
    select * into v_design from public.designs where id=new.design_id;
    new.design_name_snapshot:=coalesce(nullif(new.design_name_snapshot,''),v_design.name);
    new.bangle_type:=coalesce(new.bangle_type,v_design.bangle_type);
  end if;
  new.design_name_snapshot:=coalesce(nullif(new.design_name_snapshot,''),v_order.design);
  new.bangle_type:=coalesce(new.bangle_type,v_order.bangle_type);
  return new;
end;
$function$;
drop trigger if exists churi_work_order_line_design_snapshot on public.churi_work_order_lines;
create trigger churi_work_order_line_design_snapshot before insert or update of order_id,design_id
on public.churi_work_order_lines for each row execute function public.set_churi_work_order_line_design_snapshot();

create or replace function public.churi_line_unit_bangles(p_order_line_id bigint,p_unit text)
returns numeric language sql stable security invoker set search_path = '' as $function$
  select case p_unit
    when '12-Churi Dibbi' then 12
    when 'Lunchbox' then case when l.package_id is not null then l.component_bangles_per_package else 72 end
    when 'Set' then l.component_bangles_per_package
    when 'Toda' then 298
    when 'Katta' then 164
    when 'Bangle' then 1
    else null end
  from public.churi_work_order_lines l where l.id=p_order_line_id
$function$;
revoke all on function public.churi_line_unit_bangles(bigint,text) from public,anon;
grant execute on function public.churi_line_unit_bangles(bigint,text) to authenticated;

create or replace function public.enforce_churi_stage_available_before_move()
returns trigger language plpgsql security invoker set search_path = '' as $function$
declare v_line public.churi_work_order_lines%rowtype;v_factor numeric;v_incoming numeric;v_outgoing numeric;v_transferred numeric;v_cancelled numeric;
begin
  select * into v_line from public.churi_work_order_lines where id=new.order_line_id;
  if v_line.id is null then raise exception 'Order line not found.'; end if;
  v_factor:=public.churi_line_unit_bangles(new.order_line_id,new.from_unit);
  if v_factor is null or v_factor<=0 then raise exception 'Movement source unit is unsupported.'; end if;
  if new.from_stage=coalesce(v_line.initial_stage,'order_received') then v_incoming:=v_line.ordered_quantity*v_factor;
  else select coalesce(sum(m.to_quantity*public.churi_line_unit_bangles(m.order_line_id,m.to_unit)),0) into v_incoming
    from public.churi_workflow_movements m where m.order_line_id=new.order_line_id and m.to_stage=new.from_stage; end if;
  select coalesce(sum(m.from_quantity*public.churi_line_unit_bangles(m.order_line_id,m.from_unit)),0) into v_outgoing
    from public.churi_workflow_movements m where m.order_line_id=new.order_line_id and m.from_stage=new.from_stage;
  select coalesce(sum(t.source_quantity*public.churi_line_unit_bangles(t.order_line_id,t.source_unit)),0) into v_transferred
    from public.churi_stock_transfers t where t.order_line_id=new.order_line_id and t.source_stage=new.from_stage;
  select coalesce(sum(c.quantity*public.churi_line_unit_bangles(c.order_line_id,c.unit)),0) into v_cancelled
    from public.churi_workflow_cancellations c where c.order_line_id=new.order_line_id and c.stage=new.from_stage;
  if new.from_quantity*v_factor>v_incoming-v_outgoing-v_transferred-v_cancelled+0.000001 then
    raise exception 'Source quantity exceeds the remaining quantity at this stage.';
  end if;
  return new;
end;
$function$;
drop trigger if exists churi_workflow_movement_available_check on public.churi_workflow_movements;
create trigger churi_workflow_movement_available_check before insert on public.churi_workflow_movements
for each row execute function public.enforce_churi_stage_available_before_move();

create or replace function public.cancel_churi_work_order_stage(
  p_order_line_id bigint,p_stage text,p_quantity numeric,p_color text,p_cancelled_at date,p_note text default ''
)
returns bigint language plpgsql security invoker set search_path = '' as $function$
declare
  v_line public.churi_work_order_lines%rowtype;v_unit text;v_factor numeric;v_incoming numeric;v_outgoing numeric;
  v_transferred numeric;v_cancelled numeric;v_available numeric;v_reserved numeric:=0;v_id bigint;
begin
  if not (select private.is_staff()) then raise exception 'Not a workshop staff member.'; end if;
  select * into v_line from public.churi_work_order_lines where id=p_order_line_id for update;
  if v_line.id is null then raise exception 'Order line not found.'; end if;
  if p_stage not in ('order_received','bought_from_stock','sent_for_coloring','colored_received','received_in_godown','sent_for_designing','finished_received','out_for_delivery') then raise exception 'Choose a valid order stage.'; end if;
  if p_stage='out_for_delivery' and v_line.package_id is not null then raise exception 'Edit or undo the complete package delivery from package movement history.'; end if;
  if coalesce(p_quantity,0)<=0 or p_cancelled_at is null then raise exception 'Enter a positive quantity and cancellation date.'; end if;
  v_unit:=case when p_stage=coalesce(v_line.initial_stage,'order_received') then coalesce(v_line.initial_unit,v_line.package_type) else case p_stage
    when 'order_received' then v_line.package_type when 'bought_from_stock' then 'Toda' when 'sent_for_coloring' then 'Toda'
    when 'colored_received' then 'Toda' when 'received_in_godown' then 'Katta' when 'sent_for_designing' then 'Katta'
    when 'finished_received' then 'Katta' else coalesce(v_line.delivery_package_type,v_line.package_type) end end;
  v_factor:=public.churi_line_unit_bangles(v_line.id,v_unit);
  if coalesce(v_factor,0)<=0 then raise exception 'Order stage has an unsupported unit.'; end if;
  if p_stage='colored_received' and nullif(btrim(coalesce(v_line.color,'')),'') is null and nullif(btrim(coalesce(p_color,'')),'') is null then raise exception 'Choose the color to cancel from.'; end if;
  if p_stage='colored_received' and coalesce(v_line.color,'')='' then
    select coalesce(sum(r.received_toda),0) into v_incoming from public.churi_stock_color_receipts r where r.order_line_id=p_order_line_id and lower(r.color)=lower(btrim(coalesce(p_color,'')));
    select coalesce(sum(t.source_quantity),0) into v_transferred from public.churi_stock_transfers t where t.order_line_id=p_order_line_id and t.source_stage=p_stage and lower(coalesce(t.color,''))=lower(btrim(coalesce(p_color,'')));
    select coalesce(sum(c.quantity),0) into v_cancelled from public.churi_workflow_cancellations c where c.order_line_id=p_order_line_id and c.stage=p_stage and lower(coalesce(c.color,''))=lower(btrim(coalesce(p_color,'')));
    v_available:=v_incoming-v_transferred-v_cancelled;
  else
    if p_stage=coalesce(v_line.initial_stage,'order_received') then v_incoming:=v_line.ordered_quantity*v_factor;
    else select coalesce(sum(m.to_quantity*public.churi_line_unit_bangles(m.order_line_id,m.to_unit)),0) into v_incoming from public.churi_workflow_movements m where m.order_line_id=p_order_line_id and m.to_stage=p_stage; end if;
    select coalesce(sum(m.from_quantity*public.churi_line_unit_bangles(m.order_line_id,m.from_unit)),0) into v_outgoing from public.churi_workflow_movements m where m.order_line_id=p_order_line_id and m.from_stage=p_stage;
    select coalesce(sum(t.source_quantity*public.churi_line_unit_bangles(t.order_line_id,t.source_unit)),0) into v_transferred from public.churi_stock_transfers t where t.order_line_id=p_order_line_id and t.source_stage=p_stage;
    select coalesce(sum(c.quantity*public.churi_line_unit_bangles(c.order_line_id,c.unit)),0) into v_cancelled from public.churi_workflow_cancellations c where c.order_line_id=p_order_line_id and c.stage=p_stage;
    v_available:=v_incoming-v_outgoing-v_transferred-v_cancelled;
  end if;
  if p_stage='sent_for_coloring' then
    select greatest(0,coalesce(sum(p.parcha_toda),0)-coalesce((select sum(r.received_toda) from public.churi_stock_color_receipts r where r.order_line_id=p_order_line_id),0)) into v_reserved
    from public.churi_stock_color_parcha p where p.order_line_id=p_order_line_id;
  end if;
  if p_quantity*v_factor>greatest(0,v_available-v_reserved)+0.000001 then raise exception 'Cancellation exceeds the unassigned quantity currently available at this stage.'; end if;
  insert into public.churi_workflow_cancellations(order_line_id,stage,quantity,unit,color,cancelled_at,note)
  values(p_order_line_id,p_stage,p_quantity,v_unit,nullif(btrim(coalesce(p_color,'')),''),p_cancelled_at,coalesce(p_note,'')) returning id into v_id;
  return v_id;
end;
$function$;
revoke all on function public.cancel_churi_work_order_stage(bigint,text,numeric,text,date,text) from public,anon;
grant execute on function public.cancel_churi_work_order_stage(bigint,text,numeric,text,date,text) to authenticated;

-- Historical unit defaults remain intact; new recipe rows may use a real
-- component quantity in bangles rather than pretending each component is a box.
create or replace function public.set_churi_work_order_initial_unit()
returns trigger language plpgsql set search_path = '' as $function$
begin
  if new.initial_stage='order_received' and (new.initial_unit is null or btrim(new.initial_unit)='') then
    new.initial_unit:=new.package_type;
  end if;
  return new;
end;
$function$;

-- New matrix RPC: p_lines contains design-specific production rows in package
-- units, and p_packages contains Lunchbox/Set recipes with client recipe keys.
drop function if exists public.create_churi_work_order_matrix(bigint,bigint,text,date,jsonb,boolean);
create function public.create_churi_work_order_matrix(
  p_customer_id bigint,
  p_order_description text,
  p_order_date date,
  p_lines jsonb,
  p_packages jsonb,
  p_bangle_precolored boolean
)
returns bigint language plpgsql security definer set search_path = '' as $function$
declare
  v_order_id bigint;
  v_customer public.churi_customers%rowtype;
  v_package record;
  v_line record;
  v_design public.designs%rowtype;
  v_type public.churi_bangle_types%rowtype;
  v_package_id bigint;
  v_factor numeric;
  v_piece_price numeric;
  v_total numeric:=0;
  v_design_count integer;
  v_type_count integer;
  v_header_design text;
  v_header_type text;
begin
  if not (select private.is_staff()) then raise exception 'Not a workshop staff member.'; end if;
  select * into v_customer from public.churi_customers where id=p_customer_id and is_active;
  if v_customer.id is null then raise exception 'Choose an active customer.'; end if;
  if p_order_date is null then raise exception 'Choose the order date.'; end if;
  if p_lines is null or jsonb_typeof(p_lines)<>'array' or jsonb_array_length(p_lines)=0 then raise exception 'Enter the order quantities.'; end if;
  if p_packages is null or jsonb_typeof(p_packages)<>'array' then raise exception 'Package recipes must be a list.'; end if;
  if exists(select 1 from jsonb_to_recordset(p_lines) as x(size text,color text,quantity numeric,package_type text,design_id bigint,package_key text,component_bangles_per_package numeric)
    where btrim(coalesce(x.size,''))='' or btrim(coalesce(x.color,''))='' or coalesce(x.quantity,0)<=0
      or x.package_type not in ('12-Churi Dibbi','Lunchbox','Set') or x.design_id is null
      or (x.package_type='12-Churi Dibbi' and nullif(x.package_key,'') is not null)
      or (x.package_type<>'12-Churi Dibbi' and nullif(x.package_key,'') is null)
      or coalesce(x.component_bangles_per_package,0)<=0) then
    raise exception 'Every row needs a design, size, color, positive quantity, and a valid recipe.';
  end if;
  if exists(select 1 from jsonb_to_recordset(p_packages) as x(recipe_key text,package_type text,size text,quantity numeric,design_id bigint,bangles_per_package numeric)
    where nullif(btrim(x.recipe_key),'') is null or x.package_type not in ('Lunchbox','Set')
      or (x.package_type='Set' and btrim(coalesce(x.size,''))='') or coalesce(x.quantity,0)<=0
      or coalesce(x.bangles_per_package,0)<>case x.package_type when 'Lunchbox' then 72 when 'Set' then 12 else 0 end
      or (x.package_type='Lunchbox' and x.design_id is null)
      or (x.package_type='Set' and x.design_id is not null)) then
    raise exception 'Each Lunchbox or Set recipe needs a quantity, size, and valid package composition.';
  end if;
  if exists(select 1 from jsonb_to_recordset(p_packages) as x(recipe_key text,package_type text,size text,quantity numeric,design_id bigint,bangles_per_package numeric)
    group by lower(btrim(recipe_key)) having count(*)>1) then raise exception 'Recipe keys must be unique.'; end if;
  if exists(select 1 from jsonb_to_recordset(p_lines) as x(size text,color text,quantity numeric,package_type text,design_id bigint,package_key text,component_bangles_per_package numeric)
    left join jsonb_to_recordset(p_packages) as p(recipe_key text,package_type text,size text,quantity numeric,design_id bigint,bangles_per_package numeric)
      on p.recipe_key=x.package_key
    where x.package_type<>'12-Churi Dibbi' and (p.recipe_key is null or p.package_type<>x.package_type
      or (x.package_type='Lunchbox' and p.design_id<>x.design_id))) then
    raise exception 'Each component must match its package recipe and Lunchbox design.';
  end if;
  if exists(select 1 from jsonb_to_recordset(p_lines) as x(size text,color text,quantity numeric,package_type text,design_id bigint,package_key text,component_bangles_per_package numeric)
    group by x.package_key,x.design_id,lower(btrim(x.size)),lower(btrim(x.color)) having count(*)>1) then
    raise exception 'Combine duplicate recipe, design, size, and color components.';
  end if;
  if exists(select 1 from jsonb_to_recordset(p_lines) as x(size text,color text,quantity numeric,package_type text,design_id bigint,package_key text,component_bangles_per_package numeric)
    left join public.designs d on d.id=x.design_id where d.id is null) then raise exception 'Choose a saved design for every component.'; end if;
  if coalesce(p_bangle_precolored,false) and exists(
    select 1 from (select distinct design_id from jsonb_to_recordset(p_lines) as x(size text,color text,quantity numeric,package_type text,design_id bigint,package_key text,component_bangles_per_package numeric)) q
    join public.designs d on d.id=q.design_id join public.churi_bangle_types t on t.name=d.bangle_type where not t.can_buy_precolored
  ) then raise exception 'Every bangle type in this order must support pre-colored purchases.'; end if;

  select count(distinct d.id),count(distinct d.bangle_type),min(d.name),min(d.bangle_type)
    into v_design_count,v_type_count,v_header_design,v_header_type
  from (select distinct design_id from jsonb_to_recordset(p_lines) as x(size text,color text,quantity numeric,package_type text,design_id bigint,package_key text,component_bangles_per_package numeric)) q
  join public.designs d on d.id=q.design_id;
  insert into public.churi_work_orders(party_name,customer_id,design,bangle_type,order_description,order_date,design_id,bangle_precolored)
  values(v_customer.name,v_customer.id,case when v_design_count=1 then v_header_design else 'Multiple designs' end,
    case when v_type_count=1 then v_header_type else null end,coalesce(p_order_description,''),p_order_date,
    case when v_design_count=1 then (select min(design_id) from jsonb_to_recordset(p_lines) as x(size text,color text,quantity numeric,package_type text,design_id bigint,package_key text,component_bangles_per_package numeric)) else null end,
    coalesce(p_bangle_precolored,false)) returning id into v_order_id;

  for v_package in select * from jsonb_to_recordset(p_packages) as x(recipe_key text,package_type text,size text,quantity numeric,design_id bigint,bangles_per_package numeric) loop
    insert into public.churi_work_order_packages(order_id,recipe_key,package_type,design_id,size,quantity,bangles_per_package)
    values(v_order_id,btrim(v_package.recipe_key),v_package.package_type,v_package.design_id,btrim(v_package.size),v_package.quantity,v_package.bangles_per_package);
  end loop;

  for v_line in select * from jsonb_to_recordset(p_lines) as x(size text,color text,quantity numeric,package_type text,design_id bigint,package_key text,component_bangles_per_package numeric)
  loop
    select * into v_design from public.designs where id=v_line.design_id;
    v_factor:=v_line.component_bangles_per_package;
    if v_line.package_type='12-Churi Dibbi' and v_factor<>12 then raise exception 'A 12-Churi Dibbi component must contain 12 bangles.'; end if;
    if v_line.package_type='Lunchbox' and v_factor<>trunc(v_factor) then raise exception 'Lunchbox components must use whole bangles.'; end if;
    if v_line.package_type='Set' and (v_factor<>trunc(v_factor) or v_factor>12) then raise exception 'Each Set component must be a whole number of bangles.'; end if;
    v_piece_price:=case v_line.package_type
      when '12-Churi Dibbi' then coalesce((v_design.model->>'churi_selling_price')::numeric,0)/12
      when 'Lunchbox' then coalesce((v_design.model->>'lunchbox_selling_price')::numeric,0)/72
      when 'Set' then coalesce((v_design.model->>'churi_selling_price')::numeric,0)/12 end;
    v_package_id:=null;
    if v_line.package_type<>'12-Churi Dibbi' then
      select id into v_package_id from public.churi_work_order_packages where order_id=v_order_id and recipe_key=btrim(v_line.package_key);
      if v_line.package_type='Set' and lower(btrim(v_line.size))<>(select lower(size) from public.churi_work_order_packages where id=v_package_id) then
        raise exception 'Every bangle in a Set must use the recipe size.';
      end if;
    end if;
    insert into public.churi_work_order_lines(
      order_id,size,color,ordered_toda,ordered_quantity,package_type,initial_stage,initial_unit,
      unit_price_snapshot,line_total_snapshot,design_id,design_name_snapshot,bangle_type,package_id,component_bangles_per_package
    ) values (
      v_order_id,btrim(v_line.size),btrim(v_line.color),v_line.quantity/298,
      case when v_line.package_type='12-Churi Dibbi' then v_line.quantity/12 else v_line.quantity end,
      v_line.package_type,'order_received',case when v_line.package_type='12-Churi Dibbi' then '12-Churi Dibbi' else 'Bangle' end,
      v_piece_price,v_line.quantity*v_piece_price,
      v_design.id,v_design.name,v_design.bangle_type,v_package_id,v_factor
    );
    v_total:=v_total+v_line.quantity*v_piece_price;
  end loop;

  if exists(select 1 from public.churi_work_order_packages p where p.order_id=v_order_id and
    abs(coalesce((select sum(l.component_bangles_per_package) from public.churi_work_order_lines l where l.package_id=p.id),0)-p.bangles_per_package)>0.000001) then
    raise exception 'Every Lunchbox recipe must contain 72 bangles, and every Set recipe exactly 12.';
  end if;
  update public.churi_work_order_packages p set
    line_total_snapshot=coalesce((select sum(l.line_total_snapshot) from public.churi_work_order_lines l where l.package_id=p.id),0),
    unit_price_snapshot=coalesce((select sum(l.line_total_snapshot) from public.churi_work_order_lines l where l.package_id=p.id),0)/p.quantity
  where p.order_id=v_order_id;
  insert into public.churi_customer_account_entries(customer_id,order_id,entry_type,amount,occurred_at,note)
  values(v_customer.id,v_order_id,'order_charge',v_total,p_order_date,'Order amount');
  return v_order_id;
end;
$function$;
revoke all on function public.create_churi_work_order_matrix(bigint,text,date,jsonb,jsonb,boolean) from public,anon;
grant execute on function public.create_churi_work_order_matrix(bigint,text,date,jsonb,jsonb,boolean) to authenticated;

-- Component-aware unit conversion for new Set/Lunchbox recipe lines. Legacy
-- Lunchbox lines retain the established 72-bangle conversion.
create or replace function public.move_churi_workflow_stage(
  p_order_line_id bigint,p_to_stage text,p_from_quantity numeric,p_to_quantity numeric,
  p_wear_quantity numeric,p_to_unit text,p_moved_at date,p_materials jsonb default '[]'::jsonb,p_note text default ''
)
returns bigint language plpgsql security invoker set search_path = '' as $function$
declare
  v_line public.churi_work_order_lines%rowtype; v_order public.churi_work_orders%rowtype;
  v_stages text[]:=array['order_received','bought_from_stock','sent_for_coloring','colored_received','received_in_godown','sent_for_designing','finished_received','out_for_delivery'];
  v_index integer;v_from_stage text;v_from_unit text;v_to_unit text;v_from_factor numeric;v_to_factor numeric;
  v_incoming numeric;v_outgoing numeric;v_available numeric;v_expected numeric;v_wear numeric:=coalesce(p_wear_quantity,0);
  v_consumed numeric;v_insert_from numeric;v_id bigint;
begin
  if not (select private.is_staff()) then raise exception 'Not a workshop staff member.'; end if;
  select * into v_line from public.churi_work_order_lines where id=p_order_line_id for update;
  if v_line.id is null then raise exception 'Order line not found.'; end if;
  select * into v_order from public.churi_work_orders where id=v_line.order_id;
  v_index:=array_position(v_stages,p_to_stage);
  if v_index is null or v_index<2 then raise exception 'Select the next order stage.'; end if;
  if v_order.bangle_precolored then v_stages:=array_remove(array_remove(v_stages,'sent_for_coloring'),'colored_received'); end if;
  v_index:=array_position(v_stages,p_to_stage); if v_index is null or v_index<2 then raise exception 'Select the next order stage.'; end if;
  v_from_stage:=v_stages[v_index-1];
  v_from_unit:=case when v_from_stage=v_line.initial_stage then v_line.initial_unit else case v_from_stage
    when 'order_received' then v_line.package_type when 'bought_from_stock' then 'Toda' when 'sent_for_coloring' then 'Toda'
    when 'colored_received' then 'Toda' when 'received_in_godown' then 'Katta' when 'sent_for_designing' then 'Katta' when 'finished_received' then 'Katta' end end;
  v_to_unit:=case p_to_stage when 'bought_from_stock' then 'Toda' when 'sent_for_coloring' then 'Toda' when 'colored_received' then 'Toda'
    when 'received_in_godown' then 'Katta' when 'sent_for_designing' then 'Katta' when 'finished_received' then 'Katta' when 'out_for_delivery' then p_to_unit end;
  if v_to_unit not in ('12-Churi Dibbi','Lunchbox','Set','Toda','Katta') then raise exception 'Select a valid quantity unit.'; end if;
  if p_to_stage<>'out_for_delivery' and v_to_unit not in ('Toda','Katta') then raise exception 'This stage has a fixed quantity unit.'; end if;
  if v_to_unit='Set' and (v_line.package_type<>'Set' or v_line.package_id is null) then raise exception 'Set delivery must use a saved Set recipe.'; end if;
  if v_to_unit='Lunchbox' and v_line.package_type='Lunchbox' and v_line.package_id is null then v_to_unit:='Lunchbox'; end if;
  v_from_factor:=public.churi_line_unit_bangles(v_line.id,v_from_unit);
  v_to_factor:=public.churi_line_unit_bangles(v_line.id,v_to_unit);
  if coalesce(v_from_factor,0)<=0 or coalesce(v_to_factor,0)<=0 then raise exception 'Order stage has an unsupported unit.'; end if;
  if v_from_stage=v_line.initial_stage then v_incoming:=v_line.ordered_quantity*v_from_factor;
  else select coalesce(sum(to_quantity*public.churi_line_unit_bangles(order_line_id,to_unit)),0)
    into v_incoming from public.churi_workflow_movements where order_line_id=p_order_line_id and to_stage=v_from_stage; end if;
  select coalesce(sum(from_quantity*public.churi_line_unit_bangles(order_line_id,from_unit)),0)
    into v_outgoing from public.churi_workflow_movements where order_line_id=p_order_line_id and from_stage=v_from_stage;
  select coalesce(sum(source_quantity*public.churi_line_unit_bangles(order_line_id,source_unit)),0)
    into v_available from public.churi_stock_transfers where order_line_id=p_order_line_id and source_stage=v_from_stage;
  v_available:=v_incoming-v_outgoing-v_available;
  if coalesce(p_from_quantity,0)<=0 or p_from_quantity*v_from_factor>v_available+0.000001 then raise exception 'Source quantity exceeds the available amount at this stage.'; end if;
  if v_wear<0 or v_wear>p_from_quantity*v_from_factor then raise exception 'Wear and tear cannot exceed the selected source amount.'; end if;
  if p_to_stage='bought_from_stock' and v_wear<>0 then raise exception 'Wear is not recorded while buying from stock.'; end if;
  if coalesce(p_to_quantity,-1)<0 then raise exception 'Quantity moved cannot be negative.'; end if;
  if p_to_quantity=0 and v_wear=0 then raise exception 'Enter a quantity to move or record as wear.'; end if;
  v_expected:=(p_from_quantity*v_from_factor-v_wear)/v_to_factor;
  if p_to_stage='bought_from_stock' then
    if p_to_quantity<=0 or p_to_quantity<>trunc(p_to_quantity) then raise exception 'Toda bought from stock must be a whole number.'; end if;
    v_consumed:=p_from_quantity*v_from_factor;
  elsif p_to_stage='out_for_delivery' then
    if p_to_quantity<>ceil(v_expected-0.000001) then raise exception 'Delivery quantity is rounded up to the next whole package.'; end if;
    v_consumed:=p_from_quantity*v_from_factor;
  else
    if p_to_quantity>v_expected+0.000001 then raise exception 'Quantity moved cannot exceed the potential output. Unused quantity stays at the previous stage.'; end if;
    v_consumed:=p_to_quantity*v_to_factor+v_wear;
  end if;
  v_insert_from:=v_consumed/v_from_factor;
  if p_moved_at is null then raise exception 'Choose the movement date.'; end if;
  if p_to_stage='sent_for_designing' and (p_materials is null or jsonb_typeof(p_materials)<>'array') then raise exception 'Designing materials must be a list.'; end if;
  if p_to_stage='sent_for_coloring' and btrim(coalesce(v_line.color,''))='' then raise exception 'Enter the color on the order line before preparing its coloring parcha.'; end if;
  insert into public.churi_workflow_movements(order_line_id,from_stage,to_stage,from_quantity,from_unit,to_quantity,to_unit,wear_quantity,wear_unit,wear_bangles,loss_bangles,moved_at,materials,note)
  values(p_order_line_id,v_from_stage,p_to_stage,v_insert_from,v_from_unit,p_to_quantity,v_to_unit,v_wear/v_from_factor,v_from_unit,v_wear,v_wear,p_moved_at,coalesce(p_materials,'[]'::jsonb),coalesce(p_note,'')) returning id into v_id;
  if p_to_stage='sent_for_coloring' then
    insert into public.churi_workflow_parcha_entries(movement_id,order_line_id,size,color,parcha_toda,parcha_date)
    values(v_id,p_order_line_id,v_line.size,btrim(v_line.color),p_to_quantity,p_moved_at);
  end if;
  return v_id;
end;
$function$;
revoke all on function public.move_churi_workflow_stage(bigint,text,numeric,numeric,numeric,text,date,jsonb,text) from public,anon;
grant execute on function public.move_churi_workflow_stage(bigint,text,numeric,numeric,numeric,text,date,jsonb,text) to authenticated;

create or replace function public.record_churi_work_order_package_delivery(
  p_package_id bigint,p_quantity numeric,p_delivered_at date default current_date,p_note text default ''
)
returns bigint language plpgsql security invoker set search_path = '' as $function$
declare
  v_package public.churi_work_order_packages%rowtype;v_line record;v_available numeric;v_ready numeric;v_stock numeric;
  v_from_ready numeric;v_from_stock numeric;v_batch uuid:=pg_catalog.gen_random_uuid();v_move bigint;v_id bigint;
begin
  if not (select private.is_staff()) then raise exception 'Not a workshop staff member.'; end if;
  select * into v_package from public.churi_work_order_packages where id=p_package_id for update;
  if v_package.id is null then raise exception 'Package recipe not found.'; end if;
  if coalesce(p_quantity,0)<=0 or p_quantity<>trunc(p_quantity) then raise exception 'Enter a whole number of packages.'; end if;
  if p_delivered_at is null then raise exception 'Choose the delivery date.'; end if;
  select min(coalesce(s.quantity_bangles,0)/nullif(l.component_bangles_per_package,0)) into v_ready
  from public.churi_work_order_lines l
  left join public.churi_inventory_stage_balances s on s.order_line_id=l.id and s.stage='finished_received'
  where l.package_id=v_package.id;
  select coalesce(sum(quantity_delta),0) into v_stock from public.churi_finished_package_inventory_events where package_id=v_package.id;
  if coalesce(v_ready,0)+coalesce(v_stock,0)+0.000001<p_quantity then raise exception 'Not enough complete package components are ready to deliver.'; end if;
  v_from_ready:=least(p_quantity,greatest(0,coalesce(v_ready,0)));
  v_from_stock:=p_quantity-v_from_ready;
  if v_from_ready>0 then
    for v_line in select * from public.churi_work_order_lines where package_id=v_package.id order by id loop
      v_move:=public.move_churi_workflow_stage(v_line.id,'out_for_delivery',v_from_ready*v_line.component_bangles_per_package/164,v_from_ready,0,v_package.package_type,p_delivered_at,'[]'::jsonb,coalesce(p_note,''));
      update public.churi_workflow_movements set batch_id=v_batch where id=v_move;
    end loop;
  end if;
  if v_from_stock>0 then
    insert into public.churi_finished_package_inventory_events(package_id,quantity_delta,event_type,occurred_at,note)
    values(v_package.id,-v_from_stock,'delivered',p_delivered_at,coalesce(p_note,''));
  end if;
  insert into public.churi_work_order_package_deliveries(package_id,batch_id,quantity,delivered_at,note)
  values(v_package.id,v_batch,p_quantity,p_delivered_at,coalesce(p_note,'')) returning id into v_id;
  update public.churi_work_order_package_deliveries set inventory_quantity=v_from_stock where id=v_id;
  return v_id;
end;
$function$;
revoke all on function public.record_churi_work_order_package_delivery(bigint,numeric,date,text) from public,anon;
grant execute on function public.record_churi_work_order_package_delivery(bigint,numeric,date,text) to authenticated;

create or replace function public.edit_latest_churi_work_order_package_delivery(
  p_delivery_id bigint,p_quantity numeric,p_delivered_at date,p_undo boolean default false
)
returns void language plpgsql security invoker set search_path = '' as $function$
declare v_delivery public.churi_work_order_package_deliveries%rowtype;v_latest bigint;
begin
  if not (select private.is_staff()) then raise exception 'Not a workshop staff member.'; end if;
  select * into v_delivery from public.churi_work_order_package_deliveries where id=p_delivery_id for update;
  if v_delivery.id is null then raise exception 'Package delivery not found.'; end if;
  select id into v_latest from public.churi_work_order_package_deliveries where package_id=v_delivery.package_id order by id desc limit 1;
  if v_latest<>v_delivery.id then raise exception 'Only the latest delivery for this recipe can be edited or undone.'; end if;
  if exists(select 1 from public.churi_workflow_movements where batch_id=v_delivery.batch_id and to_stage<>'out_for_delivery') then raise exception 'This package delivery has dependent movements.'; end if;
  delete from public.churi_workflow_movements where batch_id=v_delivery.batch_id;
  if v_delivery.inventory_quantity>0 then
    insert into public.churi_finished_package_inventory_events(package_id,quantity_delta,event_type,occurred_at,note)
    values(v_delivery.package_id,v_delivery.inventory_quantity,'adjustment',v_delivery.delivered_at,'Restored by delivery edit');
  end if;
  delete from public.churi_work_order_package_deliveries where id=v_delivery.id;
  if coalesce(p_undo,false) then return; end if;
  perform public.record_churi_work_order_package_delivery(v_delivery.package_id,p_quantity,p_delivered_at,v_delivery.note);
end;
$function$;
revoke all on function public.edit_latest_churi_work_order_package_delivery(bigint,numeric,date,boolean) from public,anon;
grant execute on function public.edit_latest_churi_work_order_package_delivery(bigint,numeric,date,boolean) to authenticated;

create or replace view public.churi_work_order_package_balances
with (security_invoker=true) as
select p.id as package_id,p.order_id,p.recipe_key,p.package_type,p.design_id,p.size,p.quantity as ordered_quantity,
  p.unit_price_snapshot,p.line_total_snapshot,
  coalesce((select sum(d.quantity) from public.churi_work_order_package_deliveries d where d.package_id=p.id),0) as delivered_quantity,
  greatest(0,coalesce((select min(coalesce(s.quantity_bangles,0)/nullif(l.component_bangles_per_package,0))
    from public.churi_work_order_lines l left join public.churi_inventory_stage_balances s on s.order_line_id=l.id and s.stage='finished_received'
    where l.package_id=p.id),0)) as ready_quantity
from public.churi_work_order_packages p;
grant select on public.churi_work_order_package_balances to authenticated;

create or replace function public.transfer_churi_work_order_package_to_inventory(
  p_package_id bigint,p_quantity numeric,p_moved_at date default current_date,p_note text default ''
)
returns void language plpgsql security invoker set search_path = '' as $function$
declare v_package public.churi_work_order_packages%rowtype;v_line record;v_available numeric;v_batch uuid:=pg_catalog.gen_random_uuid();
begin
  if not (select private.is_staff()) then raise exception 'Not a workshop staff member.'; end if;
  select * into v_package from public.churi_work_order_packages where id=p_package_id for update;
  if v_package.id is null then raise exception 'Package recipe not found.'; end if;
  if coalesce(p_quantity,0)<=0 or p_quantity<>trunc(p_quantity) then raise exception 'Enter a whole number of complete packages.'; end if;
  if p_moved_at is null then raise exception 'Choose the inventory date.'; end if;
  select min(coalesce(s.quantity_bangles,0)/nullif(l.component_bangles_per_package,0)) into v_available
  from public.churi_work_order_lines l left join public.churi_inventory_stage_balances s on s.order_line_id=l.id and s.stage='finished_received'
  where l.package_id=v_package.id;
  if coalesce(v_available,0)+0.000001<p_quantity then raise exception 'Not enough complete package components are ready for inventory.'; end if;
  for v_line in select * from public.churi_work_order_lines where package_id=v_package.id order by id loop
    insert into public.churi_stock_transfers(order_line_id,source_stage,source_quantity,source_unit,inventory_quantity,inventory_unit,moved_at,note,package_id)
    values(v_line.id,'finished_received',p_quantity*v_line.component_bangles_per_package/164,'Katta',p_quantity,v_package.package_type,p_moved_at,coalesce(p_note,''),v_package.id);
  end loop;
  insert into public.churi_finished_package_inventory_events(package_id,quantity_delta,event_type,occurred_at,note)
  values(v_package.id,p_quantity,'received',p_moved_at,coalesce(p_note,''));
end;
$function$;
revoke all on function public.transfer_churi_work_order_package_to_inventory(bigint,numeric,date,text) from public,anon;
grant execute on function public.transfer_churi_work_order_package_to_inventory(bigint,numeric,date,text) to authenticated;

create or replace view public.churi_finished_package_inventory
with (security_invoker=true) as
select p.id as package_id,p.order_id,p.recipe_key,p.package_type,p.design_id,p.size,p.quantity as recipe_quantity,
  p.unit_price_snapshot,p.line_total_snapshot,coalesce(sum(e.quantity_delta),0) as quantity,
  coalesce(sum(e.quantity_delta),0)*p.unit_price_snapshot as value
from public.churi_work_order_packages p left join public.churi_finished_package_inventory_events e on e.package_id=p.id
group by p.id,p.order_id,p.recipe_key,p.package_type,p.design_id,p.size,p.quantity,p.unit_price_snapshot,p.line_total_snapshot
having coalesce(sum(e.quantity_delta),0)>0.000001;
grant select on public.churi_finished_package_inventory to authenticated;

create or replace function public.transfer_churi_work_order_stock(
  p_order_line_id bigint,p_source_stage text,p_inventory_quantity numeric,p_inventory_unit text,p_moved_at date,p_note text default ''
)
returns bigint language plpgsql security invoker set search_path = '' as $function$
declare
  v_line public.churi_work_order_lines%rowtype;v_order public.churi_work_orders%rowtype;v_design_name text;
  v_source_unit text;v_source_factor numeric;v_inventory_factor numeric;v_source_quantity numeric;
  v_initial numeric:=0;v_incoming numeric:=0;v_outgoing numeric:=0;v_transferred numeric:=0;v_cancelled numeric:=0;v_available numeric;v_id bigint;
begin
  if not (select private.is_staff()) then raise exception 'Not a workshop staff member.'; end if;
  select * into v_line from public.churi_work_order_lines where id=p_order_line_id for update;
  if v_line.id is null then raise exception 'Order line not found.'; end if;
  select * into v_order from public.churi_work_orders where id=v_line.order_id;
  if p_source_stage not in ('colored_received','received_in_godown','finished_received') then raise exception 'Stock can only be added from a received stage.'; end if;
  if v_line.package_id is not null then raise exception 'Transfer the complete Lunchbox or Set recipe to inventory.'; end if;
  v_source_unit:=case when v_line.initial_stage=p_source_stage then v_line.initial_unit else case p_source_stage when 'colored_received' then 'Toda' when 'received_in_godown' then 'Katta' when 'finished_received' then 'Katta' end end;
  v_source_factor:=public.churi_line_unit_bangles(v_line.id,v_source_unit);
  v_inventory_factor:=case p_inventory_unit when '12-Churi Dibbi' then 12 when 'Lunchbox' then 72 when 'Toda' then 298 when 'Katta' then 164 else null end;
  if p_source_stage='colored_received' and p_inventory_unit<>'Toda' then raise exception 'Colored Churi is stored in Toda.'; end if;
  if p_source_stage='received_in_godown' and p_inventory_unit<>'Katta' then raise exception 'Converted Churi is stored in Katta.'; end if;
  if p_source_stage='finished_received' and p_inventory_unit not in ('12-Churi Dibbi','Lunchbox') then raise exception 'Finished goods must be stored as Dibbi or Lunchbox.'; end if;
  if v_source_unit in ('12-Churi Dibbi','Lunchbox') and p_inventory_unit<>v_source_unit then raise exception 'Finished batch package unit must match the received package unit.'; end if;
  if coalesce(v_source_factor,0)<=0 or coalesce(v_inventory_factor,0)<=0 or coalesce(p_inventory_quantity,0)<=0 then raise exception 'Enter a positive stock quantity and valid unit.'; end if;
  if p_inventory_unit<>'Lunchbox' and p_inventory_quantity<>trunc(p_inventory_quantity) then raise exception 'Toda, Katta, and Dibbi stock quantities must be whole units.'; end if;
  if p_moved_at is null then raise exception 'Choose the inventory date.'; end if;
  v_source_quantity:=p_inventory_quantity*v_inventory_factor/v_source_factor;
  if v_line.initial_stage=p_source_stage then v_initial:=v_line.ordered_quantity*v_source_factor; end if;
  select coalesce(sum(m.to_quantity*public.churi_line_unit_bangles(m.order_line_id,m.to_unit)),0) into v_incoming from public.churi_workflow_movements m where m.order_line_id=p_order_line_id and m.to_stage=p_source_stage;
  select coalesce(sum(m.from_quantity*public.churi_line_unit_bangles(m.order_line_id,m.from_unit)),0) into v_outgoing from public.churi_workflow_movements m where m.order_line_id=p_order_line_id and m.from_stage=p_source_stage;
  select coalesce(sum(t.source_quantity*public.churi_line_unit_bangles(t.order_line_id,t.source_unit)),0) into v_transferred from public.churi_stock_transfers t where t.order_line_id=p_order_line_id and t.source_stage=p_source_stage;
  select coalesce(sum(c.quantity*public.churi_line_unit_bangles(c.order_line_id,c.unit)),0) into v_cancelled from public.churi_workflow_cancellations c where c.order_line_id=p_order_line_id and c.stage=p_source_stage;
  v_available:=v_initial+v_incoming-v_outgoing-v_transferred-v_cancelled;
  if v_source_quantity*v_source_factor>v_available+0.000001 then raise exception 'Stock transfer exceeds the available quantity at this stage.'; end if;
  if p_inventory_unit in ('Toda','Katta') then
    insert into public.churi_advance_stock(bangle_type,size,color,quantity,unit,received_date,note)
    values(coalesce(v_line.bangle_type,v_order.bangle_type),v_line.size,v_line.color,p_inventory_quantity,p_inventory_unit,p_moved_at,coalesce(p_note,''));
  else
    if v_line.design_id is null then raise exception 'A saved design is required for finished goods inventory.'; end if;
    v_design_name:=coalesce(v_line.design_name_snapshot,v_order.design);
    insert into public.churi_finished_stock(bangle_type,design_id,design_name,size,color,quantity,unit,received_date,note)
    values(coalesce(v_line.bangle_type,v_order.bangle_type),v_line.design_id,v_design_name,v_line.size,v_line.color,p_inventory_quantity,p_inventory_unit,p_moved_at,coalesce(p_note,''))
    on conflict (bangle_type,lower(design_name),lower(size),lower(color),unit)
    do update set quantity=public.churi_finished_stock.quantity+excluded.quantity,received_date=excluded.received_date,note=excluded.note;
  end if;
  insert into public.churi_stock_transfers(order_line_id,source_stage,source_quantity,source_unit,inventory_quantity,inventory_unit,moved_at,note)
  values(p_order_line_id,p_source_stage,v_source_quantity,v_source_unit,p_inventory_quantity,p_inventory_unit,p_moved_at,coalesce(p_note,'')) returning id into v_id;
  return v_id;
end;
$function$;
revoke all on function public.transfer_churi_work_order_stock(bigint,text,numeric,text,date,text) from public,anon;
grant execute on function public.transfer_churi_work_order_stock(bigint,text,numeric,text,date,text) to authenticated;

create or replace function public.record_churi_karigar_market_purchase(
  p_assignment_id bigint,p_material_catalog_id bigint,p_quantity numeric,p_unit_price numeric,
  p_purchased_at date default current_date,p_note text default ''
)
returns bigint language plpgsql security invoker set search_path = '' as $function$
declare
  v_assignment public.churi_karigar_assignments%rowtype;v_design public.designs%rowtype;
  v_design_material public.design_materials%rowtype;v_event_id bigint;v_amount numeric;
begin
  if not (select private.is_staff()) then raise exception 'Not a workshop staff member.'; end if;
  select * into v_assignment from public.churi_karigar_assignments where id=p_assignment_id for update;
  if v_assignment.id is null then raise exception 'Karigar assignment not found.'; end if;
  if v_assignment.completed_at is not null then raise exception 'This karigar assignment is already complete.'; end if;
  select * into v_design from public.designs where id=v_assignment.design_id;
  if v_design.id is null or v_design.design_type<>'Hand Made Design' then raise exception 'Market purchases can only be recorded for a Hand Made Design assignment.'; end if;
  select * into v_design_material from public.design_materials where design_id=v_assignment.design_id and material_catalog_id=p_material_catalog_id;
  if v_design_material.id is null then raise exception 'Choose a material saved on this design.'; end if;
  if coalesce(p_quantity,0)<=0 or coalesce(p_unit_price,-1)<0 then raise exception 'Enter a positive purchase quantity and a valid purchase price.'; end if;
  if p_purchased_at is null then raise exception 'Choose the purchase date.'; end if;
  v_amount:=p_quantity*p_unit_price;
  insert into public.costing_material_inventory_events(material_catalog_id,assignment_id,order_id,order_line_id,karigar_id,event_type,quantity,unit_price,custody_quantity_delta,custody_value_delta,account_amount_delta,occurred_at,note)
  values(p_material_catalog_id,v_assignment.id,v_assignment.order_id,v_assignment.order_line_id,v_assignment.karigar_id,'market_purchase',p_quantity,p_unit_price,p_quantity,v_amount,v_amount,p_purchased_at,btrim(coalesce(p_note,''))) returning id into v_event_id;
  insert into public.churi_karigar_account_entries(karigar_id,assignment_id,order_id,order_line_id,material_event_id,entry_type,amount,occurred_at,note)
  values(v_assignment.karigar_id,v_assignment.id,v_assignment.order_id,v_assignment.order_line_id,v_event_id,'material_purchase',v_amount,p_purchased_at,coalesce(nullif(btrim(p_note),''),'Material purchase for '||v_design.name));
  return v_event_id;
end;
$function$;
revoke all on function public.record_churi_karigar_market_purchase(bigint,bigint,numeric,numeric,date,text) from public,anon;
grant execute on function public.record_churi_karigar_market_purchase(bigint,bigint,numeric,numeric,date,text) to authenticated;

-- Keep the existing karigar accounting workflow intact while resolving the
-- design from its production line, not the order's optional single-design header.
do $migration$
declare v_def text; v_old text:='select m.id,l.order_id,l.id,o.design_id,d.design_type,m.from_quantity,m.to_quantity,m.to_unit';
begin
  v_def:=pg_catalog.pg_get_functiondef('public.move_churi_work_order_karigar_stage_batch(text,date,jsonb)'::regprocedure);
  if position(v_old in v_def)=0 or position('left join public.designs d on d.id=o.design_id' in v_def)=0 then
    raise exception 'Unexpected karigar movement definition; refusing a partial mixed-design update.';
  end if;
  v_def:=replace(v_def,v_old,'select m.id,l.order_id,l.id,l.design_id,d.design_type,m.from_quantity,m.to_quantity,m.to_unit');
  v_def:=replace(v_def,'left join public.designs d on d.id=o.design_id','left join public.designs d on d.id=l.design_id');
  execute v_def;
end;
$migration$;

-- Inventory remains line-specific: mixed designs and colors never collapse into
-- the order header's single legacy design field.
create or replace view public.churi_inventory_stage_balances
with (security_invoker=true) as
with line_openings as (
  select o.id as order_id,o.order_kind,o.party_name,o.design,o.design_id as order_design_id,o.bangle_type as order_bangle_type,
    o.stock_target,o.bangle_precolored,o.order_date,l.id as order_line_id,l.design_id,l.design_name_snapshot,l.bangle_type,
    l.size,l.color,l.package_type,l.package_id,l.component_bangles_per_package,
    coalesce(l.initial_stage,'order_received') as initial_stage,coalesce(l.initial_unit,l.package_type,'Toda') as initial_unit,
    coalesce(l.ordered_quantity,l.ordered_toda,0) as initial_quantity
  from public.churi_work_orders o join public.churi_work_order_lines l on l.order_id=o.id
), events as (
  select l.order_id,l.order_line_id,l.initial_stage as stage,l.initial_unit as unit,
    l.initial_quantity*case l.initial_unit when '12-Churi Dibbi' then 12 when 'Lunchbox' then case when l.package_id is not null then l.component_bangles_per_package else 72 end when 'Set' then l.component_bangles_per_package when 'Toda' then 298 when 'Katta' then 164 when 'Bangle' then 1 else 0 end as bangles
  from line_openings l
  union all
  select l.order_id,m.order_line_id,m.from_stage,m.from_unit,
    -m.from_quantity*case m.from_unit when '12-Churi Dibbi' then 12 when 'Lunchbox' then case when l.package_id is not null then l.component_bangles_per_package else 72 end when 'Set' then l.component_bangles_per_package when 'Toda' then 298 when 'Katta' then 164 when 'Bangle' then 1 else 0 end
  from public.churi_workflow_movements m join line_openings l on l.order_line_id=m.order_line_id
  union all
  select l.order_id,m.order_line_id,m.to_stage,m.to_unit,
    m.to_quantity*case m.to_unit when '12-Churi Dibbi' then 12 when 'Lunchbox' then case when l.package_id is not null then l.component_bangles_per_package else 72 end when 'Set' then l.component_bangles_per_package when 'Toda' then 298 when 'Katta' then 164 when 'Bangle' then 1 else 0 end
  from public.churi_workflow_movements m join line_openings l on l.order_line_id=m.order_line_id
  union all
  select l.order_id,c.order_line_id,c.stage,c.unit,
    -c.quantity*case c.unit when '12-Churi Dibbi' then 12 when 'Lunchbox' then case when l.package_id is not null then l.component_bangles_per_package else 72 end when 'Set' then l.component_bangles_per_package when 'Toda' then 298 when 'Katta' then 164 when 'Bangle' then 1 else 0 end
  from public.churi_workflow_cancellations c join line_openings l on l.order_line_id=c.order_line_id
  union all
  select l.order_id,t.order_line_id,t.source_stage,t.source_unit,
    -t.source_quantity*case t.source_unit when '12-Churi Dibbi' then 12 when 'Lunchbox' then case when l.package_id is not null then l.component_bangles_per_package else 72 end when 'Set' then l.component_bangles_per_package when 'Toda' then 298 when 'Katta' then 164 when 'Bangle' then 1 else 0 end
  from public.churi_stock_transfers t join line_openings l on l.order_line_id=t.order_line_id
), normalized as (
  select e.order_id,e.order_line_id,e.stage,
    case e.stage when 'order_received' then l.initial_unit when 'bought_from_stock' then 'Toda' when 'sent_for_coloring' then 'Toda'
      when 'colored_received' then 'Toda' when 'received_in_godown' then 'Katta' when 'sent_for_designing' then 'Katta'
      when 'finished_received' then 'Katta' when 'out_for_delivery' then e.unit else e.unit end as unit,e.bangles
  from events e join line_openings l on l.order_line_id=e.order_line_id
), balances as (
  select order_id,order_line_id,stage,unit,sum(bangles) as bangles from normalized group by order_id,order_line_id,stage,unit
)
select l.order_id,l.order_kind,l.party_name,l.design,coalesce(l.bangle_type,l.order_bangle_type) as bangle_type,
  l.stock_target,l.bangle_precolored,l.order_date,l.order_line_id,l.size,l.color,l.package_type,
  b.stage,case b.stage when 'order_received' then 'Order received' when 'bought_from_stock' then 'Bought from stock'
    when 'sent_for_coloring' then 'Sent for coloring' when 'colored_received' then 'Colored Churi received'
    when 'received_in_godown' then 'Converted to Katta' when 'sent_for_designing' then 'Sent for designing · Katta'
    when 'finished_received' then 'Finished product received · Katta' when 'out_for_delivery' then 'Out for delivery' end as stage_label,
  case b.stage when 'order_received' then 1 when 'bought_from_stock' then 2 when 'sent_for_coloring' then 3 when 'colored_received' then 4
    when 'received_in_godown' then 5 when 'sent_for_designing' then 6 when 'finished_received' then 7 when 'out_for_delivery' then 8 end as stage_position,
  b.unit,b.bangles/case b.unit when '12-Churi Dibbi' then 12 when 'Lunchbox' then case when l.package_id is not null then l.component_bangles_per_package else 72 end
    when 'Set' then l.component_bangles_per_package when 'Toda' then 298 when 'Katta' then 164 when 'Bangle' then 1 else 0 end as quantity,
  b.bangles as quantity_bangles,l.design_id as line_design_id,coalesce(l.design_name_snapshot,l.design) as line_design_name,l.package_id
from balances b join line_openings l on l.order_id=b.order_id and l.order_line_id=b.order_line_id where b.bangles>0.000001;
grant select on public.churi_inventory_stage_balances to authenticated;

-- Keep the customer balance view contract while allowing the order header to
-- say "Multiple designs"; its detailed designs are on the order lines.
create or replace view public.churi_customer_order_balances
with (security_invoker=true) as
select o.customer_id,o.id as order_id,o.order_date,o.party_name,o.design,o.design_id,o.order_description,
  coalesce(sum(e.amount) filter(where e.entry_type='order_charge'),0) as charged_amount,
  coalesce(sum(e.amount) filter(where e.entry_type='payment'),0) as paid_amount,
  coalesce(sum(e.amount) filter(where e.entry_type='order_charge'),0)-coalesce(sum(e.amount) filter(where e.entry_type='payment'),0) as pending_amount
from public.churi_work_orders o left join public.churi_customer_account_entries e on e.order_id=o.id
where o.order_kind='party' and o.customer_id is not null
group by o.customer_id,o.id,o.order_date,o.party_name,o.design,o.design_id,o.order_description;
grant select on public.churi_customer_order_balances to authenticated;

