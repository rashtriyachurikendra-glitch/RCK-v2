drop function public.record_churi_coloring_return(bigint,numeric,text);

create function public.record_churi_coloring_return(
  p_batch_id bigint, p_returned_toda numeric, p_returned_date date, p_note text default ''
)
returns void language plpgsql security invoker set search_path = '' as $$
declare
  v_batch public.churi_coloring_batches%rowtype;
  v_returned numeric;
begin
  if not (select private.is_staff()) then raise exception 'Not a workshop staff member.'; end if;
  select * into v_batch from public.churi_coloring_batches where id=p_batch_id for update;
  if v_batch.id is null then raise exception 'Coloring batch not found.'; end if;
  select coalesce(sum(returned_toda),0) into v_returned from public.churi_coloring_receipts where batch_id=p_batch_id;
  if coalesce(p_returned_toda,0)<=0 or p_returned_toda>v_batch.sent_toda-v_returned+0.000000001
    then raise exception 'Returned Toda must be positive and cannot exceed the quantity sent for coloring.'; end if;
  if p_returned_date is null then raise exception 'Choose the coloring return date.'; end if;
  insert into public.churi_coloring_receipts(batch_id,returned_toda,received_at,note)
  values(p_batch_id,p_returned_toda,p_returned_date::timestamptz,coalesce(p_note,''));
end;
$$;

revoke all on function public.record_churi_coloring_return(bigint,numeric,date,text) from public,anon;
grant execute on function public.record_churi_coloring_return(bigint,numeric,date,text) to authenticated;
