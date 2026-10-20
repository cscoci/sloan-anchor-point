/* Shared database settings for the CBC Event Planner (Supabase).
   The publishable key is safe to publish: the database rules only let committee editors make changes.
   Never put the secret / service_role key here. */
window.CBC_CONFIG = {
  supabaseUrl: 'https://gpbcwtxslrczqubpeojg.supabase.co',
  supabaseAnonKey: 'sb_publishable_O871Z4JRLYdIg7cupZoFkA_zhNSz8Sv',
  // 'link' = email a sign-in link (Supabase default).
  // 'code' = email a 6-digit code. Only switch after setting up custom SMTP and the code email template (see SUPABASE_SETUP.md).
  signInMethod: 'link'
};
