// Every live aircraft source Contrail can read, and how to fetch from each.
// Runs in the Vercel relay and, for sources that allow it, directly in the browser.
import { fromReadsb, fromOpenSky, fromOgn, mergeAircraft } from './normalize.js';

export const MAX_DIST_NM = 250;

// kind "readsb": the shared readsb / tar1090 v2 JSON format used by the community networks.
export const SOURCES = [
  {
    id: 'adsblol', name: 'adsb.lol', kind: 'readsb', free: true, defaultOn: true,
    about: 'Community ADS-B + MLAT, unfiltered, open data (ODbL)',
    url: (lat, lon, d) => `https://api.adsb.lol/v2/point/${lat}/${lon}/${d}`,
  },
  {
    id: 'adsbfi', name: 'adsb.fi', kind: 'readsb', free: true, defaultOn: true,
    about: 'Community ADS-B + MLAT, unfiltered, personal use',
    url: (lat, lon, d) => `https://opendata.adsb.fi/api/v3/lat/${lat}/lon/${lon}/dist/${d}`,
  },
  {
    id: 'airplaneslive', name: 'airplanes.live', kind: 'readsb', free: true, defaultOn: true,
    about: 'Community ADS-B + MLAT, unfiltered, non-commercial',
    url: (lat, lon, d) => `https://api.airplanes.live/v2/point/${lat}/${lon}/${d}`,
  },
  {
    id: 'adsbone', name: 'ADSB One', kind: 'readsb', free: true, defaultOn: true,
    about: 'Community ADS-B + MLAT, unfiltered',
    url: (lat, lon, d) => `https://api.adsb.one/v2/point/${lat}/${lon}/${d}`,
  },
  {
    id: 'opensky', name: 'OpenSky Network', kind: 'opensky', free: true, defaultOn: true,
    about: 'Research network; anonymous use is rate-limited, add a free account on the relay for more',
  },
  {
    id: 'ogn', name: 'Open Glider Network', kind: 'ogn', free: true, defaultOn: true,
    about: 'FLARM / OGN gliders, paragliders and light aircraft',
  },
];

export const SOURCE_IDS = SOURCES.map((s) => s.id);

export function bbox(lat, lon, distNm) {
  const dLat = distNm / 60;
  const dLon = distNm / (60 * Math.max(0.05, Math.cos((lat * Math.PI) / 180)));
  return {
    latMin: Math.max(-90, lat - dLat), latMax: Math.min(90, lat + dLat),
    lonMin: Math.max(-180, lon - dLon), lonMax: Math.min(180, lon + dLon),
  };
}

const withTimeout = (ms) => (typeof AbortSignal !== 'undefined' && AbortSignal.timeout ? AbortSignal.timeout(ms) : undefined);

async function getJson(url, init = {}) {
  const res = await fetch(url, { ...init, signal: withTimeout(init.timeout || 6000) });
  if (!res.ok) throw new Error(`HTTP ${res.status}`);
  return res.json();
}

// OpenSky OAuth2 client-credentials token, cached per instance.
let openskyToken = null;
async function openskyAuth(opts) {
  if (!opts.openskyClientId || !opts.openskyClientSecret) return {};
  if (openskyToken && openskyToken.exp > Date.now() + 30000) return { Authorization: `Bearer ${openskyToken.value}` };
  const body = new URLSearchParams({ grant_type: 'client_credentials', client_id: opts.openskyClientId, client_secret: opts.openskyClientSecret });
  const res = await fetch('https://auth.opensky-network.org/auth/realms/opensky-network/protocol/openid-connect/token', {
    method: 'POST', headers: { 'Content-Type': 'application/x-www-form-urlencoded' }, body, signal: withTimeout(5000),
  });
  if (!res.ok) throw new Error(`OpenSky auth HTTP ${res.status}`);
  const j = await res.json();
  openskyToken = { value: j.access_token, exp: Date.now() + (j.expires_in || 1800) * 1000 };
  return { Authorization: `Bearer ${openskyToken.value}` };
}

