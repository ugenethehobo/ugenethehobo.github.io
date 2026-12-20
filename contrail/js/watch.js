// Saved aircraft and flights: checking that what you type is real, and spotting take-offs and landings.
// No map or page code here, so it can be tested on its own (relay/test).
import { lookupRoute } from '../relay/lib/routes.js';

/** Signal lost for this long counts as "no longer tracked". */
export const LOST_MS = 5 * 60000;

const HEX = /^[0-9A-F]{6}$/;
const FLIGHT = /^([A-Z]{3}\d{1,4}[A-Z]{0,2}|[A-Z0-9]{2}\d{1,4}[A-Z]?)$/;
const REG = /^(?=.*\d)[A-Z0-9]{1,3}-?[A-Z0-9]{1,6}$|^[A-Z]{1,2}-[A-Z0-9]{2,5}$/;

export function clean(text) {
  return String(text || '').trim().toUpperCase().replace(/\s+/g, '');
}

/** What the text could be. One input can fit several (ABC123 is a valid hex and a valid flight). */
export function kindsFor(text) {
  const s = clean(text);
  const kinds = [];
  if (FLIGHT.test(s)) kinds.push('flight');
  if (REG.test(s) || /^[A-Z]{1,2}-?[A-Z]{3,4}$/.test(s)) kinds.push('reg');
  if (HEX.test(s)) kinds.push('hex');
  return kinds;
}

/** adsbdb's aircraft registry, by hex or registration. Null when it doesn't know the aircraft. */
export async function lookupAircraft(q, fetchImpl = fetch) {
  const r = await fetchImpl(`https://api.adsbdb.com/v0/aircraft/${encodeURIComponent(q)}`);
  if (r.status === 404) return null;
  if (!r.ok) throw new Error(`adsbdb HTTP ${r.status}`);
  const a = (await r.json()).response?.aircraft;
  if (!a || !a.mode_s) return null;
  return {
    hex: a.mode_s.toLowerCase(), reg: a.registration || null, type: a.icao_type || null,
    desc: [a.manufacturer, a.type].filter(Boolean).join(' ') || null, owner: a.registered_owner || null,
  };
}

export function aircraftEntry(info, extra = {}) {
  return {
    id: `hex:${info.hex}`, kind: 'aircraft', hex: info.hex, reg: info.reg || null, type: info.type || null,
    desc: info.desc || null, owner: info.owner || null, label: info.reg || info.hex.toUpperCase(),
    alerts: true, added: Date.now(), st: { phase: 'unknown' }, ...extra,
  };
}

export function flightEntry(callsign, route, extra = {}) {
  const icao = (route && route.icao) || callsign;
  return {
    id: `flight:${icao}`, kind: 'flight', callsign: icao, iata: (route && route.iata) || null,
    airline: (route && route.airline) || null, route: route ? route.route.replace('-', ' → ') : null,
    airports: route ? route.airports : null, label: icao, alerts: true, added: Date.now(), st: { phase: 'unknown' }, ...extra,
  };
}

/**
 * Check what was typed against the aircraft registry, the route database and live tracking.
 * Returns { candidates: [entry...], error }. Several candidates mean the text fits more than one thing.
 * `live(kind, value)` asks for a live position (kind: hex | callsign | reg) and returns a list.
 */
export async function validate(text, { live, fetchImpl = fetch } = {}) {
  const s = clean(text);
  if (s.length < 2) return { candidates: [], error: 'Type a registration (N29981), flight number (UA123) or hex code (A31A73).' };
  const kinds = kindsFor(s);
  if (!kinds.length) return { candidates: [], error: `"${s}" doesn't look like a registration, flight number or hex code.` };
  const out = [];
  const tryLive = async (kind, v) => { try { return (await live(kind, v)) || []; } catch { return []; } };
  let failures = 0;
  for (const kind of kinds) {
    try {
      if (kind === 'flight') {
        const route = await lookupRoute(s);
        if (route) out.push(flightEntry(s, route));
        else {
          const seen = await tryLive('callsign', s);
          if (seen.length) out.push(flightEntry(s, null));
        }
      } else {
        const info = await lookupAircraft(kind === 'hex' ? s.toLowerCase() : s, fetchImpl);
        if (info) out.push(aircraftEntry(info));
        else {
          const seen = await tryLive(kind === 'hex' ? 'hex' : 'reg', kind === 'hex' ? s.toLowerCase() : s);
          if (seen.length) {
            const a = seen[0];
            out.push(aircraftEntry({ hex: a.hex, reg: a.reg, type: a.type, desc: a.desc, owner: a.owner }));
          }
        }
      }
    } catch {
      failures++;
    }
  }
  const unique = [...new Map(out.map((e) => [e.id, e])).values()];
  if (unique.length) return { candidates: unique, error: null };
  if (failures === kinds.length) return { candidates: [], error: 'Could not reach the aircraft database. Try again in a moment.' };
  const what = kinds.map((k) => ({ flight: 'flight number', reg: 'registration', hex: 'hex code' })[k]).join(' or ');
  return { candidates: [], error: `No aircraft or flight matches ${s}. It isn't a known ${what}, and it isn't being tracked right now.` };
}

const isAir = (a) => !a.ground && !(a.alt != null && a.alt <= 0);

/**
 * Update a saved item with the latest observation (an aircraft, or null when it isn't being tracked).
 * Returns { st, event } where event is null, or { type: 'takeoff' | 'landed', probable, a }.
 * The first observation only sets a baseline, so saving something mid-flight doesn't alert.
 */
export function observe(st, a, now = Date.now()) {
  const prev = st || { phase: 'unknown' };
  if (a) {
    const phase = isAir(a) ? 'air' : 'ground';
    const next = { phase, alt: a.ground ? 0 : a.alt ?? null, vrate: a.vrate ?? null, gs: a.gs ?? null, lat: a.lat, lon: a.lon,
      seen: now, hex: a.hex, flight: a.flight || null, since: phase === prev.phase ? prev.since ?? now : now };
    let event = null;
    if (prev.phase === 'ground' && phase === 'air') event = { type: 'takeoff', probable: false };
    else if (prev.phase === 'air' && phase === 'ground') event = { type: 'landed', probable: false };
    // Often there's no coverage on the ground: first seen low and climbing means it just took off.
    else if (prev.phase === 'offline' && phase === 'air' && (a.alt ?? 99999) < 5000 && (a.vrate ?? 0) > 300) event = { type: 'takeoff', probable: true };
    return { st: next, event: event && { ...event, a } };
  }
  if (prev.phase === 'unknown') return { st: { phase: 'offline', since: now }, event: null };
  if (prev.phase === 'offline') return { st: prev, event: null };
  if (now - (prev.seen || 0) < LOST_MS) return { st: prev, event: null }; // brief gap: wait
  const next = { ...prev, phase: 'offline', since: now };
  // Lost low and descending: most likely landed somewhere without ground coverage.
  const landed = prev.phase === 'air' && prev.alt != null && (prev.alt < 3000 || (prev.alt < 6000 && (prev.vrate ?? 0) < -300));
  return { st: next, event: landed ? { type: 'landed', probable: true, a: null } : null };
}

/** The live aircraft that matches a saved item, from a list. */
export function matchFor(entry, list) {
  if (entry.kind === 'aircraft') return list.find((a) => a.hex === entry.hex) || null;
  return list.find((a) => (a.flight || '').toUpperCase() === entry.callsign) || null;
}
