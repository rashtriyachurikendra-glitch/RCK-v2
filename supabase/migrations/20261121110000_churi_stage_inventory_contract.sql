-- One database-owned inventory projection for every active Churi order stage.
-- Quantities are accumulated in bangles so unit conversions and wear are
-- reflected consistently; the output is then expressed in each stage's unit.
create or replace view public.churi_inventory_stage_balances
with (security_invoker = true)
as
with line_openings as (
  select
    o.id as order_id,
    o.order_kind,
    o.party_name,
    o.design,
    o.bangle_type,
    o.stock_target,
    o.bangle_precolored,
    o.order_date,
    l.id as order_line_id,
    l.size,
    l.color,
    l.package_type,
    coalesce(l.initial_stage, 'order_received') as initial_stage,
    coalesce(l.initial_unit, l.package_type, 'Toda') as initial_unit,
    coalesce(l.ordered_quantity, l.ordered_toda, 0) as initial_quantity
  from public.churi_work_orders o
  join public.churi_work_order_lines l on l.order_id = o.id
),
events as (
  select
    l.order_id, l.order_line_id, l.initial_stage as stage, l.initial_unit as unit,
    l.initial_quantity * case l.initial_unit
      when '12-Churi Dibbi' then 12 when 'Lunchbox' then 72
      when 'Toda' then 298 when 'Katta' then 164 else 1 end as bangles
  from line_openings l

  union all

  select l.order_id, m.order_line_id, m.from_stage, m.from_unit,
    -m.from_quantity * case m.from_unit
      when '12-Churi Dibbi' then 12 when 'Lunchbox' then 72
      when 'Toda' then 298 when 'Katta' then 164 else 1 end
  from public.churi_workflow_movements m
  join line_openings l on l.order_line_id = m.order_line_id

  union all

  select l.order_id, m.order_line_id, m.to_stage, m.to_unit,
    m.to_quantity * case m.to_unit
      when '12-Churi Dibbi' then 12 when 'Lunchbox' then 72
      when 'Toda' then 298 when 'Katta' then 164 else 1 end
  from public.churi_workflow_movements m
  join line_openings l on l.order_line_id = m.order_line_id

  union all

  select l.order_id, c.order_line_id, c.stage, c.unit,
    -c.quantity * case c.unit
      when '12-Churi Dibbi' then 12 when 'Lunchbox' then 72
      when 'Toda' then 298 when 'Katta' then 164 else 1 end
  from public.churi_workflow_cancellations c
  join line_openings l on l.order_line_id = c.order_line_id

  union all

  select l.order_id, t.order_line_id, t.source_stage, t.source_unit,
    -t.source_quantity * case t.source_unit
      when '12-Churi Dibbi' then 12 when 'Lunchbox' then 72
      when 'Toda' then 298 when 'Katta' then 164 else 1 end
  from public.churi_stock_transfers t
  join line_openings l on l.order_line_id = t.order_line_id
),
normalized as (
  select
    e.order_id,
    e.order_line_id,
    e.stage,
    case e.stage
      when 'order_received' then l.initial_unit
      when 'bought_from_stock' then 'Toda'
      when 'sent_for_coloring' then 'Toda'
      when 'colored_received' then 'Toda'
      when 'received_in_godown' then 'Katta'
      when 'sent_for_designing' then 'Katta'
      when 'finished_received' then 'Katta'
      when 'out_for_delivery' then e.unit
      else e.unit
    end as unit,
    e.bangles
  from events e
  join line_openings l on l.order_line_id = e.order_line_id
),
balances as (
  select order_id, order_line_id, stage, unit, sum(bangles) as bangles
  from normalized
  group by order_id, order_line_id, stage, unit
)
select
  l.order_id,
  l.order_kind,
  l.party_name,
  l.design,
  l.bangle_type,
  l.stock_target,
  l.bangle_precolored,
  l.order_date,
  l.order_line_id,
  l.size,
  l.color,
  l.package_type,
  b.stage,
  case b.stage
    when 'order_received' then 'Order received'
    when 'bought_from_stock' then 'Bought from stock'
    when 'sent_for_coloring' then 'Sent for coloring'
    when 'colored_received' then 'Colored Churi received'
    when 'received_in_godown' then 'Converted to Katta'
    when 'sent_for_designing' then 'Sent for designing · Katta'
    when 'finished_received' then 'Finished product received · Katta'
    when 'out_for_delivery' then 'Out for delivery'
  end as stage_label,
  case b.stage
    when 'order_received' then 1
    when 'bought_from_stock' then 2
    when 'sent_for_coloring' then 3
    when 'colored_received' then 4
    when 'received_in_godown' then 5
    when 'sent_for_designing' then 6
    when 'finished_received' then 7
    when 'out_for_delivery' then 8
  end as stage_position,
  b.unit,
  b.bangles / case b.unit
    when '12-Churi Dibbi' then 12 when 'Lunchbox' then 72
    when 'Toda' then 298 when 'Katta' then 164 else 1 end as quantity,
  b.bangles as quantity_bangles
from balances b
join line_openings l on l.order_id = b.order_id and l.order_line_id = b.order_line_id
where b.bangles > 0.000001;

grant select on public.churi_inventory_stage_balances to authenticated;

-- Advance reserve stock is stored as prepared Katta only. Toda is processed
-- through the stock work order and conversion stages instead of held as stock.
alter table public.churi_advance_stock
  add constraint churi_advance_stock_katta_only_check check (unit = 'Katta') not valid;
alter table public.churi_advance_stock
  validate constraint churi_advance_stock_katta_only_check;

create or replace function public.add_churi_advance_stock(
  p_bangle_type text, p_size text, p_color text, p_quantity numeric,
  p_unit text, p_received_date date, p_note text default ''
)
returns bigint language plpgsql security invoker set search_path = '' as $$
declare v_id bigint;
begin
  if not (select private.is_staff()) then raise exception 'Not a workshop staff member.'; end if;
  if not exists(select 1 from public.churi_bangle_types where name=p_bangle_type) then raise exception 'Choose a valid bangle type.'; end if;
  if btrim(coalesce(p_size,''))='' or btrim(coalesce(p_color,''))='' then raise exception 'Enter the size and colour.'; end if;
  if coalesce(p_quantity,0)<=0 or p_unit<>'Katta' then raise exception 'Advance reserve stock must be entered as Katta.'; end if;
  if p_quantity<>trunc(p_quantity) then raise exception 'Katta quantity must be a whole number.'; end if;
  if p_received_date is null then raise exception 'Choose the received date.'; end if;
  insert into public.churi_advance_stock(bangle_type,size,color,quantity,unit,received_date,note)
  values(p_bangle_type,btrim(p_size),btrim(p_color),p_quantity,'Katta',p_received_date,coalesce(p_note,'')) returning id into v_id;
  return v_id;
end;
$$;
revoke all on function public.add_churi_advance_stock(text,text,text,numeric,text,date,text) from public,anon;
grant execute on function public.add_churi_advance_stock(text,text,text,numeric,text,date,text) to authenticated;
