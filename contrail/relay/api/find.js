// GET /api/find?q=UAL837  (hex, callsign or registration, anywhere in the world)
import { findAircraft } from '../lib/sources.js';
import { preflight, sendJson, query, UA } from '../lib/http.js';

export default async function handler(req, res) {
  if (preflight(req, res)) return;
  const q = (query(req).get('q') || '').slice(0, 16);
  if (!q.trim()) return sendJson(res, 400, { error: 'q is required' });
  const aircraft = await findAircraft(q, { headers: UA, adsblolKey: process.env.ADSBLOL_API_KEY });
  sendJson(res, 200, { now: Date.now(), aircraft }, 5);
}
