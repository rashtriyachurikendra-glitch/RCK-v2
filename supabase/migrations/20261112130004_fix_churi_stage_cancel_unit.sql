create or replace function public.cancel_churi_work_order_stage(
  p_order_line_id bigint,p_stage text,p_quantity numeric,p_color text,p_cancelled_at date,p_note text default ''
)
returns bigint language plpgsql security invoker set search_path = '' as $$
declare
  v_line public.churi_work_order_lines%rowtype; v_unit text; v_factor numeric; v_incoming numeric; v_outgoing numeric; v_transferred numeric; v_cancelled numeric; v_available numeric; v_reserved numeric:=0; v_id bigint;
begin
  if not (select private.is_staff()) then raise exception 'Not a workshop staff member.'; end if;
  select * into v_line from public.churi_work_order_lines where id=p_order_line_id for update;
  if v_line.id is null then raise exception 'Order line not found.'; end if;
  if p_stage not in ('order_received','bought_from_stock','sent_for_coloring','colored_received','received_in_godown','sent_for_designing','finished_received','out_for_delivery') then raise exception 'Choose a valid order stage.'; end if;
  if coalesce(p_quantity,0)<=0 or p_cancelled_at is null then raise exception 'Enter a positive quantity and cancellation date.'; end if;
  v_unit:=case when p_stage=coalesce(v_line.initial_stage,'order_received') then coalesce(v_line.initial_unit,v_line.package_type) else case p_stage when 'order_received' then v_line.package_type when 'bought_from_stock' then 'Toda' when 'sent_for_coloring' then 'Toda' when 'colored_received' then 'Toda' when 'received_in_godown' then 'Katta' when 'sent_for_designing' then 'Katta' when 'finished_received' then 'Katta' else v_line.package_type end end;
  v_factor:=case v_unit when '12-Churi Dibbi' then 12 when 'Lunchbox' then 72 when 'Toda' then 298 when 'Katta' then 164 else 0 end;
  if v_factor=0 then raise exception 'Order stage has an unsupported unit.'; end if;
  if p_stage='colored_received' and nullif(btrim(coalesce(v_line.color,'')),'') is null and nullif(btrim(coalesce(p_color,'')),'') is null then raise exception 'Choose the color to cancel from.'; end if;
  if p_stage='colored_received' and coalesce(v_line.color,'')='' then
    select coalesce(sum(r.received_toda),0) into v_incoming from public.churi_stock_color_receipts r where r.order_line_id=p_order_line_id and lower(r.color)=lower(btrim(coalesce(p_color,'')));
    select coalesce(sum(t.source_quantity),0) into v_transferred from public.churi_stock_transfers t where t.order_line_id=p_order_line_id and t.source_stage=p_stage and lower(coalesce(t.color,''))=lower(btrim(coalesce(p_color,'')));
    select coalesce(sum(c.quantity),0) into v_cancelled from public.churi_workflow_cancellations c where c.order_line_id=p_order_line_id and c.stage=p_stage and lower(coalesce(c.color,''))=lower(btrim(coalesce(p_color,'')));
    v_available:=v_incoming-v_transferred-v_cancelled;
  else
    if p_stage=coalesce(v_line.initial_stage,'order_received') then v_incoming:=v_line.ordered_quantity*v_factor;
    else select coalesce(sum(m.to_quantity * case m.to_unit when '12-Churi Dibbi' then 12 when 'Lunchbox' then 72 when 'Toda' then 298 when 'Katta' then 164 end),0) into v_incoming from public.churi_workflow_movements m where m.order_line_id=p_order_line_id and m.to_stage=p_stage;
    end if;
    select coalesce(sum(m.from_quantity * case m.from_unit when '12-Churi Dibbi' then 12 when 'Lunchbox' then 72 when 'Toda' then 298 when 'Katta' then 164 end),0) into v_outgoing from public.churi_workflow_movements m where m.order_line_id=p_order_line_id and m.from_stage=p_stage;
    select coalesce(sum(t.source_quantity * case t.source_unit when '12-Churi Dibbi' then 12 when 'Lunchbox' then 72 when 'Toda' then 298 when 'Katta' then 164 end),0) into v_transferred from public.churi_stock_transfers t where t.order_line_id=p_order_line_id and t.source_stage=p_stage;
    select coalesce(sum(c.quantity * case c.unit when '12-Churi Dibbi' then 12 when 'Lunchbox' then 72 when 'Toda' then 298 when 'Katta' then 164 end),0) into v_cancelled from public.churi_workflow_cancellations c where c.order_line_id=p_order_line_id and c.stage=p_stage;
    v_available:=v_incoming-v_outgoing-v_transferred-v_cancelled;
  end if;
  if p_stage='sent_for_coloring' then
    select greatest(0,coalesce(sum(p.parcha_toda),0)-coalesce((select sum(r.received_toda) from public.churi_stock_color_receipts r where r.order_line_id=p_order_line_id),0)) into v_reserved from public.churi_stock_color_parcha p where p.order_line_id=p_order_line_id;
  end if;
  if p_quantity*v_factor>greatest(0,v_available-v_reserved)+0.000001 then raise exception 'Cancellation exceeds the unassigned quantity currently available at this stage.'; end if;
  insert into public.churi_workflow_cancellations(order_line_id,stage,quantity,unit,color,cancelled_at,note)
  values(p_order_line_id,p_stage,p_quantity,v_unit,nullif(btrim(coalesce(p_color,'')),''),p_cancelled_at,coalesce(p_note,'')) returning id into v_id;
  return v_id;
end;
$$;
revoke all on function public.cancel_churi_work_order_stage(bigint,text,numeric,text,date,text) from public,anon;
grant execute on function public.cancel_churi_work_order_stage(bigint,text,numeric,text,date,text) to authenticated;

