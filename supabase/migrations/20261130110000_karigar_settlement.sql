-- Karigar settlement: pay for the work done, deduct for waste.
--
-- On every karigar return the karigar's account now gets:
--   Sheet design
--     + labour     designed bangles / 164 x sheet karigari rate per Katta
--   Hand-made design
--     + labour     designed bangles x articles per bangle x rate per article (2 paise)
--     + thekedari  designed bangles / 164 x thekedari per Katta (paid to the head karigar)
--   Both
--     - bangle breakage  bangles broken beyond the allowance x cost of one colored bangle
--                        allowance = (designed + broken) x 4 / 164, worked out over the
--                        whole assignment so partial returns are treated fairly
--   Sheet design only
--     - material wastage  sheet material issued, not returned and not used on the
--                         designed bangles, charged when the assignment is complete
--
-- Hand-made material (figure, nag, charra) is never deducted: whatever is not
-- returned when the assignment is complete counts as used.
--
-- Unworked Katta can be handed back; it returns to the order's "Katta ready"
-- stage and counts toward the assignment being complete.
--
-- Every rate is copied onto the assignment when the Katta is sent, so a later
-- price change does not alter money already earned.

-- ---------------------------------------------------------------------------
-- 1. Rates (Global prices)
-- ---------------------------------------------------------------------------
insert into public.global_prices(key, label, value, unit)
values ('sheet_karigari_per_katta', 'Karigari per Katta (Sheet design)', 0, '₹ / Katta')
on conflict (key) do nothing;
insert into public.global_prices(key, label, value, unit)
values ('karigar_breakage_allowance', 'Karigar breakage allowance', 4, 'bangles per Katta')
on conflict (key) do nothing;
update public.global_prices set label = 'Karigari per article (Hand Made)', unit = '₹ / article'
where key = 'karigari_per_piece';
update public.global_prices set value = 0.02 where key = 'karigari_per_piece' and value = 0;
update public.global_prices set label = 'Thekedari per Katta (Hand Made)' where key = 'dhekedari_cost';

-- ---------------------------------------------------------------------------
-- 2. Rate snapshot on each assignment
-- ---------------------------------------------------------------------------
alter table public.churi_karigar_assignments
  add column if not exists design_type_snapshot text,
  add column if not exists labour_rate_per_katta numeric(18,6) not null default 0 check (labour_rate_per_katta >= 0),
  add column if not exists karigari_per_article numeric(18,6) not null default 0 check (karigari_per_article >= 0),
  add column if not exists articles_per_bangle numeric(18,6) not null default 0 check (articles_per_bangle >= 0),
  add column if not exists colored_bangle_cost numeric(18,6) not null default 0 check (colored_bangle_cost >= 0),
  add column if not exists breakage_allowance_per_katta numeric(18,6) not null default 4 check (breakage_allowance_per_katta >= 0);

create or replace function public.set_churi_karigar_assignment_rates()
returns trigger language plpgsql security definer set search_path = '' as $function$
declare
  v_design public.designs%rowtype;
  v_type text;
  v_price numeric;
begin
  select * into v_design from public.designs where id = new.design_id;
  select coalesce(l.bangle_type, o.bangle_type, v_design.bangle_type) into v_type
  from public.churi_work_order_lines l join public.churi_work_orders o on o.id = l.order_id
  where l.id = new.order_line_id;
  new.design_type_snapshot := coalesce(v_design.design_type, 'Rhinestone Sheet Design');
  if new.design_type_snapshot = 'Hand Made Design' then
    -- Thekedari: the design's own value if one was saved, else the workshop rate.
    v_price := nullif(v_design.model->>'dhekedari_cost', '')::numeric;
    new.labour_rate_per_katta := coalesce(v_price, (select value from public.global_prices where key = 'dhekedari_cost'), 0);
    new.karigari_per_article := coalesce((select value from public.global_prices where key = 'karigari_per_piece'), 0);
    -- Articles stuck on one bangle = pieces of every kg-bought material on the design.
    new.articles_per_bangle := coalesce((select sum(m.quantity_per_bangle) from public.design_materials m
      where m.design_id = new.design_id and m.purchase_unit = 'kg'), 0);
  else
    new.labour_rate_per_katta := coalesce((select value from public.global_prices where key = 'sheet_karigari_per_katta'), 0);
    new.karigari_per_article := 0;
    new.articles_per_bangle := 0;
  end if;
  new.colored_bangle_cost := coalesce(private.churi_katta_unit_cost(v_type), 0) / 164;
  new.breakage_allowance_per_katta := coalesce((select value from public.global_prices where key = 'karigar_breakage_allowance'), 4);
  return new;
