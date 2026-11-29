-- Keep unused quantities at their current stage, record only explicit wear,
-- and make each batch movement safely editable or reversible while it is latest.

alter table public.churi_workflow_movements
  add column if not exists batch_id uuid;

with movement_batches as (
  select
    o.id as order_id,
    m.to_stage,
    m.moved_at,
    m.created_at,
    pg_catalog.gen_random_uuid() as batch_id
  from public.churi_workflow_movements m
  join public.churi_work_order_lines l on l.id = m.order_line_id
  join public.churi_work_orders o on o.id = l.order_id
  where m.batch_id is null
  group by o.id, m.to_stage, m.moved_at, m.created_at
)
update public.churi_workflow_movements m
set batch_id = b.batch_id
from movement_batches b
join public.churi_work_order_lines l on l.order_id = b.order_id
where m.order_line_id = l.id
  and m.to_stage = b.to_stage
  and m.moved_at = b.moved_at
  and m.created_at = b.created_at
  and m.batch_id is null;

-- Earlier forms moved every available source unit and silently counted any
-- output difference as wear. Recalculate source usage from actual output plus
-- explicitly recorded wear, leaving the rest available at the source stage.
-- Conversion wear was never entered by a person in the old form, so reset it.
delete from public.churi_workflow_movements m
where m.to_quantity = 0
  and m.to_stage not in ('bought_from_stock', 'out_for_delivery')
  and (m.to_stage = 'received_in_godown' or m.wear_bangles = 0);

update public.churi_workflow_movements m
set from_quantity = round(
      (m.to_quantity * case m.to_unit
        when '12-Churi Dibbi' then 12 when 'Lunchbox' then 72
        when 'Toda' then 298 when 'Katta' then 164 end
       + case when m.to_stage = 'received_in_godown' then 0 else m.wear_bangles end)
      / case m.from_unit
        when '12-Churi Dibbi' then 12 when 'Lunchbox' then 72
        when 'Toda' then 298 when 'Katta' then 164 end,
      6
    ),
    wear_bangles = case when m.to_stage = 'received_in_godown' then 0 else m.wear_bangles end,
    wear_quantity = case
      when m.to_stage = 'received_in_godown' then 0
      else m.wear_bangles / case m.from_unit
        when '12-Churi Dibbi' then 12 when 'Lunchbox' then 72
        when 'Toda' then 298 when 'Katta' then 164 end
    end,
    loss_bangles = case when m.to_stage = 'received_in_godown' then 0 else m.wear_bangles end
where m.to_stage not in ('bought_from_stock', 'out_for_delivery');

alter table public.churi_workflow_movements
  alter column batch_id set default pg_catalog.gen_random_uuid(),
  alter column batch_id set not null;

create index if not exists churi_workflow_movements_batch_idx
  on public.churi_workflow_movements(batch_id, id);

create or replace function public.move_churi_workflow_stage(
  p_order_line_id bigint,
  p_to_stage text,
  p_from_quantity numeric,
  p_to_quantity numeric,
  p_wear_quantity numeric,
  p_to_unit text,
  p_moved_at date,
  p_materials jsonb default '[]'::jsonb,
  p_note text default ''::text
)
returns bigint
language plpgsql
security invoker
set search_path = ''
as $function$
declare
  v_line public.churi_work_order_lines%rowtype;
  v_order public.churi_work_orders%rowtype;
  v_stages text[] := array['order_received','bought_from_stock','sent_for_coloring','colored_received','received_in_godown','sent_for_designing','finished_received','out_for_delivery'];
  v_index integer;
  v_from_stage text;
  v_from_unit text;
  v_to_unit text;
  v_from_factor numeric;
  v_to_factor numeric;
  v_incoming_bangles numeric;
  v_outgoing_bangles numeric;
  v_available_bangles numeric;
  v_expected numeric;
  v_wear_bangles numeric := coalesce(p_wear_quantity, 0);
  v_id bigint;
