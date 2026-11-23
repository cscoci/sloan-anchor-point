-- CBC Event Planner: open the planner to every Ocean (Nov 2026)
-- Run AFTER schema.sql (or the older setup files). Paste the whole file into
-- Supabase → SQL Editor → New query → Run. Safe to run more than once.
--
-- What it does
--   1. An `oceans` table (one row per Ocean that has set up the planner).
--   2. `cbc_allowlist`: the CBC emails Chloe pre-approves to start an Ocean.
--   3. Tags every plan, event, venue, committee member and feedback row with its Ocean.
--      Everything that exists today becomes The Caribbean's.
--   4. Committee members can only edit their own Ocean.
--   5. start_ocean(): the "Start your Ocean" survey creates the Ocean + its committee.
--   6. shared_calendar(): dates and titles from Oceans that opted in, for the All Oceans page.
--   7. event_links: ready for co-hosted mixers later (not used by the site yet).

begin;

-- 1. Oceans -------------------------------------------------------------------
create table if not exists public.oceans (
  id              text primary key check (id in ('atlantic', 'baltic', 'caribbean', 'indian', 'mediterranean', 'pacific')),
  name            text not null,                     -- 'The Atlantic'
  share_calendar  boolean not null default false,    -- opt in to the All Oceans calendar (dates + titles only)
  settings        jsonb not null default '{}'::jsonb, -- answers from the setup survey
  created_at      timestamptz not null default now(),
  created_by      text
);
insert into public.oceans (id, name, created_by) values ('caribbean', 'The Caribbean', 'setup')
on conflict (id) do nothing;

-- 2. Who may start an Ocean, and who runs the whole site ------------------------
create table if not exists public.cbc_allowlist (
  email     text primary key,                        -- lower-case MIT email
  ocean_id  text check (ocean_id in ('atlantic', 'baltic', 'caribbean', 'indian', 'mediterranean', 'pacific')), -- optional: lock this CBC to one Ocean
  note      text,
  added_at  timestamptz not null default now()
);
create table if not exists public.site_admins (
  email     text primary key,
  added_at  timestamptz not null default now()
);
insert into public.site_admins (email) values ('cscoci@mit.edu') on conflict do nothing;

create or replace function public.jwt_email()
returns text language sql stable as $$ select lower(coalesce(auth.jwt() ->> 'email', '')) $$;

create or replace function public.is_site_admin()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.site_admins where lower(email) = public.jwt_email());
$$;
grant execute on function public.is_site_admin() to anon, authenticated;

-- 3. Tag everything with its Ocean ---------------------------------------------
-- (These tables come from schema.sql / viewer-privacy.sql / feedback.sql; created here only if missing.)
create table if not exists public.public_events (
  id text primary key, plan_id text not null references public.plans(id) on delete cascade,
  data jsonb not null, updated_at timestamptz not null default now(), updated_by text
);
alter table public.public_events enable row level security;
create table if not exists public.page_visits (
  id bigserial primary key, visitor text not null, page text not null,
  role text not null default 'viewer', at timestamptz not null default now()
);
create table if not exists public.helpful_votes (
  visitor text not null, page text not null default 'calendar', vote smallint not null check (vote in (-1, 1)),
  at timestamptz not null default now(), primary key (visitor, page)
);
create table if not exists public.feedback (
  id bigserial primary key, visitor text not null, page text not null default 'calendar',
  kind text not null default 'other' check (kind in ('idea', 'problem', 'other')),
  message text not null check (char_length(message) between 1 and 2000), at timestamptz not null default now()
);
alter table public.page_visits   enable row level security;
alter table public.helpful_votes enable row level security;
alter table public.feedback      enable row level security;
revoke all on public.page_visits, public.helpful_votes, public.feedback from anon, authenticated;
grant select on public.page_visits, public.helpful_votes, public.feedback to authenticated;

