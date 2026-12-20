// Every aircraft in the world squawking an emergency code, from adsb.fi's open data API (free, not metered
// like adsb.lol). adsb.fi allows one request a second, so the three codes are asked one after another.
import { fromReadsb, mergeAircraft } from './normalize.js';

export const EMERGENCY_SQUAWKS = ['7700', '7600', '7500'];
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

export async function fetchEmergencies(opts = {}) {
  const lists = [];
  const errors = {};
  for (const [i, sq] of EMERGENCY_SQUAWKS.entries()) {
    if (i) await sleep(opts.spacingMs ?? 1100);
    try {
      const res = await fetch(`https://opendata.adsb.fi/api/v2/sqk/${sq}`, {
        headers: opts.headers, signal: AbortSignal.timeout(opts.timeout || 4000),
      });
      if (!res.ok) throw new Error(`HTTP ${res.status}`);
      const j = await res.json();
      const now = Number(j.now) || Date.now();
      lists.push((j.ac || j.aircraft || []).map((a) => fromReadsb(a, now, 'adsbfi')).filter(Boolean));
    } catch (e) {
      errors[sq] = String(e && e.message ? e.message : e);
    }
  }
  // A squawk alone can be a brief mis-set; keep aircraft that still report it now.
  const aircraft = mergeAircraft(lists).filter((a) => EMERGENCY_SQUAWKS.includes(a.squawk));
  return { now: Date.now(), aircraft, errors };
}
