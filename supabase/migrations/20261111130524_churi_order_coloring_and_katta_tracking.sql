-- Track Churi through supplier purchase, coloring transit, Toda return, and
-- manually recorded Katta conversion. Conversion quantities are never inferred.
create table public.churi_purchase_orders (
  id bigint generated always as identity primary key,
  bangle_type text not null check (bangle_type in ('Panali', 'Chaupela')),
  size text not null,
  color text not null,
  ordered_toda numeric(18, 6) not null check (ordered_toda > 0),
  supplier text not null default '',
  note text not null default '',
  ordered_at timestamptz not null default now()
);

create index churi_purchase_orders_created_idx
  on public.churi_purchase_orders (ordered_at desc);
create index churi_purchase_orders_variant_idx
  on public.churi_purchase_orders (bangle_type, lower(size), lower(color));

create table public.churi_order_receipts (
  id bigint generated always as identity primary key,
  order_id bigint not null references public.churi_purchase_orders (id) on delete cascade,
  received_toda numeric(18, 6) not null check (received_toda > 0),
  received_at timestamptz not null default now(),
  note text not null default ''
);
create index churi_order_receipts_order_idx on public.churi_order_receipts (order_id);

create table public.churi_coloring_batches (
  id bigint generated always as identity primary key,
  order_id bigint not null references public.churi_purchase_orders (id) on delete cascade,
  sent_toda numeric(18, 6) not null check (sent_toda > 0),
  sent_at timestamptz not null default now(),
  note text not null default ''
);
create index churi_coloring_batches_order_idx on public.churi_coloring_batches (order_id);

create table public.churi_coloring_receipts (
  id bigint generated always as identity primary key,
  batch_id bigint not null references public.churi_coloring_batches (id) on delete cascade,
  returned_toda numeric(18, 6) not null check (returned_toda > 0),
  received_at timestamptz not null default now(),
  note text not null default ''
);
create index churi_coloring_receipts_batch_idx on public.churi_coloring_receipts (batch_id);

create table public.churi_katta_conversions (
  id bigint generated always as identity primary key,
  batch_id bigint not null references public.churi_coloring_batches (id) on delete cascade,
  toda_converted numeric(18, 6) not null check (toda_converted > 0),
  katta_recorded numeric(18, 6) not null check (katta_recorded >= 0),
  converted_at timestamptz not null default now(),
  note text not null default ''
);
create index churi_katta_conversions_batch_idx on public.churi_katta_conversions (batch_id);

do $$
declare
  t text;
begin
  foreach t in array array[
    'churi_purchase_orders',
    'churi_order_receipts',
    'churi_coloring_batches',
    'churi_coloring_receipts',
    'churi_katta_conversions'
  ]
  loop
    execute format('alter table public.%I enable row level security', t);
    execute format('alter table public.%I force row level security', t);
    execute format(
      'create policy %I on public.%I for select to authenticated using ((select private.is_staff()))',
      t || '_select', t
    );
    execute format(
      'create policy %I on public.%I for insert to authenticated with check ((select private.is_staff()))',
      t || '_insert', t
    );
    execute format(
      'create policy %I on public.%I for update to authenticated using ((select private.is_staff())) with check ((select private.is_staff()))',
      t || '_update', t
    );
    execute format(
      'create policy %I on public.%I for delete to authenticated using ((select private.is_staff()))',
      t || '_delete', t
    );
  end loop;
end $$;

grant select, insert, update, delete on
  public.churi_purchase_orders,
  public.churi_order_receipts,
  public.churi_coloring_batches,
  public.churi_coloring_receipts,
  public.churi_katta_conversions
to authenticated;
grant usage, select on all sequences in schema public to authenticated;

create or replace function public.create_churi_order(
  p_bangle_type text,
  p_size text,
  p_color text,
  p_ordered_toda numeric,
  p_supplier text default '',
  p_note text default ''
)
returns bigint
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_id bigint;
begin
  if not (select private.is_staff()) then
    raise exception 'Not a workshop staff member.';
  end if;
  if p_bangle_type not in ('Panali', 'Chaupela') then
    raise exception 'Select Panali or Chaupela.';
  end if;
  if btrim(coalesce(p_size, '')) = '' or btrim(coalesce(p_color, '')) = '' then
    raise exception 'Enter a Churi size and colour.';
  end if;
  if coalesce(p_ordered_toda, 0) <= 0 then
    raise exception 'Ordered Toda must be greater than zero.';
  end if;
  insert into public.churi_purchase_orders (
    bangle_type, size, color, ordered_toda, supplier, note
  ) values (
    p_bangle_type, btrim(p_size), btrim(p_color), p_ordered_toda,
    btrim(coalesce(p_supplier, '')), coalesce(p_note, '')
  ) returning id into v_id;
  return v_id;