alter table public.plans         add column if not exists ocean_id text references public.oceans(id) on delete cascade;
alter table public.events        add column if not exists ocean_id text references public.oceans(id) on delete cascade;
alter table public.public_events add column if not exists ocean_id text references public.oceans(id) on delete cascade;
alter table public.venues        add column if not exists ocean_id text references public.oceans(id) on delete cascade;
alter table public.editors       add column if not exists ocean_id text references public.oceans(id) on delete cascade;
alter table public.editors       add column if not exists role  text not null default 'committee' check (role in ('cbc', 'committee'));
alter table public.editors       add column if not exists title text;   -- 'Social chair', 'Treasurer', ...
alter table public.editors       add column if not exists name  text;

update public.plans         set ocean_id = 'caribbean' where ocean_id is null;
update public.events        set ocean_id = 'caribbean' where ocean_id is null;
update public.public_events set ocean_id = 'caribbean' where ocean_id is null;
update public.venues        set ocean_id = 'caribbean' where ocean_id is null;
update public.editors       set ocean_id = 'caribbean' where ocean_id is null;
update public.editors       set role = 'cbc' where ocean_id = 'caribbean' and lower(email) = 'cscoci@mit.edu';

-- Plan ids become '<ocean>:<semester>' so every Ocean can have its own 'spring-2027'.
insert into public.plans (id, ocean_id, data, updated_at, updated_by)
  select ocean_id || ':' || id, ocean_id, data, updated_at, updated_by from public.plans where position(':' in id) = 0
on conflict (id) do nothing;
update public.events        set plan_id = ocean_id || ':' || plan_id where position(':' in plan_id) = 0;
update public.public_events set plan_id = ocean_id || ':' || plan_id where position(':' in plan_id) = 0;
delete from public.plans where position(':' in id) = 0;

alter table public.plans         alter column ocean_id set not null;
alter table public.events        alter column ocean_id set not null;
alter table public.public_events alter column ocean_id set not null;
alter table public.venues        alter column ocean_id set not null;
alter table public.editors       alter column ocean_id set not null;

create index if not exists plans_ocean_idx         on public.plans(ocean_id);
create index if not exists events_ocean_idx        on public.events(ocean_id);
create index if not exists public_events_ocean_idx on public.public_events(ocean_id);
create index if not exists venues_ocean_idx        on public.venues(ocean_id);

-- One person can sit on more than one Ocean's committee.
do $$
begin
  if exists (select 1 from pg_constraint where conname = 'editors_pkey'
             and conrelid = 'public.editors'::regclass and array_length(conkey, 1) = 1) then
    alter table public.editors drop constraint editors_pkey;
    alter table public.editors add constraint editors_pkey primary key (email, ocean_id);
  end if;
end $$;

-- 4. Who can edit what -----------------------------------------------------------
create or replace function public.is_ocean_editor(p_ocean text)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.editors where lower(email) = public.jwt_email() and ocean_id = p_ocean);
$$;
grant execute on function public.is_ocean_editor(text) to anon, authenticated;

create or replace function public.is_cbc(p_ocean text)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.editors where lower(email) = public.jwt_email() and ocean_id = p_ocean and role = 'cbc');
$$;
grant execute on function public.is_cbc(text) to anon, authenticated;

-- is_editor() (no Ocean) = on any committee. The event assistant (api/assistant.js) uses it.
create or replace function public.is_editor()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.editors where lower(email) = public.jwt_email());
$$;

-- Sign-in box: is this email on that Ocean's committee?
drop function if exists public.is_committee_email(text);
create or replace function public.is_committee_email(check_email text, p_ocean text default null)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.editors where lower(email) = lower(trim(check_email))
                 and (p_ocean is null or ocean_id = p_ocean));
$$;
grant execute on function public.is_committee_email(text, text) to anon, authenticated;

do $$
declare t text;
begin
  foreach t in array array['plans', 'venues', 'public_events'] loop
    execute format('drop policy if exists "read %1$s" on public.%1$I', t);
    execute format('create policy "read %1$s" on public.%1$I for select to anon, authenticated using (true)', t);
    execute format('drop policy if exists "edit %1$s" on public.%1$I', t);
    execute format('create policy "edit %1$s" on public.%1$I for all to authenticated using (public.is_ocean_editor(ocean_id)) with check (public.is_ocean_editor(ocean_id))', t);
  end loop;
