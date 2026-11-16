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

-- 10. Anonymous usage feedback (same as feedback.sql) ---
-- 1. Tables ---------------------------------------------------------------
create table if not exists public.page_visits (
  id       bigserial primary key,
  visitor  text not null,                                -- random ID kept only in that person's browser
  page     text not null,                                -- 'calendar', 'survey', 'event', ...
  role     text not null default 'viewer',               -- 'viewer' or 'committee' (checked on the server)
  at       timestamptz not null default now()
);
create index if not exists page_visits_at_idx on public.page_visits(at);
create index if not exists page_visits_recent_idx on public.page_visits(visitor, page, at);

create table if not exists public.helpful_votes (
  visitor  text not null,
  page     text not null default 'calendar',
  vote     smallint not null check (vote in (-1, 1)),
  at       timestamptz not null default now(),
  primary key (visitor, page)
);

create table if not exists public.feedback (
  id       bigserial primary key,
  visitor  text not null,
  page     text not null default 'calendar',
  kind     text not null default 'other' check (kind in ('idea', 'problem', 'other')),
  message  text not null check (char_length(message) between 1 and 2000),
  at       timestamptz not null default now()
);
create index if not exists feedback_at_idx on public.feedback(at);

-- 2. Lock the tables: no direct reads or writes with the public key ------
alter table public.page_visits   enable row level security;
alter table public.helpful_votes enable row level security;
alter table public.feedback      enable row level security;
revoke all on public.page_visits, public.helpful_votes, public.feedback from anon, authenticated;

-- Editors may read the raw rows (handy in the Table Editor / for exports)
grant select on public.page_visits, public.helpful_votes, public.feedback to authenticated;
drop policy if exists "editors read visits" on public.page_visits;
create policy "editors read visits" on public.page_visits for select to authenticated using (public.is_editor());
drop policy if exists "editors read votes" on public.helpful_votes;
create policy "editors read votes" on public.helpful_votes for select to authenticated using (public.is_editor());
drop policy if exists "editors read feedback" on public.feedback;
create policy "editors read feedback" on public.feedback for select to authenticated using (public.is_editor());

-- 3. Writing: the only way in is through these checks ---------------------
-- A visit. The same browser on the same page within 30 minutes counts once.
create or replace function public.log_visit(p_visitor text, p_page text)
returns void language plpgsql volatile security definer set search_path = public as $$
begin
  if p_visitor is null or p_visitor !~ '^[A-Za-z0-9-]{8,64}$' or p_page is null or p_page !~ '^[a-z-]{1,24}$' then return; end if;
  if exists (select 1 from page_visits where visitor = p_visitor and page = p_page and at > now() - interval '30 minutes') then return; end if;
  insert into page_visits (visitor, page, role)
  values (p_visitor, p_page, case when public.is_editor() then 'committee' else 'viewer' end);
end $$;

-- 👍 (1) or 👎 (-1); 0 takes the vote back.
create or replace function public.vote_helpful(p_visitor text, p_vote int, p_page text default 'calendar')
returns void language plpgsql volatile security definer set search_path = public as $$
begin
  if p_visitor is null or p_visitor !~ '^[A-Za-z0-9-]{8,64}$' or p_page is null or p_page !~ '^[a-z-]{1,24}$' then raise exception 'Bad request'; end if;
  if p_vote = 0 then delete from helpful_votes where visitor = p_visitor and page = p_page; return; end if;
  if p_vote not in (-1, 1) then raise exception 'Bad vote'; end if;
  insert into helpful_votes (visitor, page, vote) values (p_visitor, p_page, p_vote)
  on conflict (visitor, page) do update set vote = excluded.vote, at = now();
end $$;

-- A written note. At most 5 per browser per hour.
create or replace function public.send_feedback(p_visitor text, p_message text, p_kind text default 'other', p_page text default 'calendar')
returns void language plpgsql volatile security definer set search_path = public as $$
declare msg text := btrim(coalesce(p_message, ''));
begin
  if p_visitor is null or p_visitor !~ '^[A-Za-z0-9-]{8,64}$' or p_page is null or p_page !~ '^[a-z-]{1,24}$' then raise exception 'Bad request'; end if;
  if char_length(msg) = 0 then raise exception 'Please write something first'; end if;
  if char_length(msg) > 2000 then raise exception 'Please keep it under 2,000 characters'; end if;
  if (select count(*) from feedback where visitor = p_visitor and at > now() - interval '1 hour') >= 5 then
    raise exception 'Thanks! That''s a lot of feedback for one hour. Please try again later.';
  end if;
  insert into feedback (visitor, page, kind, message)
  values (p_visitor, p_page, case when p_kind in ('idea', 'problem', 'other') then p_kind else 'other' end, msg);
end $$;

revoke all on function public.log_visit(text, text) from public;
revoke all on function public.vote_helpful(text, int, text) from public;
revoke all on function public.send_feedback(text, text, text, text) from public;
grant execute on function public.log_visit(text, text) to anon, authenticated;
grant execute on function public.vote_helpful(text, int, text) to anon, authenticated;
grant execute on function public.send_feedback(text, text, text, text) to anon, authenticated;

-- 4. Reading: totals for the editors' panel --------------------------------
create or replace function public.feedback_stats()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare since timestamptz := now() - interval '7 days';
begin
  if not public.is_editor() then raise exception 'Editors only'; end if;
  return jsonb_build_object(
    'visits_week',    (select count(*) from page_visits where at > since),
    'unique_week',    (select count(distinct visitor) from page_visits where at > since),
    'viewers_week',   (select count(distinct visitor) from page_visits where at > since and role = 'viewer'),
    'committee_week', (select count(distinct visitor) from page_visits where at > since and role = 'committee'),
    'pages_week',     (select coalesce(jsonb_object_agg(page, n), '{}'::jsonb) from (select page, count(*) n from page_visits where at > since group by page) x),
    'visits_all',     (select count(*) from page_visits),
    'unique_all',     (select count(distinct visitor) from page_visits),
    'up',             (select count(*) from helpful_votes where vote = 1),
    'down',           (select count(*) from helpful_votes where vote = -1),
    'feedback_week',  (select count(*) from feedback where at > since),
    'feedback_all',   (select count(*) from feedback),
    'feedback',       (select coalesce(jsonb_agg(jsonb_build_object('at', at, 'page', page, 'kind', kind, 'message', message) order by at desc), '[]'::jsonb)
                       from (select * from feedback order by at desc limit 50) f)
  );
end $$;
revoke all on function public.feedback_stats() from public, anon;
grant execute on function public.feedback_stats() to authenticated;