end;
$function$;
drop trigger if exists churi_karigar_assignment_rates on public.churi_karigar_assignments;
create trigger churi_karigar_assignment_rates before insert on public.churi_karigar_assignments
for each row execute function public.set_churi_karigar_assignment_rates();

-- ---------------------------------------------------------------------------
-- 3. Ledger shape
-- ---------------------------------------------------------------------------
alter table public.churi_karigar_deliveries
  add column if not exists return_kind text not null default 'designed' check (return_kind in ('designed','plain'));

alter table public.churi_karigar_account_entries
  add column if not exists movement_id bigint references public.churi_workflow_movements(id) on delete cascade,
  add column if not exists quantity numeric(18,6);
create index if not exists churi_karigar_account_entries_movement_idx on public.churi_karigar_account_entries(movement_id);
alter table public.churi_karigar_account_entries drop constraint if exists churi_karigar_account_entries_entry_type_check;
alter table public.churi_karigar_account_entries add constraint churi_karigar_account_entries_entry_type_check
  check (entry_type in ('material_purchase','material_breakage','payment','adjustment','labour','thekedari','bangle_breakage','material_wastage'));
alter table public.churi_karigar_account_entries drop constraint if exists churi_karigar_account_entries_check;
alter table public.churi_karigar_account_entries drop constraint if exists churi_karigar_account_entries_amount_sign_check;
alter table public.churi_karigar_account_entries add constraint churi_karigar_account_entries_amount_sign_check check (
  (entry_type in ('material_purchase','labour','thekedari') and amount >= 0)
  or (entry_type in ('material_breakage','payment','material_wastage') and amount <= 0)
  or entry_type in ('adjustment','bangle_breakage')
);

alter table public.costing_material_inventory_events drop constraint if exists costing_material_inventory_events_event_type_check;
alter table public.costing_material_inventory_events add constraint costing_material_inventory_events_event_type_check
  check (event_type in ('stock_received','issued','market_purchase','returned','broken','consumed','wasted'));

-- Plain number text for ledger notes: 4.0976 -> 4.1, 160.00 -> 160
create or replace function private.churi_num(p_value numeric)
returns text language sql immutable set search_path = '' as $function$
  select case when p_value is null then '' else rtrim(rtrim(round(p_value, 2)::text, '0'), '.') end
$function$;
grant execute on function private.churi_num(numeric) to authenticated;

-- ---------------------------------------------------------------------------
-- 4. Settlement for one karigar return
-- ---------------------------------------------------------------------------
create or replace function private.settle_churi_karigar_delivery(p_movement_id bigint, p_occurred_at date)
returns void language plpgsql security definer set search_path = '' as $function$
declare
  v_delivery public.churi_karigar_deliveries%rowtype;
  v_a public.churi_karigar_assignments%rowtype;
  v_design_name text;
  v_designed numeric;
  v_amount numeric;
  v_total_designed numeric;
  v_total_broken numeric;
  v_allowance numeric;
  v_excess numeric;
  v_charged numeric;
  v_delta numeric;
  v_processed numeric;
  v_mat record;
  v_custody numeric;
  v_custody_value numeric;
  v_unit_price numeric;
  v_use numeric;
  v_event_id bigint;