end $$;
-- Full event details (budgets, contacts, notes, to-dos): that Ocean's committee only
drop policy if exists "read events" on public.events;
create policy "read events" on public.events for select to authenticated using (public.is_ocean_editor(ocean_id));
drop policy if exists "edit events" on public.events;
create policy "edit events" on public.events for all to authenticated using (public.is_ocean_editor(ocean_id)) with check (public.is_ocean_editor(ocean_id));

-- Committee list: members of an Ocean see and manage that Ocean's list. Only a CBC can add or remove CBCs.
drop policy if exists "editors see list" on public.editors;
drop policy if exists "editors manage list" on public.editors;
drop policy if exists "committee sees list" on public.editors;
drop policy if exists "committee adds" on public.editors;
drop policy if exists "committee edits" on public.editors;
drop policy if exists "committee removes" on public.editors;
create policy "committee sees list" on public.editors for select to authenticated
  using (public.is_ocean_editor(ocean_id) or public.is_site_admin());
create policy "committee adds" on public.editors for insert to authenticated
  with check (public.is_ocean_editor(ocean_id) and (role = 'committee' or public.is_cbc(ocean_id)));
create policy "committee edits" on public.editors for update to authenticated
  using (public.is_ocean_editor(ocean_id))
  with check (public.is_ocean_editor(ocean_id) and (role = 'committee' or public.is_cbc(ocean_id)));
create policy "committee removes" on public.editors for delete to authenticated
  using (public.is_ocean_editor(ocean_id) and (role = 'committee' or public.is_cbc(ocean_id)));

-- Oceans: anyone can read the name / share switch; that Ocean's committee changes its settings.
alter table public.oceans enable row level security;
drop policy if exists "read oceans" on public.oceans;
create policy "read oceans" on public.oceans for select to anon, authenticated using (true);
drop policy if exists "committee updates ocean" on public.oceans;
create policy "committee updates ocean" on public.oceans for update to authenticated
  using (public.is_ocean_editor(id)) with check (public.is_ocean_editor(id));
drop policy if exists "admin manages oceans" on public.oceans;
create policy "admin manages oceans" on public.oceans for all to authenticated
  using (public.is_site_admin()) with check (public.is_site_admin());

-- Allowlist and admins: only site admins (Chloe) read or change them. Everyone else goes through the functions below.
alter table public.cbc_allowlist enable row level security;
alter table public.site_admins   enable row level security;
drop policy if exists "admin allowlist" on public.cbc_allowlist;
create policy "admin allowlist" on public.cbc_allowlist for all to authenticated
  using (public.is_site_admin()) with check (public.is_site_admin());
drop policy if exists "admin admins" on public.site_admins;
create policy "admin admins" on public.site_admins for select to authenticated using (public.is_site_admin());

-- 5. Start your Ocean ------------------------------------------------------------
-- Before sending a sign-in email: is this email pre-approved? Returns the Ocean it's locked to (or 'any').
create or replace function public.cbc_check(check_email text)
returns text language sql stable security definer set search_path = public as $$
  select coalesce(ocean_id, 'any') from public.cbc_allowlist where lower(email) = lower(trim(check_email))
  union all
  select 'any' from public.site_admins where lower(email) = lower(trim(check_email))
  limit 1;
$$;
grant execute on function public.cbc_check(text) to anon, authenticated;

-- Called by start.html once the CBC is signed in.
--   p_committee: [{ "email": "...", "name": "...", "title": "Social chair", "cbc": false }, ...]
create or replace function public.start_ocean(p_ocean text, p_name text, p_settings jsonb, p_share boolean,
                                              p_my_name text, p_my_title text, p_committee jsonb)
returns jsonb language plpgsql volatile security definer set search_path = public as $$
declare
  me     text := public.jwt_email();
  locked text;
  ok     boolean;
  c      jsonb;
  n      int := 0;
