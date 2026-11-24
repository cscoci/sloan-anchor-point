# Sloan Anchor Point

_Formerly the CBC Event Planner._

A shared planning tool for MIT Sloan Ocean social committees (started by the Caribbean). Each Ocean gets its own planner at `sloananchorpoint.vercel.app/<ocean>`, and Oceans can opt in to a shared All Oceans calendar. The committee plans a semester of events on one drag-and-drop calendar, budgets each event against the $1,500 SLO allowance (with the SLO rules built in), and publishes a viewer-safe calendar for Ocean members. Changes appear live for everyone.

**Live site:** [sloananchorpoint.vercel.app](https://sloananchorpoint.vercel.app/)

![Sloan Anchor Point calendar view](docs/screenshot.png)

## Features
- **Calendar**: drag-and-drop semester calendar with C-Functions, pregames, themed Thursdays and Sloan-wide events, plus a "No date yet" tray for parked ideas.
- **Event pages**: venue finder with ~40 researched venues and quoted prices, a budget builder that enforces SLO rules, supplies, to-dos and WhatsApp promos.
- **Split funding**: SLO pays for food while attendees or the social fund cover drinks.
- **✦ Plan with AI**: describe an event in plain English and the assistant fills in the details.
- **Sharing**: committee editors sign in with their MIT email; everyone else sees a read-only calendar.
- **Anonymous feedback**: 👍/👎 and notes from Ocean members, with a stats panel only editors see.

## Tools
- **Front end**: a single HTML/CSS/JavaScript page (fonts: Tinos, Arimo), styled with MIT brand colors
- **Hosting**: [Vercel](https://vercel.com) (auto-deploys from this repo; serverless functions in `api/`; daily keep-alive cron)
- **Database and sign-in**: [Supabase](https://supabase.com) (Postgres, row-level security, Realtime, email sign-in)
- **AI**: Claude API (`api/assistant.js`) for the event assistant
- **Integrations**: Partiful event reader (`api/partiful.js`); .csv and .ics export
- **Built with**: Claude as a coding partner

## What's inside
- **Survey results**: combined numbers from the Caribbean census (no names, emails or birthdays).
- **Plan questions**: semester dates, Sloan-wide events, which events to run, and how each is paid for.
- **Draft calendar**: builds a semester calendar in the style of the Fall 2026 calendar.
- **Budget & promos**: tracks the $1,500 SLO budget, exports .csv / .ics, and writes WhatsApp promos and a weekly digest.

## SLO budget rules
- CBC gets **$1,500 of SLO money per semester**. Each semester's budget is tracked on its own (Fall and Spring each get $1,500), and an event moved into another semester counts against that semester's budget. SLO money only goes to **Sloan Groups** events.
- It can never pay for **alcohol** or **retreats**. The planner enforces this: turning alcohol on or picking a retreat moves the event to Partiful and moves any SLO budget lines to attendees.

## Changing an event's type
On any event page, change **Type** (Event, Pre-event, Themed Thursday, Sloan-wide) and **What kind of event?** (holiday party, mixer, retreat…). A Sloan-wide event switched to Event gets the full planning tabs.

## How events are tagged
- **Partiful**: serves alcohol, or attendees / the opt-in social fund pay.
- **Sloan Groups**: alcohol-free and paid from the SLO budget.

## Editing the calendar
- **Drag** an event to another day to move it. Multi-day events move together.
- **Click** an event to select it, then use the arrow keys to move it, or Delete to remove it. Every move and delete can be undone.
- **Double-click** an event (or tap it, then **Open details** on a phone) to open its planning page: location, budget lines, supplies, to-dos with owners and due dates, notes, and a WhatsApp promo.
- The planning page can open in its own browser tab (**Open in new tab**). Tabs stay in sync.
- **Location** tab: a venue finder with ~40 researched Cambridge/Boston venues (bars, restaurants with private rooms, karaoke, games, museums, parks, orchards, ski, MIT spaces, coffee catering, and member-hosted spaces from the census), each with its public events contact. Venues marked "Confirm details" need a quick check. You can add your own venues.
- **Budget** tab: tick what the event needs (food, drinks, alcohol, venue, activities, supplies…), get an estimate, the SLO vs. attendee split, a recommended price per person checked against the census, and one-click budget lines and shopping list.
- A new event starts with guiding questions and a **Start with suggestions** button that fills in typical supplies, budget lines and to-dos.

## Shared plan
With Supabase connected (see `SUPABASE_SETUP.md`), everyone sees the same plan and changes appear live. Committee members sign in with their MIT email to edit; anyone else with the link can view. Each event shows who last edited it. Without Supabase settings in `config.js`, plans save in each person's browser.

## Files
- `planner.html`: the whole planner (served at `/caribbean`, `/atlantic`, … via `vercel.json`).
- `index.html`: All Oceans home page and shared calendar. `start.html`: Start-your-Ocean survey for CBCs. `site.css`: their shared styles.
- `OCEANS_SETUP.md`: how the multi-Ocean setup works and the go-live steps.
- `supabase/oceans.sql`: Ocean tables, CBC allowlist, per-Ocean access rules, shared calendar.
- `api/`: Vercel functions (`assistant.js`, `partiful.js`, `keepalive.js`).
- `docs/screenshot.png`: the screenshot above.
- `config.js`: Supabase project URL and anon key (placeholders = this-browser-only mode).
- `supabase/schema.sql`: tables, access rules and live updates. Run once in the Supabase SQL Editor.
- `supabase/feedback.sql`: anonymous feedback tables and the editors-only stats.
- `SUPABASE_SETUP.md`: step-by-step setup.
