// GET /api/lookup?hex=a1b2c3  |  ?callsign=UAL837  |  ?reg=N29981
// The aircraft's live position if it is being tracked anywhere in the world, else an empty list.
import { lookupLive } from '../lib/lookup.js';
import { preflight, sendJson, query, UA } from '../lib/http.js';

export default async function handler(req, res) {
  if (preflight(req, res)) return;
  const q = query(req);
  const kind = ['hex', 'callsign', 'reg'].find((k) => q.get(k));
  if (!kind) return sendJson(res, 400, { error: 'hex, callsign or reg is required' });
  try {
    const aircraft = await lookupLive(kind, q.get(kind), { headers: UA });
    sendJson(res, 200, { now: Date.now(), aircraft }, 10);
  } catch (e) {
    const status = e.status === 400 ? 400 : e.status === 429 ? 429 : 502;
    sendJson(res, status, { error: String(e.message || e), aircraft: [] }, 0);
  }
}
