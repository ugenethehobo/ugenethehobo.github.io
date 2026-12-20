// GET /api/photo?hex=a3f2c1  ->  one aircraft photo from Planespotters.net, with credit.
import { preflight, sendJson, query, UA } from '../lib/http.js';

export default async function handler(req, res) {
  if (preflight(req, res)) return;
  const hex = (query(req).get('hex') || '').toLowerCase();
  if (!/^[0-9a-f]{6}$/.test(hex)) return sendJson(res, 400, { error: 'hex is required' });
  try {
    const r = await fetch(`https://api.planespotters.net/pub/photos/hex/${hex}`, { headers: UA, signal: AbortSignal.timeout(6000) });
    if (!r.ok) throw new Error(`HTTP ${r.status}`);
    const j = await r.json();
    const p = (j.photos || [])[0];
    if (!p) return sendJson(res, 200, { hex, photo: null }, 86400);
    sendJson(res, 200, {
      hex,
      photo: {
        src: (p.thumbnail_large || p.thumbnail || {}).src || null,
        link: p.link || null,
        photographer: p.photographer || null,
      },
    }, 86400);
  } catch (e) {
    sendJson(res, 502, { hex, photo: null, error: String(e.message || e) });
  }
}