begin
  select * into v_delivery from public.churi_karigar_deliveries where movement_id = p_movement_id;
  if v_delivery.movement_id is null then return; end if;
  select * into v_a from public.churi_karigar_assignments where id = v_delivery.assignment_id for update;
  select coalesce(l.design_name_snapshot, d.name, 'design') into v_design_name
  from public.churi_work_order_lines l left join public.designs d on d.id = v_a.design_id where l.id = v_a.order_line_id;

  if v_delivery.return_kind = 'designed' then
    v_designed := round(v_delivery.finished_katta * 164, 2);

    -- Labour for designed bangles only.
    if v_designed > 0.000001 then
      if v_a.design_type_snapshot = 'Hand Made Design' then
        v_amount := round(v_designed * v_a.articles_per_bangle * v_a.karigari_per_article, 2);
        if v_amount > 0 then
          insert into public.churi_karigar_account_entries(karigar_id,assignment_id,order_id,order_line_id,movement_id,entry_type,amount,quantity,occurred_at,note)
          values(v_a.karigar_id,v_a.id,v_a.order_id,v_a.order_line_id,p_movement_id,'labour',v_amount,v_designed,p_occurred_at,
            private.churi_num(v_designed) || ' bangles x ' || private.churi_num(v_a.articles_per_bangle) || ' articles x ₹' || private.churi_num(v_a.karigari_per_article) || ' · ' || v_design_name);
        end if;
        v_amount := round(v_designed / 164 * v_a.labour_rate_per_katta, 2);
        if v_amount > 0 then
          insert into public.churi_karigar_account_entries(karigar_id,assignment_id,order_id,order_line_id,movement_id,entry_type,amount,quantity,occurred_at,note)
          values(v_a.karigar_id,v_a.id,v_a.order_id,v_a.order_line_id,p_movement_id,'thekedari',v_amount,v_designed,p_occurred_at,
            'Thekedari ' || private.churi_num(v_designed) || ' bangles · ₹' || private.churi_num(v_a.labour_rate_per_katta) || ' per Katta');
        end if;
      else
        v_amount := round(v_designed / 164 * v_a.labour_rate_per_katta, 2);
        if v_amount > 0 then
          insert into public.churi_karigar_account_entries(karigar_id,assignment_id,order_id,order_line_id,movement_id,entry_type,amount,quantity,occurred_at,note)
          values(v_a.karigar_id,v_a.id,v_a.order_id,v_a.order_line_id,p_movement_id,'labour',v_amount,v_designed,p_occurred_at,
            private.churi_num(v_designed) || ' bangles · ₹' || private.churi_num(v_a.labour_rate_per_katta) || ' per Katta · ' || v_design_name);
        end if;
      end if;
    end if;

    -- Breakage beyond the allowance, over the whole assignment so far.
    select coalesce(round(sum(finished_katta) * 164, 2), 0), coalesce(sum(wear_bangles), 0)
      into v_total_designed, v_total_broken
    from public.churi_karigar_deliveries where assignment_id = v_a.id and return_kind = 'designed';
    v_allowance := (v_total_designed + v_total_broken) * v_a.breakage_allowance_per_katta / 164;
    v_excess := greatest(0, v_total_broken - v_allowance);
    select coalesce(sum(quantity), 0) into v_charged
    from public.churi_karigar_account_entries where assignment_id = v_a.id and entry_type = 'bangle_breakage';
    v_delta := round(v_excess - v_charged, 4);
    if abs(v_delta) >= 0.01 and round(v_delta * v_a.colored_bangle_cost, 2) <> 0 then
      insert into public.churi_karigar_account_entries(karigar_id,assignment_id,order_id,order_line_id,movement_id,entry_type,amount,quantity,occurred_at,note)
      values(v_a.karigar_id,v_a.id,v_a.order_id,v_a.order_line_id,p_movement_id,'bangle_breakage',round(-v_delta * v_a.colored_bangle_cost, 2),v_delta,p_occurred_at,
        private.churi_num(v_total_broken) || ' broken, ' || private.churi_num(v_allowance) || ' allowed · ' ||
        private.churi_num(v_delta) || ' x ₹' || rtrim(rtrim(round(v_a.colored_bangle_cost, 4)::text, '0'), '.'));
    end if;

    -- Sheet designs: material on the designed bangles is used.
    if v_a.design_type_snapshot <> 'Hand Made Design' and v_designed > 0.000001 then
      for v_mat in
        select e.material_catalog_id, dm.quantity_per_bangle, dm.pieces_per_unit
        from (select distinct material_catalog_id from public.costing_material_inventory_events where assignment_id = v_a.id) e
        join public.design_materials dm on dm.design_id = v_a.design_id and dm.material_catalog_id = e.material_catalog_id
      loop
        select coalesce(sum(custody_quantity_delta),0), coalesce(sum(custody_value_delta),0) into v_custody, v_custody_value
        from public.costing_material_inventory_events where assignment_id = v_a.id and material_catalog_id = v_mat.material_catalog_id;
        v_use := least(v_custody, v_designed * v_mat.quantity_per_bangle / greatest(v_mat.pieces_per_unit, 0.000001));
        if v_use > 0.000001 then
          v_unit_price := case when v_custody > 0 then greatest(0, v_custody_value / v_custody) else 0 end;
          insert into public.costing_material_inventory_events(material_catalog_id,assignment_id,movement_id,order_id,order_line_id,karigar_id,event_type,
            quantity,unit_price,custody_quantity_delta,custody_value_delta,occurred_at,note)
          values(v_mat.material_catalog_id,v_a.id,p_movement_id,v_a.order_id,v_a.order_line_id,v_a.karigar_id,'consumed',
            v_use,v_unit_price,-v_use,-v_use*v_unit_price,p_occurred_at,'Used on ' || private.churi_num(v_designed) || ' designed bangles');
        end if;
      end loop;
    end if;
  end if;

  -- Assignment complete: everything handed over is accounted for.
  select coalesce(sum(source_katta),0) into v_processed from public.churi_karigar_deliveries where assignment_id = v_a.id;
  if v_processed >= v_a.assigned_katta - 0.000001 then
    for v_mat in select distinct material_catalog_id from public.costing_material_inventory_events where assignment_id = v_a.id loop
      select coalesce(sum(custody_quantity_delta),0), coalesce(sum(custody_value_delta),0) into v_custody, v_custody_value
      from public.costing_material_inventory_events where assignment_id = v_a.id and material_catalog_id = v_mat.material_catalog_id;
      if v_custody > 0.000001 then
        v_unit_price := greatest(0, v_custody_value / v_custody);
        if v_a.design_type_snapshot = 'Hand Made Design' then
          insert into public.costing_material_inventory_events(material_catalog_id,assignment_id,movement_id,order_id,order_line_id,karigar_id,event_type,
            quantity,unit_price,custody_quantity_delta,custody_value_delta,occurred_at,note)
          values(v_mat.material_catalog_id,v_a.id,p_movement_id,v_a.order_id,v_a.order_line_id,v_a.karigar_id,'consumed',
            v_custody,v_unit_price,-v_custody,-v_custody_value,p_occurred_at,'Remaining hand-made material counted as used');
        else
          insert into public.costing_material_inventory_events(material_catalog_id,assignment_id,movement_id,order_id,order_line_id,karigar_id,event_type,
            quantity,unit_price,custody_quantity_delta,custody_value_delta,account_amount_delta,occurred_at,note)
          values(v_mat.material_catalog_id,v_a.id,p_movement_id,v_a.order_id,v_a.order_line_id,v_a.karigar_id,'wasted',
            v_custody,v_unit_price,-v_custody,-v_custody_value,-v_custody_value,p_occurred_at,'Not returned and not used on designed bangles')
          returning id into v_event_id;
          insert into public.churi_karigar_account_entries(karigar_id,assignment_id,order_id,order_line_id,material_event_id,movement_id,entry_type,amount,quantity,occurred_at,note)
          values(v_a.karigar_id,v_a.id,v_a.order_id,v_a.order_line_id,v_event_id,p_movement_id,'material_wastage',round(-v_custody_value,2),v_custody,p_occurred_at,
            'Wasted ' || (select name from public.costing_material_catalog where id = v_mat.material_catalog_id) || ': ' || private.churi_num(v_custody));
        end if;
      end if;
    end loop;
    update public.churi_karigar_assignments set completed_at = now() where id = v_a.id;
  end if;
