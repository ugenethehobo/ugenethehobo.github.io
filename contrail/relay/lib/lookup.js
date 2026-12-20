// Find one aircraft anywhere in the world by hex, callsign or registration, from adsb.fi's open data API
// (free and unmetered, about one request a second). Used to watch saved aircraft and flights.
import { fromReadsb, mergeAircraft } from './normalize.js';

const PATHS = { hex: 'hex', callsign: 'callsign', reg: 'registration' };
const CHECK = {
  hex: /^~?[0-9a-f]{6}$/,
  callsign: /^[A-Z0-9]{2,8}$/,
  reg: /^[A-Z0-9-]{2,10}$/,
};

export function normalizeQuery(kind, value) {
  let v = String(value || '').trim().replace(/\s+/g, '');
  v = kind === 'hex' ? v.toLowerCase() : v.toUpperCase();
  return PATHS[kind] && CHECK[kind].test(v) ? v : null;
}

export async function lookupLive(kind, value, opts = {}) {
  const v = normalizeQuery(kind, value);
  if (!v) {
    const e = new Error(`invalid ${kind}`);
    e.status = 400;
    throw e;
  }
  const res = await fetch(`https://opendata.adsb.fi/api/v2/${PATHS[kind]}/${encodeURIComponent(v)}`, {
    headers: opts.headers, signal: AbortSignal.timeout(opts.timeout || 5000),
  });
  if (res.status === 404) return [];
  if (!res.ok) {
    const e = new Error(`adsb.fi HTTP ${res.status}`);
    e.status = res.status;
    throw e;
  }
  const j = await res.json();
  const now = Number(j.now) || Date.now();
  const list = (j.ac || j.aircraft || []).map((a) => fromReadsb(a, now, 'adsbfi')).filter(Boolean);
  // adsb.fi matches callsigns by prefix in some versions: keep exact matches only.
  const exact = kind === 'hex' ? list.filter((a) => a.hex === v.replace('~', '') || a.hex === v)
    : kind === 'callsign' ? list.filter((a) => (a.flight || '').toUpperCase() === v)
    : list.filter((a) => (a.reg || '').toUpperCase().replace(/-/g, '') === v.replace(/-/g, ''));
  return mergeAircraft([exact]);
}
