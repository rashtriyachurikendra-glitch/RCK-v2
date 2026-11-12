create table public.churi_workflow_movements (
  id bigint generated always as identity primary key,
  order_line_id bigint not null references public.churi_work_order_lines(id) on delete cascade,
  from_stage text not null check (from_stage in ('order_received','bought_from_stock','sent_for_coloring','colored_received','received_in_godown','sent_for_designing','finished_received')),
  to_stage text not null check (to_stage in ('bought_from_stock','sent_for_coloring','colored_received','received_in_godown','sent_for_designing','finished_received','out_for_delivery')),
  from_quantity numeric(18,6) not null check (from_quantity > 0),
  from_unit text not null check (from_unit in ('12-Churi Dibbi','Lunchbox','Toda','Katta')),
  to_quantity numeric(18,6) not null check (to_quantity >= 0),
  to_unit text not null check (to_unit in ('12-Churi Dibbi','Lunchbox','Toda','Katta')),
  wear_quantity numeric(18,6) not null default 0 check (wear_quantity >= 0),
  wear_unit text not null check (wear_unit in ('12-Churi Dibbi','Lunchbox','Toda','Katta')),
  wear_bangles numeric(18,6) not null default 0 check (wear_bangles >= 0),
  moved_at date not null default current_date,
  materials jsonb not null default '[]'::jsonb check (jsonb_typeof(materials)='array'),
  note text not null default '',
  created_at timestamptz not null default now(),
  check (wear_quantity <= from_quantity),
  check ((array_position(array['order_received','bought_from_stock','sent_for_coloring','colored_received','received_in_godown','sent_for_designing','finished_received','out_for_delivery'],to_stage)) = (array_position(array['order_received','bought_from_stock','sent_for_coloring','colored_received','received_in_godown','sent_for_designing','finished_received','out_for_delivery'],from_stage)+1))
);
create index churi_workflow_movements_line_idx on public.churi_workflow_movements(order_line_id,created_at);
alter table public.churi_workflow_movements enable row level security;
alter table public.churi_workflow_movements force row level security;
create policy churi_workflow_movements_staff on public.churi_workflow_movements for all to authenticated
  using ((select private.is_staff())) with check ((select private.is_staff()));
grant select,insert,update,delete on public.churi_workflow_movements to authenticated;
grant usage,select on sequence public.churi_workflow_movements_id_seq to authenticated;