end;
$function$;
revoke all on function private.settle_churi_karigar_delivery(bigint, date) from public, anon;
grant execute on function private.settle_churi_karigar_delivery(bigint, date) to authenticated;

-- Record returned (reusable) material from a karigar into workshop stock.
-- Broken material on a sheet design is charged; on a hand-made design it is
-- simply counted as used.
create or replace function private.record_churi_karigar_material_returns(
  p_assignment_id bigint, p_movement_id bigint, p_returns jsonb, p_occurred_at date
)
returns void language plpgsql security definer set search_path = '' as $function$
declare
  v_a public.churi_karigar_assignments%rowtype;
  v_mat jsonb;
  v_material_id bigint;
  v_returned numeric;
  v_broken numeric;
  v_custody numeric;
  v_custody_value numeric;
  v_unit_price numeric;
  v_amount numeric;
  v_event_id bigint;
begin
  select * into v_a from public.churi_karigar_assignments where id = p_assignment_id;
  for v_mat in select item.value from jsonb_array_elements(coalesce(p_returns,'[]'::jsonb)) as item(value) loop
    v_material_id := nullif(v_mat->>'material_catalog_id','')::bigint;
    v_returned := coalesce(nullif(v_mat->>'returned_quantity','')::numeric,0);
    v_broken := coalesce(nullif(v_mat->>'broken_quantity','')::numeric,0);
    if v_returned < 0 or v_broken < 0 then raise exception 'Returned and broken material quantities cannot be negative.'; end if;
    if v_returned + v_broken <= 0 then continue; end if;
    if not exists(select 1 from public.costing_material_inventory_events where assignment_id = v_a.id and material_catalog_id = v_material_id) then
      raise exception 'The material does not belong to this karigar assignment.';
    end if;
    select coalesce(sum(custody_quantity_delta),0), coalesce(sum(custody_value_delta),0) into v_custody, v_custody_value
    from public.costing_material_inventory_events where assignment_id = v_a.id and material_catalog_id = v_material_id;
    if v_returned + v_broken > v_custody + 0.000001 then raise exception 'Returned or broken quantity exceeds material held by this karigar.'; end if;
    v_unit_price := case when v_custody > 0 then greatest(0, v_custody_value / v_custody) else 0 end;
    if v_returned > 0 then
      insert into public.costing_material_inventory_events(material_catalog_id,assignment_id,movement_id,order_id,order_line_id,karigar_id,event_type,
        quantity,unit_price,available_quantity_delta,custody_quantity_delta,available_value_delta,custody_value_delta,occurred_at)
      values(v_material_id,v_a.id,p_movement_id,v_a.order_id,v_a.order_line_id,v_a.karigar_id,'returned',
        v_returned,v_unit_price,v_returned,-v_returned,v_returned*v_unit_price,-v_returned*v_unit_price,p_occurred_at);
    end if;
    if v_broken > 0 then
      if v_a.design_type_snapshot = 'Hand Made Design' then
        insert into public.costing_material_inventory_events(material_catalog_id,assignment_id,movement_id,order_id,order_line_id,karigar_id,event_type,
          quantity,unit_price,custody_quantity_delta,custody_value_delta,occurred_at,note)
        values(v_material_id,v_a.id,p_movement_id,v_a.order_id,v_a.order_line_id,v_a.karigar_id,'consumed',
          v_broken,v_unit_price,-v_broken,-v_broken*v_unit_price,p_occurred_at,'Broken hand-made material (not deducted)');
      else
        v_amount := v_broken * v_unit_price;
        insert into public.costing_material_inventory_events(material_catalog_id,assignment_id,movement_id,order_id,order_line_id,karigar_id,event_type,
          quantity,unit_price,custody_quantity_delta,custody_value_delta,account_amount_delta,occurred_at)
        values(v_material_id,v_a.id,p_movement_id,v_a.order_id,v_a.order_line_id,v_a.karigar_id,'broken',
          v_broken,v_unit_price,-v_broken,-v_amount,-v_amount,p_occurred_at) returning id into v_event_id;
        insert into public.churi_karigar_account_entries(karigar_id,assignment_id,order_id,order_line_id,material_event_id,movement_id,entry_type,amount,quantity,occurred_at,note)
        values(v_a.karigar_id,v_a.id,v_a.order_id,v_a.order_line_id,v_event_id,p_movement_id,'material_breakage',round(-v_amount,2),v_broken,p_occurred_at,'Broken raw material');
      end if;
    end if;
  end loop;
