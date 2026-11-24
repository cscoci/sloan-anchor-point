# Committee launch checklist

## 1. Test sign-in with someone who isn't Chloe (do this first)
1. Ask one committee member to open the site on their own device and click **Committee sign in**.
2. They enter their real MIT address (the one on the committee list) and click **Send sign-in link**.
3. Success = they land back on the planner showing "Editor" next to their email.
4. If the link says it expired, MIT's email scanner probably opened it first. They should go back to the planner, click **Committee sign in** again, and type the **6-digit code** from the newest email.
   - The code only appears in the email if the Supabase email template includes `{{ .Token }}`.
   - Check once: Supabase → **Authentication → Emails → Templates → Magic link**. Add a line such as `Or enter this code: {{ .Token }}` below the link, then Save.

## 2. Invite in small batches
- The free built-in email sender allows only a few sign-in emails per hour for the whole site.
- Add 3 or 4 people in **Committee**, use **Copy invite text**, and wait until they're signed in before adding the next group.
- If someone sees "Too many sign-in emails", wait an hour, or set up custom SMTP (SUPABASE_SETUP.md, "Custom email").

## 3. First-edit guide
Editors see a **Your first edit** box on the Calendar tab (add one event, change one date, find the budget). **Committee → Show the first-edit guide** brings it back after someone hides it.

## 4. Quotes instead of estimates
- Each event's **Budget** tab has **Where do these prices come from?** (Estimate, Published prices, Quote from the vendor, Final bill) and a note, for example "Quote from Walker, Nov 20".
- The budget tile on the Calendar and Budget & promos tabs shows how much of the $1,500 is backed by quotes and how much is still an estimate. Events using SLO money on an estimate are flagged in the table.

## 5. Keep the free Supabase project from pausing
- `api/keepalive.js` runs daily at 14:00 UTC (see `vercel.json`) and reads one row from Supabase.
- Check once before Nov 29:
  1. Open https://sloananchorpoint.vercel.app/api/keepalive. You should see `{"ok":true,"status":200,...}`.
  2. Vercel → your project → **Settings → Cron Jobs** (or **Logs**, filter `/api/keepalive`): a recent run with status 200.
  3. Supabase dashboard → the project shows **Active**, not "Paused". If it says paused, click **Restore project**.
