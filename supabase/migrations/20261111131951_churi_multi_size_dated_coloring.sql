-- A supplier purchase is one dated order with one line per size.
create table public.churi_order_groups (
  id bigint generated always as identity primary key,
  bangle_type text not null check (bangle_type in ('Panali', 'Chaupela')),
  supplier text not null default '',
  note text not null default '',
  order_date date not null default current_date,
  created_at timestamptz not null default now()
);

alter table public.churi_purchase_orders
  add column order_group_id bigint references public.churi_order_groups(id) on delete cascade;
alter table public.churi_coloring_batches
  add column color text not null default '';
update public.churi_coloring_batches b
set color = coalesce(nullif(o.color, ''), 'Unspecified')
from public.churi_purchase_orders o where o.id = b.order_id;

alter table public.churi_order_groups enable row level security;
alter table public.churi_order_groups force row level security;
create policy churi_order_groups_staff on public.churi_order_groups
  for all to authenticated using ((select private.is_staff()))
  with check ((select private.is_staff()));
grant select, insert, update, delete on public.churi_order_groups to authenticated;
grant usage, select on sequence public.churi_order_groups_id_seq to authenticated;

create or replace function public.create_churi_order_group(
  p_bangle_type text, p_order_date date, p_supplier text, p_note text, p_lines jsonb
)
returns bigint language plpgsql security invoker set search_path = '' as $$
declare
  v_group_id bigint;
  v_line record;
begin
  if not (select private.is_staff()) then raise exception 'Not a workshop staff member.'; end if;
  if p_bangle_type not in ('Panali','Chaupela') then raise exception 'Select Panali or Chaupela.'; end if;
  if p_order_date is null then raise exception 'Choose the order date.'; end if;
  if jsonb_typeof(p_lines) <> 'array' or jsonb_array_length(p_lines) = 0 then raise exception 'Add at least one size.'; end if;
  if exists (
    select 1 from jsonb_to_recordset(p_lines) as x(size text, ordered_toda numeric)
    where btrim(coalesce(x.size,'')) = '' or coalesce(x.ordered_toda,0) <= 0
  ) then raise exception 'Every size needs a positive Toda quantity.'; end if;
  if (select count(*) from jsonb_to_recordset(p_lines) as x(size text, ordered_toda numeric)) <>
     (select count(distinct lower(btrim(x.size))) from jsonb_to_recordset(p_lines) as x(size text, ordered_toda numeric))
  then raise exception 'Each size can only appear once in an order.'; end if;
  insert into public.churi_order_groups(bangle_type,supplier,note,order_date)
  values(p_bangle_type,btrim(coalesce(p_supplier,'')),coalesce(p_note,''),p_order_date)
  returning id into v_group_id;
  for v_line in select * from jsonb_to_recordset(p_lines) as x(size text, ordered_toda numeric) loop
    insert into public.churi_purchase_orders(order_group_id,bangle_type,size,color,ordered_toda,supplier,note,ordered_at)
    values(v_group_id,p_bangle_type,btrim(v_line.size),'',v_line.ordered_toda,
      btrim(coalesce(p_supplier,'')),coalesce(p_note,''),p_order_date::timestamptz);
  end loop;
  return v_group_id;
end;
$$;

-- Each partial supplier delivery is recorded against its size and sent to coloring
-- with its own date and chosen color.
drop function public.receive_churi_order(bigint,numeric,text);
create function public.receive_churi_order(
  p_order_id bigint, p_received_toda numeric, p_color text,
  p_received_date date, p_sent_date date, p_note text default ''
)
returns bigint language plpgsql security invoker set search_path = '' as $$
declare
  v_order public.churi_purchase_orders%rowtype;
  v_received numeric;
  v_batch_id bigint;
begin
  if not (select private.is_staff()) then raise exception 'Not a workshop staff member.'; end if;
  select * into v_order from public.churi_purchase_orders where id=p_order_id for update;
  if v_order.id is null then raise exception 'Churi purchase order not found.'; end if;
  select coalesce(sum(received_toda),0) into v_received from public.churi_order_receipts where order_id=p_order_id;
  if coalesce(p_received_toda,0)<=0 or p_received_toda>v_order.ordered_toda-v_received+0.000000001
    then raise exception 'Received Toda must be positive and cannot exceed the unreceived order quantity.'; end if;
  if btrim(coalesce(p_color,''))='' then raise exception 'Enter the color sent for coloring.'; end if;
  if p_received_date is null or p_sent_date is null then raise exception 'Choose the received date and coloring dispatch date.'; end if;
  insert into public.churi_order_receipts(order_id,received_toda,received_at,note)
  values(p_order_id,p_received_toda,p_received_date::timestamptz,coalesce(p_note,''));
  insert into public.churi_coloring_batches(order_id,sent_toda,sent_at,color,note)
  values(p_order_id,p_received_toda,p_sent_date::timestamptz,btrim(p_color),coalesce(p_note,'')) returning id into v_batch_id;
  return v_batch_id;
end;
$$;

revoke all on function public.create_churi_order_group(text,date,text,text,jsonb) from public,anon;
grant execute on function public.create_churi_order_group(text,date,text,text,jsonb) to authenticated;
revoke all on function public.receive_churi_order(bigint,numeric,text,date,date,text) from public,anon;
grant execute on function public.receive_churi_order(bigint,numeric,text,date,date,text) to authenticated;
