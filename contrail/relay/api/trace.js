// GET /api/trace?hex=a1b2c3
// The track flown so far on this aircraft's current flight.
import { fetchTrace } from '../lib/trace.js';
import { preflight, sendJson, query, UA } from '../lib/http.js';

export default async function handler(req, res) {
  if (preflight(req, res)) return;
  const hex = (query(req).get('hex') || '').trim().toLowerCase();
  if (!/^~?[0-9a-f]{6}$/.test(hex)) return sendJson(res, 400, { error: 'hex is required' });
  const t = await fetchTrace(hex, { headers: UA });
  sendJson(res, 200, { hex, ...t }, t.points.length ? 20 : 5);
}
