// GET /api/aircraft?lat=37.6&lon=-122.4&dist=150&sources=adsblol,adsbfi
// Live aircraft around a point from every requested source, merged by ICAO hex.
import { fetchAll, SOURCE_IDS, MAX_DIST_NM } from '../lib/sources.js';
import { preflight, sendJson, query, UA } from '../lib/http.js';

const DIST_STEPS = [10, 25, 50, 100, 150, 200, MAX_DIST_NM];

export default async function handler(req, res) {
  if (preflight(req, res)) return;
  const q = query(req);
  const lat = parseFloat(q.get('lat'));
  const lon = parseFloat(q.get('lon'));
  if (!Number.isFinite(lat) || !Number.isFinite(lon) || Math.abs(lat) > 90 || Math.abs(lon) > 180) {
    return sendJson(res, 400, { error: 'lat and lon are required' });
  }
  const want = parseFloat(q.get('dist')) || 100;
  const dist = DIST_STEPS.find((d) => d >= want) || MAX_DIST_NM;
  const ids = (q.get('sources') || SOURCE_IDS.join(',')).split(',').filter((id) => SOURCE_IDS.includes(id));

  // Round the point so nearby viewers share Vercel's edge cache and the sources see fewer calls.
  const step = dist <= 25 ? 0.1 : dist <= 100 ? 0.25 : 0.5;
  const rLat = Math.round(lat / step) * step;
  const rLon = Math.round(lon / step) * step;

  const data = await fetchAll({
    lat: +rLat.toFixed(3), lon: +rLon.toFixed(3), dist: dist + step * 60, ids, headers: UA, timeout: 3500,
    adsblolKey: process.env.ADSBLOL_API_KEY, openskyClientId: process.env.OPENSKY_CLIENT_ID, openskyClientSecret: process.env.OPENSKY_CLIENT_SECRET,
  });
  sendJson(res, 200, { ...data, query: { lat: rLat, lon: rLon, dist } }, 3);
}