begin
  if not (select private.is_staff()) then
    raise exception 'Not a workshop staff member.';
  end if;

  select * into v_line
  from public.churi_work_order_lines
  where id = p_order_line_id
  for update;
  if v_line.id is null then raise exception 'Order line not found.'; end if;

  select * into v_order
  from public.churi_work_orders
  where id = v_line.order_id;
  if v_order.id is null then raise exception 'Order not found.'; end if;

  if v_order.bangle_precolored then
    v_stages := array_remove(array_remove(v_stages, 'sent_for_coloring'), 'colored_received');
  end if;

  v_index := array_position(v_stages, p_to_stage);
  if v_index is null or v_index < 2 then raise exception 'Select the next order stage.'; end if;
  v_from_stage := v_stages[v_index - 1];

  v_from_unit := case
    when v_from_stage = v_line.initial_stage then v_line.initial_unit
    else case v_from_stage
      when 'order_received' then v_line.package_type
      when 'bought_from_stock' then 'Toda'
      when 'sent_for_coloring' then 'Toda'
      when 'colored_received' then 'Toda'
      when 'received_in_godown' then 'Katta'
      when 'sent_for_designing' then 'Katta'
      when 'finished_received' then 'Katta'
    end
  end;

  v_to_unit := case p_to_stage
    when 'bought_from_stock' then 'Toda'
    when 'sent_for_coloring' then 'Toda'
    when 'colored_received' then 'Toda'
    when 'received_in_godown' then 'Katta'
    when 'sent_for_designing' then 'Katta'
    when 'finished_received' then 'Katta'
    when 'out_for_delivery' then p_to_unit
  end;

  if v_to_unit not in ('12-Churi Dibbi','Lunchbox','Toda','Katta') then
    raise exception 'Select a valid quantity unit.';
  end if;
  if p_to_stage <> 'out_for_delivery' and v_to_unit not in ('Toda','Katta') then
    raise exception 'This stage has a fixed quantity unit.';
  end if;

  v_from_factor := case v_from_unit
    when '12-Churi Dibbi' then 12 when 'Lunchbox' then 72
    when 'Toda' then 298 when 'Katta' then 164 else 0 end;
  v_to_factor := case v_to_unit
    when '12-Churi Dibbi' then 12 when 'Lunchbox' then 72
    when 'Toda' then 298 when 'Katta' then 164 else 0 end;
  if v_from_factor = 0 or v_to_factor = 0 then
    raise exception 'Order stage has an unsupported unit.';
  end if;

  if v_from_stage = v_line.initial_stage then
    v_incoming_bangles := v_line.ordered_quantity * v_from_factor;
  else
    select coalesce(sum(to_quantity * case to_unit
      when '12-Churi Dibbi' then 12 when 'Lunchbox' then 72
      when 'Toda' then 298 when 'Katta' then 164 end), 0)
    into v_incoming_bangles
    from public.churi_workflow_movements
    where order_line_id = p_order_line_id and to_stage = v_from_stage;
  end if;

  select coalesce(sum(from_quantity * case from_unit
    when '12-Churi Dibbi' then 12 when 'Lunchbox' then 72
    when 'Toda' then 298 when 'Katta' then 164 end), 0)
  into v_outgoing_bangles
  from public.churi_workflow_movements
  where order_line_id = p_order_line_id and from_stage = v_from_stage;

  v_available_bangles := v_incoming_bangles - v_outgoing_bangles;
  if coalesce(p_from_quantity, 0) <= 0
     or p_from_quantity * v_from_factor > v_available_bangles + 0.000001 then
    raise exception 'Source quantity exceeds the available amount at this stage.';
  end if;
  if v_wear_bangles < 0 or v_wear_bangles > p_from_quantity * v_from_factor then
    raise exception 'Wear and tear cannot exceed the source bangles used.';
  end if;
  if p_to_stage = 'bought_from_stock' and v_wear_bangles <> 0 then
    raise exception 'Wear is not recorded while buying from stock.';
  end if;
  if p_to_quantity is null or p_to_quantity < 0 then
    raise exception 'Quantity moved cannot be negative.';
  end if;

  v_expected := (p_from_quantity * v_from_factor - v_wear_bangles) / v_to_factor;
  if p_to_stage = 'bought_from_stock' then
    if p_to_quantity <= 0 or p_to_quantity <> trunc(p_to_quantity) then
      raise exception 'Toda bought from stock must be a whole number.';
    end if;
  elsif p_to_stage = 'out_for_delivery' then
    if p_to_quantity <> ceil(v_expected - 0.000001) then
      raise exception 'Delivery quantity is rounded up to the next whole package.';
    end if;
  elsif abs(p_to_quantity - v_expected) > 0.000001 then
    raise exception 'Source used must equal quantity moved plus entered wear. Unused quantity stays at the previous stage.';
  end if;

  if p_moved_at is null then raise exception 'Choose the movement date.'; end if;
  if p_to_stage = 'sent_for_designing'
     and (p_materials is null or jsonb_typeof(p_materials) <> 'array') then
    raise exception 'Designing materials must be a list.';
  end if;
  if p_to_stage = 'sent_for_coloring' and btrim(coalesce(v_line.color, '')) = '' then
    raise exception 'Enter the color on the order line before preparing its coloring parcha.';
  end if;

  insert into public.churi_workflow_movements(
    order_line_id, from_stage, to_stage, from_quantity, from_unit,
    to_quantity, to_unit, wear_quantity, wear_unit, wear_bangles,
    loss_bangles, moved_at, materials, note
  ) values (
    p_order_line_id, v_from_stage, p_to_stage, p_from_quantity, v_from_unit,
    p_to_quantity, v_to_unit, v_wear_bangles / v_from_factor, v_from_unit,
    v_wear_bangles, v_wear_bangles, p_moved_at,
    coalesce(p_materials, '[]'::jsonb), coalesce(p_note, '')
  ) returning id into v_id;

  if p_to_stage = 'sent_for_coloring' then
    insert into public.churi_workflow_parcha_entries(
      movement_id, order_line_id, size, color, parcha_toda, parcha_date
    ) values (
      v_id, p_order_line_id, v_line.size, btrim(v_line.color), p_to_quantity, p_moved_at
    );
  end if;

  return v_id;
