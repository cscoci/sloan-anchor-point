/* Cohort birthdays for the calendar and the weekly digest.

   This file ships EMPTY on purpose. This repository is public, and the census
   birthdays are committee data: first names and dates that members gave for
   planning, not for publication.

   The real list lives in birthdays.local.js, which is git-ignored and stays on
   the chair's machine. The page works fine with an empty list — birthday rows
   simply do not appear.

   To put birthdays back for everyone, move them into Supabase behind the
   editor sign-in (same pattern as the other tables) and have this file read
   them, rather than hard-coding names here again. */
window.CBC_BIRTHDAYS = [];
