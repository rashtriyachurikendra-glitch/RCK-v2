-- Normalize party orders around customers, preserve the selling price quoted
-- when an order is created, and support partial customer payments.

create table public.churi_customers (
  id bigint generated always as identity primary key,
  name text not null check (btrim(name) <> ''),
  phone text not null default '',
  note text not null default '',
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);
create unique index churi_customers_name_lower_idx
  on public.churi_customers (lower(btrim(name)));

alter table public.churi_work_orders
  add column customer_id bigint references public.churi_customers(id) on delete restrict;
alter table public.churi_work_order_lines
  add column unit_price_snapshot numeric(18,6) not null default 0 check (unit_price_snapshot >= 0),
  add column line_total_snapshot numeric(18,6) not null default 0 check (line_total_snapshot >= 0);

-- Preserve existing mock/workshop records by creating one customer for each
-- distinct party name and attaching the old orders to that customer.
insert into public.churi_customers(name)
select distinct on (lower(btrim(party_name))) btrim(party_name)
from public.churi_work_orders
where order_kind = 'party' and btrim(coalesce(party_name, '')) <> ''
order by lower(btrim(party_name)), btrim(party_name);

update public.churi_work_orders o
set customer_id = c.id
from public.churi_customers c
where o.order_kind = 'party'
  and lower(btrim(o.party_name)) = lower(btrim(c.name));

update public.churi_work_order_lines l
set unit_price_snapshot = case l.package_type
      when '12-Churi Dibbi' then coalesce((d.model->>'churi_selling_price')::numeric, 0)
      when 'Lunchbox' then coalesce((d.model->>'lunchbox_selling_price')::numeric, 0)
      else 0
    end,
    line_total_snapshot = l.ordered_quantity * case l.package_type
      when '12-Churi Dibbi' then coalesce((d.model->>'churi_selling_price')::numeric, 0)
      when 'Lunchbox' then coalesce((d.model->>'lunchbox_selling_price')::numeric, 0)
      else 0
    end
from public.churi_work_orders o
join public.designs d on d.id = o.design_id
where l.order_id = o.id and o.order_kind = 'party';

alter table public.churi_work_orders
  add constraint churi_work_orders_party_customer_required
  check (order_kind = 'stock' or customer_id is not null);
create index churi_work_orders_customer_date_idx
  on public.churi_work_orders (customer_id, order_date desc)
  where customer_id is not null;

create table public.churi_customer_account_entries (
  id bigint generated always as identity primary key,
  customer_id bigint not null references public.churi_customers(id) on delete restrict,
  order_id bigint not null references public.churi_work_orders(id) on delete cascade,
  entry_type text not null check (entry_type in ('order_charge', 'payment')),
  amount numeric(18,6) not null check (amount >= 0),
  occurred_at date not null default current_date,
  note text not null default '',
  created_at timestamptz not null default now(),
  check (entry_type = 'order_charge' or amount > 0)
);
create unique index churi_customer_one_order_charge_idx
  on public.churi_customer_account_entries (order_id)
  where entry_type = 'order_charge';
create index churi_customer_account_entries_customer_idx
  on public.churi_customer_account_entries (customer_id, occurred_at desc, id desc);
create index churi_customer_account_entries_order_idx
  on public.churi_customer_account_entries (order_id, occurred_at desc, id desc);

-- Seed the historical order-charge ledger from the quoted line snapshots.
insert into public.churi_customer_account_entries(customer_id, order_id, entry_type, amount, occurred_at, note)
select o.customer_id, o.id, 'order_charge', coalesce(sum(l.line_total_snapshot), 0), o.order_date, 'Order amount'
from public.churi_work_orders o
left join public.churi_work_order_lines l on l.order_id = o.id
where o.order_kind = 'party' and o.customer_id is not null
group by o.customer_id, o.id, o.order_date
on conflict (order_id) where entry_type = 'order_charge' do nothing;

alter table public.churi_customers enable row level security;
alter table public.churi_customers force row level security;
create policy churi_customers_staff on public.churi_customers
  for all to authenticated using ((select private.is_staff()))
  with check ((select private.is_staff()));

alter table public.churi_customer_account_entries enable row level security;
alter table public.churi_customer_account_entries force row level security;
create policy churi_customer_account_entries_staff on public.churi_customer_account_entries
  for all to authenticated using ((select private.is_staff()))
  with check ((select private.is_staff()));

grant select, insert, update on public.churi_customers to authenticated;
grant select, insert on public.churi_customer_account_entries to authenticated;
grant usage, select on sequence public.churi_customers_id_seq,
  public.churi_customer_account_entries_id_seq to authenticated;

