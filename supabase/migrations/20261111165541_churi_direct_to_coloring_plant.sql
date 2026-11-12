-- A newly placed Churi purchase order is considered sent directly to the
-- coloring plant, so no supplier-receipt transaction is part of this flow.

create or replace function public.record_churi_color_parcha(
  p_order_id bigint,p_color text,p_parcha_toda numeric,p_parcha_date date,p_note text default ''
)
returns bigint language plpgsql security invoker set search_path = '' as $$
declare
  v_order public.churi_purchase_orders%rowtype;
  v_parcha numeric;
  v_id bigint;
begin
  if not (select private.is_staff()) then raise exception 'Not a workshop staff member.'; end if;
  select * into v_order from public.churi_purchase_orders where id=p_order_id for update;
  if v_order.id is null then raise exception 'Churi purchase order not found.'; end if;
  if v_order.order_group_id is null then raise exception 'Add this old order under a dated multi-size purchase first.'; end if;
  if btrim(coalesce(p_color,''))='' then raise exception 'Enter the colour name.'; end if;
  if p_parcha_date is null then raise exception 'Choose the Parcha date.'; end if;
  select coalesce(sum(parcha_toda),0) into v_parcha from public.churi_color_parcha where order_id=p_order_id;
  if coalesce(p_parcha_toda,0)<=0 or p_parcha_toda>v_order.ordered_toda-v_parcha+0.000000001 then
    raise exception 'Parcha Toda must be positive and cannot exceed the quantity sent to the coloring plant for this size.';
  end if;
  insert into public.churi_color_parcha(order_id,color,parcha_toda,parcha_date,note)
  values(p_order_id,btrim(p_color),p_parcha_toda,p_parcha_date,coalesce(p_note,'')) returning id into v_id;
  return v_id;
end;
$$;

revoke all on function public.record_churi_color_parcha(bigint,text,numeric,date,text) from public,anon;
grant execute on function public.record_churi_color_parcha(bigint,text,numeric,date,text) to authenticated;
