-- Supabase grants new public-schema functions to anon by default on this project.
-- These setup operations are intended for signed-in users only.
revoke execute on function public.claim_workshop() from anon, public;
revoke execute on function public.add_staff(text) from anon, public;
grant execute on function public.claim_workshop() to authenticated;
grant execute on function public.add_staff(text) to authenticated;
