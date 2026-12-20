// Full flight history for one aircraft, from the tar1090 "trace" files the community networks publish.
// Each trace point is [secondsAfterStart, lat, lon, alt|"ground"|null, gs, track, flags, ...].
// flags & 2 marks the start of a new leg, so we keep only the points of the current flight.

export const TRACE_HOSTS = [
  { id: 'adsblol', name: 'adsb.lol', base: 'https://adsb.lol' },
  { id: 'adsbfi', name: 'adsb.fi', base: 'https://globe.adsb.fi' },
];

const GAP_S = 25 * 60; // a gap this long means a new flight

// Returns [[lon, lat, altFt, tsMs], ...] for the current leg, oldest first.
export function parseTrace(j) {
  if (!j || !Array.isArray(j.trace)) return [];
  const t0 = Number(j.timestamp) || 0;
  let start = 0;
  for (let i = 1; i < j.trace.length; i++) {
    const p = j.trace[i];
    const prev = j.trace[i - 1];
    if ((Number(p[6]) & 2) || p[0] - prev[0] > GAP_S) start = i;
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
  return out;
}

export async function fetchTrace(hex, opts = {}) {
  const h = String(hex || '').toLowerCase();
  if (!/^~?[0-9a-f]{6}$/.test(h)) throw new Error('bad hex');
  const errors = {};
  for (const host of TRACE_HOSTS) {
    try {
      const url = `${host.base}/data/traces/${h.slice(-2)}/trace_full_${h}.json`;
      const res = await fetch(url, {
        headers: { ...opts.headers, Referer: `${host.base}/`, Accept: 'application/json' },
        signal: AbortSignal.timeout(opts.timeout || 4000),
      });
      if (!res.ok) throw new Error(`HTTP ${res.status}`);
      const points = parseTrace(await res.json());
      if (points.length) return { source: host.id, points, errors };
      errors[host.id] = 'no points';
    } catch (e) {
      errors[host.id] = String(e && e.message ? e.message : e);
    }
  }
  return { source: null, points: [], errors };
}
