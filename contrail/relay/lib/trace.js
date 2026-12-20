// The track flown so far on an aircraft's current flight, from adsb.lol's stored traces (/1/trace/full).
// Each trace point is [secondsAfterStart, lat, lon, alt|"ground"|null, gs, track, flags, ...].
// flags & 2 marks the start of a new leg, so we keep only the points of the current flight.
// adsb.lol meters this endpoint (500 requests a day per address without a key); set ADSBLOL_API_KEY on the relay
// to use a key's larger quota.

const GAP_S = 25 * 60; // a gap this long means a new flight

const isLow = (p) => p[3] === 'ground' || !Number.isFinite(p[3]) || p[3] < 8000;

// Returns [[lon, lat, altFt, tsMs], ...] for the current leg, oldest first.
export function parseTrace(j) {
  if (!j || !Array.isArray(j.trace)) return [];
  const t0 = Number(j.timestamp) || 0;
  let start = 0;
  for (let i = 1; i < j.trace.length; i++) {
    const p = j.trace[i];
    const prev = j.trace[i - 1];
    // A long gap with the plane cruising at both ends is just an area without receivers (oceans), not a new flight.
    if ((Number(p[6]) & 2) || (p[0] - prev[0] > GAP_S && (isLow(prev) || isLow(p)))) start = i;
    else if (prev[3] === 'ground' && p[3] !== 'ground') start = i - 1; // take-off: keep the runway point
  }
  const out = [];
  for (let i = start; i < j.trace.length; i++) {
    const p = j.trace[i];
    if (!Number.isFinite(p[1]) || !Number.isFinite(p[2])) continue;
    const alt = p[3] === 'ground' ? 0 : Number.isFinite(p[3]) ? p[3] : null;
    out.push([+p[2].toFixed(5), +p[1].toFixed(5), alt, Math.round((t0 + p[0]) * 1000)]);
  }
  // Drop leading ground taxi points, keep the last one as the take-off spot.
  let firstAir = out.findIndex((p) => p[2] !== 0);
  if (firstAir > 1) out.splice(0, firstAir - 1);
  return thin(out);
}

// Drop points that add nothing visible (closer than ~1 km and at a similar altitude) to keep replies small.
export function thin(pts) {
  if (pts.length < 3) return pts;
  const out = [pts[0]];
  for (let i = 1; i < pts.length - 1; i++) {
    const k = out[out.length - 1];
    const p = pts[i];
    if (Math.abs(p[0] - k[0]) + Math.abs(p[1] - k[1]) > 0.012 || Math.abs((p[2] ?? 0) - (k[2] ?? 0)) > 1000) out.push(p);
  }
  out.push(pts[pts.length - 1]);
  return out;
}

export async function fetchTrace(hex, opts = {}) {
  const h = String(hex || '').toLowerCase();
  if (!/^[0-9a-f]{6}$/.test(h)) throw new Error('bad hex');
  const headers = { ...opts.headers };
  if (opts.apiKey) headers['x-api-key'] = opts.apiKey;
  const res = await fetch(`https://api.adsb.lol/1/trace/full/${h}`, { headers, signal: AbortSignal.timeout(opts.timeout || 8000) });
  if (res.status === 404) return { points: [] };
  if (!res.ok) throw new Error(`HTTP ${res.status}`);
  return { points: parseTrace(await res.json()) };
}
