// Vercel serverless function: GET /api/partiful?url=https://partiful.com/e/XXXX
// Reads a Partiful event page on the server (browsers can't, because of cross-site rules)
// and returns the basics so the planner can fill in an event.
const UA = 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0 Safari/537.36';

function pick(html, re) { const m = html.match(re); return m ? m[1] : null; }
function decode(s) { return s == null ? s : s.replace(/&amp;/g, '&').replace(/&quot;/g, '"').replace(/&#39;|&#x27;/g, "'").replace(/&lt;/g, '<').replace(/&gt;/g, '>'); }

function fromNextData(html) {
  const raw = pick(html, /<script id="__NEXT_DATA__" type="application\/json"[^>]*>([\s\S]*?)<\/script>/);
  if (!raw) return null;
  let j; try { j = JSON.parse(raw); } catch { return null; }
  const pp = (j.props && j.props.pageProps) || {}; const ev = pp.event; if (!ev) return null;
  const li = ev.locationInfo || {}; const mi = li.mapsInfo || {};
  const addr = (mi.addressLines && mi.addressLines.length ? mi.addressLines : li.displayAddressLines) || [];
  return {
    title: ev.title || null,
    startDate: ev.startDate || null,
    endDate: ev.endDate || null,
    timezone: ev.timezone || null,
    venue: mi.name || (typeof ev.location === 'string' ? ev.location : null) || null,
    address: addr.join(', ') || null,
    approximateLocation: mi.approximateLocation || null,
    description: typeof ev.description === 'string' ? ev.description : null,
    maxCapacity: ev.maxCapacity || null,
    passwordRequired: !!pp.passwordRequired
  };
}

function fromJsonLd(html) {
  const blocks = [...html.matchAll(/<script type="application\/ld\+json"[^>]*>([\s\S]*?)<\/script>/g)].map(m => m[1]);
  for (const b of blocks) {
    try {
      const d = JSON.parse(b); const arr = Array.isArray(d) ? d : [d];
      const ev = arr.find(x => x && x['@type'] === 'Event');
      if (ev) {
        const loc = ev.location || {}; const a = loc.address || {};
        return { title: ev.name || null, startDate: ev.startDate || null, endDate: ev.endDate || null, description: ev.description || null,
          venue: loc.name || null, address: typeof a === 'string' ? a : [a.streetAddress, a.addressLocality, a.addressRegion].filter(Boolean).join(', ') || null };
      }
    } catch {}
  }
  return null;
}

module.exports = async (req, res) => {
  res.setHeader('Content-Type', 'application/json');
  let u;
  try { u = new URL(String(req.query.url || '').trim()); } catch { return res.status(400).json({ error: 'Paste the full Partiful link, starting with https://' }); }
  const id = (u.pathname.match(/^\/e\/([A-Za-z0-9_-]+)/) || [])[1];
  if (!/^(www\.)?partiful\.com$/i.test(u.hostname) || !id) return res.status(400).json({ error: 'That isn’t a Partiful event link (it should look like partiful.com/e/…).' });
  try {
    const r = await fetch(`https://partiful.com/e/${id}`, { headers: { 'User-Agent': UA, Accept: 'text/html', 'Accept-Language': 'en-US' }, redirect: 'follow' });
    if (!r.ok) return res.status(502).json({ error: `Partiful didn’t share this event (status ${r.status}). It may be private or deleted.` });
    const html = await r.text();
    const data = {}; [fromJsonLd(html), fromNextData(html)].forEach(src => Object.entries(src || {}).forEach(([k, v]) => { if (v != null && v !== '') data[k] = v; }));
    if (!data.title) data.title = decode(pick(html, /<meta property="og:title" content="([^"]*)"/))?.replace(/ \| Partiful$/, '') || null;
    if (!data.description) data.description = decode(pick(html, /<meta property="og:description" content="([^"]*)"/));
    if (!data.title && !data.startDate) return res.status(422).json({ error: 'Couldn’t find event details on that Partiful page. It may be private.' });
    res.setHeader('Cache-Control', 's-maxage=120');
    return res.status(200).json({ ok: true, url: `https://partiful.com/e/${id}`, ...data });
  } catch (err) {
    return res.status(502).json({ error: 'Couldn’t reach Partiful. Try again in a minute.' });
  }
};
