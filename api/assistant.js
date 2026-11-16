// Vercel serverless function: POST /api/assistant
// Turns a plain-English event description into planner fields using Claude.
// Needs the ANTHROPIC_API_KEY environment variable in Vercel (Settings -> Environment Variables).
// Optional: ANTHROPIC_MODEL (defaults below), SUPABASE_URL.
// Only signed-in committee editors can use it, so strangers can't run up the API bill.
const MODEL = process.env.ANTHROPIC_MODEL || 'claude-haiku-5-5';
const SB_URL = process.env.SUPABASE_URL || 'https://gpbcwtxslrczqubpeojg.supabase.co';

async function isEditor(req) {
  const auth = String(req.headers.authorization || '');
  const key = String(req.headers['x-sb-key'] || process.env.SUPABASE_ANON_KEY || '');
  if (!auth.startsWith('Bearer ') || !key) return false;
  try {
    const r = await fetch(`${SB_URL}/rest/v1/rpc/is_editor`, { method: 'POST', headers: { apikey: key, Authorization: auth, 'Content-Type': 'application/json' }, body: '{}' });
    return r.ok && (await r.json()) === true;
  } catch { return false; }
}

const TOOL = {
  name: 'fill_event',
  description: 'Fill in or change an event in the planner.',
  input_schema: {
    type: 'object',
    properties: {
      action: { type: 'string', enum: ['create', 'update', 'none'], description: 'create = a new event; update = change the event on screen (page) or the one just made (lastEvent); none = just answering' },
      reply: { type: 'string', description: '1-2 short, friendly sentences for the user' },
      fields: {
        type: 'object',
        properties: {
          title: { type: 'string' },
          kind: { type: 'string', enum: ['event', 'pre'] },
          anchor: { type: 'string', description: 'for pregames: the exact Sloan event title from context.sloanEvents' },
          tpl: { type: 'string', description: 'template id from context.templates' },
          date: { type: 'string', description: 'YYYY-MM-DD' },
          end: { type: 'string', description: 'YYYY-MM-DD, only for multi-day events' },
          startTime: { type: 'string', description: 'HH:MM, 24-hour' },
          endTime: { type: 'string', description: 'HH:MM, 24-hour' },
          headcount: { type: 'integer' },
          capacity: { type: 'integer' },
          venueId: { type: 'string', description: 'id from context.venues, only on a clear match' },
          venue: { type: 'string' },
          address: { type: 'string' },
          alcohol: { type: 'boolean' },
          payer: { type: 'string', enum: ['slo', 'attendees', 'social'] },
          chargePP: { type: 'number', description: 'price per person attendees pay; 0 = free' },
          notes: { type: 'string', description: 'extra details worth keeping (dress code, what to bring)' },
          rsvpUrl: { type: 'string' }
        }
      }
    },
    required: ['action', 'reply', 'fields']
  }
};

const system = ctx => `You fill in events for the CBC social committee's event planner (the Caribbean cohort at MIT Sloan). Today is ${ctx.today}.
Always call fill_event.
- If context.page is set, the user is looking at that event: use "update" by default, even when they mention its name or a date ("Holiday party is Dec 4 now" moves it). Only use "create" when they clearly ask for a separate new event ("add another…", "new event…", "also plan a…"). Same for context.lastEvent when there's no page.
- With no page or lastEvent, use "create" when they describe an event. "none" for questions or chit-chat.
- On "update", don't change tpl or title unless they ask to rename it or change what kind of event it is.
- Only include fields the user stated or clearly implied. Never invent venues, prices, times or headcounts. For "update", include only what changes.
- Resolve relative dates ("next Friday", "the 4th") from today. Dates must fall inside one of context.semesters; if not, leave date out and say so.
- tpl: a template id from context.templates when one clearly fits. title: a short, natural event name (use the user's name for it if they gave one).
- venueId: only when the place clearly matches context.venues; then also set venue to that name.
- Pregame for a Sloan-wide event (context.sloanEvents): kind "pre", tpl "pregame", date = that event's date, title "Pregame: <event name>", anchor = that event's exact title.
- alcohol true if drinks, a bar, BYOB, wine, beer or a pregame are mentioned; false if they say dry or no alcohol.
- payer: "slo" only for alcohol-free events paid from club (SLO) funds; SLO money never pays for alcohol or retreats. "attendees" if people pay their own way or buy tickets.
- chargePP: what each attendee pays. "free" = 0.
- reply: plain, friendly English, no markdown lists. Say briefly what you filled in. If a new event has no date, ask for the date. Otherwise ask at most one question about the most useful missing detail (start time, place, or how many people).

Context (JSON): ${JSON.stringify(ctx)}`;

module.exports = async (req, res) => {
  res.setHeader('Content-Type', 'application/json');
  if (req.method !== 'POST') return res.status(405).json({ error: 'POST only' });
  if (!process.env.ANTHROPIC_API_KEY) return res.status(503).json({ error: 'not_configured' });
  if (!(await isEditor(req))) return res.status(401).json({ error: 'Sign in as a committee member to use the assistant.' });
  let body = req.body;
  if (typeof body === 'string') { try { body = JSON.parse(body); } catch { body = {}; } }
  const message = String((body && body.message) || '').slice(0, 2000).trim();
  if (!message) return res.status(400).json({ error: 'Empty message' });
  const ctx = (body && body.context) || {};
  const history = (Array.isArray(body.history) ? body.history : []).slice(-8)
    .filter(m => m && (m.role === 'user' || m.role === 'assistant') && m.text)
    .map(m => ({ role: m.role, content: String(m.text).slice(0, 1500) }));
  while (history.length && history[0].role !== 'user') history.shift();
  const messages = [...history, { role: 'user', content: message }];
  for (let i = messages.length - 1; i > 0; i--) if (messages[i].role === messages[i - 1].role) messages.splice(i - 1, 1); // roles must alternate
  try {
    const r = await fetch('https://api.anthropic.com/v1/messages', {
      method: 'POST',
      headers: { 'x-api-key': process.env.ANTHROPIC_API_KEY, 'anthropic-version': '2023-06-01', 'content-type': 'application/json' },
      body: JSON.stringify({ model: MODEL, max_tokens: 1000, system: system(ctx), tools: [TOOL], tool_choice: { type: 'tool', name: 'fill_event' }, messages })
    });
    const d = await r.json();
    if (!r.ok) { console.warn('anthropic', r.status, d); return res.status(502).json({ error: (d.error && d.error.message) || `AI error ${r.status}` }); }
    const use = (d.content || []).find(c => c.type === 'tool_use');
    if (!use) return res.status(502).json({ error: 'The AI didn’t return event details.' });
    return res.status(200).json({ ok: true, ...use.input });
  } catch (err) {
    console.warn(err);
    return res.status(502).json({ error: 'Couldn’t reach the AI. Try again in a minute.' });
  }
};
