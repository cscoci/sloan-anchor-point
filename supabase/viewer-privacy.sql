-- CBC Event Planner: viewers only see an event's date, location and cost.
-- Run once in Supabase → SQL Editor → New query → Run. Safe to run more than once.

-- 1. A public copy of each event with just the viewer-safe details
create table if not exists public.public_events (
  id          text primary key,
  plan_id     text not null references public.plans(id) on delete cascade,
  data        jsonb not null,               -- title, date, time, venue, address, price, platform
  updated_at  timestamptz not null default now(),
  updated_by  text
);
drop trigger if exists public_events_stamp on public.public_events;
create trigger public_events_stamp before insert or update on public.public_events for each row execute function public.stamp_change();

alter table public.public_events enable row level security;
drop policy if exists "read public_events" on public.public_events;
create policy "read public_events" on public.public_events for select to anon, authenticated using (true);
drop policy if exists "edit public_events" on public.public_events;
create policy "edit public_events" on public.public_events for all to authenticated using (public.is_editor()) with check (public.is_editor());

-- 2. Full event details (budgets, contacts, notes, to-dos): committee editors only
drop policy if exists "read events" on public.events;
create policy "read events" on public.events for select to authenticated using (public.is_editor());

-- 3. Live updates for the public copy
do $$
begin
  begin alter publication supabase_realtime add table public.public_events; exception when duplicate_object then null; end;
end $$;
