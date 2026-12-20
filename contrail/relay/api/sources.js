// GET /api/sources  ->  the sources this relay knows, for the apps' Data sources screen.
import { SOURCES } from '../lib/sources.js';
import { preflight, sendJson } from '../lib/http.js';

export default function handler(req, res) {
  if (preflight(req, res)) return;
  sendJson(res, 200, {
    sources: SOURCES.map(({ id, name, about, free, defaultOn }) => ({ id, name, about, free, defaultOn })),
    openskyAccount: !!(process.env.OPENSKY_CLIENT_ID && process.env.OPENSKY_CLIENT_SECRET),
  }, 300);
}
