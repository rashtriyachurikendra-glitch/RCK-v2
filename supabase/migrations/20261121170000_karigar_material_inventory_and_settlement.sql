-- Karigar assignments, material custody, returns, breakage deductions, and
-- reusable-material inventory are stored as linked transactional records.
create table public.churi_karigars (
  id bigint generated always as identity primary key,
  name text not null check (btrim(name) <> ''),
  phone text not null default '',
  note text not null default '',
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);
create unique index churi_karigars_name_lower_idx on public.churi_karigars (lower(btrim(name)));

alter table public.churi_workflow_movements
  add column karigar_id bigint references public.churi_karigars(id) on delete restrict;

create table public.churi_karigar_assignments (
  id bigint generated always as identity primary key,
  movement_id bigint not null unique references public.churi_workflow_movements(id) on delete cascade,
  order_id bigint not null references public.churi_work_orders(id) on delete cascade,
  order_line_id bigint not null references public.churi_work_order_lines(id) on delete cascade,
  design_id bigint references public.designs(id) on delete set null,
  karigar_id bigint not null references public.churi_karigars(id) on delete restrict,
  assigned_katta numeric(18,6) not null check (assigned_katta > 0),
  material_estimates jsonb not null default '[]'::jsonb check (jsonb_typeof(material_estimates) = 'array'),
  completed_at timestamptz,
  created_at timestamptz not null default now()
);
create index churi_karigar_assignments_karigar_idx on public.churi_karigar_assignments(karigar_id,created_at desc);
create index churi_karigar_assignments_line_idx on public.churi_karigar_assignments(order_line_id,created_at desc);
create index churi_karigar_assignments_order_idx on public.churi_karigar_assignments(order_id,order_line_id);

create table public.churi_karigar_deliveries (
  movement_id bigint primary key references public.churi_workflow_movements(id) on delete cascade,
  assignment_id bigint not null references public.churi_karigar_assignments(id) on delete cascade,
  source_katta numeric(18,6) not null check (source_katta > 0),
  finished_katta numeric(18,6) not null check (finished_katta >= 0),
  wear_bangles numeric(18,6) not null default 0 check (wear_bangles >= 0),
  created_at timestamptz not null default now()
);
create index churi_karigar_deliveries_assignment_idx on public.churi_karigar_deliveries(assignment_id,movement_id);

create table public.costing_material_inventory_events (
  id bigint generated always as identity primary key,
  material_catalog_id bigint not null references public.costing_material_catalog(id) on delete restrict,
  assignment_id bigint references public.churi_karigar_assignments(id) on delete cascade,
  movement_id bigint references public.churi_workflow_movements(id) on delete cascade,
  order_id bigint references public.churi_work_orders(id) on delete set null,
  order_line_id bigint references public.churi_work_order_lines(id) on delete set null,
  karigar_id bigint references public.churi_karigars(id) on delete restrict,
  event_type text not null check (event_type in ('stock_received','issued','market_purchase','returned','broken','consumed')),
  quantity numeric(18,6) not null check (quantity > 0),
  unit_price numeric(18,6) not null check (unit_price >= 0),
  available_quantity_delta numeric(18,6) not null default 0,
  custody_quantity_delta numeric(18,6) not null default 0,
  available_value_delta numeric(18,6) not null default 0,
  custody_value_delta numeric(18,6) not null default 0,
  account_amount_delta numeric(18,6) not null default 0,
  occurred_at date not null default current_date,
  note text not null default '',
  created_at timestamptz not null default now()
);
create index costing_material_events_material_idx on public.costing_material_inventory_events(material_catalog_id,created_at);
create index costing_material_events_assignment_idx on public.costing_material_inventory_events(assignment_id,material_catalog_id,created_at);
create index costing_material_events_karigar_idx on public.costing_material_inventory_events(karigar_id,created_at desc);
create index costing_material_events_order_idx on public.costing_material_inventory_events(order_id,order_line_id,created_at desc);

