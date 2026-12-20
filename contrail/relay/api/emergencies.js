// GET /api/emergencies  ->  aircraft worldwide squawking 7700 (emergency), 7600 (radio failure) or 7500 (hijack).
import { fetchEmergencies } from '../lib/emergencies.js';
import { preflight, sendJson, UA } from '../lib/http.js';

export default async function handler(req, res) {
  if (preflight(req, res)) return;
  const data = await fetchEmergencies({ headers: UA });
  // Shared at Vercel's edge for 45 s, so adsb.fi sees at most a few calls a minute however many people watch.
  sendJson(res, 200, data, 45);
}
