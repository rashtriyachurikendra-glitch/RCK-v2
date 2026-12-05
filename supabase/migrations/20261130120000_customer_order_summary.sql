-- One row per customer order with everything the customer page needs:
-- what was ordered and delivered, what we quoted, what it has cost so far,
-- and what has been paid and is still due.
--
-- Cost so far =
--     Katta taken from stock   (Katta x cost of one Katta when it was taken)
--   + karigar labour/thekedari, less deductions charged to the karigar
--   + design material handed to karigars or bought by them, less what came back
--   + packing for what has been delivered (current dibbi / lunchbox rates;
--     a Set is packed in a dibbi)
-- Estimated cost is the design manufacturing cost saved when the order was taken.
create or replace view public.churi_customer_order_summary
with (security_invoker = true) as
with lines as (
  select l.order_id,
    sum(case when l.package_type = '12-Churi Dibbi' then l.ordered_quantity * 12 else l.ordered_quantity end) as ordered_bangles,
    sum(case when l.package_type = '12-Churi Dibbi' then l.ordered_quantity else 0 end) as dibbis_ordered,
    sum(l.line_cost_snapshot) as estimated_cost,
    count(distinct l.design_id) as design_count
  from public.churi_work_order_lines l group by l.order_id
), dibbi_delivered as (
  select l.order_id,
    sum(m.to_quantity) as dibbis_delivered,
    sum(m.to_quantity * 12 * l.unit_price_snapshot) as delivered_value
  from public.churi_workflow_movements m
  join public.churi_work_order_lines l on l.id = m.order_line_id
  where m.to_stage = 'out_for_delivery' and l.package_id is null and m.to_unit = '12-Churi Dibbi'
  group by l.order_id
), packages as (
  select p.order_id,
    sum(p.quantity) filter (where p.package_type = 'Lunchbox') as lunchboxes_ordered,
    sum(p.quantity) filter (where p.package_type = 'Set') as sets_ordered,
    sum(d.delivered) filter (where p.package_type = 'Lunchbox') as lunchboxes_delivered,
    sum(d.delivered) filter (where p.package_type = 'Set') as sets_delivered,
    sum(d.delivered * p.unit_price_snapshot) as delivered_value
  from public.churi_work_order_packages p
  left join (select package_id, sum(quantity) as delivered from public.churi_work_order_package_deliveries group by package_id) d on d.package_id = p.id
  group by p.order_id
), katta as (
  select l.order_id, sum(-e.quantity_delta) as katta_taken, sum(-e.quantity_delta * e.katta_cost_snapshot) as katta_cost
  from public.churi_katta_stock_events e join public.churi_work_order_lines l on l.id = e.order_line_id
  where e.event_type = 'allocated_to_order'
  group by l.order_id
), karigar as (
  select e.order_id,
    sum(e.amount) filter (where e.entry_type in ('labour','thekedari')) as labour_cost,
    sum(e.amount) filter (where e.entry_type in ('bangle_breakage','material_wastage','material_breakage')) as karigar_deductions
  from public.churi_karigar_account_entries e where e.order_id is not null
  group by e.order_id
), materials as (
  select e.order_id, sum(e.custody_value_delta) as material_cost
  from public.costing_material_inventory_events e
  where e.order_id is not null and e.event_type in ('issued','market_purchase','returned')
  group by e.order_id
), money as (
  select e.order_id,
    coalesce(sum(e.amount) filter (where e.entry_type = 'order_charge'), 0) as quoted_amount,
    coalesce(sum(e.amount) filter (where e.entry_type = 'payment'), 0) as paid_amount
  from public.churi_customer_account_entries e group by e.order_id
), rates as (
  select coalesce((select value from public.global_prices where key = 'dibbi_packing'), 0) as dibbi_packing,
         coalesce((select value from public.global_prices where key = 'lunchbox_packing'), 0) as lunchbox_packing
)
select o.id as order_id, o.customer_id, o.order_date, o.party_name, o.design, o.order_description,
  coalesce(li.ordered_bangles, 0) as ordered_bangles,
  coalesce(li.design_count, 0) as design_count,
  coalesce(li.dibbis_ordered, 0) as dibbis_ordered,
  coalesce(dd.dibbis_delivered, 0) as dibbis_delivered,
  coalesce(pk.lunchboxes_ordered, 0) as lunchboxes_ordered,
  coalesce(pk.lunchboxes_delivered, 0) as lunchboxes_delivered,
  coalesce(pk.sets_ordered, 0) as sets_ordered,
  coalesce(pk.sets_delivered, 0) as sets_delivered,
  coalesce(dd.delivered_value, 0) + coalesce(pk.delivered_value, 0) as delivered_value,
  mo.quoted_amount,
  coalesce(li.estimated_cost, 0) as estimated_cost,
  coalesce(ka.katta_taken, 0) as katta_taken,
  coalesce(ka.katta_cost, 0) as katta_cost,
  coalesce(kg.labour_cost, 0) as labour_cost,
  coalesce(kg.karigar_deductions, 0) as karigar_deductions,
  coalesce(ma.material_cost, 0) as material_cost,
  coalesce(dd.dibbis_delivered, 0) * r.dibbi_packing
    + coalesce(pk.sets_delivered, 0) * r.dibbi_packing
    + coalesce(pk.lunchboxes_delivered, 0) * r.lunchbox_packing as packing_cost,
  coalesce(ka.katta_cost, 0) + coalesce(kg.labour_cost, 0) + coalesce(kg.karigar_deductions, 0) + coalesce(ma.material_cost, 0)
    + coalesce(dd.dibbis_delivered, 0) * r.dibbi_packing + coalesce(pk.sets_delivered, 0) * r.dibbi_packing
    + coalesce(pk.lunchboxes_delivered, 0) * r.lunchbox_packing as cost_so_far,
  mo.paid_amount,
  mo.quoted_amount - mo.paid_amount as pending_amount,
  (coalesce(dd.dibbis_delivered, 0) >= coalesce(li.dibbis_ordered, 0) - 0.000001
    and coalesce(pk.lunchboxes_delivered, 0) >= coalesce(pk.lunchboxes_ordered, 0) - 0.000001
    and coalesce(pk.sets_delivered, 0) >= coalesce(pk.sets_ordered, 0) - 0.000001
    and coalesce(li.ordered_bangles, 0) > 0) as fully_delivered
from public.churi_work_orders o
cross join rates r
left join lines li on li.order_id = o.id
left join dibbi_delivered dd on dd.order_id = o.id
left join packages pk on pk.order_id = o.id
left join katta ka on ka.order_id = o.id
left join karigar kg on kg.order_id = o.id
left join materials ma on ma.order_id = o.id
left join money mo on mo.order_id = o.id
where o.order_kind = 'party' and o.customer_id is not null;
grant select on public.churi_customer_order_summary to authenticated;
