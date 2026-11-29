-- Allow a user to edit or undo the latest movement for one color at a time,
-- even when the original action batch contained several colors.
create or replace function public.edit_latest_churi_workflow_color_batch(
  p_batch_id uuid,
  p_color text,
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
  v_stage_count integer;
  v_color_key text := lower(btrim(coalesce(nullif(p_color, ''), 'Color not assigned')));
begin
  if not (select private.is_staff()) then raise exception 'Not a workshop staff member.'; end if;
  if p_batch_id is null then raise exception 'Select a movement batch.'; end if;

  select min(o.id), min(m.to_stage), max(m.created_at), max(m.id), count(distinct m.to_stage)
  into v_order_id, v_to_stage, v_created_at, v_last_id, v_stage_count
  from public.churi_workflow_movements m
  join public.churi_work_order_lines l on l.id = m.order_line_id
  join public.churi_work_orders o on o.id = l.order_id
  where m.batch_id = p_batch_id
    and lower(btrim(coalesce(nullif(l.color, ''), 'Color not assigned'))) = v_color_key;
  if v_order_id is null then raise exception 'No movement exists for this color in the selected batch.'; end if;
  if v_stage_count <> 1 then raise exception 'Movement batch has inconsistent stages.'; end if;

  perform pg_catalog.pg_advisory_xact_lock(v_order_id);
  perform 1
  from public.churi_work_order_lines l
  join public.churi_workflow_movements m on m.order_line_id = l.id
  where m.batch_id = p_batch_id
    and l.order_id = v_order_id
    and lower(btrim(coalesce(nullif(l.color, ''), 'Color not assigned'))) = v_color_key
  order by l.id
  for update of l;

  if exists (
    select 1
    from public.churi_workflow_movements m
    join public.churi_work_order_lines l on l.id = m.order_line_id
    where l.order_id = v_order_id
      and lower(btrim(coalesce(nullif(l.color, ''), 'Color not assigned'))) = v_color_key
      and m.batch_id <> p_batch_id
      and (m.created_at > v_created_at or (m.created_at = v_created_at and m.id > v_last_id))
  ) then
    raise exception 'Only the latest movement for this color can be edited or undone.';
  end if;

  if exists (
    select 1 from public.churi_stock_transfers t
    join public.churi_work_order_lines l on l.id = t.order_line_id
    where l.order_id = v_order_id
      and lower(btrim(coalesce(nullif(t.color, ''), nullif(l.color, ''), 'Color not assigned'))) = v_color_key
      and t.created_at > v_created_at
  ) or exists (
    select 1 from public.churi_workflow_cancellations c
    join public.churi_work_order_lines l on l.id = c.order_line_id
    where l.order_id = v_order_id
      and lower(btrim(coalesce(nullif(c.color, ''), nullif(l.color, ''), 'Color not assigned'))) = v_color_key
      and c.created_at > v_created_at
  ) or exists (
    select 1 from public.churi_stock_color_receipts r
    join public.churi_work_order_lines l on l.id = r.order_line_id
    where l.order_id = v_order_id
      and lower(btrim(coalesce(nullif(r.color, ''), nullif(l.color, ''), 'Color not assigned'))) = v_color_key
      and r.created_at > v_created_at
  ) or exists (
    select 1 from public.churi_stock_color_parcha p
    join public.churi_work_order_lines l on l.id = p.order_line_id
    where l.order_id = v_order_id
      and lower(btrim(coalesce(nullif(p.color, ''), nullif(l.color, ''), 'Color not assigned'))) = v_color_key
      and p.created_at > v_created_at
  ) then
    raise exception 'A later inventory, receipt, parcha, or cancellation depends on this color movement.';
  end if;

  if not p_undo then
    if p_moved_at is null then raise exception 'Choose the movement date.'; end if;
    if p_moves is null or jsonb_typeof(p_moves) <> 'array' or jsonb_array_length(p_moves) = 0 then
      raise exception 'Keep at least one movement, or undo this color.';
    end if;
    if exists (
      select 1
      from jsonb_to_recordset(p_moves) as x(order_line_id bigint)
      left join public.churi_work_order_lines l on l.id = x.order_line_id
      where l.id is null
        or l.order_id <> v_order_id
        or lower(btrim(coalesce(nullif(l.color, ''), 'Color not assigned'))) <> v_color_key
    ) then raise exception 'Every edited size must belong to this color and order.'; end if;
    if exists (
      select 1 from (
        select x.order_line_id
        from jsonb_to_recordset(p_moves) as x(order_line_id bigint)
        group by x.order_line_id having count(*) > 1
      ) duplicates
    ) then raise exception 'Each size can appear only once in a color movement.'; end if;
  end if;

  delete from public.churi_workflow_movements m
  using public.churi_work_order_lines l
  where m.batch_id = p_batch_id
    and l.id = m.order_line_id
    and l.order_id = v_order_id
    and lower(btrim(coalesce(nullif(l.color, ''), 'Color not assigned'))) = v_color_key;

  if not p_undo then
    perform public.move_churi_work_order_stage_batch(v_to_stage, p_moved_at, p_moves);
  end if;
end;
$function$;

revoke all on function public.edit_latest_churi_workflow_color_batch(uuid,text,date,jsonb,boolean) from public, anon;
grant execute on function public.edit_latest_churi_workflow_color_batch(uuid,text,date,jsonb,boolean) to authenticated;
