create or replace function public.transfer_churi_work_order_stock(
  p_order_line_id bigint,p_source_stage text,p_inventory_quantity numeric,p_inventory_unit text,p_moved_at date,p_note text default ''
)
returns bigint language plpgsql security invoker set search_path = '' as $$
declare
  v_line public.churi_work_order_lines%rowtype;v_order public.churi_work_orders%rowtype;v_design_name text;
  v_source_unit text;v_source_factor numeric;v_inventory_factor numeric;v_source_quantity numeric;
  v_initial_bangles numeric:=0;v_incoming_bangles numeric:=0;v_outgoing_bangles numeric:=0;v_transferred_bangles numeric:=0;v_available numeric;v_id bigint;
begin
  if not (select private.is_staff()) then raise exception 'Not a workshop staff member.'; end if;
  select * into v_line from public.churi_work_order_lines where id=p_order_line_id for update;
  if v_line.id is null then raise exception 'Order line not found.'; end if;
  select * into v_order from public.churi_work_orders where id=v_line.order_id;
  if p_source_stage not in ('colored_received','received_in_godown','finished_received') then raise exception 'Stock can only be added from a received stage.'; end if;
  v_source_unit:=case when v_line.initial_stage=p_source_stage then v_line.initial_unit else case p_source_stage when 'colored_received' then 'Toda' when 'received_in_godown' then 'Katta' when 'finished_received' then 'Katta' end end;
  v_source_factor:=case v_source_unit when '12-Churi Dibbi' then 12 when 'Lunchbox' then 72 when 'Toda' then 298 when 'Katta' then 164 end;
  v_inventory_factor:=case p_inventory_unit when '12-Churi Dibbi' then 12 when 'Lunchbox' then 72 when 'Toda' then 298 when 'Katta' then 164 end;
  if p_source_stage='colored_received' and p_inventory_unit<>'Toda' then raise exception 'Colored Churi is stored in Toda.'; end if;
  if p_source_stage='received_in_godown' and p_inventory_unit<>'Katta' then raise exception 'Converted Churi is stored in Katta.'; end if;
  if p_source_stage='finished_received' and p_inventory_unit not in ('12-Churi Dibbi','Lunchbox') then raise exception 'Finished goods must be stored as Dibbi or Lunchbox.'; end if;
  if v_source_unit in ('12-Churi Dibbi','Lunchbox') and p_inventory_unit<>v_source_unit then raise exception 'Finished batch package unit must match the received package unit.'; end if;
  if v_source_factor is null or v_inventory_factor is null or p_inventory_quantity is null or p_inventory_quantity<=0 then raise exception 'Enter a positive stock quantity and valid unit.'; end if;
  if p_inventory_unit<>'Lunchbox' and p_inventory_quantity<>trunc(p_inventory_quantity) then raise exception 'Toda, Katta, and Dibbi stock quantities must be whole units.'; end if;
  if p_moved_at is null then raise exception 'Choose the inventory date.'; end if;
  v_source_quantity:=p_inventory_quantity*v_inventory_factor/v_source_factor;
  if v_line.initial_stage=p_source_stage then v_initial_bangles:=v_line.ordered_quantity*v_source_factor; end if;
  select coalesce(sum(m.to_quantity*case m.to_unit when '12-Churi Dibbi' then 12 when 'Lunchbox' then 72 when 'Toda' then 298 when 'Katta' then 164 end),0)
    into v_incoming_bangles from public.churi_workflow_movements m where m.order_line_id=p_order_line_id and m.to_stage=p_source_stage;
  select coalesce(sum(m.from_quantity*case m.from_unit when '12-Churi Dibbi' then 12 when 'Lunchbox' then 72 when 'Toda' then 298 when 'Katta' then 164 end),0)
    into v_outgoing_bangles from public.churi_workflow_movements m where m.order_line_id=p_order_line_id and m.from_stage=p_source_stage;
  select coalesce(sum(t.source_quantity*case t.source_unit when '12-Churi Dibbi' then 12 when 'Lunchbox' then 72 when 'Toda' then 298 when 'Katta' then 164 end),0)
    into v_transferred_bangles from public.churi_stock_transfers t where t.order_line_id=p_order_line_id and t.source_stage=p_source_stage;
  v_available:=v_initial_bangles+v_incoming_bangles-v_outgoing_bangles-v_transferred_bangles;
  if v_source_quantity*v_source_factor>v_available+0.000001 then raise exception 'Stock transfer exceeds the available quantity at this stage.'; end if;
  if p_inventory_unit in ('Toda','Katta') then
    insert into public.churi_advance_stock(bangle_type,size,color,quantity,unit,received_date,note)
    values(v_order.bangle_type,v_line.size,v_line.color,p_inventory_quantity,p_inventory_unit,p_moved_at,coalesce(p_note,''));
  else
    v_design_name:=v_order.design;
    if v_order.design_id is not null then select name into v_design_name from public.designs where id=v_order.design_id; end if;
    if nullif(btrim(v_design_name),'') is null then raise exception 'A saved design is required for finished goods inventory.'; end if;
    insert into public.churi_finished_stock(bangle_type,design_id,design_name,size,color,quantity,unit,received_date,note)
    values(v_order.bangle_type,v_order.design_id,v_design_name,v_line.size,v_line.color,p_inventory_quantity,p_inventory_unit,p_moved_at,coalesce(p_note,''))
    on conflict (bangle_type,lower(design_name),lower(size),lower(color),unit)
    do update set quantity=public.churi_finished_stock.quantity+excluded.quantity,received_date=excluded.received_date,note=excluded.note;
  end if;
  insert into public.churi_stock_transfers(order_line_id,source_stage,source_quantity,source_unit,inventory_quantity,inventory_unit,moved_at,note)
  values(p_order_line_id,p_source_stage,v_source_quantity,v_source_unit,p_inventory_quantity,p_inventory_unit,p_moved_at,coalesce(p_note,'')) returning id into v_id;
  return v_id;
end;
$$;
revoke all on function public.transfer_churi_work_order_stock(bigint,text,numeric,text,date,text) from public,anon;
grant execute on function public.transfer_churi_work_order_stock(bigint,text,numeric,text,date,text) to authenticated;
