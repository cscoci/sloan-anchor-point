-- Only site admins (Chloe) can publish an Ocean's calendar to All Oceans.
-- Committee members and CBCs can still edit everything else about their Ocean.
-- Safe to re-run. Run in the Supabase SQL editor after oceans.sql.

create or replace function public.guard_share_calendar()
returns trigger language plpgsql security invoker set search_path = public as $$
begin
  -- SQL editor / service role (no signed-in user) and site admins are allowed.
  if auth.uid() is null or public.is_site_admin() then
    return new;
  end if;
  if tg_op = 'INSERT' then
    new.share_calendar := false;               -- new Oceans start unpublished
  elsif new.share_calendar is distinct from old.share_calendar then
    raise exception 'Only the site admin can publish a calendar to All Oceans. Ask Chloe (cscoci@mit.edu).';
  end if;
  return new;
end $$;

drop trigger if exists guard_share_calendar on public.oceans;
create trigger guard_share_calendar
  before insert or update on public.oceans
  for each row execute function public.guard_share_calendar();