create view public.churi_customer_order_balances
with (security_invoker = true)
as
select o.customer_id, o.id as order_id, o.order_date, o.party_name, o.design,
  o.design_id, o.order_description,
  coalesce(sum(e.amount) filter (where e.entry_type = 'order_charge'), 0) as charged_amount,
  coalesce(sum(e.amount) filter (where e.entry_type = 'payment'), 0) as paid_amount,
  coalesce(sum(e.amount) filter (where e.entry_type = 'order_charge'), 0)
    - coalesce(sum(e.amount) filter (where e.entry_type = 'payment'), 0) as pending_amount
from public.churi_work_orders o
left join public.churi_customer_account_entries e on e.order_id = o.id
where o.order_kind = 'party' and o.customer_id is not null
group by o.customer_id, o.id, o.order_date, o.party_name, o.design,
  o.design_id, o.order_description;

create view public.churi_customer_account_balances
with (security_invoker = true)
as
select c.id as customer_id,
  coalesce(sum(b.charged_amount), 0) as charged_amount,
  coalesce(sum(b.paid_amount), 0) as paid_amount,
  coalesce(sum(b.pending_amount), 0) as pending_amount
from public.churi_customers c
left join public.churi_customer_order_balances b on b.customer_id = c.id
group by c.id;
grant select on public.churi_customer_order_balances,
  public.churi_customer_account_balances to authenticated;

create or replace function public.create_churi_customer(
  p_name text, p_phone text default '', p_note text default ''
)
returns bigint
language plpgsql security invoker set search_path = '' as $function$
declare v_id bigint;
begin
  if not (select private.is_staff()) then raise exception 'Not a workshop staff member.'; end if;
  if btrim(coalesce(p_name, '')) = '' then raise exception 'Enter the customer name.'; end if;
  insert into public.churi_customers(name, phone, note)
  values (btrim(p_name), btrim(coalesce(p_phone, '')), btrim(coalesce(p_note, '')))
  returning id into v_id;
  return v_id;
end;
$function$;

-- Remove legacy RPC overloads so every newly created party order is linked to
-- a customer and receives a price snapshot in the same transaction.
drop function if exists public.create_churi_work_order_matrix(text, bigint, text, date, jsonb);
drop function if exists public.create_churi_work_order_matrix(text, bigint, text, date, jsonb, boolean);

create function public.create_churi_work_order_matrix(
  p_customer_id bigint,
  p_design_id bigint,
  p_order_description text,
  p_order_date date,
  p_lines jsonb,
  p_bangle_precolored boolean
)
returns bigint
language plpgsql security invoker set search_path = '' as $function$
declare
  v_order_id bigint;
  v_customer public.churi_customers%rowtype;
  v_design public.designs%rowtype;
  v_type public.churi_bangle_types%rowtype;
  v_line record;
  v_bangle_count numeric;
  v_unit_price numeric;
  v_total numeric := 0;
