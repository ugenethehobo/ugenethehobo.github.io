// Normalizes aircraft records from every source into one shape, and merges them.
// Pure JavaScript with no Node-only APIs, so the web app can import it directly too.
//
// Aircraft shape:
// { hex, flight, reg, type, desc, owner, lat, lon, alt (ft, 0 when on ground), ground,
//   gs (kt), track (deg), vrate (ft/min), squawk, emergency, category, military,
//   kind (adsb_icao | mlat | tisb_icao | flarm | ...), ts (ms epoch of position), src: [ids] }

const FT_PER_M = 3.28084;
const KT_PER_MS = 1.943844;
const KT_PER_KMH = 0.539957;
const FPM_PER_MS = 196.850394;

const num = (v) => (typeof v === 'number' && Number.isFinite(v) ? v : null);

export function fromReadsb(a, nowMs, sourceId) {
  const lat = num(a.lat);
  const lon = num(a.lon);
  if (lat === null || lon === null || !a.hex) return null;
  const ground = a.alt_baro === 'ground';
  const alt = ground ? 0 : num(a.alt_baro) ?? num(a.alt_geom);
  const seenPos = num(a.seen_pos) ?? num(a.seen) ?? 0;
  return {
    hex: String(a.hex).toLowerCase(),
    flight: typeof a.flight === 'string' && a.flight.trim() ? a.flight.trim() : null,
    reg: a.r || null,
    type: a.t || null,
    desc: a.desc || null,
    owner: a.ownOp || null,
    lat,
    lon,
    alt,
    ground,
    gs: num(a.gs),
    track: num(a.track) ?? num(a.true_heading) ?? num(a.mag_heading),
    vrate: num(a.baro_rate) ?? num(a.geom_rate),
    squawk: a.squawk || null,
    emergency: a.emergency && a.emergency !== 'none' ? a.emergency : null,
    category: a.category || null,
    military: (Number(a.dbFlags) & 1) === 1,
    kind: a.type || null,
    ts: Math.round(nowMs - seenPos * 1000),
    src: [sourceId],
  };
}

// OpenSky /states/all row:
// [icao24, callsign, origin_country, time_position, last_contact, lon, lat, baro_alt_m,
//  on_ground, velocity_ms, true_track, vertical_rate_ms, sensors, geo_alt_m, squawk, spi,
//  position_source, category]
const OPENSKY_CATEGORY = { 2: 'A1', 3: 'A2', 4: 'A3', 5: 'A4', 6: 'A5', 7: 'A6', 8: 'A7', 9: 'B1', 10: 'B2', 11: 'B3', 12: 'B4', 14: 'B6', 15: 'B7', 16: 'C1', 17: 'C2' };

export function fromOpenSky(s, sourceId) {
  const lon = num(s[5]);
  const lat = num(s[6]);
  if (lat === null || lon === null || !s[0]) return null;
  const ground = !!s[8];
  const altM = num(s[7]) ?? num(s[13]);
  const squawk = s[14] || null;
  return {
    hex: String(s[0]).toLowerCase(),
    flight: typeof s[1] === 'string' && s[1].trim() ? s[1].trim() : null,
    reg: null,
    type: null,
    desc: null,
    owner: null,
    lat,
    lon,
    alt: ground ? 0 : altM === null ? null : Math.round(altM * FT_PER_M),
    ground,
    gs: num(s[9]) === null ? null : Math.round(s[9] * KT_PER_MS),
    track: num(s[10]),
    vrate: num(s[11]) === null ? null : Math.round(s[11] * FPM_PER_MS),
    squawk,
    emergency: emergencyFromSquawk(squawk),
    category: OPENSKY_CATEGORY[s[17]] || null,
    military: false,
    kind: s[16] === 2 ? 'mlat' : s[16] === 3 ? 'flarm' : 'adsb_icao',
    ts: Math.round((num(s[3]) ?? num(s[4]) ?? Date.now() / 1000) * 1000),
    src: [sourceId],
  };
}

// Open Glider Network live.glidernet.org lxml.php marker attribute "a":
// lat,lon,competition id,registration,alt m,HH:MM:SS,age s,track,speed km/h,vario m/s,type,receiver,device id
export function fromOgn(attr, nowMs, sourceId) {
  const f = attr.split(',');
  const lat = parseFloat(f[0]);
  const lon = parseFloat(f[1]);
  if (!Number.isFinite(lat) || !Number.isFinite(lon)) return null;
  const id = (f[12] || f[3] || f[2] || '').trim();
  if (!id) return null;
  const age = parseFloat(f[6]);
  const altM = parseFloat(f[4]);
  const kmh = parseFloat(f[8]);
  const vario = parseFloat(f[9]);
  const track = parseFloat(f[7]);
  return {
    hex: 'ogn-' + id.toLowerCase(),
    flight: (f[2] || '').trim() || null,
    reg: (f[3] || '').trim() || null,
    type: null,
    desc: 'Glider / light aircraft (FLARM)',
    owner: null,
    lat,
    lon,
    alt: Number.isFinite(altM) ? Math.round(altM * FT_PER_M) : null,
    ground: Number.isFinite(kmh) && kmh < 10,
    gs: Number.isFinite(kmh) ? Math.round(kmh * KT_PER_KMH) : null,
    track: Number.isFinite(track) ? track : null,
    vrate: Number.isFinite(vario) ? Math.round(vario * FPM_PER_MS) : null,
    squawk: null,
    emergency: null,
    category: 'B1',
    military: false,
    kind: 'flarm',
    ts: Math.round(nowMs - (Number.isFinite(age) ? age * 1000 : 0)),
    src: [sourceId],
  };
}

export function emergencyFromSquawk(sq) {
  if (sq === '7500') return 'unlawful';
  if (sq === '7600') return 'nordo';
  if (sq === '7700') return 'general';
  return null;
}

const FILL = ['flight', 'reg', 'type', 'desc', 'owner', 'category', 'squawk', 'emergency', 'gs', 'track', 'vrate', 'alt'];

// Merge lists from several sources: one record per hex, newest position wins,
// missing fields are filled from the other sources, and src lists every source that saw it.
export function mergeAircraft(lists) {
  const byHex = new Map();
  for (const list of lists) {
    for (const a of list) {
      if (!a) continue;
      const prev = byHex.get(a.hex);
      if (!prev) {
        byHex.set(a.hex, { ...a, src: [...a.src] });
        continue;
      }
      const newer = a.ts > prev.ts ? a : prev;
      const older = newer === a ? prev : a;
      const merged = { ...newer, src: [...new Set([...newer.src, ...older.src])] };
      for (const k of FILL) if (merged[k] == null && older[k] != null) merged[k] = older[k];
      merged.military = newer.military || older.military;
      byHex.set(a.hex, merged);
    }
  }
  return [...byHex.values()];
}
