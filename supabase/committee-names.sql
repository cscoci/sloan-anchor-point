-- CBC Event Planner: store a first name for each committee member (used in the event-owner dropdown).
-- Run once in Supabase → SQL Editor → New query → Run. Safe to run more than once.
alter table public.editors add column if not exists name text;
-- Optional: set your own name
update public.editors set name = 'Chloe' where email = 'cscoci@mit.edu' and name is null;
