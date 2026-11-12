create or replace function public.clear_workshop_orders_and_inventory()
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null or not exists (
    select 1 from public.staff
    where user_id=auth.uid() and role='owner'
  ) then
    raise exception 'Only the workshop owner can clear orders and inventory.';
  end if;

  delete from public.churi_work_orders;
  delete from public.churi_order_groups;
  delete from public.churi_purchase_orders;
  delete from public.coloring_batches;
  delete from public.churi_advance_stock;
  delete from public.inventory_transactions;
  delete from public.inventory_sheet_batches;
  delete from public.inventory_rhinestone_items;
end;
$$;

revoke all on function public.clear_workshop_orders_and_inventory() from public,anon;
grant execute on function public.clear_workshop_orders_and_inventory() to authenticated;
