create table public.churi_color_parcha (
  id bigint generated always as identity primary key,
  order_id bigint not null references public.churi_purchase_orders(id) on delete cascade,
  color text not null check (btrim(color) <> ''),
  parcha_toda numeric(18,6) not null check (parcha_toda > 0),
  parcha_date date not null default current_date,
  note text not null default '',
  created_at timestamptz not null default now()
);
create index churi_color_parcha_order_idx on public.churi_color_parcha(order_id);

create table public.churi_color_returns (
  id bigint generated always as identity primary key,
  order_group_id bigint not null references public.churi_order_groups(id) on delete cascade,
  color text not null check (btrim(color) <> ''),
  returned_toda numeric(18,6) not null check (returned_toda > 0),
  returned_date date not null default current_date,
  note text not null default '',
  created_at timestamptz not null default now()
);
create index churi_color_returns_group_color_idx on public.churi_color_returns(order_group_id,lower(color));

create table public.churi_color_katta_preparations (
  id bigint generated always as identity primary key,
  order_group_id bigint not null references public.churi_order_groups(id) on delete cascade,
  color text not null check (btrim(color) <> ''),
  toda_prepared numeric(18,6) not null check (toda_prepared > 0),
  katta_recorded numeric(18,6) not null check (katta_recorded >= 0),
  prepared_date date not null default current_date,
  note text not null default '',
  created_at timestamptz not null default now()
);
create index churi_color_katta_group_color_idx on public.churi_color_katta_preparations(order_group_id,lower(color));

do $$ declare t text; begin
  foreach t in array array['churi_color_parcha','churi_color_returns','churi_color_katta_preparations'] loop
    execute format('alter table public.%I enable row level security',t);
    execute format('alter table public.%I force row level security',t);
    execute format('create policy %I on public.%I for all to authenticated using ((select private.is_staff())) with check ((select private.is_staff()))',t||'_staff',t);
  end loop;
end $$;
grant select,insert,update,delete on public.churi_color_parcha,public.churi_color_returns,public.churi_color_katta_preparations to authenticated;
grant usage,select on sequence public.churi_color_parcha_id_seq,public.churi_color_returns_id_seq,public.churi_color_katta_preparations_id_seq to authenticated;

-- Supplier receipt records only received Toda. Colour allocation is a distinct Parcha step.
drop function public.receive_churi_order(bigint,numeric,text,date,date,text);
create function public.receive_churi_order(p_order_id bigint,p_received_toda numeric,p_received_date date,p_note text default '')
returns void language plpgsql security invoker set search_path = '' as $$
declare v_order public.churi_purchase_orders%rowtype; v_received numeric;
begin
  if not (select private.is_staff()) then raise exception 'Not a workshop staff member.'; end if;
  select * into v_order from public.churi_purchase_orders where id=p_order_id for update;
  if v_order.id is null then raise exception 'Churi purchase order not found.'; end if;
  select coalesce(sum(received_toda),0) into v_received from public.churi_order_receipts where order_id=p_order_id;
  if coalesce(p_received_toda,0)<=0 or p_received_toda>v_order.ordered_toda-v_received+0.000000001 then raise exception 'Received Toda must be positive and cannot exceed the unreceived order quantity.'; end if;
  if p_received_date is null then raise exception 'Choose the supplier receipt date.'; end if;
  insert into public.churi_order_receipts(order_id,received_toda,received_at,note) values(p_order_id,p_received_toda,p_received_date::timestamptz,coalesce(p_note,''));
end;
$$;
revoke all on function public.receive_churi_order(bigint,numeric,date,text) from public,anon;
grant execute on function public.receive_churi_order(bigint,numeric,date,text) to authenticated;