end;
$function$;
revoke all on function private.record_churi_karigar_material_returns(bigint, bigint, jsonb, date) from public, anon;
grant execute on function private.record_churi_karigar_material_returns(bigint, bigint, jsonb, date) to authenticated;

-- ---------------------------------------------------------------------------
-- 5. Send to / receive from karigar (replaces the previous version)
-- ---------------------------------------------------------------------------
create or replace function public.move_churi_work_order_karigar_stage_batch(p_to_stage text, p_moved_at date, p_moves jsonb)
returns void language plpgsql set search_path = '' as $function$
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
  v_available numeric;
  v_available_value numeric;
  v_unit_price numeric;
  v_assigned numeric;
  v_processed numeric;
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
    if coalesce(v_move.to_quantity,0)=0 and coalesce(v_move.wear_quantity,0)=0 then continue; end if;
    select m.id,l.order_id,l.id,l.design_id,d.design_type,m.from_quantity,m.to_quantity,m.to_unit
      into v_movement_id,v_order_id,v_line_id,v_design_id,v_design_type,v_quantity,v_assigned,v_unit
    from public.churi_workflow_movements m
    join public.churi_work_order_lines l on l.id=m.order_line_id
    left join public.designs d on d.id=coalesce(l.design_id,(select o.design_id from public.churi_work_orders o where o.id=l.order_id))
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

      for v_mat in select item.value from jsonb_array_elements(coalesce(v_move.materials,'[]'::jsonb)) as item(value) loop
        v_material_id:=nullif(v_mat->>'material_catalog_id','')::bigint;
        v_quantity:=coalesce(nullif(v_mat->>'quantity','')::numeric,0);
        if v_quantity<0 then raise exception 'Issued material quantity cannot be negative.'; end if;
        if v_quantity<=0 then continue; end if;
        select * into v_design_material from public.design_materials where design_id=v_design_id and material_catalog_id=v_material_id;
        if v_design_material.id is null then raise exception 'Only materials saved on the selected design can be issued.'; end if;
        if lower(coalesce(v_mat->>'unit',v_design_material.purchase_unit))<>v_design_material.purchase_unit then raise exception 'Issued material unit does not match the saved design.'; end if;
        select coalesce(sum(available_quantity_delta),0),coalesce(sum(available_value_delta),0) into v_available,v_available_value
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

    else
      if v_move.assignment_id is null then raise exception 'Select the karigar assignment receiving this delivery.'; end if;
      select * into v_assignment from public.churi_karigar_assignments
      where id=v_move.assignment_id and order_line_id=v_line_id for update;
      if v_assignment.id is null then raise exception 'The selected karigar assignment does not belong to this order line.'; end if;
      if v_unit<>'Katta' then raise exception 'Karigar returns must be recorded in Katta.'; end if;
      v_quantity:=(select from_quantity from public.churi_workflow_movements where id=v_movement_id);
      select coalesce(sum(source_katta),0) into v_processed from public.churi_karigar_deliveries where assignment_id=v_assignment.id;
      if v_processed+v_quantity>v_assignment.assigned_katta+0.000001 then raise exception 'Returned Katta exceeds the quantity still with this karigar.'; end if;
      insert into public.churi_karigar_deliveries(movement_id,assignment_id,source_katta,finished_katta,wear_bangles,return_kind)
      select v_movement_id,v_assignment.id,m.from_quantity,m.to_quantity,m.wear_bangles,'designed'
      from public.churi_workflow_movements m where m.id=v_movement_id;
      update public.churi_workflow_movements set karigar_id=v_assignment.karigar_id where id=v_movement_id;
      perform private.record_churi_karigar_material_returns(v_assignment.id,v_movement_id,coalesce(v_move.material_returns,v_move.materials,'[]'::jsonb),p_moved_at);
      perform private.settle_churi_karigar_delivery(v_movement_id,p_moved_at);
    end if;
  end loop;
