-- Customer orders take converted Katta from shared stock.
--
-- Production up to Katta (buying Toda, parcha, coloring, conversion) runs as
-- stock batches. Converted Katta lands in churi_advance_stock, kept per
-- bangle type + size + color. A customer order never buys or colors Toda
-- itself: its lines move straight from "Order received" to "Katta ready"
-- (received_in_godown) by taking Katta out of that shared stock.
--
-- This migration also:
--   * lets unworked Katta come back from a karigar to the order's Katta stage,
--   * fixes pre-colored stock batches, which could never reach Katta because
--     movements were limited to adjacent stages,
--   * stops single Lunchbox/Set components from being delivered on their own,
--   * checks that package component quantities match their recipe, and saves
--     an estimated cost on every order line.

-- ---------------------------------------------------------------------------
-- 1. Katta stock ledger
-- ---------------------------------------------------------------------------
-- Receipts stay in churi_advance_stock (positive rows). Everything that takes
-- Katta out of stock (or puts it back) is a signed event here, linked to the
-- movement that caused it so undoing the movement restores the stock.
create table if not exists public.churi_katta_stock_events (
  id bigint generated always as identity primary key,
  bangle_type text not null references public.churi_bangle_types(name) on update cascade on delete restrict,
  size text not null check (btrim(size) <> ''),
  color text not null check (btrim(color) <> ''),
  quantity_delta numeric(18,6) not null check (quantity_delta <> 0),
  event_type text not null check (event_type in ('allocated_to_order','adjustment')),
  order_line_id bigint references public.churi_work_order_lines(id) on delete cascade,
  movement_id bigint references public.churi_workflow_movements(id) on delete cascade,
  katta_cost_snapshot numeric(18,4) not null default 0 check (katta_cost_snapshot >= 0),
  occurred_at date not null default current_date,
  note text not null default '',
  created_at timestamptz not null default now()
);
create index if not exists churi_katta_stock_events_key_idx
  on public.churi_katta_stock_events(bangle_type, lower(btrim(size)), lower(btrim(color)));
create index if not exists churi_katta_stock_events_line_idx on public.churi_katta_stock_events(order_line_id);
create index if not exists churi_katta_stock_events_movement_idx on public.churi_katta_stock_events(movement_id);

alter table public.churi_katta_stock_events enable row level security;
alter table public.churi_katta_stock_events force row level security;
drop policy if exists churi_katta_stock_events_staff on public.churi_katta_stock_events;
create policy churi_katta_stock_events_staff on public.churi_katta_stock_events
  for all to authenticated using ((select private.is_staff())) with check ((select private.is_staff()));
grant select on public.churi_katta_stock_events to authenticated;

-- One row per bangle type + size + color. Size and color match without
-- regard to case or surrounding spaces.
create or replace view public.churi_katta_stock_balances
with (security_invoker = true) as
with entries as (
  select a.bangle_type, btrim(a.size) as size, btrim(a.color) as color, a.quantity as quantity_delta, a.received_date as occurred_at
  from public.churi_advance_stock a where a.unit = 'Katta'
  union all
  select e.bangle_type, btrim(e.size), btrim(e.color), e.quantity_delta, e.occurred_at
  from public.churi_katta_stock_events e
)
select bangle_type,
  min(size) as size,
  min(color) as color,
  lower(size) as size_key,
  lower(color) as color_key,
  coalesce(sum(quantity_delta) filter (where quantity_delta > 0), 0) as received_katta,
  -coalesce(sum(quantity_delta) filter (where quantity_delta < 0), 0) as used_katta,
  coalesce(sum(quantity_delta), 0) as available_katta,
  max(occurred_at) as last_activity
from entries
group by bangle_type, lower(size), lower(color);
grant select on public.churi_katta_stock_balances to authenticated;

-- Cost of one Katta of plain colored bangles for a bangle type:
-- the type's Toda price converted to Katta (x 41 / 74.5, as in design costing)
-- plus the coloring rate per Katta.
create or replace function private.churi_katta_unit_cost(p_bangle_type text)
returns numeric language sql stable security definer set search_path = '' as $function$
  select coalesce(
      (select g.value from public.global_prices g where g.key = lower(p_bangle_type) || '_toda'),
      (select t.price_per_toda from public.churi_bangle_types t where t.name = p_bangle_type),
      0) * 41 / 74.5
    + coalesce((select g.value from public.global_prices g where g.key = 'colouring'), 0)
