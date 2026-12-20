// Formatting, geometry and lookup helpers.

export const ALT_STOPS = [
  [0, '#8B7CF6'], [5000, '#4C8DF0'], [12000, '#2FC3D6'], [20000, '#7BD86A'],
  [28000, '#F2D14B'], [36000, '#FFB020'], [45000, '#FFE7B3'],
];

export function altColor(alt) {
  if (alt == null) return '#B4C2D9';
  for (let i = ALT_STOPS.length - 1; i >= 0; i--) if (alt >= ALT_STOPS[i][0]) return ALT_STOPS[i][1];
  return ALT_STOPS[0][1];
}

const n0 = new Intl.NumberFormat('en-US', { maximumFractionDigits: 0 });

export const fmt = {
  alt: (a) => (a.ground ? 'Ground' : a.alt == null ? '—' : `${n0.format(a.alt)} ft`),
  gs: (a) => (a.gs == null ? '—' : `${n0.format(a.gs)} kt`),
  vrate: (a) => (a.vrate == null ? '—' : `${a.vrate > 0 ? '+' : ''}${n0.format(Math.round(a.vrate / 50) * 50)}`),
  track: (a) => (a.track == null ? '—' : `${String(Math.round(a.track) % 360).padStart(3, '0')}°`),
  squawk: (a) => a.squawk || '—',
  hex: (a) => (a.hex.startsWith('ogn-') ? 'FLARM' : a.hex.toUpperCase()),
  count: (n) => n0.format(n),
  age: (ms) => (ms < 1000 ? 'just now' : ms < 60000 ? `${(ms / 1000).toFixed(ms < 10000 ? 1 : 0)} s ago` : `${Math.round(ms / 60000)} min ago`),
  kind: (k) => ({ adsb_icao: 'ADS-B', adsb_icao_nt: 'ADS-B', adsr_icao: 'ADS-R', tisb_icao: 'TIS-B', tisb_trackfile: 'TIS-B', mlat: 'MLAT', mode_s: 'Mode S', flarm: 'FLARM', other: 'Other' }[k] || 'ADS-B'),
};

export const EMERGENCY_TEXT = { general: '7700 · Emergency', unlawful: '7500 · Hijack', nordo: '7600 · Radio failure', minfuel: 'Minimum fuel', lifeguard: 'Medical', downed: 'Downed aircraft', reserved: 'Emergency' };

// ICAO airline designators -> names, for the most common operators.
const AIRLINES = {
  AAL: 'American', DAL: 'Delta', UAL: 'United', SWA: 'Southwest', ASA: 'Alaska', JBU: 'JetBlue', NKS: 'Spirit', FFT: 'Frontier',
  HAL: 'Hawaiian', SKW: 'SkyWest', RPA: 'Republic', ENY: 'Envoy', EDV: 'Endeavor', JIA: 'PSA', AAY: 'Allegiant', SCX: 'Sun Country',
  FDX: 'FedEx', UPS: 'UPS', GTI: 'Atlas Air', ACA: 'Air Canada', WJA: 'WestJet', AMX: 'Aeroméxico', VOI: 'Volaris',
  BAW: 'British Airways', VIR: 'Virgin Atlantic', EZY: 'easyJet', RYR: 'Ryanair', DLH: 'Lufthansa', AFR: 'Air France', KLM: 'KLM',
  IBE: 'Iberia', SWR: 'Swiss', AUA: 'Austrian', SAS: 'SAS', FIN: 'Finnair', TAP: 'TAP Air Portugal', AZA: 'ITA Airways', ITY: 'ITA Airways',
  THY: 'Turkish', UAE: 'Emirates', QTR: 'Qatar', ETD: 'Etihad', SIA: 'Singapore', CPA: 'Cathay Pacific', JAL: 'Japan Airlines',
  ANA: 'ANA', KAL: 'Korean Air', AAR: 'Asiana', CES: 'China Eastern', CSN: 'China Southern', CCA: 'Air China', QFA: 'Qantas',
  ANZ: 'Air New Zealand', VOZ: 'Virgin Australia', EVA: 'EVA Air', CAL: 'China Airlines', THA: 'Thai', MAS: 'Malaysia',
  GIA: 'Garuda', PAL: 'Philippine', AIC: 'Air India', IGO: 'IndiGo', SVA: 'Saudia', ELY: 'El Al', ETH: 'Ethiopian',
  KQA: 'Kenya Airways', SAA: 'South African', LAN: 'LATAM', TAM: 'LATAM Brasil', AVA: 'Avianca', CMP: 'Copa', GLO: 'Gol', AZU: 'Azul',
  WZZ: 'Wizz Air', VLG: 'Vueling', EIN: 'Aer Lingus', ICE: 'Icelandair', LOT: 'LOT', NAX: 'Norwegian', PGT: 'Pegasus',
};

export function airlineFor(flight) {
  const m = /^([A-Z]{3})\d/.exec(flight || '');
  return m ? AIRLINES[m[1]] || null : null;
}

export function isAirliner(a) {
  return /^[A-Z]{3}\d/.test(a.flight || '') && !a.military && !['A1', 'A7', 'B1', 'B4'].includes(a.category || '');
}

export function isHeli(a) {
  return a.category === 'A7';
}

export function isEmergency(a) {
  return !!a.emergency || ['7500', '7600', '7700'].includes(a.squawk);
}

const R_NM = 3440.065;
const rad = (d) => (d * Math.PI) / 180;
const deg = (r) => (r * 180) / Math.PI;

export function distanceNm(lat1, lon1, lat2, lon2) {
  const dLat = rad(lat2 - lat1);
  const dLon = rad(lon2 - lon1);
  const h = Math.sin(dLat / 2) ** 2 + Math.cos(rad(lat1)) * Math.cos(rad(lat2)) * Math.sin(dLon / 2) ** 2;
  return 2 * R_NM * Math.asin(Math.min(1, Math.sqrt(h)));
}

// Move a point along a great circle: distance in nm, bearing in degrees.
export function project(lat, lon, distNm, bearing) {
  const d = distNm / R_NM;
  const b = rad(bearing);
  const p1 = rad(lat);
  const l1 = rad(lon);
  const p2 = Math.asin(Math.sin(p1) * Math.cos(d) + Math.cos(p1) * Math.sin(d) * Math.cos(b));
  const l2 = l1 + Math.atan2(Math.sin(b) * Math.sin(d) * Math.cos(p1), Math.cos(d) - Math.sin(p1) * Math.sin(p2));
  return [((deg(l2) + 540) % 360) - 180, deg(p2)];
}

// Where the aircraft should be now, extrapolated from its last report (at most 30 s ahead).
export function predict(a, now) {
  if (a.ground || a.gs == null || a.track == null || a.gs < 30) return [a.lon, a.lat];
  const dt = Math.max(0, Math.min(30, (now - a.ts) / 1000));
  return project(a.lat, a.lon, (a.gs * dt) / 3600, a.track);
}

export function esc(s) {
  return String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
}
