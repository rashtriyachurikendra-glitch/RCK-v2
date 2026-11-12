create or replace function public.record_churi_stock_color_parcha(
  p_order_line_id bigint,p_color text,p_parcha_toda numeric,p_parcha_date date,p_note text default ''
)
returns bigint language plpgsql security invoker set search_path = '' as $$
declare v_line public.churi_work_order_lines%rowtype;v_order public.churi_work_orders%rowtype;v_sent numeric;v_assigned numeric;v_id bigint;
begin
  if not (select private.is_staff()) then raise exception 'Not a workshop staff member.'; end if;
  select * into v_line from public.churi_work_order_lines where id=p_order_line_id for update;
  select * into v_order from public.churi_work_orders where id=v_line.order_id;
  if v_line.id is null or v_order.order_kind<>'stock' or v_order.stock_target<>'colored_toda' then raise exception 'Select a stock Toda order line.'; end if;
  if btrim(coalesce(p_color,''))='' or p_parcha_date is null then raise exception 'Enter a color and parcha date.'; end if;
  if coalesce(p_parcha_toda,0)<=0 or p_parcha_toda<>trunc(p_parcha_toda) then raise exception 'Parcha quantity must be a positive whole Toda amount.'; end if;
  select coalesce(sum(m.to_quantity) filter(where m.to_stage='sent_for_coloring'),0)-coalesce(sum(m.from_quantity) filter(where m.from_stage='sent_for_coloring'),0)
    into v_sent from public.churi_workflow_movements m where m.order_line_id=p_order_line_id and (m.to_stage='sent_for_coloring' or m.from_stage='sent_for_coloring');
  select coalesce(sum(c.quantity),0) into v_assigned from public.churi_workflow_cancellations c where c.order_line_id=p_order_line_id and c.stage='sent_for_coloring';
  v_sent:=v_sent-v_assigned;
  select greatest(0,coalesce(sum(p.parcha_toda),0)-coalesce((select sum(r.received_toda) from public.churi_stock_color_receipts r where r.order_line_id=p_order_line_id),0))
    into v_assigned from public.churi_stock_color_parcha p where p.order_line_id=p_order_line_id;
  if p_parcha_toda>v_sent-v_assigned+0.000001 then raise exception 'Parcha Toda cannot exceed the uncancelled, unassigned quantity sent to coloring.'; end if;
  insert into public.churi_stock_color_parcha(order_line_id,color,parcha_toda,parcha_date,note)
  values(p_order_line_id,btrim(p_color),p_parcha_toda,p_parcha_date,coalesce(p_note,'')) returning id into v_id;
  return v_id;
end;
$$;
revoke all on function public.record_churi_stock_color_parcha(bigint,text,numeric,date,text) from public,anon;
grant execute on function public.record_churi_stock_color_parcha(bigint,text,numeric,date,text) to authenticated;

create or replace function public.enforce_churi_parcha_available()
returns trigger language plpgsql security invoker set search_path = '' as $$
declare v_sent numeric; v_cancelled numeric; v_assigned numeric;
begin
  perform 1 from public.churi_work_order_lines where id=new.order_line_id for update;
  select coalesce(sum(m.to_quantity) filter(where m.to_stage='sent_for_coloring'),0)-coalesce(sum(m.from_quantity) filter(where m.from_stage='sent_for_coloring'),0) into v_sent from public.churi_workflow_movements m where m.order_line_id=new.order_line_id and (m.to_stage='sent_for_coloring' or m.from_stage='sent_for_coloring');
  select coalesce(sum(c.quantity),0) into v_cancelled from public.churi_workflow_cancellations c where c.order_line_id=new.order_line_id and c.stage='sent_for_coloring';
  select greatest(0,coalesce(sum(p.parcha_toda),0)-coalesce((select sum(r.received_toda) from public.churi_stock_color_receipts r where r.order_line_id=new.order_line_id),0)) into v_assigned from public.churi_stock_color_parcha p where p.order_line_id=new.order_line_id;
  if new.parcha_toda>v_sent-v_cancelled-v_assigned+0.000001 then raise exception 'Parcha Toda cannot exceed the uncancelled, unassigned quantity sent to coloring.'; end if;
  return new;
end;
$$;