create table public.churi_karigar_account_entries (
  id bigint generated always as identity primary key,
  karigar_id bigint not null references public.churi_karigars(id) on delete restrict,
  assignment_id bigint references public.churi_karigar_assignments(id) on delete cascade,
  order_id bigint references public.churi_work_orders(id) on delete set null,
  order_line_id bigint references public.churi_work_order_lines(id) on delete set null,
  material_event_id bigint unique references public.costing_material_inventory_events(id) on delete cascade,
  entry_type text not null check (entry_type in ('material_purchase','material_breakage','payment','adjustment')),
  amount numeric(18,6) not null,
  occurred_at date not null default current_date,
  note text not null default '',
  created_at timestamptz not null default now(),
  check ((entry_type = 'material_purchase' and amount >= 0) or
         (entry_type in ('material_breakage','payment') and amount <= 0) or
         entry_type = 'adjustment')
);
create index churi_karigar_account_entries_karigar_idx on public.churi_karigar_account_entries(karigar_id,occurred_at desc,id desc);
create index churi_karigar_account_entries_order_idx on public.churi_karigar_account_entries(order_id,order_line_id,occurred_at desc);

create view public.costing_material_inventory_balances
with (security_invoker = true)
as
select material_catalog_id,
  coalesce(sum(available_quantity_delta),0) as available_quantity,
  coalesce(sum(available_value_delta),0) as available_value,
  coalesce(sum(custody_quantity_delta),0) as with_karigars_quantity,
  coalesce(sum(custody_value_delta),0) as with_karigars_value
from public.costing_material_inventory_events
group by material_catalog_id;

create view public.churi_karigar_account_balances
with (security_invoker = true)
as
select karigar_id, coalesce(sum(amount),0) as payable_balance
from public.churi_karigar_account_entries
group by karigar_id;

do $$
declare t text;
begin
  foreach t in array array[
    'churi_karigars','churi_karigar_assignments','churi_karigar_deliveries',
    'costing_material_inventory_events','churi_karigar_account_entries'
  ] loop
    execute format('alter table public.%I enable row level security',t);
    execute format('alter table public.%I force row level security',t);
    execute format('create policy %I on public.%I for all to authenticated using ((select private.is_staff())) with check ((select private.is_staff()))',t||'_staff',t);
  end loop;
end $$;

grant select,insert,update on public.churi_karigars to authenticated;
grant select,insert,update,delete on public.churi_karigar_assignments,public.churi_karigar_deliveries to authenticated;
grant select,insert on public.costing_material_inventory_events,public.churi_karigar_account_entries to authenticated;
grant select on public.costing_material_inventory_balances,public.churi_karigar_account_balances to authenticated;
grant usage,select on sequence public.churi_karigars_id_seq,public.churi_karigar_assignments_id_seq,public.costing_material_inventory_events_id_seq,public.churi_karigar_account_entries_id_seq to authenticated;

create or replace function public.create_churi_karigar(p_name text,p_phone text default '',p_note text default '')
returns bigint language plpgsql security invoker set search_path = '' as $$
declare v_id bigint;
begin
  if not (select private.is_staff()) then raise exception 'Not a workshop staff member.'; end if;
  if btrim(coalesce(p_name,''))='' then raise exception 'Enter the karigar name.'; end if;
  insert into public.churi_karigars(name,phone,note)
  values(btrim(p_name),btrim(coalesce(p_phone,'')),btrim(coalesce(p_note,'')))
  returning id into v_id;
  return v_id;
end;
$$;

create or replace function public.record_costing_material_stock_receipt(
  p_material_catalog_id bigint,p_quantity numeric,p_received_at date default current_date,p_note text default ''
)
returns bigint language plpgsql security invoker set search_path = '' as $$
declare v_material public.costing_material_catalog%rowtype; v_id bigint;
begin
  if not (select private.is_staff()) then raise exception 'Not a workshop staff member.'; end if;
  select * into v_material from public.costing_material_catalog where id=p_material_catalog_id;
  if v_material.id is null then raise exception 'Select a saved material.'; end if;
  if coalesce(p_quantity,0)<=0 then raise exception 'Enter a positive quantity.'; end if;
  if p_received_at is null then raise exception 'Choose the stock date.'; end if;
  insert into public.costing_material_inventory_events(
    material_catalog_id,event_type,quantity,unit_price,available_quantity_delta,
    available_value_delta,occurred_at,note
  ) values(
    v_material.id,'stock_received',p_quantity,v_material.unit_price,p_quantity,
    p_quantity*v_material.unit_price,p_received_at,btrim(coalesce(p_note,''))
  ) returning id into v_id;
  return v_id;
end;
$$;

create or replace function public.record_churi_karigar_market_purchase(
  p_assignment_id bigint,p_material_catalog_id bigint,p_quantity numeric,p_unit_price numeric,
  p_purchased_at date default current_date,p_note text default ''
)
returns bigint language plpgsql security invoker set search_path = '' as $$
declare
  v_assignment public.churi_karigar_assignments%rowtype;
  v_order public.churi_work_orders%rowtype;
  v_design_material public.design_materials%rowtype;
  v_event_id bigint;
  v_amount numeric;