$function$;
revoke all on function private.churi_katta_unit_cost(text) from public, anon;
grant execute on function private.churi_katta_unit_cost(text) to authenticated;

-- ---------------------------------------------------------------------------
-- 2. Allowed stage movements
-- ---------------------------------------------------------------------------
-- Before: every movement had to go exactly one stage forward. Now also allowed:
--   order_received     -> received_in_godown  (customer order takes Katta from stock)
--   bought_from_stock  -> received_in_godown  (pre-colored Toda skips the coloring stages)
--   sent_for_designing -> received_in_godown  (karigar returns unworked Katta)
alter table public.churi_workflow_movements drop constraint if exists churi_workflow_movements_check1;
alter table public.churi_workflow_movements drop constraint if exists churi_workflow_movements_stage_path_check;
alter table public.churi_workflow_movements add constraint churi_workflow_movements_stage_path_check check (
  array_position(array['order_received','bought_from_stock','sent_for_coloring','colored_received','received_in_godown','sent_for_designing','finished_received','out_for_delivery'], to_stage)
    = array_position(array['order_received','bought_from_stock','sent_for_coloring','colored_received','received_in_godown','sent_for_designing','finished_received','out_for_delivery'], from_stage) + 1
  or (from_stage = 'order_received' and to_stage = 'received_in_godown')
  or (from_stage = 'bought_from_stock' and to_stage = 'received_in_godown')
  or (from_stage = 'sent_for_designing' and to_stage = 'received_in_godown')
);

-- ---------------------------------------------------------------------------
-- 3. Take Katta from stock for a customer order
-- ---------------------------------------------------------------------------
-- p_allocations: [{ "order_line_id": 12, "katta": 1.5 }, ...]
-- Each Katta is expected to give 160 designed bangles (the karigar may break
-- 4 of every 164), so 1 Katta covers up to 160 bangles of the order line.
create or replace function public.allocate_churi_katta_to_order(
  p_order_id bigint, p_moved_at date, p_allocations jsonb, p_note text default ''
)
returns uuid language plpgsql security invoker set search_path = '' as $function$
declare
  v_order public.churi_work_orders%rowtype;
  v_line public.churi_work_order_lines%rowtype;
  v_item record;
  v_batch uuid := pg_catalog.gen_random_uuid();
  v_factor numeric;
  v_needed numeric;
  v_available numeric;
  v_cover numeric;
  v_type text;
  v_movement_id bigint;