end;
$$;

create or replace function public.receive_churi_order(
  p_order_id bigint,
  p_received_toda numeric,
  p_note text default ''
)
returns bigint
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_order public.churi_purchase_orders%rowtype;
  v_received numeric;
  v_batch_id bigint;
begin
  if not (select private.is_staff()) then
    raise exception 'Not a workshop staff member.';
  end if;
  select * into v_order
  from public.churi_purchase_orders
  where id = p_order_id
  for update;
  if v_order.id is null then
    raise exception 'Churi purchase order not found.';
  end if;
  select coalesce(sum(received_toda), 0) into v_received
  from public.churi_order_receipts where order_id = p_order_id;
  if coalesce(p_received_toda, 0) <= 0 or p_received_toda > v_order.ordered_toda - v_received + 0.000000001 then
    raise exception 'Received Toda must be positive and cannot exceed the unreceived order quantity.';
  end if;

  insert into public.churi_order_receipts (order_id, received_toda, note)
  values (p_order_id, p_received_toda, coalesce(p_note, ''));
  -- Purchased Churi goes directly to the colorist when received.
  insert into public.churi_coloring_batches (order_id, sent_toda, note)
  values (p_order_id, p_received_toda, coalesce(p_note, ''))
  returning id into v_batch_id;
  return v_batch_id;
end;
$$;

create or replace function public.record_churi_coloring_return(
  p_batch_id bigint,
  p_returned_toda numeric,
  p_note text default ''
)
returns void
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_batch public.churi_coloring_batches%rowtype;
  v_returned numeric;
begin
  if not (select private.is_staff()) then
    raise exception 'Not a workshop staff member.';
  end if;
  select * into v_batch
  from public.churi_coloring_batches
  where id = p_batch_id
  for update;
  if v_batch.id is null then
    raise exception 'Coloring batch not found.';
  end if;
  select coalesce(sum(returned_toda), 0) into v_returned
  from public.churi_coloring_receipts where batch_id = p_batch_id;
  if coalesce(p_returned_toda, 0) <= 0 or p_returned_toda > v_batch.sent_toda - v_returned + 0.000000001 then
    raise exception 'Returned Toda must be positive and cannot exceed the quantity sent for coloring.';
  end if;
  insert into public.churi_coloring_receipts (batch_id, returned_toda, note)
  values (p_batch_id, p_returned_toda, coalesce(p_note, ''));
end;
$$;

create or replace function public.record_churi_katta_conversion(
  p_batch_id bigint,
  p_toda_converted numeric,
  p_katta_recorded numeric,
  p_note text default ''
)
returns bigint
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_batch public.churi_coloring_batches%rowtype;
  v_returned numeric;
  v_converted numeric;
  v_id bigint;
begin
  if not (select private.is_staff()) then
    raise exception 'Not a workshop staff member.';
  end if;
  select * into v_batch
  from public.churi_coloring_batches
  where id = p_batch_id
  for update;
  if v_batch.id is null then
    raise exception 'Coloring batch not found.';
  end if;
  select coalesce(sum(returned_toda), 0) into v_returned
  from public.churi_coloring_receipts where batch_id = p_batch_id;
  select coalesce(sum(toda_converted), 0) into v_converted
  from public.churi_katta_conversions where batch_id = p_batch_id;
  if coalesce(p_toda_converted, 0) <= 0 or p_toda_converted > v_returned - v_converted + 0.000000001 then
    raise exception 'Toda converted must be positive and cannot exceed the returned Toda awaiting conversion.';
  end if;
  if p_katta_recorded is null or p_katta_recorded < 0 then
    raise exception 'Manually recorded Katta cannot be negative.';
  end if;
  insert into public.churi_katta_conversions (
    batch_id, toda_converted, katta_recorded, note
  ) values (
    p_batch_id, p_toda_converted, p_katta_recorded, coalesce(p_note, '')
  ) returning id into v_id;
  return v_id;
end;
$$;

revoke all on function public.create_churi_order(text, text, text, numeric, text, text) from public, anon;
revoke all on function public.receive_churi_order(bigint, numeric, text) from public, anon;
revoke all on function public.record_churi_coloring_return(bigint, numeric, text) from public, anon;
revoke all on function public.record_churi_katta_conversion(bigint, numeric, numeric, text) from public, anon;
grant execute on function public.create_churi_order(text, text, text, numeric, text, text) to authenticated;
grant execute on function public.receive_churi_order(bigint, numeric, text) to authenticated;
grant execute on function public.record_churi_coloring_return(bigint, numeric, text) to authenticated;
grant execute on function public.record_churi_katta_conversion(bigint, numeric, numeric, text) to authenticated;