begin
  if not (select private.is_staff()) then raise exception 'Not a workshop staff member.'; end if;
  select * into v_assignment from public.churi_karigar_assignments where id=p_assignment_id for update;
  if v_assignment.id is null then raise exception 'Karigar assignment not found.'; end if;
  if v_assignment.completed_at is not null then raise exception 'This karigar assignment is already complete.'; end if;
  select * into v_order from public.churi_work_orders where id=v_assignment.order_id;
  if v_order.design_id is null or not exists(select 1 from public.designs where id=v_order.design_id and design_type='Hand Made Design') then
    raise exception 'Market purchases can only be recorded for a Hand Made Design assignment.';
  end if;
  select * into v_design_material from public.design_materials
  where design_id=v_order.design_id and material_catalog_id=p_material_catalog_id;
  if v_design_material.id is null then raise exception 'Choose a material saved on this design.'; end if;
  if coalesce(p_quantity,0)<=0 or coalesce(p_unit_price,-1)<0 then raise exception 'Enter a positive purchase quantity and a valid purchase price.'; end if;
  if p_purchased_at is null then raise exception 'Choose the purchase date.'; end if;
  v_amount:=p_quantity*p_unit_price;
  insert into public.costing_material_inventory_events(
    material_catalog_id,assignment_id,order_id,order_line_id,karigar_id,event_type,
    quantity,unit_price,custody_quantity_delta,custody_value_delta,account_amount_delta,
    occurred_at,note
  ) values(
    p_material_catalog_id,v_assignment.id,v_assignment.order_id,v_assignment.order_line_id,
    v_assignment.karigar_id,'market_purchase',p_quantity,p_unit_price,p_quantity,v_amount,v_amount,
    p_purchased_at,btrim(coalesce(p_note,''))
  ) returning id into v_event_id;
  insert into public.churi_karigar_account_entries(
    karigar_id,assignment_id,order_id,order_line_id,material_event_id,entry_type,amount,occurred_at,note
  ) values(
    v_assignment.karigar_id,v_assignment.id,v_assignment.order_id,v_assignment.order_line_id,
    v_event_id,'material_purchase',v_amount,p_purchased_at,
    coalesce(nullif(btrim(p_note),''),'Material purchase for '||v_order.design)
  );
  return v_event_id;
end;
$$;

create or replace function public.record_churi_karigar_payment(
  p_karigar_id bigint,p_amount numeric,p_paid_at date default current_date,p_note text default ''
)
returns bigint language plpgsql security invoker set search_path = '' as $$
declare v_id bigint;
begin
  if not (select private.is_staff()) then raise exception 'Not a workshop staff member.'; end if;
  if not exists(select 1 from public.churi_karigars where id=p_karigar_id) then raise exception 'Select a karigar.'; end if;
  if coalesce(p_amount,0)<=0 then raise exception 'Enter a positive payment amount.'; end if;
  if p_paid_at is null then raise exception 'Choose the payment date.'; end if;
  insert into public.churi_karigar_account_entries(karigar_id,entry_type,amount,occurred_at,note)
  values(p_karigar_id,'payment',-p_amount,p_paid_at,btrim(coalesce(p_note,''))) returning id into v_id;
  return v_id;
end;
$$;

create or replace function public.move_churi_work_order_karigar_stage_batch(
  p_to_stage text,p_moved_at date,p_moves jsonb
)
returns void language plpgsql security invoker set search_path = '' as $$
declare
  v_move record;
  v_before_id bigint;
  v_movement_id bigint;
  v_assignment_id bigint;
  v_order_id bigint;
  v_line_id bigint;
  v_design_id bigint;
  v_design_type text;
  v_unit text;
  v_material_name text;
  v_material_id bigint;
  v_quantity numeric;
  v_returned numeric;
  v_broken numeric;
  v_available numeric;
  v_available_value numeric;
  v_custody numeric;
  v_custody_value numeric;
  v_unit_price numeric;
  v_amount numeric;
  v_assigned numeric;
  v_processed numeric;
  v_event_id bigint;
  v_mat jsonb;
  v_assignment public.churi_karigar_assignments%rowtype;
  v_design_material public.design_materials%rowtype;
  v_material public.costing_material_catalog%rowtype;
