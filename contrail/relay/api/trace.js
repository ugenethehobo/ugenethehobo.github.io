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
    // Cached briefly at Vercel's edge so several viewers of one flight cost one metered call.
    sendJson(res, 200, { hex, source: 'adsblol', ...t }, t.points.length ? 30 : 60);
  } catch (e) {
    sendJson(res, 502, { hex, points: [], error: String(e.message || e) });
  }
}
