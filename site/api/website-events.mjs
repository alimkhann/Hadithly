const events = new Set(['web_waitlist_viewed','web_waitlist_joined','web_phone_preview_opened']);
const clients = new Set(['touch','pointer']);
const origin = 'https://hadithly.app';

export default async function captureWebsiteEvent(req, res) {
  res.setHeader('Cache-Control','no-store');
  if (req.method !== 'POST') return res.status(405).end();
  if (req.headers.origin !== origin ||
      (req.headers['sec-fetch-site'] && req.headers['sec-fetch-site'] !== 'same-origin')) return res.status(403).end();
  if (Number(req.headers['content-length']) > 256) return res.status(413).end();
  const {event, device, visit} = req.body || {};
  if (!events.has(event) || !clients.has(device) || typeof visit !== 'string'
      || !/^[\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12}$/.test(visit)) return res.status(400).end();
  if (!process.env.HADITHLY_WEB_POSTHOG_TOKEN) return res.status(503).end();
  try {
    const upstream = await fetch('https://eu.i.posthog.com/i/v0/e/',{
      method:'POST',redirect:'error',headers:{'Content-Type':'application/json'},signal:AbortSignal.timeout(1800),
      body:JSON.stringify({api_key:process.env.HADITHLY_WEB_POSTHOG_TOKEN,event,distinct_id:visit,
        properties:{surface:'hadithly_web',device,$process_person_profile:false,$geoip_disable:true}})
    });
    return res.status(upstream.ok?204:502).end();
  } catch { return res.status(502).end(); }
}