async function fetchOne(src, lat, lon, dist, opts) {
  if (src.kind === 'readsb') {
    const headers = src.id === 'adsblol' && opts.adsblolKey ? { ...opts.headers, 'x-api-key': opts.adsblolKey } : opts.headers;
    const j = await getJson(src.url(lat, lon, dist), { headers, timeout: opts.timeout });
    const now = Number(j.now) || Date.now();
    const list = j.ac || j.aircraft || [];
    return list.map((a) => fromReadsb(a, now, src.id)).filter(Boolean);
  }
  if (src.kind === 'opensky') {
    const b = bbox(lat, lon, dist);
    const q = `lamin=${b.latMin.toFixed(3)}&lomin=${b.lonMin.toFixed(3)}&lamax=${b.latMax.toFixed(3)}&lomax=${b.lonMax.toFixed(3)}&extended=1`;
    const auth = await openskyAuth(opts);
    const j = await getJson(`https://opensky-network.org/api/states/all?${q}`, { headers: { ...opts.headers, ...auth }, timeout: opts.timeout });
    return (j.states || []).map((s) => fromOpenSky(s, src.id)).filter(Boolean);
  }
  if (src.kind === 'ogn') {
    const b = bbox(lat, lon, dist);
    const url = `https://live.glidernet.org/lxml.php?a=0&b=${b.latMax.toFixed(4)}&c=${b.latMin.toFixed(4)}&d=${b.lonMax.toFixed(4)}&e=${b.lonMin.toFixed(4)}`;
    const res = await fetch(url, { headers: opts.headers, signal: withTimeout(opts.timeout || 6000) });
    if (!res.ok) throw new Error(`HTTP ${res.status}`);
    const xml = await res.text();
    const now = Date.now();
    const out = [];
    for (const m of xml.matchAll(/<m\s+a="([^"]+)"/g)) {
      const a = fromOgn(m[1], now, src.id);
      if (a) out.push(a);
    }
    return out;
  }
  throw new Error('Unknown source kind');
}

// A source that keeps failing is paused for a while, so one dead network never slows every refresh.
// Refused (401/403) sources rest longest; timeouts a few minutes; other errors briefly.
const paused = new Map(); // id -> { until, error }

export function pauseFor(error) {
  if (/HTTP (401|403)/.test(error)) return 10 * 60000;
  if (/HTTP 429/.test(error)) return 60000;
  if (/timeout|aborted/i.test(error)) return 3 * 60000;
  return 20000;
}

export function resetPauses() {
  paused.clear();
}

// Fetch every requested source in parallel. A failing source never fails the whole call.
export async function fetchAll({ lat, lon, dist, ids = SOURCE_IDS, ...opts }) {
  dist = Math.max(1, Math.min(MAX_DIST_NM, dist));
  const picked = SOURCES.filter((s) => ids.includes(s.id) && (!opts.only || opts.only.includes(s.kind)));
  const now = Date.now();
  const results = await Promise.all(
    picked.map(async (src) => {
      const p = paused.get(src.id);
      if (p && p.until > now) {
        return { src, list: [], status: { ok: false, count: 0, ms: 0, paused: true, error: p.error, retryIn: Math.round((p.until - now) / 1000) } };
      }
      const t0 = Date.now();
      try {
        const list = await fetchOne(src, lat, lon, dist, opts);
        paused.delete(src.id);
        return { src, list, status: { ok: true, count: list.length, ms: Date.now() - t0 } };
      } catch (e) {
        const error = String(e && e.message ? e.message : e);
        paused.set(src.id, { until: Date.now() + pauseFor(error), error });
        return { src, list: [], status: { ok: false, count: 0, ms: Date.now() - t0, error } };
      }
    }),
  );
  const aircraft = mergeAircraft(results.map((r) => r.list));
  const sources = {};
  for (const r of results) sources[r.src.id] = { name: r.src.name, ...r.status };
  return { now: Date.now(), aircraft, sources };
}

// Look up one aircraft anywhere in the world by hex, callsign or registration (adsb.lol).
export async function findAircraft(q, opts = {}) {
  const s = String(q || '').trim().toUpperCase().replace(/\s+/g, '');
  if (!s) return [];
  const paths = [];
  if (/^~?[0-9A-F]{6}$/.test(s)) paths.push(`hex/${s.toLowerCase()}`);
  if (/^[A-Z0-9]{2,8}$/.test(s)) paths.push(`callsign/${s}`);
  if (/^[A-Z0-9-]{2,10}$/.test(s)) paths.push(`reg/${s}`);
  const lists = await Promise.all(
    paths.map(async (p) => {
      try {
        const j = await getJson(`https://api.adsb.lol/v2/${p}`, { headers: opts.adsblolKey ? { ...opts.headers, 'x-api-key': opts.adsblolKey } : opts.headers });
        const now = Number(j.now) || Date.now();
        return (j.ac || []).map((a) => fromReadsb(a, now, 'adsblol')).filter(Boolean);
      } catch {
        return [];
      }
    }),
  );
  return mergeAircraft(lists);
}
