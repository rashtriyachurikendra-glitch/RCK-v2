alter table public.churi_work_orders
  add column design_id bigint references public.designs(id) on delete set null;

alter table public.churi_work_order_lines
  add column ordered_quantity numeric(18,6) not null default 1 check (ordered_quantity > 0),
  add column package_type text not null default 'Toda' check (package_type in ('12-Churi Dibbi','Lunchbox','Toda'));
update public.churi_work_order_lines set ordered_quantity=ordered_toda;

create function public.create_churi_work_order_matrix(
  p_party_name text,p_design_id bigint,p_order_description text,p_order_date date,p_lines jsonb
)
returns bigint language plpgsql security invoker set search_path = '' as $$
declare v_order_id bigint; v_design public.designs%rowtype; v_line record; v_bangle_count numeric;
begin
  if not (select private.is_staff()) then raise exception 'Not a workshop staff member.'; end if;
  if btrim(coalesce(p_party_name,''))='' then raise exception 'Enter the party name.'; end if;
  select * into v_design from public.designs where id=p_design_id;
  if v_design.id is null then raise exception 'Select a saved design.'; end if;
  if p_order_date is null then raise exception 'Choose the order date.'; end if;
  if p_lines is null or jsonb_typeof(p_lines)<>'array' or jsonb_array_length(p_lines)=0 then raise exception 'Add at least one coloured order row.'; end if;
  if exists(select 1 from jsonb_to_recordset(p_lines) as x(size text,color text,package_type text,quantity numeric)
    where btrim(coalesce(x.size,''))='' or btrim(coalesce(x.color,''))='' or coalesce(x.quantity,0)<0
      or x.package_type not in ('12-Churi Dibbi','Lunchbox') ) then raise exception 'Each size and colour quantity must use Dibbi or Lunchbox.'; end if;
  if not exists(select 1 from jsonb_to_recordset(p_lines) as x(size text,color text,package_type text,quantity numeric) where coalesce(x.quantity,0)>0) then raise exception 'Enter a positive quantity for at least one size and colour.'; end if;
  if (select count(*) from jsonb_to_recordset(p_lines) as x(size text,color text,package_type text,quantity numeric) where coalesce(x.quantity,0)>0) <>
     (select count(distinct lower(btrim(x.size))||'|'||lower(btrim(x.color))) from jsonb_to_recordset(p_lines) as x(size text,color text,package_type text,quantity numeric) where coalesce(x.quantity,0)>0)
     then raise exception 'Each size and colour combination can only appear once.'; end if;
  insert into public.churi_work_orders(party_name,design,bangle_type,order_description,order_date,design_id)
    values(btrim(p_party_name),v_design.name,v_design.bangle_type,coalesce(p_order_description,''),p_order_date,p_design_id) returning id into v_order_id;
  for v_line in select * from jsonb_to_recordset(p_lines) as x(size text,color text,package_type text,quantity numeric) where coalesce(x.quantity,0)>0 loop
    v_bangle_count:=case v_line.package_type when '12-Churi Dibbi' then 12 when 'Lunchbox' then 72 else 298 end;
    insert into public.churi_work_order_lines(order_id,size,color,ordered_toda,ordered_quantity,package_type)
      values(v_order_id,btrim(v_line.size),btrim(v_line.color),v_line.quantity*v_bangle_count/298,v_line.quantity,v_line.package_type);
  end loop;
  return v_order_id;
end;
$$;

create function public.move_churi_order_stage_units(
  p_order_line_id bigint,p_to_stage text,p_quantity numeric,p_wear numeric,p_moved_at date,p_materials jsonb default '[]'::jsonb,p_note text default ''
)
returns bigint language plpgsql security invoker set search_path = '' as $$
declare
  v_line public.churi_work_order_lines%rowtype;
  v_stages text[] := array['order_received','bought_from_stock','colored','received_in_godown','sent_for_designing','finished_received','out_for_delivery'];
  v_target_index integer; v_from_stage text; v_available numeric; v_incoming numeric; v_outgoing numeric; v_id bigint;
begin
  if not (select private.is_staff()) then raise exception 'Not a workshop staff member.'; end if;
  select * into v_line from public.churi_work_order_lines where id=p_order_line_id for update;
  if v_line.id is null then raise exception 'Order line not found.'; end if;
  v_target_index:=array_position(v_stages,p_to_stage);
  if v_target_index is null or v_target_index<2 then raise exception 'Select the next order stage.'; end if;
  v_from_stage:=v_stages[v_target_index-1];
  select coalesce(sum(quantity_toda-wear_toda),0) into v_incoming from public.churi_stage_movements where order_line_id=p_order_line_id and to_stage=v_from_stage;
  select coalesce(sum(quantity_toda),0) into v_outgoing from public.churi_stage_movements where order_line_id=p_order_line_id and from_stage=v_from_stage;
  v_available:=case when v_from_stage='order_received' then v_line.ordered_quantity else v_incoming end-v_outgoing;
  if coalesce(p_quantity,0)<=0 or p_quantity>v_available+0.000000001 then raise exception 'Move quantity must be positive and cannot exceed the available quantity at this stage.'; end if;
  if coalesce(p_wear,0)<0 or p_wear>p_quantity then raise exception 'Wear and tear must be between zero and the quantity moved.'; end if;
  if p_moved_at is null then raise exception 'Choose the movement date.'; end if;
  if p_to_stage='sent_for_designing' and (p_materials is null or jsonb_typeof(p_materials)<>'array') then raise exception 'Designing materials must be a list.'; end if;
  insert into public.churi_stage_movements(order_line_id,from_stage,to_stage,quantity_toda,wear_toda,moved_at,materials,note)
    values(p_order_line_id,v_from_stage,p_to_stage,p_quantity,coalesce(p_wear,0),p_moved_at,coalesce(p_materials,'[]'::jsonb),coalesce(p_note,'')) returning id into v_id;
  return v_id;
end;
$$;

revoke all on function public.create_churi_work_order_matrix(text,bigint,text,date,jsonb) from public,anon;
revoke all on function public.move_churi_order_stage_units(bigint,text,numeric,numeric,date,jsonb,text) from public,anon;
grant execute on function public.create_churi_work_order_matrix(text,bigint,text,date,jsonb) to authenticated;
grant execute on function public.move_churi_order_stage_units(bigint,text,numeric,numeric,date,jsonb,text) to authenticated;
