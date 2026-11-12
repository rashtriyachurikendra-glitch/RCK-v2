-- Keep wear_quantity at zero; wear_bangles stores the actual bangle count.
create or replace function public.move_churi_workflow_stage(
  p_order_line_id bigint,p_to_stage text,p_from_quantity numeric,p_to_quantity numeric,
  p_wear_quantity numeric,p_to_unit text,p_moved_at date,p_materials jsonb default '[]'::jsonb,p_note text default ''
)
returns bigint language plpgsql security invoker set search_path = '' as $$
declare
  v_line public.churi_work_order_lines%rowtype;
  v_stages text[]:=array['order_received','bought_from_stock','sent_for_coloring','colored_received','received_in_godown','sent_for_designing','finished_received','out_for_delivery'];
  v_index integer;v_from_stage text;v_from_unit text;v_to_unit text;v_from_factor numeric;v_to_factor numeric;
  v_incoming_bangles numeric;v_outgoing_bangles numeric;v_available_bangles numeric;v_expected numeric;v_total_loss numeric;v_analytics_loss numeric;v_id bigint;
begin
  if not (select private.is_staff()) then raise exception 'Not a workshop staff member.'; end if;
  select * into v_line from public.churi_work_order_lines where id=p_order_line_id for update;
  if v_line.id is null then raise exception 'Order line not found.'; end if;
  v_index:=array_position(v_stages,p_to_stage);
  if v_index is null or v_index<2 then raise exception 'Select the next order stage.'; end if;
  v_from_stage:=v_stages[v_index-1];
  v_from_unit:=case v_from_stage when 'order_received' then v_line.package_type when 'bought_from_stock' then 'Toda' when 'sent_for_coloring' then 'Toda' when 'colored_received' then 'Toda' when 'received_in_godown' then 'Katta' when 'sent_for_designing' then 'Katta' when 'finished_received' then 'Katta' end;
  v_to_unit:=case p_to_stage when 'bought_from_stock' then 'Toda' when 'sent_for_coloring' then 'Toda' when 'colored_received' then 'Toda' when 'received_in_godown' then 'Katta' when 'sent_for_designing' then 'Katta' when 'finished_received' then 'Katta' when 'out_for_delivery' then p_to_unit end;
  if v_to_unit not in ('12-Churi Dibbi','Lunchbox','Toda','Katta') then raise exception 'Select a valid quantity unit.'; end if;
  if p_to_stage<>'out_for_delivery' and v_to_unit not in ('Toda','Katta') then raise exception 'This stage has a fixed quantity unit.'; end if;
  v_from_factor:=case v_from_unit when '12-Churi Dibbi' then 12 when 'Lunchbox' then 72 when 'Toda' then 298 when 'Katta' then 164 else 0 end;
  v_to_factor:=case v_to_unit when '12-Churi Dibbi' then 12 when 'Lunchbox' then 72 when 'Toda' then 298 when 'Katta' then 164 else 0 end;
  if v_from_factor=0 or v_to_factor=0 then raise exception 'Order stage has an unsupported unit.'; end if;
  if v_from_stage='order_received' then v_incoming_bangles:=v_line.ordered_quantity*v_from_factor;
  else
    select coalesce(sum(to_quantity*case to_unit when '12-Churi Dibbi' then 12 when 'Lunchbox' then 72 when 'Toda' then 298 when 'Katta' then 164 end),0)
      into v_incoming_bangles from public.churi_workflow_movements where order_line_id=p_order_line_id and to_stage=v_from_stage;
  end if;
  select coalesce(sum(from_quantity*case from_unit when '12-Churi Dibbi' then 12 when 'Lunchbox' then 72 when 'Toda' then 298 when 'Katta' then 164 end),0)
    into v_outgoing_bangles from public.churi_workflow_movements where order_line_id=p_order_line_id and from_stage=v_from_stage;
  v_available_bangles:=v_incoming_bangles-v_outgoing_bangles;
  if coalesce(p_from_quantity,0)<=0 or p_from_quantity*v_from_factor>v_available_bangles+0.000001 then raise exception 'Source quantity exceeds the available amount at this stage.'; end if;
  if coalesce(p_wear_quantity,0)<0 or p_wear_quantity>p_from_quantity*v_from_factor then raise exception 'Wear and tear cannot exceed the source bangles used.'; end if;
  if p_to_stage in ('bought_from_stock','sent_for_coloring','colored_received','received_in_godown') and coalesce(p_wear_quantity,0)<>0 then raise exception 'Wear and tear is not recorded at this stage.'; end if;
  if coalesce(p_to_quantity,0)<0 then raise exception 'Quantity moved cannot be negative.'; end if;
  v_expected:=(p_from_quantity*v_from_factor-coalesce(p_wear_quantity,0))/v_to_factor;
  if p_to_stage='bought_from_stock' then
    if p_to_quantity<=0 or p_to_quantity<>trunc(p_to_quantity) then raise exception 'Toda bought from stock must be a whole number.'; end if;
  elsif p_to_stage='out_for_delivery' then
    if p_to_quantity<>ceil(v_expected-0.000001) then raise exception 'Delivery quantity is rounded up to the next whole package.'; end if;
  elsif p_to_quantity>v_expected+0.000001 then raise exception 'Quantity moved cannot exceed the potential output after wear and tear.';
  end if;
  if p_moved_at is null then raise exception 'Choose the movement date.'; end if;
  if p_to_stage='sent_for_designing' and (p_materials is null or jsonb_typeof(p_materials)<>'array') then raise exception 'Designing materials must be a list.'; end if;
  v_total_loss:=greatest(0,p_from_quantity*v_from_factor-p_to_quantity*v_to_factor);
  v_analytics_loss:=case when p_to_stage='received_in_godown' then v_total_loss else 0 end;
  insert into public.churi_workflow_movements(order_line_id,from_stage,to_stage,from_quantity,from_unit,to_quantity,to_unit,wear_quantity,wear_unit,wear_bangles,loss_bangles,moved_at,materials,note)
  values(p_order_line_id,v_from_stage,p_to_stage,p_from_quantity,v_from_unit,p_to_quantity,v_to_unit,0,v_from_unit,
    case when p_to_stage='received_in_godown' then v_analytics_loss else coalesce(p_wear_quantity,0) end,
    case when p_to_stage='received_in_godown' then v_analytics_loss else v_total_loss end,
    p_moved_at,coalesce(p_materials,'[]'::jsonb),coalesce(p_note,'')) returning id into v_id;
  return v_id;
end;
$$;

revoke all on function public.move_churi_workflow_stage(bigint,text,numeric,numeric,numeric,text,date,jsonb,text) from public,anon;
grant execute on function public.move_churi_workflow_stage(bigint,text,numeric,numeric,numeric,text,date,jsonb,text) to authenticated;