end;
$function$;

create or replace function public.move_churi_work_order_stage_batch(
  p_to_stage text,
  p_moved_at date,
  p_moves jsonb
)
returns void
language plpgsql
security invoker
set search_path = ''
as $function$
declare
  v_move record;
  v_batch_id uuid := pg_catalog.gen_random_uuid();
  v_movement_id bigint;
  v_order_id bigint;
  v_move_order_id bigint;
begin
  if not (select private.is_staff()) then raise exception 'Not a workshop staff member.'; end if;
  if p_moves is null or jsonb_typeof(p_moves) <> 'array' or jsonb_array_length(p_moves) = 0 then
    raise exception 'Enter at least one quantity to move.';
  end if;

  for v_move in
    select * from jsonb_to_recordset(p_moves) as x(
      order_line_id bigint, from_quantity numeric, to_quantity numeric,
      wear_quantity numeric, to_unit text, materials jsonb
    )
  loop
    select order_id into v_move_order_id
    from public.churi_work_order_lines where id = v_move.order_line_id;
    if v_move_order_id is null then raise exception 'Order line not found.'; end if;
    if v_order_id is null then v_order_id := v_move_order_id;
    elsif v_order_id <> v_move_order_id then raise exception 'A movement batch must belong to one order.';
    end if;

    v_movement_id := public.move_churi_workflow_stage(
      v_move.order_line_id, p_to_stage, v_move.from_quantity, v_move.to_quantity,
      v_move.wear_quantity, v_move.to_unit, p_moved_at,
      coalesce(v_move.materials, '[]'::jsonb), ''
    );
    update public.churi_workflow_movements
    set batch_id = v_batch_id
    where id = v_movement_id;
  end loop;
end;
$function$;

create or replace function public.edit_latest_churi_workflow_batch(
  p_batch_id uuid,
  p_moved_at date,
  p_moves jsonb,
  p_undo boolean default false
)
returns void
language plpgsql
security invoker
set search_path = ''
as $function$
declare
  v_order_id bigint;
  v_to_stage text;
  v_created_at timestamptz;
  v_last_id bigint;
  v_batch_count integer;
  v_stage_count integer;
