-- Keep privileged implementations outside the exposed public API schema.
create or replace function private.claim_workshop_impl()
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if (select auth.uid()) is null then
    raise exception 'Sign in before claiming the workshop.';
  end if;
  lock table public.staff in exclusive mode;
  if exists (select 1 from public.staff) then
    raise exception 'This workshop already has an owner. Ask them to add your email as staff.';
  end if;
  insert into public.staff (user_id, role)
  values ((select auth.uid()), 'owner');
end;
$$;

create or replace function private.add_staff_impl(p_email text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid;
begin
  if (select auth.uid()) is null then
    raise exception 'Sign in first.';
  end if;
  if not exists (
    select 1 from public.staff
    where user_id = (select auth.uid())
      and role = 'owner'
  ) then
    raise exception 'Only the workshop owner can add staff.';
  end if;
  select id into v_uid
  from auth.users
  where lower(email) = lower(btrim(p_email));
  if v_uid is null then
    raise exception 'No account exists for that email yet. Ask them to sign up first.';
  end if;
  insert into public.staff (user_id, role)
  values (v_uid, 'staff')
  on conflict (user_id) do nothing;
end;
$$;

revoke all on function private.claim_workshop_impl() from public, anon;
revoke all on function private.add_staff_impl(text) from public, anon;
grant execute on function private.claim_workshop_impl() to authenticated;
grant execute on function private.add_staff_impl(text) to authenticated;

-- The public functions are invoker-rights API wrappers; the checked helpers
-- above perform the minimal privileged work.
create or replace function public.claim_workshop()
returns void
language sql
security invoker
set search_path = ''
as $$
  select private.claim_workshop_impl();
$$;

create or replace function public.add_staff(p_email text)
returns void
language sql
security invoker
set search_path = ''
as $$
  select private.add_staff_impl(p_email);
$$;

revoke all on function public.claim_workshop() from public, anon;
revoke all on function public.add_staff(text) from public, anon;
grant execute on function public.claim_workshop() to authenticated;
grant execute on function public.add_staff(text) to authenticated;

-- The RLS helper is only used by authenticated policies and database functions.
revoke all on function private.is_staff() from public, anon;
grant execute on function private.is_staff() to authenticated;
