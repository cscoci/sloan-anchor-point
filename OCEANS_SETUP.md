# Opening the planner to every Ocean

The planner now has one page per Ocean, a shared All Oceans calendar, and a setup survey for new CBCs.

| Address | What it is |
|---|---|
| `sloananchorpoint.vercel.app/` | All Oceans: an Ocean picker and the shared calendar (dates and titles only, from Oceans that opt in) |
| `sloananchorpoint.vercel.app/caribbean` (or `/atlantic`, `/baltic`, `/indian`, `/mediterranean`, `/pacific`) | That Ocean's planner |
| `sloananchorpoint.vercel.app/start` | Start your Ocean: the setup survey for pre-approved CBCs |

Old links to the home page that carried an event (`/#event-…`) or a sign-in link are forwarded to the Caribbean planner automatically.

## Go-live steps (in this order)

1. **Push the code.** In Terminal: `cd ~/CBC-Planning-Website && git add . && git commit -m "Open the planner to every Ocean" && git push`. Until step 2, the site keeps working exactly as before for the Caribbean (other Oceans show "not set up yet").
2. **Run `supabase/oceans.sql`** in Supabase → SQL Editor → New query → Run. It tags all current data as the Caribbean's and turns on per-Ocean access rules. Safe to run more than once.
3. **Allow sign-in links on the new addresses.** Supabase → Authentication → URL Configuration → Redirect URLs → add `https://sloananchorpoint.vercel.app/**`.
4. **Pre-approve CBCs.** In the SQL Editor (fill in real emails):
   ```sql
   insert into public.cbc_allowlist (email, ocean_id, note) values
     ('someone@mit.edu', 'atlantic', 'Atlantic CBC'),
     ('another@mit.edu', 'pacific',  'Pacific CBC')
   on conflict (email) do update set ocean_id = excluded.ocean_id, note = excluded.note;
   ```
   Leave `ocean_id` as `null` to let that person pick any Ocean that isn't set up yet. You can also add rows in Table Editor → `cbc_allowlist`.
5. **Share the Caribbean calendar (optional).** In the Caribbean planner: Committee → tick "Share our calendar with other Oceans".
6. Send each approved CBC the link `sloananchorpoint.vercel.app/start`.

## How it works

- **Who can start an Ocean:** only emails on `cbc_allowlist` (plus you as site admin). The survey checks the list before sending a sign-in email, and the database checks it again when the Ocean is created. Each Ocean can only be created once.
- **What the survey sets up:** the Ocean's name, its committee (names, roles and emails; co-CBCs too), which event types it wants (must / maybe / skip), best weeknights, typical spend per person, SLO budget, retreat destination and budget, dietary notes, themed Thursdays, and the semester to start in. The planner builds and shares the first draft calendar the first time the CBC opens it.
- **Committees:** each Ocean has its own list. Committee members can add or remove other committee members; only a CBC can add, change or remove a CBC. One person can sit on more than one Ocean's committee.
- **Privacy:** each Ocean's full event details are visible only to its own committee. The All Oceans calendar shows date and title only, for Oceans that opted in. Each Ocean's viewer page (title, date, place, price) is public to anyone with its link, as before.
- **Feedback** (👍/👎, notes, visit counts) is now counted per Ocean; editors see only their own Ocean's.
- **Venues** each committee adds stay with that Ocean. The built-in list of ~40 researched venues is shared by everyone.

## Next step: co-hosted mixers

`oceans.sql` already creates an `event_links` table (event, host Ocean, guest Ocean, invited / accepted / declined). The planned flow: on a mixer's event page the host picks another Ocean → that Ocean's committee sees an invite → once accepted, the event shows on both calendars. No further database migration is needed for that beyond its access rules.

## Notes

- If you ever re-run `schema.sql`, run `oceans.sql` again right after it (schema.sql resets the access rules to the single-Ocean version).
- The Caribbean keeps its census on the Survey tab. Other Oceans see "Setup answers" there until they run their own census.