begin
  if not (select private.is_staff()) then raise exception 'Not a workshop staff member.'; end if;
  if p_to_stage not in ('sent_for_designing','finished_received') then
    raise exception 'Karigar details are only valid for designing assignments and returns.';
  end if;
  if p_moves is null or jsonb_typeof(p_moves)<>'array' or jsonb_array_length(p_moves)=0 then
    raise exception 'Enter at least one quantity.';
  end if;

  select coalesce(max(id),0) into v_before_id from public.churi_workflow_movements;
  perform public.move_churi_work_order_stage_batch(p_to_stage,p_moved_at,p_moves);

  for v_move in select * from jsonb_to_recordset(p_moves) as x(
    order_line_id bigint,from_quantity numeric,to_quantity numeric,wear_quantity numeric,to_unit text,
    materials jsonb,karigar_id bigint,assignment_id bigint,material_returns jsonb
  ) loop
    select m.id,l.order_id,l.id,o.design_id,d.design_type,m.from_quantity,m.to_quantity,m.to_unit
      into v_movement_id,v_order_id,v_line_id,v_design_id,v_design_type,v_quantity,v_assigned,v_unit
    from public.churi_workflow_movements m
    join public.churi_work_order_lines l on l.id=m.order_line_id
    join public.churi_work_orders o on o.id=l.order_id
    left join public.designs d on d.id=o.design_id
    where m.id>v_before_id and m.order_line_id=v_move.order_line_id
      and m.to_stage=p_to_stage and m.moved_at=p_moved_at
    order by m.id desc limit 1;
    if v_movement_id is null then raise exception 'Could not find the new stage movement.'; end if;

    if p_to_stage='sent_for_designing' then
      if v_move.karigar_id is null or not exists(select 1 from public.churi_karigars where id=v_move.karigar_id and is_active) then
        raise exception 'Choose an active karigar for each designing movement.';
      end if;
      if v_unit<>'Katta' or coalesce(v_assigned,0)<=0 then raise exception 'A karigar assignment must move a positive Katta quantity.'; end if;
      insert into public.churi_karigar_assignments(
        movement_id,order_id,order_line_id,design_id,karigar_id,assigned_katta,material_estimates
      ) values(
        v_movement_id,v_order_id,v_line_id,v_design_id,v_move.karigar_id,v_assigned,coalesce(v_move.materials,'[]'::jsonb)
      ) returning id into v_assignment_id;
      update public.churi_workflow_movements set karigar_id=v_move.karigar_id where id=v_movement_id;

      if v_design_type='Rhinestone Sheet Design' then
        for v_mat in select item.value from jsonb_array_elements(coalesce(v_move.materials,'[]'::jsonb)) as item(value) loop
          v_material_id:=nullif(v_mat->>'material_catalog_id','')::bigint;
          v_quantity:=coalesce((v_mat->>'quantity')::numeric,0);
          if v_quantity<0 then raise exception 'Issued material quantity cannot be negative.'; end if;
          if v_quantity<=0 then continue; end if;
          select * into v_design_material from public.design_materials
          where design_id=v_design_id and material_catalog_id=v_material_id;
          if v_design_material.id is null then raise exception 'Only materials saved on the selected design can be issued.'; end if;
          if lower(coalesce(v_mat->>'unit',''))<>v_design_material.purchase_unit then raise exception 'Issued material unit does not match the saved design.'; end if;
          select coalesce(sum(available_quantity_delta),0),coalesce(sum(available_value_delta),0)
            into v_available,v_available_value
          from public.costing_material_inventory_events where material_catalog_id=v_material_id;
          if v_available+0.000001<v_quantity then
            select name into v_material_name from public.costing_material_catalog where id=v_material_id;
            raise exception 'Not enough % in material inventory. Available: % %.',v_material_name,round(v_available,3),v_design_material.purchase_unit;
          end if;
          select * into v_material from public.costing_material_catalog where id=v_material_id;
          v_unit_price:=case when v_available>0 then v_available_value/v_available else v_material.unit_price end;
          insert into public.costing_material_inventory_events(
            material_catalog_id,assignment_id,movement_id,order_id,order_line_id,karigar_id,event_type,
            quantity,unit_price,available_quantity_delta,custody_quantity_delta,available_value_delta,custody_value_delta,occurred_at
          ) values(
            v_material_id,v_assignment_id,v_movement_id,v_order_id,v_line_id,v_move.karigar_id,'issued',
            v_quantity,v_unit_price,-v_quantity,v_quantity,-v_quantity*v_unit_price,v_quantity*v_unit_price,p_moved_at
          );
        end loop;
      end if;

    else
      if v_move.assignment_id is null then raise exception 'Select the karigar assignment receiving this delivery.'; end if;
      select * into v_assignment from public.churi_karigar_assignments
      where id=v_move.assignment_id and order_line_id=v_line_id for update;
      if v_assignment.id is null then raise exception 'The selected karigar assignment does not belong to this order line.'; end if;
      if v_unit<>'Katta' then raise exception 'Karigar returns must be recorded in Katta.'; end if;
      v_quantity:=(select from_quantity from public.churi_workflow_movements where id=v_movement_id);
      select coalesce(sum(source_katta),0) into v_processed from public.churi_karigar_deliveries where assignment_id=v_assignment.id;
      if v_processed+v_quantity>v_assignment.assigned_katta+0.000001 then raise exception 'Returned Katta exceeds the quantity assigned to this karigar.'; end if;
      insert into public.churi_karigar_deliveries(movement_id,assignment_id,source_katta,finished_katta,wear_bangles)
      select v_movement_id,v_assignment.id,m.from_quantity,m.to_quantity,m.wear_bangles
      from public.churi_workflow_movements m where m.id=v_movement_id;
      update public.churi_workflow_movements set karigar_id=v_assignment.karigar_id where id=v_movement_id;

      for v_mat in select item.value from jsonb_array_elements(coalesce(v_move.material_returns,v_move.materials,'[]'::jsonb)) as item(value) loop
        v_material_id:=nullif(v_mat->>'material_catalog_id','')::bigint;
        v_returned:=coalesce((v_mat->>'returned_quantity')::numeric,0);
        v_broken:=coalesce((v_mat->>'broken_quantity')::numeric,0);
        if v_returned<0 or v_broken<0 then raise exception 'Returned and broken material quantities cannot be negative.'; end if;
        if v_returned+v_broken<=0 then continue; end if;
        if not exists(select 1 from public.design_materials where design_id=v_assignment.design_id and material_catalog_id=v_material_id)
          and not exists(select 1 from public.costing_material_inventory_events where assignment_id=v_assignment.id and material_catalog_id=v_material_id) then
          raise exception 'The material does not belong to this karigar assignment.';
        end if;
        select coalesce(sum(custody_quantity_delta),0),coalesce(sum(custody_value_delta),0)
          into v_custody,v_custody_value
        from public.costing_material_inventory_events
        where assignment_id=v_assignment.id and material_catalog_id=v_material_id;
        if v_returned+v_broken>v_custody+0.000001 then raise exception 'Returned or broken quantity exceeds material held by this karigar.'; end if;
        v_unit_price:=case when v_custody>0 then greatest(0,v_custody_value/v_custody) else 0 end;
        if v_returned>0 then
          insert into public.costing_material_inventory_events(
            material_catalog_id,assignment_id,movement_id,order_id,order_line_id,karigar_id,event_type,
            quantity,unit_price,available_quantity_delta,custody_quantity_delta,available_value_delta,custody_value_delta,occurred_at
          ) values(
            v_material_id,v_assignment.id,v_movement_id,v_assignment.order_id,v_assignment.order_line_id,v_assignment.karigar_id,'returned',
            v_returned,v_unit_price,v_returned,-v_returned,v_returned*v_unit_price,-v_returned*v_unit_price,p_moved_at
          );
        end if;
        if v_broken>0 then
          v_amount:=v_broken*v_unit_price;
          insert into public.costing_material_inventory_events(
            material_catalog_id,assignment_id,movement_id,order_id,order_line_id,karigar_id,event_type,
            quantity,unit_price,custody_quantity_delta,custody_value_delta,account_amount_delta,occurred_at
          ) values(
            v_material_id,v_assignment.id,v_movement_id,v_assignment.order_id,v_assignment.order_line_id,v_assignment.karigar_id,'broken',
            v_broken,v_unit_price,-v_broken,-v_amount,-v_amount,p_moved_at
          ) returning id into v_event_id;
          insert into public.churi_karigar_account_entries(
            karigar_id,assignment_id,order_id,order_line_id,material_event_id,entry_type,amount,occurred_at,note
          ) values(
            v_assignment.karigar_id,v_assignment.id,v_assignment.order_id,v_assignment.order_line_id,
            v_event_id,'material_breakage',-v_amount,p_moved_at,'Broken raw material'
          );
        end if;
      end loop;

      select coalesce(sum(source_katta),0) into v_processed from public.churi_karigar_deliveries where assignment_id=v_assignment.id;
      if v_processed>=v_assignment.assigned_katta-0.000001 then
        for v_material_id in select distinct e.material_catalog_id
          from public.costing_material_inventory_events e where e.assignment_id=v_assignment.id
        loop
          select coalesce(sum(custody_quantity_delta),0),coalesce(sum(custody_value_delta),0)
            into v_custody,v_custody_value
          from public.costing_material_inventory_events
          where assignment_id=v_assignment.id and material_catalog_id=v_material_id;
          if v_custody>0.000001 then
            v_unit_price:=greatest(0,v_custody_value/v_custody);
            insert into public.costing_material_inventory_events(
              material_catalog_id,assignment_id,movement_id,order_id,order_line_id,karigar_id,event_type,
              quantity,unit_price,custody_quantity_delta,custody_value_delta,occurred_at,note
            ) values(
              v_material_id,v_assignment.id,v_movement_id,v_assignment.order_id,v_assignment.order_line_id,v_assignment.karigar_id,'consumed',
              v_custody,v_unit_price,-v_custody,-v_custody_value,p_moved_at,'Remaining material used for completed assignment'
            );
          end if;
        end loop;
        update public.churi_karigar_assignments set completed_at=now() where id=v_assignment.id;
      end if;
    end if;
  end loop;