begin
  if not (select private.is_staff()) then raise exception 'Not a workshop staff member.'; end if;
  select * into v_order from public.churi_work_orders where id = p_order_id for update;
  if v_order.id is null or v_order.order_kind <> 'party' then raise exception 'Customer order not found.'; end if;
  if p_moved_at is null then raise exception 'Choose the date.'; end if;
  if p_allocations is null or jsonb_typeof(p_allocations) <> 'array' or jsonb_array_length(p_allocations) = 0 then
    raise exception 'Enter the Katta to take for at least one row.';
  end if;
  if exists (select 1 from jsonb_to_recordset(p_allocations) as x(order_line_id bigint, katta numeric)
             group by x.order_line_id having count(*) > 1) then
    raise exception 'Each order row can appear only once.';
  end if;

  for v_item in select * from jsonb_to_recordset(p_allocations) as x(order_line_id bigint, katta numeric) loop
    if coalesce(v_item.katta, 0) <= 0 then continue; end if;
    select * into v_line from public.churi_work_order_lines where id = v_item.order_line_id for update;
    if v_line.id is null or v_line.order_id <> v_order.id then raise exception 'Order row does not belong to this order.'; end if;
    if coalesce(v_line.initial_stage, 'order_received') <> 'order_received' then raise exception 'This order row does not start at Order received.'; end if;
    v_type := coalesce(v_line.bangle_type, v_order.bangle_type);
    if v_type is null then raise exception 'The design on this row has no bangle type.'; end if;
    if btrim(coalesce(v_line.color, '')) = '' then raise exception 'Every order row needs a color before taking Katta.'; end if;

    -- Serialize stock use for this type + size + color.
    perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtext(v_type || '|' || lower(btrim(v_line.size)) || '|' || lower(btrim(v_line.color))));
    select coalesce(sum(b.available_katta), 0) into v_available
    from public.churi_katta_stock_balances b
    where b.bangle_type = v_type and b.size_key = lower(btrim(v_line.size)) and b.color_key = lower(btrim(v_line.color));
    if v_item.katta > v_available + 0.000001 then
      raise exception 'Only % Katta of % % size % is in stock.', round(v_available, 3), v_type, btrim(v_line.color), btrim(v_line.size);
    end if;

    -- Bangles of this row still waiting for Katta.
    v_factor := public.churi_line_unit_bangles(v_line.id, coalesce(v_line.initial_unit, v_line.package_type));
    select coalesce(sum(s.quantity_bangles), 0) into v_needed
    from public.churi_inventory_stage_balances s
    where s.order_line_id = v_line.id and s.stage = 'order_received';
    if v_needed <= 0.000001 then raise exception 'Size % % already has Katta for the full quantity.', btrim(v_line.size), btrim(v_line.color); end if;
    v_cover := least(v_needed, v_item.katta * 160);

    insert into public.churi_workflow_movements(
      order_line_id, from_stage, to_stage, from_quantity, from_unit, to_quantity, to_unit,
      wear_quantity, wear_unit, wear_bangles, loss_bangles, moved_at, materials, note, batch_id
    ) values (
      v_line.id, 'order_received', 'received_in_godown', v_cover / v_factor, coalesce(v_line.initial_unit, v_line.package_type),
      v_item.katta, 'Katta', 0, coalesce(v_line.initial_unit, v_line.package_type), 0, 0, p_moved_at, '[]'::jsonb,
      coalesce(p_note, ''), v_batch
    ) returning id into v_movement_id;

    insert into public.churi_katta_stock_events(
      bangle_type, size, color, quantity_delta, event_type, order_line_id, movement_id, katta_cost_snapshot, occurred_at, note
    ) values (
      v_type, btrim(v_line.size), btrim(v_line.color), -v_item.katta, 'allocated_to_order', v_line.id, v_movement_id,
      private.churi_katta_unit_cost(v_type), p_moved_at, 'Order #' || v_order.id
    );
  end loop;

  if not exists (select 1 from public.churi_workflow_movements where batch_id = v_batch) then
    raise exception 'Enter the Katta to take for at least one row.';
  end if;
  return v_batch;
end;
$function$;
revoke all on function public.allocate_churi_katta_to_order(bigint, date, jsonb, text) from public, anon;
grant execute on function public.allocate_churi_katta_to_order(bigint, date, jsonb, text) to authenticated;

-- ---------------------------------------------------------------------------
-- 4. A complete Lunchbox / Set is delivered as a package, never one component
-- ---------------------------------------------------------------------------
create or replace function public.move_churi_work_order_stage_batch(p_to_stage text, p_moved_at date, p_moves jsonb)
returns void language plpgsql set search_path = '' as $function$
declare
  v_move record;
  v_batch_id uuid := pg_catalog.gen_random_uuid();
  v_movement_id bigint;
  v_order_id bigint;
  v_move_order_id bigint;
  v_package_id bigint;
