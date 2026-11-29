-- All balance-changing ledger writes go through staff-checked transactional RPCs.
alter function public.create_churi_work_order_matrix(bigint, bigint, text, date, jsonb, boolean)
  security definer;
alter function public.record_churi_customer_payment(bigint, numeric, date, text)
  security definer;

revoke insert, update, delete on public.churi_customer_account_entries from authenticated;
grant select on public.churi_customer_account_entries to authenticated;