end;
$$;

create or replace function public.guard_churi_karigar_assignment_movement_delete()
returns trigger language plpgsql security invoker set search_path = '' as $$
begin
  if old.to_stage='sent_for_designing' and exists(
    select 1 from public.churi_karigar_assignments a
    join public.costing_material_inventory_events e on e.assignment_id=a.id
    where a.movement_id=old.id and e.event_type in ('market_purchase','returned','broken','consumed')
  ) or (old.to_stage='sent_for_designing' and exists(
    select 1 from public.churi_karigar_assignments a
    join public.churi_karigar_deliveries d on d.assignment_id=a.id
    where a.movement_id=old.id
  )) or (old.to_stage='sent_for_designing' and exists(
    select 1 from public.churi_karigar_assignments a
    join public.churi_karigar_account_entries e on e.assignment_id=a.id and e.entry_type='payment'
    where a.movement_id=old.id
  )) then
    raise exception 'This karigar assignment has material purchases or returns. Reconcile those entries before editing it.';
  end if;
  return old;
end;
$$;
create trigger churi_karigar_assignment_movement_delete_guard
before delete on public.churi_workflow_movements
for each row execute function public.guard_churi_karigar_assignment_movement_delete();

revoke all on function public.create_churi_karigar(text,text,text) from public,anon;
revoke all on function public.record_costing_material_stock_receipt(bigint,numeric,date,text) from public,anon;
revoke all on function public.record_churi_karigar_market_purchase(bigint,bigint,numeric,numeric,date,text) from public,anon;
revoke all on function public.record_churi_karigar_payment(bigint,numeric,date,text) from public,anon;
revoke all on function public.move_churi_work_order_karigar_stage_batch(text,date,jsonb) from public,anon;
grant execute on function public.create_churi_karigar(text,text,text) to authenticated;
grant execute on function public.record_costing_material_stock_receipt(bigint,numeric,date,text) to authenticated;
grant execute on function public.record_churi_karigar_market_purchase(bigint,bigint,numeric,numeric,date,text) to authenticated;
grant execute on function public.record_churi_karigar_payment(bigint,numeric,date,text) to authenticated;
grant execute on function public.move_churi_work_order_karigar_stage_batch(text,date,jsonb) to authenticated;

-- Latest movement edits recreate movements through the karigar-aware batch RPC
-- so assignment/material records are rebuilt in the same transaction.
do $$
declare v_definition text;
begin
  select pg_get_functiondef('public.edit_latest_churi_workflow_color_batch(uuid,text,date,jsonb,boolean)'::regprocedure)
    into v_definition;
  v_definition:=replace(v_definition,
    'perform public.move_churi_work_order_stage_batch(v_to_stage, p_moved_at, p_moves);',
    'perform public.move_churi_work_order_karigar_stage_batch(v_to_stage, p_moved_at, p_moves);');
  execute v_definition;
end;
$$;