end;
$function$;
revoke all on function public.move_churi_work_order_karigar_stage_batch(text,date,jsonb) from public,anon;
grant execute on function public.move_churi_work_order_karigar_stage_batch(text,date,jsonb) to authenticated;

-- ---------------------------------------------------------------------------
-- 6. Karigar hands back unworked Katta
-- ---------------------------------------------------------------------------
-- The Katta goes back to the order's "Katta ready" stage, from where it can be
-- given to another karigar. Material handed back at the same time can be
-- entered in p_material_returns.
create or replace function public.return_churi_karigar_plain_katta(
  p_assignment_id bigint, p_katta numeric, p_returned_at date,
  p_material_returns jsonb default '[]'::jsonb, p_note text default ''
)
returns bigint language plpgsql security invoker set search_path = '' as $function$
declare
  v_a public.churi_karigar_assignments%rowtype;
  v_processed numeric;
  v_movement_id bigint;
begin
  if not (select private.is_staff()) then raise exception 'Not a workshop staff member.'; end if;
  select * into v_a from public.churi_karigar_assignments where id = p_assignment_id for update;
  if v_a.id is null then raise exception 'Karigar assignment not found.'; end if;
  if v_a.completed_at is not null then raise exception 'This karigar assignment is already complete.'; end if;
  if coalesce(p_katta,0) <= 0 then raise exception 'Enter the unworked Katta returned.'; end if;
  if p_returned_at is null then raise exception 'Choose the return date.'; end if;
  select coalesce(sum(source_katta),0) into v_processed from public.churi_karigar_deliveries where assignment_id = v_a.id;
  if v_processed + p_katta > v_a.assigned_katta + 0.000001 then raise exception 'Returned Katta exceeds the quantity still with this karigar.'; end if;

  insert into public.churi_workflow_movements(
    order_line_id, from_stage, to_stage, from_quantity, from_unit, to_quantity, to_unit,
    wear_quantity, wear_unit, wear_bangles, loss_bangles, moved_at, materials, note, karigar_id
  ) values (
    v_a.order_line_id, 'sent_for_designing', 'received_in_godown', p_katta, 'Katta', p_katta, 'Katta',
    0, 'Katta', 0, 0, p_returned_at, coalesce(p_material_returns,'[]'::jsonb), coalesce(nullif(btrim(p_note),''),'Unworked Katta returned by karigar'), v_a.karigar_id
  ) returning id into v_movement_id;
  insert into public.churi_karigar_deliveries(movement_id, assignment_id, source_katta, finished_katta, wear_bangles, return_kind)
  values (v_movement_id, v_a.id, p_katta, 0, 0, 'plain');
  perform private.record_churi_karigar_material_returns(v_a.id, v_movement_id, p_material_returns, p_returned_at);
  perform private.settle_churi_karigar_delivery(v_movement_id, p_returned_at);
  return v_movement_id;