begin
  if not (select private.is_staff()) then raise exception 'Not a workshop staff member.'; end if;
  if p_moves is null or jsonb_typeof(p_moves) <> 'array' or jsonb_array_length(p_moves) = 0 then
    raise exception 'Enter at least one quantity to move.';
  end if;
  if not exists (
    select 1 from jsonb_to_recordset(p_moves) as x(to_quantity numeric, wear_quantity numeric)
    where coalesce(x.to_quantity, 0) > 0 or coalesce(x.wear_quantity, 0) > 0
  ) then raise exception 'Enter a quantity to move or record as wear.'; end if;

  for v_move in
    select * from jsonb_to_recordset(p_moves) as x(
      order_line_id bigint, from_quantity numeric, to_quantity numeric,
      wear_quantity numeric, to_unit text, materials jsonb
    )
  loop
    if coalesce(v_move.to_quantity, 0) = 0 and coalesce(v_move.wear_quantity, 0) = 0 then continue; end if;
    select order_id, package_id into v_move_order_id, v_package_id
    from public.churi_work_order_lines where id = v_move.order_line_id;
    if v_move_order_id is null then raise exception 'Order line not found.'; end if;
    if p_to_stage = 'out_for_delivery' and v_package_id is not null then
      raise exception 'Lunchbox and Set components are delivered together as a complete package.';
    end if;
    if v_order_id is null then v_order_id := v_move_order_id;
    elsif v_order_id <> v_move_order_id then raise exception 'A movement batch must belong to one order.';
    end if;

    v_movement_id := public.move_churi_workflow_stage(
      v_move.order_line_id, p_to_stage, v_move.from_quantity, v_move.to_quantity,
      v_move.wear_quantity, v_move.to_unit, p_moved_at,
      coalesce(v_move.materials, '[]'::jsonb), ''
    );
    update public.churi_workflow_movements set batch_id = v_batch_id where id = v_movement_id;
  end loop;
end;
$function$;
revoke all on function public.move_churi_work_order_stage_batch(text, date, jsonb) from public, anon;
grant execute on function public.move_churi_work_order_stage_batch(text, date, jsonb) to authenticated;

-- ---------------------------------------------------------------------------
-- 5. Order creation: recipe quantity check + estimated cost snapshot
-- ---------------------------------------------------------------------------
alter table public.churi_work_order_lines
  add column if not exists unit_cost_snapshot numeric(18,4) not null default 0 check (unit_cost_snapshot >= 0),
  add column if not exists line_cost_snapshot numeric(18,4) not null default 0 check (line_cost_snapshot >= 0);

drop function if exists public.create_churi_work_order_matrix(bigint, text, date, jsonb, jsonb, boolean);
create function public.create_churi_work_order_matrix(
  p_customer_id bigint,
  p_order_description text,
  p_order_date date,
  p_lines jsonb,
  p_packages jsonb,
  p_bangle_precolored boolean default false
)
returns bigint language plpgsql security definer set search_path = '' as $function$
-- p_lines (quantity is always in bangles):
--   12-Churi Dibbi: {design_id,size,color,quantity,package_type:'12-Churi Dibbi',component_bangles_per_package:12}
--   Lunchbox / Set component: {..., package_type, package_key, component_bangles_per_package: bangles in ONE package}
--     and quantity = package quantity x component_bangles_per_package
-- p_packages: {recipe_key, package_type:'Lunchbox'|'Set', size, quantity, design_id, bangles_per_package}
--   Lunchbox = 72 bangles of one design (sizes and colors may mix)
--   Set      = 12 bangles of one size (designs and colors may mix)
declare
  v_order_id bigint;
  v_customer public.churi_customers%rowtype;
  v_package record;
  v_line record;
  v_design public.designs%rowtype;
  v_package_id bigint;
  v_package_qty numeric;
  v_factor numeric;
  v_piece_price numeric;
  v_piece_cost numeric;
  v_markup numeric;
  v_total numeric := 0;
  v_design_count integer;
  v_type_count integer;
  v_header_design text;
  v_header_type text;
