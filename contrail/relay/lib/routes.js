// Origin and destination for a callsign, from adsbdb.com (free, open to browsers).
// adsb.lol's route service stopped answering in late 2026, so it is no longer used.

const toAirport = (a) => a && {
  iata: a.iata_code || null, icao: a.icao_code || null, name: a.name || null, city: a.municipality || null,
  country: a.country_iso_name || null, lat: a.latitude ?? null, lon: a.longitude ?? null,
};

export function parseAdsbdb(j) {
  const r = j && j.response && j.response.flightroute;
  if (!r || !r.origin || !r.destination) return null;
  const airports = [toAirport(r.origin), toAirport(r.destination)];
  return {
    callsign: r.callsign || null,
    icao: r.callsign_icao || r.callsign || null,
    iata: r.callsign_iata || null,
    airline: r.airline ? r.airline.name : null,
    route: airports.map((a) => a.iata || a.icao).join('-'),
    airports,
  };
}

export async function lookupRoute(callsign, opts = {}) {
  const cs = String(callsign || '').trim().toUpperCase();
  if (!/^[A-Z0-9]{2,8}$/.test(cs)) return null;
  const res = await fetch(`https://api.adsbdb.com/v0/callsign/${cs}`, {
    headers: opts.headers, signal: AbortSignal.timeout ? AbortSignal.timeout(opts.timeout || 5000) : undefined,
  });
  if (res.status === 404) return null; // unknown callsign
  if (!res.ok) throw new Error(`HTTP ${res.status}`);
  return parseAdsbdb(await res.json());
}

// Route databases go by callsign and are sometimes out of date. A route is plausible when the aircraft is
// near either airport or close to the great circle between them.
export function routePlausible(r, lat, lon) {
  const [o, d] = [r.airports[0], r.airports[r.airports.length - 1]];
  if (o.lat == null || d.lat == null || lat == null) return true;
  const nm = (a1, o1, a2, o2) => {
    const t = Math.PI / 180;
    const h = Math.sin(((a2 - a1) * t) / 2) ** 2 + Math.cos(a1 * t) * Math.cos(a2 * t) * Math.sin(((o2 - o1) * t) / 2) ** 2;
    return 2 * 3440.065 * Math.asin(Math.min(1, Math.sqrt(h)));
  };
  const total = nm(o.lat, o.lon, d.lat, d.lon);
  const viaPlane = nm(o.lat, o.lon, lat, lon) + nm(lat, lon, d.lat, d.lon);
  // Detour ratio: 1.0 means exactly on the great circle. Allow generous room for airways and holding.
  return viaPlane <= total * 1.25 + 60;
}