begin
  if me = '' then raise exception 'Please sign in first'; end if;
  select true, a.ocean_id into ok, locked from public.cbc_allowlist a where lower(a.email) = me;
  if not coalesce(ok, false) and not public.is_site_admin() then
    raise exception 'This email isn''t on the list of approved CBCs. Ask Chloe (cscoci@mit.edu) to add you.';
  end if;
  if locked is not null and locked <> p_ocean then
    raise exception 'Your email is approved for %, not %.', initcap(locked), initcap(p_ocean);
  end if;
  if exists (select 1 from public.oceans where id = p_ocean) then
    raise exception 'That Ocean already has a planner. Ask its CBC to add you to their committee.';
  end if;
  if p_settings is null or jsonb_typeof(p_settings) <> 'object' or length(p_settings::text) > 20000 then
    raise exception 'Bad settings';
  end if;

  insert into public.oceans (id, name, share_calendar, settings, created_by)
  values (p_ocean, left(coalesce(nullif(trim(p_name), ''), 'The ' || initcap(p_ocean)), 40), coalesce(p_share, false), p_settings, me);

  insert into public.editors (email, ocean_id, role, name, title, added_by)
  values (me, p_ocean, 'cbc', nullif(left(trim(p_my_name), 60), ''), nullif(left(trim(p_my_title), 60), ''), 'start');

  for c in select * from jsonb_array_elements(coalesce(p_committee, '[]'::jsonb)) loop
    n := n + 1; exit when n > 40;
    continue when coalesce(c->>'email', '') !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$';
    insert into public.editors (email, ocean_id, role, name, title, added_by)
    values (lower(trim(c->>'email')), p_ocean, case when (c->>'cbc')::boolean then 'cbc' else 'committee' end,
            nullif(left(trim(c->>'name'), 60), ''), nullif(left(trim(c->>'title'), 60), ''), me)
    on conflict (email, ocean_id) do nothing;
  end loop;

  return jsonb_build_object('ocean', p_ocean, 'committee', (select count(*) from public.editors where ocean_id = p_ocean));
end $$;
revoke all on function public.start_ocean(text, text, jsonb, boolean, text, text, jsonb) from public, anon;
grant execute on function public.start_ocean(text, text, jsonb, boolean, text, text, jsonb) to authenticated;

-- 6. All Oceans calendar: dates and titles only, from Oceans that opted in ------
create or replace function public.shared_calendar(p_from date default null, p_to date default null)
returns table (ocean_id text, ocean_name text, date date, end_date date, title text)
language sql stable security definer set search_path = public as $$
  select o.id, o.name, (e.data->>'date')::date, nullif(e.data->>'end', '')::date, left(e.data->>'title', 90)
  from public.public_events e join public.oceans o on o.id = e.ocean_id
  where o.share_calendar
    and coalesce(e.data->>'kind', 'event') in ('event', 'pre')
    and (e.data->>'date') ~ '^\d{4}-\d{2}-\d{2}$'
    and (p_from is null or (e.data->>'date')::date >= p_from)
    and (p_to   is null or (e.data->>'date')::date <= p_to)
  order by 3, 1;
$$;
grant execute on function public.shared_calendar(date, date) to anon, authenticated;