create function public.record_churi_color_parcha(p_order_id bigint,p_color text,p_parcha_toda numeric,p_parcha_date date,p_note text default '')
returns bigint language plpgsql security invoker set search_path = '' as $$
declare v_order public.churi_purchase_orders%rowtype; v_received numeric; v_parcha numeric; v_id bigint;
begin
  if not (select private.is_staff()) then raise exception 'Not a workshop staff member.'; end if;
  select * into v_order from public.churi_purchase_orders where id=p_order_id for update;
  if v_order.id is null then raise exception 'Churi purchase order not found.'; end if;
  if v_order.order_group_id is null then raise exception 'Add this old order under a dated multi-size purchase first.'; end if;
  if btrim(coalesce(p_color,''))='' then raise exception 'Enter the colour name.'; end if;
  if p_parcha_date is null then raise exception 'Choose the Parcha date.'; end if;
  select coalesce(sum(received_toda),0) into v_received from public.churi_order_receipts where order_id=p_order_id;
  select coalesce(sum(parcha_toda),0) into v_parcha from public.churi_color_parcha where order_id=p_order_id;
  if coalesce(p_parcha_toda,0)<=0 or p_parcha_toda>v_received-v_parcha+0.000000001 then raise exception 'Parcha Toda must be positive and cannot exceed received purchased Toda for this size.'; end if;
  insert into public.churi_color_parcha(order_id,color,parcha_toda,parcha_date,note) values(p_order_id,btrim(p_color),p_parcha_toda,p_parcha_date,coalesce(p_note,'')) returning id into v_id;
  return v_id;
end;
$$;

create function public.record_churi_color_return(p_order_group_id bigint,p_color text,p_returned_toda numeric,p_returned_date date,p_note text default '')
returns bigint language plpgsql security invoker set search_path = '' as $$
declare v_parcha numeric; v_received numeric; v_id bigint;
begin
  if not (select private.is_staff()) then raise exception 'Not a workshop staff member.'; end if;
  if btrim(coalesce(p_color,''))='' or p_returned_date is null then raise exception 'Enter the colour and return date.'; end if;
  select coalesce(sum(p.parcha_toda),0) into v_parcha from public.churi_color_parcha p join public.churi_purchase_orders o on o.id=p.order_id where o.order_group_id=p_order_group_id and lower(p.color)=lower(btrim(p_color));
  select coalesce(sum(returned_toda),0) into v_received from public.churi_color_returns where order_group_id=p_order_group_id and lower(color)=lower(btrim(p_color));
  if coalesce(p_returned_toda,0)<=0 or p_returned_toda>v_parcha-v_received+0.000000001 then raise exception 'Returned Toda must be positive and cannot exceed Parcha Toda recorded for this colour.'; end if;
  insert into public.churi_color_returns(order_group_id,color,returned_toda,returned_date,note) values(p_order_group_id,btrim(p_color),p_returned_toda,p_returned_date,coalesce(p_note,'')) returning id into v_id;
  return v_id;
end;
$$;

create function public.record_churi_color_katta(p_order_group_id bigint,p_color text,p_toda_prepared numeric,p_katta_recorded numeric,p_prepared_date date,p_note text default '')
returns bigint language plpgsql security invoker set search_path = '' as $$
declare v_returned numeric; v_prepared numeric; v_id bigint;
begin
  if not (select private.is_staff()) then raise exception 'Not a workshop staff member.'; end if;
  if btrim(coalesce(p_color,''))='' or p_prepared_date is null then raise exception 'Enter the colour and Katta preparation date.'; end if;
  select coalesce(sum(returned_toda),0) into v_returned from public.churi_color_returns where order_group_id=p_order_group_id and lower(color)=lower(btrim(p_color));
  select coalesce(sum(toda_prepared),0) into v_prepared from public.churi_color_katta_preparations where order_group_id=p_order_group_id and lower(color)=lower(btrim(p_color));
  if coalesce(p_toda_prepared,0)<=0 or p_toda_prepared>v_returned-v_prepared+0.000000001 then raise exception 'Toda prepared must be positive and cannot exceed returned Toda for this colour.'; end if;
  if p_katta_recorded is null or p_katta_recorded<0 then raise exception 'Actual Katta cannot be negative.'; end if;
  insert into public.churi_color_katta_preparations(order_group_id,color,toda_prepared,katta_recorded,prepared_date,note) values(p_order_group_id,btrim(p_color),p_toda_prepared,p_katta_recorded,p_prepared_date,coalesce(p_note,'')) returning id into v_id;
  return v_id;
end;
$$;

revoke all on function public.record_churi_color_parcha(bigint,text,numeric,date,text) from public,anon;
revoke all on function public.record_churi_color_return(bigint,text,numeric,date,text) from public,anon;
revoke all on function public.record_churi_color_katta(bigint,text,numeric,numeric,date,text) from public,anon;
grant execute on function public.record_churi_color_parcha(bigint,text,numeric,date,text) to authenticated;
grant execute on function public.record_churi_color_return(bigint,text,numeric,date,text) to authenticated;
grant execute on function public.record_churi_color_katta(bigint,text,numeric,numeric,date,text) to authenticated;