create function public.move_churi_workflow_stage(
  p_order_line_id bigint,p_to_stage text,p_from_quantity numeric,p_to_quantity numeric,
  p_wear_quantity numeric,p_to_unit text,p_moved_at date,p_materials jsonb default '[]'::jsonb,p_note text default ''
)
returns bigint language plpgsql security invoker set search_path = '' as $$
declare
  v_line public.churi_work_order_lines%rowtype;
  v_stages text[]:=array['order_received','bought_from_stock','sent_for_coloring','colored_received','received_in_godown','sent_for_designing','finished_received','out_for_delivery'];
  v_index integer;v_from_stage text;v_from_unit text;v_to_unit text;v_from_factor numeric;v_to_factor numeric;
  v_incoming_bangles numeric;v_outgoing_bangles numeric;v_available_bangles numeric;v_expected numeric;v_wear_bangles numeric;v_id bigint;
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
  if (case v_from_unit when '12-Churi Dibbi' then 12 when 'Lunchbox' then 72 when 'Toda' then 298 when 'Katta' then 164 else 0 end)=0 then raise exception 'Order line has an unsupported source unit.'; end if;
  v_from_factor:=case v_from_unit when '12-Churi Dibbi' then 12 when 'Lunchbox' then 72 when 'Toda' then 298 when 'Katta' then 164 end;
  v_to_factor:=case v_to_unit when '12-Churi Dibbi' then 12 when 'Lunchbox' then 72 when 'Toda' then 298 when 'Katta' then 164 end;
  if v_from_stage='order_received' then
    v_incoming_bangles:=v_line.ordered_quantity*v_from_factor;
  else
    select coalesce(sum(to_quantity*case to_unit when '12-Churi Dibbi' then 12 when 'Lunchbox' then 72 when 'Toda' then 298 when 'Katta' then 164 end),0)
      into v_incoming_bangles from public.churi_workflow_movements where order_line_id=p_order_line_id and to_stage=v_from_stage;
  end if;
  select coalesce(sum(from_quantity*case from_unit when '12-Churi Dibbi' then 12 when 'Lunchbox' then 72 when 'Toda' then 298 when 'Katta' then 164 end),0)
    into v_outgoing_bangles from public.churi_workflow_movements where order_line_id=p_order_line_id and from_stage=v_from_stage;
  v_available_bangles:=v_incoming_bangles-v_outgoing_bangles;
  if coalesce(p_from_quantity,0)<=0 or p_from_quantity*v_from_factor>v_available_bangles+0.000001 then raise exception 'Source quantity exceeds the available amount at this stage.'; end if;
  if coalesce(p_wear_quantity,0)<0 or p_wear_quantity>p_from_quantity then raise exception 'Wear and tear must be between zero and the quantity used.'; end if;
  if coalesce(p_to_quantity,0)<0 then raise exception 'Quantity moved cannot be negative.'; end if;
  v_expected:=(p_from_quantity-coalesce(p_wear_quantity,0))*v_from_factor/v_to_factor;
  if p_to_quantity>v_expected+0.000001 then raise exception 'Quantity moved cannot exceed the potential output after wear and tear.'; end if;
  if p_moved_at is null then raise exception 'Choose the movement date.'; end if;
  if p_to_stage='sent_for_designing' and (p_materials is null or jsonb_typeof(p_materials)<>'array') then raise exception 'Designing materials must be a list.'; end if;
  v_wear_bangles:=greatest(0,p_from_quantity*v_from_factor-p_to_quantity*v_to_factor);
  insert into public.churi_workflow_movements(order_line_id,from_stage,to_stage,from_quantity,from_unit,to_quantity,to_unit,wear_quantity,wear_unit,wear_bangles,moved_at,materials,note)
  values(p_order_line_id,v_from_stage,p_to_stage,p_from_quantity,v_from_unit,p_to_quantity,v_to_unit,coalesce(p_wear_quantity,0),v_from_unit,v_wear_bangles,p_moved_at,coalesce(p_materials,'[]'::jsonb),coalesce(p_note,'')) returning id into v_id;
  return v_id;
end;
$$;

create function public.move_churi_work_order_stage_batch(p_to_stage text,p_moved_at date,p_moves jsonb)
returns void language plpgsql security invoker set search_path = '' as $$
declare v_move record;
begin
  if not (select private.is_staff()) then raise exception 'Not a workshop staff member.'; end if;
  if p_moves is null or jsonb_typeof(p_moves)<>'array' or jsonb_array_length(p_moves)=0 then raise exception 'Enter at least one quantity to move.'; end if;
  for v_move in select * from jsonb_to_recordset(p_moves) as x(order_line_id bigint,from_quantity numeric,to_quantity numeric,wear_quantity numeric,to_unit text,materials jsonb) loop
    perform public.move_churi_workflow_stage(v_move.order_line_id,p_to_stage,v_move.from_quantity,v_move.to_quantity,v_move.wear_quantity,v_move.to_unit,p_moved_at,coalesce(v_move.materials,'[]'::jsonb),'');
  end loop;
end;
$$;

revoke all on function public.move_churi_workflow_stage(bigint,text,numeric,numeric,numeric,text,date,jsonb,text) from public,anon;
revoke all on function public.move_churi_work_order_stage_batch(text,date,jsonb) from public,anon;
grant execute on function public.move_churi_workflow_stage(bigint,text,numeric,numeric,numeric,text,date,jsonb,text) to authenticated;
grant execute on function public.move_churi_work_order_stage_batch(text,date,jsonb) to authenticated;
