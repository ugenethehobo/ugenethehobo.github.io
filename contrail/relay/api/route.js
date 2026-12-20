// GET /api/route?callsign=UAL837&lat=37.6&lon=-122.4
// Origin and destination for a callsign, from adsbdb.com, with a check that the aircraft is plausibly on it.
import { lookupRoute, routePlausible } from '../lib/routes.js';
import { preflight, sendJson, query, UA } from '../lib/http.js';

export default async function handler(req, res) {
  if (preflight(req, res)) return;
  const q = query(req);
  const callsign = (q.get('callsign') || '').trim().toUpperCase();
  const lat = parseFloat(q.get('lat'));
  const lon = parseFloat(q.get('lon'));
  if (!/^[A-Z0-9]{2,8}$/.test(callsign)) return sendJson(res, 400, { error: 'callsign is required' });
  try {
    const r = await lookupRoute(callsign, { headers: UA });
    if (!r) return sendJson(res, 200, { callsign, route: null }, 900);
    const plausible = Number.isFinite(lat) && Number.isFinite(lon) ? routePlausible(r, lat, lon) : null;
    sendJson(res, 200, { ...r, callsign, plausible }, 900);
  } catch (e) {
    sendJson(res, 502, { callsign, route: null, error: String(e.message || e) });
  }
}
