-- CBC Event Planner: shared database
-- Paste this whole file into Supabase → SQL Editor → New query → Run.
-- Safe to run more than once.

-- 1. Tables ---------------------------------------------------------------
create table if not exists public.plans (
  id          text primary key,              -- 'fall-2026', 'spring-2027'
  data        jsonb not null,                -- semester settings (dates, breaks, picks…)
  updated_at  timestamptz not null default now(),
  updated_by  text
);

create table if not exists public.events (
  id          text primary key,
  plan_id     text not null references public.plans(id) on delete cascade,
  data        jsonb not null,                -- everything about one event
  updated_at  timestamptz not null default now(),
  updated_by  text
);
create index if not exists events_plan_id_idx on public.events(plan_id);

create table if not exists public.venues (
  id          text primary key,
  data        jsonb not null,                -- venues the committee added
  updated_at  timestamptz not null default now(),
  updated_by  text
);

create table if not exists public.editors (
  email       text primary key,              -- committee members who can edit
  added_at    timestamptz not null default now(),
  added_by    text
);

-- 2. Who is an editor? ------------------------------------------------------
create or replace function public.is_editor()
returns boolean
language sql stable security definer set search_path = public
as $$
  select exists (
    select 1 from public.editors
    where lower(email) = lower(coalesce(auth.jwt() ->> 'email', ''))
  );
$$;
grant execute on function public.is_editor() to anon, authenticated;

-- 3. Stamp every change with the time and the editor's email ----------------
create or replace function public.stamp_change()
returns trigger language plpgsql as $$
begin
  new.updated_at := now();
  new.updated_by := coalesce(auth.jwt() ->> 'email', new.updated_by);
  return new;
end $$;

drop trigger if exists plans_stamp on public.plans;
create trigger plans_stamp before insert or update on public.plans for each row execute function public.stamp_change();
drop trigger if exists events_stamp on public.events;
create trigger events_stamp before insert or update on public.events for each row execute function public.stamp_change();
drop trigger if exists venues_stamp on public.venues;
create trigger venues_stamp before insert or update on public.venues for each row execute function public.stamp_change();

-- 4. Access rules: anyone with the link can read; only editors can change ---
alter table public.plans   enable row level security;
alter table public.events  enable row level security;
alter table public.venues  enable row level security;
alter table public.editors enable row level security;

do $$
declare t text;
begin
  foreach t in array array['plans', 'events', 'venues'] loop
    execute format('drop policy if exists "read %1$s" on public.%1$I', t);
    execute format('create policy "read %1$s" on public.%1$I for select to anon, authenticated using (true)', t);
    execute format('drop policy if exists "edit %1$s" on public.%1$I', t);
    execute format('create policy "edit %1$s" on public.%1$I for all to authenticated using (public.is_editor()) with check (public.is_editor())', t);
  end loop;
end $$;

drop policy if exists "editors see list" on public.editors;
create policy "editors see list" on public.editors for select to authenticated using (public.is_editor());
drop policy if exists "editors manage list" on public.editors;
create policy "editors manage list" on public.editors for all to authenticated using (public.is_editor()) with check (public.is_editor());

-- 5. Live updates ------------------------------------------------------------
do $$
begin
  begin alter publication supabase_realtime add table public.plans;  exception when duplicate_object then null; end;
  begin alter publication supabase_realtime add table public.events; exception when duplicate_object then null; end;
  begin alter publication supabase_realtime add table public.venues; exception when duplicate_object then null; end;
end $$;

-- 6. First editor (you). Add more from the planner's "Committee" button. -----
insert into public.editors (email, added_by) values ('cscoci@mit.edu', 'setup')
on conflict (email) do nothing;

-- 7. Viewers only see date, location and cost (same as viewer-privacy.sql) ---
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

-- 8. Sign-in box checks the committee list before sending an email (same as committee-check.sql) ---
create or replace function public.is_committee_email(check_email text)
returns boolean
language sql stable security definer set search_path = public
as $$
  select exists (select 1 from public.editors where lower(email) = lower(trim(check_email)));
$$;
grant execute on function public.is_committee_email(text) to anon, authenticated;

-- 9. Names for committee members (same as committee-names.sql) ---
alter table public.editors add column if not exists name text;
update public.editors set name = 'Chloe' where email = 'cscoci@mit.edu' and name is null;