end;
$function$;
revoke all on function public.return_churi_karigar_plain_katta(bigint, numeric, date, jsonb, text) from public, anon;
grant execute on function public.return_churi_karigar_plain_katta(bigint, numeric, date, jsonb, text) to authenticated;

-- ---------------------------------------------------------------------------
-- 7. Per-assignment settlement summary (for the Karigars page)
-- ---------------------------------------------------------------------------
create or replace view public.churi_karigar_assignment_settlement
with (security_invoker = true) as
select a.id as assignment_id, a.karigar_id, a.order_id, a.order_line_id, a.design_id, a.design_type_snapshot,
  a.assigned_katta,
  coalesce((select round(sum(d.finished_katta) * 164, 2) from public.churi_karigar_deliveries d where d.assignment_id = a.id and d.return_kind = 'designed'), 0) as designed_bangles,
  coalesce((select sum(d.wear_bangles) from public.churi_karigar_deliveries d where d.assignment_id = a.id and d.return_kind = 'designed'), 0) as broken_bangles,
  coalesce((select sum(d.source_katta) from public.churi_karigar_deliveries d where d.assignment_id = a.id and d.return_kind = 'plain'), 0) as plain_returned_katta,
  coalesce((select sum(d.source_katta) from public.churi_karigar_deliveries d where d.assignment_id = a.id), 0) as processed_katta,
  a.breakage_allowance_per_katta, a.labour_rate_per_katta, a.karigari_per_article, a.articles_per_bangle, a.colored_bangle_cost,
  coalesce((select sum(e.amount) from public.churi_karigar_account_entries e where e.assignment_id = a.id and e.entry_type in ('labour','thekedari')), 0) as earned_amount,
  coalesce((select sum(e.amount) from public.churi_karigar_account_entries e where e.assignment_id = a.id and e.entry_type in ('bangle_breakage','material_wastage','material_breakage')), 0) as deducted_amount,
  coalesce((select sum(e.amount) from public.churi_karigar_account_entries e where e.assignment_id = a.id and e.entry_type = 'material_purchase'), 0) as purchase_amount,
  a.completed_at
from public.churi_karigar_assignments a;
grant select on public.churi_karigar_assignment_settlement to authenticated;