-- 7. Ready for co-hosted mixers (next step; the site doesn't use this yet) -------
create table if not exists public.event_links (
  event_id     text not null references public.events(id) on delete cascade,
  host_ocean   text not null references public.oceans(id) on delete cascade,
  guest_ocean  text not null references public.oceans(id) on delete cascade,
  status       text not null default 'invited' check (status in ('invited', 'accepted', 'declined')),
  created_at   timestamptz not null default now(),
  created_by   text,
  primary key (event_id, guest_ocean)
);
alter table public.event_links enable row level security;
drop policy if exists "both oceans see links" on public.event_links;
create policy "both oceans see links" on public.event_links for select to authenticated
  using (public.is_ocean_editor(host_ocean) or public.is_ocean_editor(guest_ocean));
drop policy if exists "host invites" on public.event_links;
create policy "host invites" on public.event_links for insert to authenticated with check (public.is_ocean_editor(host_ocean));
drop policy if exists "either side updates" on public.event_links;
create policy "either side updates" on public.event_links for update to authenticated
  using (public.is_ocean_editor(host_ocean) or public.is_ocean_editor(guest_ocean));
drop policy if exists "host removes" on public.event_links;
create policy "host removes" on public.event_links for delete to authenticated using (public.is_ocean_editor(host_ocean));

-- 8. Feedback per Ocean ------------------------------------------------------------
alter table public.page_visits   add column if not exists ocean_id text not null default 'caribbean';
alter table public.helpful_votes add column if not exists ocean_id text not null default 'caribbean';
alter table public.feedback      add column if not exists ocean_id text not null default 'caribbean';
do $$
begin
  if exists (select 1 from pg_constraint where conname = 'helpful_votes_pkey' and conrelid = 'public.helpful_votes'::regclass
             and array_length(conkey, 1) = 2) then
    alter table public.helpful_votes drop constraint helpful_votes_pkey;
    alter table public.helpful_votes add constraint helpful_votes_pkey primary key (visitor, page, ocean_id);
  end if;
end $$;

drop policy if exists "editors read visits" on public.page_visits;
create policy "editors read visits" on public.page_visits for select to authenticated using (public.is_ocean_editor(ocean_id));
drop policy if exists "editors read votes" on public.helpful_votes;
create policy "editors read votes" on public.helpful_votes for select to authenticated using (public.is_ocean_editor(ocean_id));
drop policy if exists "editors read feedback" on public.feedback;
create policy "editors read feedback" on public.feedback for select to authenticated using (public.is_ocean_editor(ocean_id));

drop function if exists public.log_visit(text, text);
drop function if exists public.vote_helpful(text, int, text);
drop function if exists public.send_feedback(text, text, text, text);
drop function if exists public.feedback_stats();

create or replace function public.ocean_ok(p text)
returns boolean language sql stable security definer set search_path = public as $$ select exists (select 1 from public.oceans where id = p) $$;

create or replace function public.log_visit(p_visitor text, p_page text, p_ocean text default 'caribbean')
returns void language plpgsql volatile security definer set search_path = public as $$
begin
  if p_visitor is null or p_visitor !~ '^[A-Za-z0-9-]{8,64}$' or p_page is null or p_page !~ '^[a-z-]{1,24}$' or not public.ocean_ok(p_ocean) then return; end if;
  if exists (select 1 from page_visits where visitor = p_visitor and page = p_page and ocean_id = p_ocean and at > now() - interval '30 minutes') then return; end if;
  insert into page_visits (visitor, page, role, ocean_id)
  values (p_visitor, p_page, case when public.is_ocean_editor(p_ocean) then 'committee' else 'viewer' end, p_ocean);
end $$;

create or replace function public.vote_helpful(p_visitor text, p_vote int, p_page text default 'calendar', p_ocean text default 'caribbean')
returns void language plpgsql volatile security definer set search_path = public as $$
begin
  if p_visitor is null or p_visitor !~ '^[A-Za-z0-9-]{8,64}$' or p_page is null or p_page !~ '^[a-z-]{1,24}$' or not public.ocean_ok(p_ocean) then raise exception 'Bad request'; end if;
  if p_vote = 0 then delete from helpful_votes where visitor = p_visitor and page = p_page and ocean_id = p_ocean; return; end if;
  if p_vote not in (-1, 1) then raise exception 'Bad vote'; end if;
  insert into helpful_votes (visitor, page, vote, ocean_id) values (p_visitor, p_page, p_vote, p_ocean)
  on conflict (visitor, page, ocean_id) do update set vote = excluded.vote, at = now();
end $$;

create or replace function public.send_feedback(p_visitor text, p_message text, p_kind text default 'other', p_page text default 'calendar', p_ocean text default 'caribbean')
returns void language plpgsql volatile security definer set search_path = public as $$
declare msg text := btrim(coalesce(p_message, ''));
begin
  if p_visitor is null or p_visitor !~ '^[A-Za-z0-9-]{8,64}$' or p_page is null or p_page !~ '^[a-z-]{1,24}$' or not public.ocean_ok(p_ocean) then raise exception 'Bad request'; end if;
  if char_length(msg) = 0 then raise exception 'Please write something first'; end if;
  if char_length(msg) > 2000 then raise exception 'Please keep it under 2,000 characters'; end if;
  if (select count(*) from feedback where visitor = p_visitor and at > now() - interval '1 hour') >= 5 then
    raise exception 'Thanks! That''s a lot of feedback for one hour. Please try again later.';
  end if;
  insert into feedback (visitor, page, kind, message, ocean_id)
  values (p_visitor, p_page, case when p_kind in ('idea', 'problem', 'other') then p_kind else 'other' end, msg, p_ocean);
end $$;

create or replace function public.feedback_stats(p_ocean text default 'caribbean')
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare since timestamptz := now() - interval '7 days';
begin
  if not public.is_ocean_editor(p_ocean) then raise exception 'Editors only'; end if;
  return jsonb_build_object(
    'visits_week',    (select count(*) from page_visits where ocean_id = p_ocean and at > since),
    'unique_week',    (select count(distinct visitor) from page_visits where ocean_id = p_ocean and at > since),
    'viewers_week',   (select count(distinct visitor) from page_visits where ocean_id = p_ocean and at > since and role = 'viewer'),
    'committee_week', (select count(distinct visitor) from page_visits where ocean_id = p_ocean and at > since and role = 'committee'),
    'pages_week',     (select coalesce(jsonb_object_agg(page, n), '{}'::jsonb) from (select page, count(*) n from page_visits where ocean_id = p_ocean and at > since group by page) x),
    'weekly',         (select coalesce(jsonb_agg(jsonb_build_object('week', to_char(w, 'YYYY-MM-DD'), 'unique', u, 'viewers', v) order by w), '[]'::jsonb)
                       from (select date_trunc('week', at at time zone 'America/New_York') w, count(distinct visitor) u, count(distinct visitor) filter (where role = 'viewer') v
                             from page_visits where ocean_id = p_ocean and at >= (date_trunc('week', now() at time zone 'America/New_York') - interval '7 weeks') at time zone 'America/New_York' group by 1) x),
    'visits_all',     (select count(*) from page_visits where ocean_id = p_ocean),
    'unique_all',     (select count(distinct visitor) from page_visits where ocean_id = p_ocean),
    'up',             (select count(*) from helpful_votes where ocean_id = p_ocean and vote = 1),
    'down',           (select count(*) from helpful_votes where ocean_id = p_ocean and vote = -1),
    'feedback_week',  (select count(*) from feedback where ocean_id = p_ocean and at > since),
    'feedback_all',   (select count(*) from feedback where ocean_id = p_ocean),
    'feedback',       (select coalesce(jsonb_agg(jsonb_build_object('at', at, 'page', page, 'kind', kind, 'message', message) order by at desc), '[]'::jsonb)
                       from (select * from feedback where ocean_id = p_ocean order by at desc limit 50) f)
  );
end $$;

revoke all on function public.log_visit(text, text, text) from public;
revoke all on function public.vote_helpful(text, int, text, text) from public;
revoke all on function public.send_feedback(text, text, text, text, text) from public;
revoke all on function public.feedback_stats(text) from public, anon;
grant execute on function public.log_visit(text, text, text) to anon, authenticated;
grant execute on function public.vote_helpful(text, int, text, text) to anon, authenticated;
grant execute on function public.send_feedback(text, text, text, text, text) to anon, authenticated;
grant execute on function public.feedback_stats(text) to authenticated;

-- 9. Live updates --------------------------------------------------------------------
do $$
begin
  begin alter publication supabase_realtime add table public.oceans; exception when duplicate_object then null; end;
end $$;

commit;

-- 10. Pre-approve CBCs: replace the examples with real emails and run just these lines.
--     Leave ocean_id null to let them pick any Ocean that isn't set up yet.
-- insert into public.cbc_allowlist (email, ocean_id, note) values
--   ('atlanticcbc@mit.edu', 'atlantic', 'Atlantic CBC'),
--   ('balticcbc@mit.edu',   'baltic',   'Baltic CBC')
-- on conflict (email) do update set ocean_id = excluded.ocean_id, note = excluded.note;
