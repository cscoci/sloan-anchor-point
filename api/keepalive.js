// Vercel cron job: runs once a day (see vercel.json) and makes one tiny read from Supabase,
// so the free Supabase project never sits idle for 7 days and gets paused.
// Uses the same publishable key as the website, and only reads the public, viewer-safe table.
const SUPABASE_URL = 'https://gpbcwtxslrczqubpeojg.supabase.co';
const KEY = 'sb_publishable_O871Z4JRLYdIg7cupZoFkA_zhNSz8Sv';

module.exports = async (req, res) => {
  try {
    const r = await fetch(`${SUPABASE_URL}/rest/v1/public_events?select=id&limit=1`, {
      headers: { apikey: KEY }
    });
    res.setHeader('Cache-Control', 'no-store');
    return res.status(r.ok ? 200 : 502).json({ ok: r.ok, status: r.status, at: new Date().toISOString() });
  } catch (err) {
    return res.status(502).json({ ok: false, error: 'Couldn’t reach Supabase' });
  }
};
