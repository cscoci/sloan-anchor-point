# Turning on the shared plan (Supabase)

About 15 minutes, one time. After this, everyone who opens https://cbcplanning.vercel.app sees the same plan. Committee members sign in with their MIT email to edit; everyone else can only view.

## 1. Create the Supabase project
1. Go to https://supabase.com and sign in (the "Continue with GitHub" option is easiest).
2. Click **New project**.
   - Name: `cbc-planner`
   - Database password: click **Generate** and save it somewhere safe (you won't need it day to day).
   - Region: **East US**
3. Click **Create new project** and wait about 2 minutes.

## 2. Create the tables and access rules
1. In the left sidebar, open **SQL Editor** → **New query**.
2. Open `supabase/schema.sql` from this folder, copy everything, paste it in, and click **Run**.
3. You should see "Success. No rows returned." This also adds `cscoci@mit.edu` as the first editor.

### 2b. Keep event details private (if you set up before Oct 20)
If you ran `schema.sql` before this step was added, also open `supabase/viewer-privacy.sql`, paste it into a new SQL Editor query and click **Run**. Viewers then only see each event's date, location and cost; committee editors see everything. (New setups get this from `schema.sql` automatically.)

## 3. Let sign-in links come back to the website
1. Go to **Authentication → URL Configuration**.
2. **Site URL:** `https://cbcplanning.vercel.app`
3. **Redirect URLs:** click **Add URL** and enter `https://cbcplanning.vercel.app/**`
4. Click **Save**.

## 4. (Optional) Add a sign-in code to the email
Skip this step for now. Supabase only lets you edit the email once you connect your own email sender (custom SMTP), and the sign-in link works without it.

Come back to it only if sign-in links from your MIT inbox say "invalid or expired". That can happen when MIT's email security opens the link before you do. To fix it:
1. Set up custom SMTP: **Authentication → Emails → Set up SMTP**. A Gmail account works: turn on 2-Step Verification, create an App Password at myaccount.google.com/apppasswords, then enter host `smtp.gmail.com`, port `465`, username = the Gmail address, password = the App Password, sender email = the same Gmail address.
2. Then open **Magic link or OTP**, switch Body to **Source**, and add this line below the link:
   `<p>Or enter this code on the planner: {{ .Token }}</p>`
3. Save. The planner's sign-in box already accepts the code.

## 5. Connect the website
1. Go to **Project Settings → API Keys** (or click **Connect** at the top of the project).
2. Copy the **Project URL** (looks like `https://abcd1234.supabase.co`).
3. Copy the **publishable** key (starts with `sb_publishable_`) or the legacy **anon public** key (starts with `eyJ`). Either works. Never use the secret / service_role key.
4. Open `config.js` in this folder (right-click → Open With → TextEdit) and replace the two placeholders:
   ```js
   window.CBC_CONFIG = {
     supabaseUrl: 'https://abcd1234.supabase.co',
     supabaseAnonKey: 'eyJhbGciOi...'
   };
   ```
   Save the file. The anon key is safe to publish: the database rules only let committee editors make changes.

## 6. Push
```
cd ~/CBC-Planning-Website
git add .
git commit -m "Turn on the shared plan"
git push
```
Vercel redeploys in about a minute.

## 7. Upload your plan and invite the committee
1. Open https://cbcplanning.vercel.app and click **Committee sign in**.
2. Enter `cscoci@mit.edu`, then click the link in the email or type the code.
3. You'll see "The shared plan is empty". Click **Upload this plan**. Whatever this browser has becomes the shared plan.
4. Click **Committee** (top right) and add each committee member's email. They sign in the same way.

## Good to know
- **Who can do what:** anyone with the link can view. Only emails on the Committee list can edit. Each event shows who last edited it.
- **Editing at the same time:** changes show up for everyone within a second or two. If two people edit the *same* event at once, the last save wins and the other person gets a notice.
- **Email limits:** Supabase's built-in email sender only sends a few sign-in emails per hour. That's fine for a small committee. If people hit the limit, set up custom email under **Authentication → Emails → SMTP**.
- **Free plan pausing:** free Supabase projects pause after about a week with no activity. If the planner says it can't reach the shared plan, open the Supabase dashboard and click **Restore project**.
- **Turning it off:** put the placeholders back in `config.js` and push. The planner goes back to saving in each browser.
