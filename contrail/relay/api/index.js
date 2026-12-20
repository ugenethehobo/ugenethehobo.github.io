// GET /api  ->  a short description, so the relay's address shows something useful.
import { preflight, sendJson } from '../lib/http.js';

export default function handler(req, res) {
  if (preflight(req, res)) return;
  sendJson(res, 200, {
    name: 'Contrail relay',
    endpoints: ['/api/aircraft?lat=&lon=&dist=&sources=', '/api/find?q=', '/api/route?callsign=&lat=&lon=', '/api/photo?hex=', '/api/sources'],
  }, 300);
}