begin
  if not (select private.is_staff()) then raise exception 'Not a workshop staff member.'; end if;
  if p_batch_id is null then raise exception 'Select a movement batch.'; end if;

  select min(o.id), min(m.to_stage), max(m.created_at), max(m.id),
         count(*), count(distinct m.to_stage)
  into v_order_id, v_to_stage, v_created_at, v_last_id, v_batch_count, v_stage_count
  from public.churi_workflow_movements m
  join public.churi_work_order_lines l on l.id = m.order_line_id
  join public.churi_work_orders o on o.id = l.order_id
  where m.batch_id = p_batch_id;
  if v_order_id is null then raise exception 'Movement batch no longer exists.'; end if;
  if v_stage_count <> 1 then raise exception 'Movement batch has inconsistent stages.'; end if;

  perform pg_catalog.pg_advisory_xact_lock(v_order_id);
  perform 1 from public.churi_workflow_movements where batch_id = p_batch_id for update;
  perform 1
  from public.churi_work_order_lines
  where order_id = v_order_id
  order by id
  for update;

  if exists (
    select 1
    from public.churi_workflow_movements m
    join public.churi_work_order_lines l on l.id = m.order_line_id
    where l.order_id = v_order_id and m.batch_id <> p_batch_id
      and (m.created_at > v_created_at or (m.created_at = v_created_at and m.id > v_last_id))
  ) then
    raise exception 'Only the latest movement batch can be edited or undone.';
  end if;

  if exists (
    select 1 from public.churi_stock_transfers t
    join public.churi_work_order_lines l on l.id = t.order_line_id
    where l.order_id = v_order_id and t.created_at > v_created_at
  ) or exists (
    select 1 from public.churi_workflow_cancellations c
    join public.churi_work_order_lines l on l.id = c.order_line_id
    where l.order_id = v_order_id and c.created_at > v_created_at
  ) or exists (
    select 1 from public.churi_stock_color_receipts r
    join public.churi_work_order_lines l on l.id = r.order_line_id
    where l.order_id = v_order_id and r.created_at > v_created_at
  ) or exists (
    select 1 from public.churi_stock_color_parcha p
    join public.churi_work_order_lines l on l.id = p.order_line_id
    where l.order_id = v_order_id and p.created_at > v_created_at
  ) then
    raise exception 'A later inventory, receipt, parcha, or cancellation depends on this movement. Edit or undo that action first.';
  end if;

  if not p_undo then
    if p_moved_at is null then raise exception 'Choose the movement date.'; end if;
    if p_moves is null or jsonb_typeof(p_moves) <> 'array' or jsonb_array_length(p_moves) = 0 then
      raise exception 'Keep at least one movement, or undo the batch.';
    end if;
    if exists (
      select 1
      from jsonb_to_recordset(p_moves) as x(order_line_id bigint)
      left join public.churi_work_order_lines l on l.id = x.order_line_id
      where l.id is null or l.order_id <> v_order_id
    ) then raise exception 'Every edited line must belong to the same order.'; end if;
    if exists (
      select 1 from (
        select x.order_line_id
        from jsonb_to_recordset(p_moves) as x(order_line_id bigint)
        group by x.order_line_id having count(*) > 1
      ) duplicates
    ) then raise exception 'Each size and color can appear only once in a movement batch.'; end if;
  end if;

  delete from public.churi_workflow_movements where batch_id = p_batch_id;
  if not p_undo then
    perform public.move_churi_work_order_stage_batch(v_to_stage, p_moved_at, p_moves);
  end if;
end;
$function$;

revoke all on function public.move_churi_workflow_stage(bigint,text,numeric,numeric,numeric,text,date,jsonb,text) from public, anon;
revoke all on function public.move_churi_work_order_stage_batch(text,date,jsonb) from public, anon;
revoke all on function public.edit_latest_churi_workflow_batch(uuid,date,jsonb,boolean) from public, anon;
grant execute on function public.move_churi_workflow_stage(bigint,text,numeric,numeric,numeric,text,date,jsonb,text) to authenticated;
grant execute on function public.move_churi_work_order_stage_batch(text,date,jsonb) to authenticated;
grant execute on function public.edit_latest_churi_workflow_batch(uuid,date,jsonb,boolean) to authenticated;
