// GET /api/route?callsign=UAL837&lat=37.6&lon=-122.4
// Origin and destination for a callsign, from the adsb.lol route database.
import { preflight, sendJson, query, UA } from '../lib/http.js';

export default async function handler(req, res) {
  if (preflight(req, res)) return;
  const q = query(req);
  const callsign = (q.get('callsign') || '').trim().toUpperCase();
  const lat = parseFloat(q.get('lat')) || 0;
  const lng = parseFloat(q.get('lon')) || 0;
  if (!/^[A-Z0-9]{2,8}$/.test(callsign)) return sendJson(res, 400, { error: 'callsign is required' });
  try {
    const r = await fetch('https://api.adsb.lol/api/0/routeset', {
      method: 'POST',
      headers: { ...UA, 'Content-Type': 'application/json' },
      body: JSON.stringify({ planes: [{ callsign, lat, lng }] }),
      signal: AbortSignal.timeout(6000),
    });
    if (!r.ok) throw new Error(`HTTP ${r.status}`);
    const [hit] = await r.json();
    if (!hit || !hit._airports || hit._airports.length < 2) return sendJson(res, 200, { callsign, route: null }, 900);
    const airports = hit._airports.map((a) => ({
      iata: a.iata || null, icao: a.icao || null, name: a.name || null, city: a.location || null,
      country: a.countryiso2 || null, lat: a.lat ?? null, lon: a.lon ?? null,
    }));
    sendJson(res, 200, { callsign, route: hit._airport_codes_iata || null, plausible: hit.plausible ?? null, airports }, 900);
  } catch (e) {
    sendJson(res, 502, { callsign, route: null, error: String(e.message || e) });
  }
}