begin
  if not (select private.is_staff()) then raise exception 'Not a workshop staff member.'; end if;
  select * into v_customer from public.churi_customers where id = p_customer_id and is_active;
  if v_customer.id is null then raise exception 'Choose an active customer.'; end if;
  if p_order_date is null then raise exception 'Choose the order date.'; end if;
  if p_lines is null or jsonb_typeof(p_lines) <> 'array' or jsonb_array_length(p_lines) = 0 then raise exception 'Enter the order quantities.'; end if;
  if p_packages is null or jsonb_typeof(p_packages) <> 'array' then raise exception 'Package recipes must be a list.'; end if;
  if exists(select 1 from jsonb_to_recordset(p_lines) as x(size text,color text,quantity numeric,package_type text,design_id bigint,package_key text,component_bangles_per_package numeric)
    where btrim(coalesce(x.size,''))='' or btrim(coalesce(x.color,''))='' or coalesce(x.quantity,0)<=0
      or x.package_type not in ('12-Churi Dibbi','Lunchbox','Set') or x.design_id is null
      or (x.package_type='12-Churi Dibbi' and nullif(x.package_key,'') is not null)
      or (x.package_type<>'12-Churi Dibbi' and nullif(x.package_key,'') is null)
      or coalesce(x.component_bangles_per_package,0)<=0) then
    raise exception 'Every row needs a design, size, color, positive quantity, and a valid recipe.';
  end if;
  if exists(select 1 from jsonb_to_recordset(p_lines) as x(quantity numeric,package_type text)
    where x.package_type='12-Churi Dibbi' and (x.quantity/12)<>trunc(x.quantity/12)) then
    raise exception 'A 12-Churi Dibbi row must be a whole number of dibbis.';
  end if;
  if exists(select 1 from jsonb_to_recordset(p_packages) as x(recipe_key text,package_type text,size text,quantity numeric,design_id bigint,bangles_per_package numeric)
    where nullif(btrim(x.recipe_key),'') is null or x.package_type not in ('Lunchbox','Set')
      or (x.package_type='Set' and btrim(coalesce(x.size,''))='') or coalesce(x.quantity,0)<=0 or x.quantity<>trunc(x.quantity)
      or coalesce(x.bangles_per_package,0)<>case x.package_type when 'Lunchbox' then 72 when 'Set' then 12 else 0 end
      or (x.package_type='Lunchbox' and x.design_id is null)
      or (x.package_type='Set' and x.design_id is not null)) then
    raise exception 'Each Lunchbox or Set needs a whole quantity, a size for Sets, and a valid package composition.';
  end if;
  if exists(select 1 from jsonb_to_recordset(p_packages) as x(recipe_key text)
    group by lower(btrim(recipe_key)) having count(*)>1) then raise exception 'Recipe keys must be unique.'; end if;
  if exists(select 1 from jsonb_to_recordset(p_lines) as x(size text,color text,quantity numeric,package_type text,design_id bigint,package_key text,component_bangles_per_package numeric)
    left join jsonb_to_recordset(p_packages) as p(recipe_key text,package_type text,size text,quantity numeric,design_id bigint,bangles_per_package numeric)
      on p.recipe_key=x.package_key
    where x.package_type<>'12-Churi Dibbi' and (p.recipe_key is null or p.package_type<>x.package_type
      or (x.package_type='Lunchbox' and p.design_id<>x.design_id)
      or abs(x.quantity - p.quantity*x.component_bangles_per_package) > 0.000001)) then
    raise exception 'Each component must match its package recipe and quantity (packages x bangles per package).';
  end if;
  if exists(select 1 from jsonb_to_recordset(p_lines) as x(size text,color text,design_id bigint,package_key text)
    group by coalesce(x.package_key,''),x.design_id,lower(btrim(x.size)),lower(btrim(x.color)) having count(*)>1) then
    raise exception 'Combine duplicate recipe, design, size, and color rows.';
  end if;
  if exists(select 1 from jsonb_to_recordset(p_lines) as x(design_id bigint)
    left join public.designs d on d.id=x.design_id where d.id is null) then raise exception 'Choose a saved design for every row.'; end if;

  select count(distinct d.id),count(distinct d.bangle_type),min(d.name),min(d.bangle_type)
    into v_design_count,v_type_count,v_header_design,v_header_type
  from (select distinct design_id from jsonb_to_recordset(p_lines) as x(design_id bigint)) q
  join public.designs d on d.id=q.design_id;
  insert into public.churi_work_orders(party_name,customer_id,design,bangle_type,order_description,order_date,design_id,bangle_precolored)
  values(v_customer.name,v_customer.id,case when v_design_count=1 then v_header_design else 'Multiple designs' end,
    case when v_type_count=1 then v_header_type else null end,coalesce(p_order_description,''),p_order_date,
    case when v_design_count=1 then (select min(design_id) from jsonb_to_recordset(p_lines) as x(design_id bigint)) else null end,
    false) returning id into v_order_id;

  for v_package in select * from jsonb_to_recordset(p_packages) as x(recipe_key text,package_type text,size text,quantity numeric,design_id bigint,bangles_per_package numeric) loop
    insert into public.churi_work_order_packages(order_id,recipe_key,package_type,design_id,size,quantity,bangles_per_package)
    values(v_order_id,btrim(v_package.recipe_key),v_package.package_type,v_package.design_id,nullif(btrim(coalesce(v_package.size,'')),''),v_package.quantity,v_package.bangles_per_package);
  end loop;

  for v_line in select * from jsonb_to_recordset(p_lines) as x(size text,color text,quantity numeric,package_type text,design_id bigint,package_key text,component_bangles_per_package numeric)
  loop
    select * into v_design from public.designs where id=v_line.design_id;
    v_factor:=v_line.component_bangles_per_package;
    if v_line.package_type='12-Churi Dibbi' and v_factor<>12 then raise exception 'A 12-Churi Dibbi contains 12 bangles.'; end if;
    if v_line.package_type='Lunchbox' and v_factor<>trunc(v_factor) then raise exception 'Lunchbox components must use whole bangles.'; end if;
    if v_line.package_type='Set' and (v_factor<>trunc(v_factor) or v_factor>12) then raise exception 'Each Set component must be a whole number of bangles.'; end if;
    v_markup:=coalesce(nullif(v_design.model->>'markup_rate','')::numeric,0.15);
    v_piece_price:=case v_line.package_type
      when 'Lunchbox' then coalesce((v_design.model->>'lunchbox_selling_price')::numeric,0)/72
      else coalesce((v_design.model->>'churi_selling_price')::numeric,0)/12 end;
    v_piece_cost:=v_piece_price/(1+v_markup);
    v_package_id:=null;
    if v_line.package_type<>'12-Churi Dibbi' then
      select id,quantity into v_package_id,v_package_qty from public.churi_work_order_packages where order_id=v_order_id and recipe_key=btrim(v_line.package_key);
      if v_line.package_type='Set' and lower(btrim(v_line.size))<>(select lower(size) from public.churi_work_order_packages where id=v_package_id) then
        raise exception 'Every bangle in a Set must use the Set size.';
      end if;
    end if;
    insert into public.churi_work_order_lines(
      order_id,size,color,ordered_toda,ordered_quantity,package_type,initial_stage,initial_unit,
      unit_price_snapshot,line_total_snapshot,unit_cost_snapshot,line_cost_snapshot,
      design_id,design_name_snapshot,bangle_type,package_id,component_bangles_per_package
    ) values (
      v_order_id,btrim(v_line.size),btrim(v_line.color),v_line.quantity/298,
      case when v_line.package_type='12-Churi Dibbi' then v_line.quantity/12 else v_line.quantity end,
      v_line.package_type,'order_received',case when v_line.package_type='12-Churi Dibbi' then '12-Churi Dibbi' else 'Bangle' end,
      v_piece_price,v_line.quantity*v_piece_price,v_piece_cost,v_line.quantity*v_piece_cost,
      v_design.id,v_design.name,v_design.bangle_type,v_package_id,v_factor
    );
    v_total:=v_total+v_line.quantity*v_piece_price;
  end loop;

  if exists(select 1 from public.churi_work_order_packages p where p.order_id=v_order_id and
    abs(coalesce((select sum(l.component_bangles_per_package) from public.churi_work_order_lines l where l.package_id=p.id),0)-p.bangles_per_package)>0.000001) then
    raise exception 'Every Lunchbox must contain 72 bangles, and every Set exactly 12.';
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

-- Clearing the workshop also clears the new stock ledger (it is linked to
-- order lines, so order deletion already removes allocations; adjustments
-- have no order line).
create or replace function public.clear_workshop_orders_and_inventory()
returns void language plpgsql security definer set search_path = '' as $function$
begin
  if auth.uid() is null or not exists (select 1 from public.staff where user_id=auth.uid() and role='owner') then
    raise exception 'Only the workshop owner can clear orders and inventory.';
  end if;
  delete from public.churi_work_orders where true;
  delete from public.churi_order_groups where true;
  delete from public.churi_purchase_orders where true;
  delete from public.coloring_batches where true;
  delete from public.churi_katta_stock_events where true;
  delete from public.churi_advance_stock where true;
  delete from public.churi_finished_stock where true;
  delete from public.inventory_transactions where true;
  delete from public.inventory_sheet_batches where true;
  delete from public.inventory_rhinestone_items where true;
end;
$function$;
