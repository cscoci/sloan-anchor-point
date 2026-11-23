-- CBC Event Planner: private, anonymous usage feedback
-- Paste this whole file into Supabase → SQL Editor → New query → Run. Safe to run more than once.
--
-- What it stores (no names, no emails):
--   page_visits   one row per visit to a page (a random browser ID, the page, viewer/committee, time)
--   helpful_votes one 👍/👎 per random browser ID (people can change their vote)
--   feedback      optional written notes (type + message + page + time)
-- Nobody can read these tables through the website's public key. The planner writes through the
-- functions below, and only committee editors can read the totals (feedback_stats).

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
    'weekly',         (select coalesce(jsonb_agg(jsonb_build_object('week', to_char(w, 'YYYY-MM-DD'), 'unique', u, 'viewers', v) order by w), '[]'::jsonb)
                       from (select date_trunc('week', at at time zone 'America/New_York') w, count(distinct visitor) u, count(distinct visitor) filter (where role = 'viewer') v
                             from page_visits where at >= (date_trunc('week', now() at time zone 'America/New_York') - interval '7 weeks') at time zone 'America/New_York' group by 1) x),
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
