-- CBC Event Planner: let the sign-in box check the committee list before sending an email.
-- Run once in Supabase → SQL Editor → New query → Run. Safe to run more than once.
-- It only answers yes/no for one email; it never reveals the list.
create or replace function public.is_committee_email(check_email text)
returns boolean
language sql stable security definer set search_path = public
as $$
  select exists (select 1 from public.editors where lower(email) = lower(trim(check_email)));
$$;
grant execute on function public.is_committee_email(text) to anon, authenticated;
