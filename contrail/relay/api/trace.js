// GET /api/trace?hex=a1b2c3
// The real track flown so far on this aircraft's current flight, from adsb.lol's stored traces.
import { fetchTrace } from '../lib/trace.js';
import { preflight, sendJson, query, UA } from '../lib/http.js';

export default async function handler(req, res) {
  if (preflight(req, res)) return;
  const hex = (query(req).get('hex') || '').trim().toLowerCase();
  if (!/^[0-9a-f]{6}$/.test(hex)) return sendJson(res, 400, { error: 'hex is required' });
  try {
    const t = await fetchTrace(hex, { headers: UA, apiKey: process.env.ADSBLOL_API_KEY });
    // Cached at Vercel's edge so viewers of one flight share a metered call. The app keeps extending the
    // track with live positions, so the history itself can be a few minutes old.
    sendJson(res, 200, { hex, source: 'adsblol', ...t }, t.points.length ? 180 : 300);
  } catch (e) {
    if (e.status === 429) {
      res.setHeader('Retry-After', e.retryAfter || '600');
      return sendJson(res, 429, { hex, points: [], error: 'adsb.lol daily quota reached' });
    }
    sendJson(res, 502, { hex, points: [], error: String(e.message || e) });
  }
}