begin
  if not (select private.is_staff()) then raise exception 'Not a workshop staff member.'; end if;
  select * into v_customer from public.churi_customers where id = p_customer_id and is_active;
  if v_customer.id is null then raise exception 'Choose an active customer.'; end if;
  select * into v_design from public.designs where id = p_design_id;
  if v_design.id is null then raise exception 'Choose a saved design.'; end if;
  select * into v_type from public.churi_bangle_types where name = v_design.bangle_type;
  if p_bangle_precolored and not v_type.can_buy_precolored then
    raise exception 'This bangle type is not configured for pre-colored purchases.';
  end if;
  if p_order_date is null then raise exception 'Choose the order date.'; end if;
  if p_lines is null or jsonb_typeof(p_lines) <> 'array' then raise exception 'Enter the order quantities.'; end if;
  if exists (
    select 1 from jsonb_to_recordset(p_lines) as x(size text, color text, package_type text, quantity numeric)
    where btrim(coalesce(x.size, '')) = '' or btrim(coalesce(x.color, '')) = ''
      or coalesce(x.quantity, 0) <= 0 or x.package_type not in ('12-Churi Dibbi', 'Lunchbox')
  ) then raise exception 'Each order row needs a size, color, positive quantity, and package type.'; end if;
  if not exists (
    select 1 from jsonb_to_recordset(p_lines) as x(size text, color text, package_type text, quantity numeric)
    where coalesce(x.quantity, 0) > 0
  ) then raise exception 'Enter a positive quantity for at least one size and color.'; end if;
  if (select count(*) from jsonb_to_recordset(p_lines) as x(size text, color text, package_type text, quantity numeric) where coalesce(x.quantity,0)>0)<>
     (select count(distinct lower(btrim(x.size))||'|'||lower(btrim(x.color))||'|'||x.package_type) from jsonb_to_recordset(p_lines) as x(size text, color text, package_type text, quantity numeric) where coalesce(x.quantity,0)>0) then
    raise exception 'Combine duplicate size, color, and package rows before saving.';
  end if;

  insert into public.churi_work_orders(
    party_name, customer_id, design, bangle_type, order_description,
    order_date, design_id, bangle_precolored
  ) values (
    v_customer.name, v_customer.id, v_design.name, v_design.bangle_type,
    coalesce(p_order_description, ''), p_order_date, p_design_id,
    coalesce(p_bangle_precolored, false)
  ) returning id into v_order_id;

  for v_line in
    select * from jsonb_to_recordset(p_lines) as x(size text, color text, package_type text, quantity numeric)
    where coalesce(x.quantity, 0) > 0
  loop
    v_bangle_count := case v_line.package_type when '12-Churi Dibbi' then 12 when 'Lunchbox' then 72 else 298 end;
    v_unit_price := case v_line.package_type
      when '12-Churi Dibbi' then coalesce((v_design.model->>'churi_selling_price')::numeric, 0)
      when 'Lunchbox' then coalesce((v_design.model->>'lunchbox_selling_price')::numeric, 0)
      else 0
    end;
    insert into public.churi_work_order_lines(
      order_id, size, color, ordered_toda, ordered_quantity, package_type,
      unit_price_snapshot, line_total_snapshot
    ) values (
      v_order_id, btrim(v_line.size), btrim(v_line.color),
      v_line.quantity * v_bangle_count / 298, v_line.quantity, v_line.package_type,
      v_unit_price, v_line.quantity * v_unit_price
    );
    v_total := v_total + v_line.quantity * v_unit_price;
  end loop;

  insert into public.churi_customer_account_entries(customer_id, order_id, entry_type, amount, occurred_at, note)
  values (v_customer.id, v_order_id, 'order_charge', v_total, p_order_date, 'Order amount');
  return v_order_id;
end;
$function$;

create or replace function public.record_churi_customer_payment(
  p_order_id bigint, p_amount numeric, p_paid_at date default current_date, p_note text default ''
)
returns bigint
language plpgsql security invoker set search_path = '' as $function$
declare
  v_order public.churi_work_orders%rowtype;
  v_charged numeric;
  v_paid numeric;
  v_id bigint;
begin
  if not (select private.is_staff()) then raise exception 'Not a workshop staff member.'; end if;
  if coalesce(p_amount, 0) <= 0 then raise exception 'Enter a positive payment amount.'; end if;
  if p_paid_at is null then raise exception 'Choose the payment date.'; end if;
  select * into v_order from public.churi_work_orders where id = p_order_id for update;
  if v_order.id is null or v_order.order_kind <> 'party' or v_order.customer_id is null then
    raise exception 'Customer order not found.';
  end if;
  select coalesce(sum(amount) filter (where entry_type = 'order_charge'), 0),
         coalesce(sum(amount) filter (where entry_type = 'payment'), 0)
    into v_charged, v_paid
  from public.churi_customer_account_entries where order_id = p_order_id;
  if p_amount > v_charged - v_paid + 0.000001 then
    raise exception 'Payment is greater than the pending amount for this order.';
  end if;
  insert into public.churi_customer_account_entries(customer_id, order_id, entry_type, amount, occurred_at, note)
  values (v_order.customer_id, v_order.id, 'payment', p_amount, p_paid_at, btrim(coalesce(p_note, '')))
  returning id into v_id;
  return v_id;
end;
$function$;

revoke all on function public.create_churi_customer(text, text, text) from public, anon;
revoke all on function public.create_churi_work_order_matrix(bigint, bigint, text, date, jsonb, boolean) from public, anon;
revoke all on function public.record_churi_customer_payment(bigint, numeric, date, text) from public, anon;
grant execute on function public.create_churi_customer(text, text, text) to authenticated;
grant execute on function public.create_churi_work_order_matrix(bigint, bigint, text, date, jsonb, boolean) to authenticated;
grant execute on function public.record_churi_customer_payment(bigint, numeric, date, text) to authenticated;

-- Katta can include Ganda fractions. Toda stays whole; Katta is recorded with
-- its fractional precision in the existing stage-unit conversion logic.
alter table public.churi_workflow_movements
  drop constraint if exists churi_whole_toda_katta_transfers;
alter table public.churi_workflow_movements
  add constraint churi_whole_toda_katta_transfers
  check (
    to_stage not in ('bought_from_stock', 'sent_for_coloring', 'colored_received')
    or to_quantity = trunc(to_quantity)
  );
