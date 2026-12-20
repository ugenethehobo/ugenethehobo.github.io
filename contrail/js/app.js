// Contrail web app: live aircraft on a MapLibre map.
import { CONFIG } from './config.js';
import { BASEMAPS, basemapById, styleFor, isLight, weatherTiles } from './basemaps.js';
import { addAircraftImages, addBracketImage, shapeName, SHAPE_EXTENT } from './icons.js';
import { countryOf, NAMES as COUNTRY_NAMES } from './countries.js';
import { loadFlags, addFlagImage, flagHtml } from './flags.js';
import { ALT_STOPS, fmt, airlineFor, isAirliner, isHeli, isEmergency, EMERGENCY_TEXT, distanceNm, predict, esc, greatCircle } from './format.js';
import { lookupRoute, routePlausible } from '../relay/lib/routes.js';
import { validate, observe, matchFor, aircraftEntry, flightEntry } from './watch.js';
import { SOURCES, fetchAll, findAircraft, MAX_DIST_NM } from '../relay/lib/sources.js';
import { fromReadsb, mergeAircraft } from '../relay/lib/normalize.js';

const $ = (id) => document.getElementById(id);
const store = {
  get: (k, d) => { try { const v = localStorage.getItem(`contrail.${k}`); return v == null ? d : JSON.parse(v); } catch { return d; } },
  set: (k, v) => { try { localStorage.setItem(`contrail.${k}`, JSON.stringify(v)); } catch { /* private mode */ } },
};

// ---------- State ----------
const params = new URLSearchParams(location.search);
const hash = new URLSearchParams(location.hash.slice(1));
if (params.get('relay')) store.set('relay', params.get('relay'));

const state = {
  aircraft: new Map(), // hex -> record with trail
  selected: hash.get('hex') || null,
  follow: false,
  filter: store.get('filter', 'all'),
  basemap: store.get('basemap', 'dark'),
  weather: store.get('weather', false),
  allTrails: store.get('allTrails', false),
  labels: store.get('labels', false),
  sources: new Set(store.get('sources', SOURCES.filter((s) => s.defaultOn).map((s) => s.id))),
  relay: (store.get('relay', '') || CONFIG.relayUrl || '').replace(/\/+$/, ''),
  receiver: store.get('receiver', ''),
  status: {},
  lastPoll: 0,
  routes: new Map(),
  photos: new Map(),
  traces: new Map(), // hex -> 'loading' | 'none' | 'done'
};

const FILTERS = [
  ['all', 'All aircraft', () => true],
  ['airliners', 'Airliners', (a) => isAirliner(a)],
  ['private', 'Private & GA', (a) => !isAirliner(a) && !a.military && !isHeli(a) && a.kind !== 'flarm'],
  ['military', 'Military', (a) => a.military],
  ['heli', 'Helicopters', (a) => isHeli(a)],
  ['gliders', 'Gliders', (a) => a.kind === 'flarm' || a.category === 'B1'],
  ['emergency', 'Emergencies', (a) => isEmergency(a)],
];
const filterFn = () => (FILTERS.find((f) => f[0] === state.filter) || FILTERS[0])[2];

// ---------- Map ----------
const startView = {
  lat: parseFloat(hash.get('lat')) || store.get('view', CONFIG.defaultView).lat,
  lon: parseFloat(hash.get('lon')) || store.get('view', CONFIG.defaultView).lon,
  zoom: parseFloat(hash.get('z')) || store.get('view', CONFIG.defaultView).zoom,
};

const map = new maplibregl.Map({
  container: 'map',
  style: styleFor(state.basemap),
  center: [startView.lon, startView.lat],
  zoom: startView.zoom,
  attributionControl: false,
  dragRotate: false,
  pitchWithRotate: false,
  maxPitch: 0,
});
map.touchZoomRotate.disableRotation();
map.addControl(new maplibregl.AttributionControl({ compact: true }), 'bottom-left');

/** Aircraft icon size by zoom, times k (and times the feature's `k` property when byShape is set). */
function iconSize(k, byShape = false) {
  const v = (sel, other) => {
    const base = ['case', ['get', 'sel'], sel * k, other * k];
    return byShape ? ['*', ['get', 'ext'], base] : base;
  };
  return ['interpolate', ['linear'], ['zoom'], 2, v(0.55, 0.22), 5, v(0.65, 0.33), 7, v(0.8, 0.55), 11, v(1, 0.78)];
}

const altRamp = ['interpolate', ['linear'], ['get', 'alt'], ...ALT_STOPS.flat()];
const colorExpr = ['case', ['get', 'emg'], '#FF5D5D', ['get', 'sel'], '#7FE3FF', altRamp];

let weatherUrl = null;

async function setupLayers() {
  addAircraftImages(map);
  addBracketImage(map);
  const light = isLight(state.basemap);
  if (state.weather) await addWeather();
  map.addSource('route', { type: 'geojson', data: empty() });
  map.addSource('trails', { type: 'geojson', data: empty() });
  map.addSource('ac', { type: 'geojson', data: empty() });
  // The selected flight's planned path: origin to where our track starts, and from the plane to the destination.
  map.addLayer({ id: 'route-glow', type: 'line', source: 'route', layout: { 'line-cap': 'round', 'line-join': 'round' },
    paint: { 'line-color': ['case', ['==', ['get', 'part'], 'ahead'], '#7FE3FF', '#8B5CF6'], 'line-width': 6, 'line-blur': 5, 'line-opacity': 0.25 } });
  map.addLayer({ id: 'route-line', type: 'line', source: 'route', layout: { 'line-join': 'round' },
    paint: { 'line-color': ['case', ['==', ['get', 'part'], 'ahead'], '#7FE3FF', '#A88BFA'], 'line-width': 1.8,
      'line-dasharray': [2, 2.5], 'line-opacity': ['case', ['==', ['get', 'part'], 'ahead'], 0.85, 0.6] } });
  map.addLayer({ id: 'trail-glow', type: 'line', source: 'trails', layout: { 'line-cap': 'round', 'line-join': 'round' },
    paint: { 'line-color': altRamp, 'line-width': ['case', ['get', 'sel'], 10, 5], 'line-blur': 6, 'line-opacity': ['case', ['get', 'sel'], 0.55, 0.18] } });
  map.addLayer({ id: 'trail-line', type: 'line', source: 'trails', layout: { 'line-cap': 'round', 'line-join': 'round' },
    paint: { 'line-color': altRamp, 'line-width': ['case', ['get', 'sel'], 3, 1.4], 'line-opacity': ['case', ['get', 'sel'], 1, 0.5] } });
  map.addLayer({ id: 'ac-glow', type: 'circle', source: 'ac',
    paint: {
      'circle-radius': ['interpolate', ['linear'], ['zoom'], 2, ['case', ['get', 'sel'], 14, 3], 8, ['case', ['get', 'sel'], 24, 11], 12, ['case', ['get', 'sel'], 34, 16]],
      'circle-color': colorExpr, 'circle-blur': 1, 'circle-opacity': light ? 0.35 : 0.5,
    } });
  map.addLayer({ id: 'ac-icon', type: 'symbol', source: 'ac',
    layout: {
      'icon-image': ['get', 'icon'],
      // Icons are drawn to scale by type (an A380 is bigger than a Cessna), then sized by zoom.
      'icon-size': iconSize(1),
      'icon-rotate': ['get', 'track'], 'icon-rotation-alignment': 'map',
      'icon-allow-overlap': true, 'icon-ignore-placement': true, 'symbol-sort-key': ['get', 'z'],
    },
    paint: { 'icon-color': colorExpr, 'icon-opacity': ['case', ['get', 'sel'], 1, ['==', ['get', 'alt'], 0], 0.7, 1],
      'icon-halo-color': light ? 'rgba(6,11,23,.95)' : 'rgba(6,11,23,.7)', 'icon-halo-width': light ? 1.6 : 1 } });
  // Military: amber corner brackets around the aircraft, like a radar lock; a small amber ring when zoomed out.
  const amber = light ? '#C77700' : '#FFB020';
  map.addLayer({ id: 'mil-ring', type: 'circle', source: 'ac', maxzoom: 6, filter: ['get', 'mil'],
    paint: { 'circle-radius': ['interpolate', ['linear'], ['zoom'], 2, 5, 6, 9], 'circle-color': 'rgba(0,0,0,0)',
      'circle-stroke-color': amber, 'circle-stroke-width': 1.4, 'circle-stroke-opacity': 0.9 } }, 'ac-icon');
  map.addLayer({ id: 'mil-brackets', type: 'symbol', source: 'ac', minzoom: 6, filter: ['get', 'mil'],
    layout: { 'icon-image': 'mil-brackets', 'icon-size': iconSize(1.3, true), 'icon-rotation-alignment': 'viewport',
      'icon-allow-overlap': true, 'icon-ignore-placement': true },
    paint: { 'icon-color': amber, 'icon-halo-color': light ? 'rgba(255,255,255,.6)' : 'rgba(255,176,32,.35)', 'icon-halo-width': 1, 'icon-halo-blur': 1.5 } }, 'ac-icon');
  // Country of registration: a small flag at the upper left of each aircraft once you zoom in.
  map.addLayer({ id: 'ac-flag', type: 'symbol', source: 'ac', minzoom: 6.5, filter: ['has', 'cc'],
    layout: { 'icon-image': ['concat', 'flag-', ['get', 'cc']], 'icon-anchor': 'bottom-right', 'icon-rotation-alignment': 'viewport',
      'icon-size': ['interpolate', ['linear'], ['zoom'], 6.5, 0.5, 9, 0.7, 12, 0.85], 'icon-offset': ['interpolate', ['linear'], ['zoom'], 6.5, ['literal', [-10, -8]], 12, ['literal', [-16, -14]]],
      'icon-allow-overlap': false, 'icon-ignore-placement': false, 'icon-padding': 2, 'symbol-sort-key': ['-', 0, ['get', 'z']] },
    paint: { 'icon-opacity': ['interpolate', ['linear'], ['zoom'], 6.5, 0, 7, 0.95] } });
  map.addLayer({ id: 'ac-hit', type: 'circle', source: 'ac', paint: { 'circle-radius': 16, 'circle-opacity': 0 } });
  render(true);
}

async function addWeather() {
  try {
    weatherUrl = weatherUrl || (await weatherTiles());
    if (!weatherUrl || map.getSource('wx')) return;
    map.addSource('wx', { type: 'raster', tiles: [weatherUrl], tileSize: 256, maxzoom: 7, attribution: '<a href="https://www.rainviewer.com">RainViewer</a>' });
    map.addLayer({ id: 'wx', type: 'raster', source: 'wx', paint: { 'raster-opacity': 0.65 } }, map.getLayer('trail-glow') ? 'trail-glow' : undefined);
  } catch {
    toast('Weather radar could not load.');
  }
}

function removeWeather() {
  if (map.getLayer('wx')) map.removeLayer('wx');
  if (map.getSource('wx')) map.removeSource('wx');
}

map.on('style.load', setupLayers);
map.on('styleimagemissing', (e) => { if (e.id.startsWith('flag-')) addFlagImage(map, e.id.slice(5)); });
loadFlags().then(() => render(true));

map.on('click', 'ac-hit', (e) => {
  const f = e.features && e.features[0];
  if (f) select(f.properties.hex);
});
map.on('click', (e) => {
  const hits = map.getLayer('ac-hit') ? map.queryRenderedFeatures(e.point, { layers: ['ac-hit'] }) : [];
  if (!hits.length && state.selected) select(null);
});
map.on('mouseenter', 'ac-hit', () => (map.getCanvas().style.cursor = 'pointer'));
map.on('mouseleave', 'ac-hit', () => (map.getCanvas().style.cursor = ''));
map.on('dragstart', () => { if (state.follow) setFollow(false); });
map.on('moveend', () => {
  const c = map.getCenter();
  store.set('view', { lat: +c.lat.toFixed(4), lon: +c.lng.toFixed(4), zoom: +map.getZoom().toFixed(2) });
  writeHash();
  schedulePoll(250);
});

function empty() {
  return { type: 'FeatureCollection', features: [] };
}

// ---------- Data ----------
let pollTimer = null;
let polling = false;
let slowInFlight = false;
let lastLolPoll = 0;
let warnedFar = false;
/** True while the view is wider than one 250 nm query; the wide area is then filled in tile by tile. */
let wide = false;

function schedulePoll(ms) {
  clearTimeout(pollTimer);
  pollTimer = setTimeout(poll, ms);
}

async function poll() {
  if (polling) return schedulePoll(500);
  if (document.hidden) return schedulePoll(CONFIG.pollMs);
  polling = true;
  try {
    const c = map.getCenter();
    const b = map.getBounds();
    let dist = Math.ceil(distanceNm(c.lat, c.lng, b.getNorth(), b.getEast()) * 1.1);
    const wasWide = wide;
    wide = dist > MAX_DIST_NM && state.sources.has('adsbfi');
    if (wide && !wasWide) startTiles();
    if (dist > MAX_DIST_NM && !wide && !warnedFar) {
      warnedFar = true;
      toast(`Zoomed far out: showing aircraft within ${MAX_DIST_NM} nm of the map centre. Turn on adsb.fi to fill in the whole view.`);
    }
    dist = Math.min(MAX_DIST_NM, Math.max(5, dist));
    const lat = +c.lat.toFixed(3);
    const lon = +c.lng.toFixed(3);
    const ids = [...state.sources].filter((id) => SOURCES.some((s) => s.id === id));
    // Fast community feeds and slower networks are asked separately, and each answer is drawn as soon as it
    // arrives, so one slow network never holds back the map.
    const jobs = [];
    if (ids.length && state.relay) {
      // adsb.lol meters its API (500 calls a day without a key) and mostly repeats adsb.fi, so it is asked
      // every 30 s instead of every refresh, leaving its quota for flight tracks.
      const lolDue = Date.now() - lastLolPoll > 30000 || !ids.includes('adsbfi') || (state.status.adsbfi && !state.status.adsbfi.ok);
      // In a wide view adsb.fi is asked tile by tile instead (see tileLoop), within its one-request-a-second limit.
      const fast = ids.filter((id) => SOURCES.find((x) => x.id === id).kind === 'readsb' && (id !== 'adsblol' || lolDue) && !(wide && id === 'adsbfi'));
      if (fast.includes('adsblol')) lastLolPoll = Date.now();
      const slow = ids.filter((id) => SOURCES.find((x) => x.id === id).kind !== 'readsb');
      if (fast.length) jobs.push(fromRelay(lat, lon, dist, fast));
      // Slow networks run on their own: the fast feeds keep refreshing every few seconds while they answer.
      if (slow.length && !slowInFlight) {
        slowInFlight = true;
        fromRelay(lat, lon, dist, slow).then((r) => {
          Object.assign(state.status, r.sources);
          ingest(r.aircraft);
          renderStatus();
        }, (e) => console.warn('slow sources failed', e)).finally(() => { slowInFlight = false; });
      }
    } else if (ids.length) {
      jobs.push(fetchAll({ lat, lon, dist, ids, only: ['readsb'], timeout: 4000 }).then((r) => markDirect(r, ids)));
    }
    if (state.receiver && state.sources.has('receiver')) jobs.push(fromReceiver());
    const status = { ...state.status };
    for (const k of Object.keys(status)) if (!ids.includes(k) && k !== 'receiver') delete status[k];
    let failed = 0;
    await Promise.all(jobs.map((job) => job.then((r) => {
      Object.assign(status, r.sources);
      delete status.relay;
      state.status = status;
      ingest(r.aircraft);
      renderStatus();
    }, (e) => { failed++; console.warn('poll part failed', e); })));
    if (failed && failed === jobs.length) throw new Error('Relay could not be reached');
    state.lastPoll = Date.now();
    renderStatus();
    queueVisibleTraces();
  } catch (e) {
    console.warn('poll failed', e);
    state.status = { relay: { name: 'Relay', ok: false, error: String(e.message || e) } };
    renderStatus();
  } finally {
    polling = false;
    schedulePoll(CONFIG.pollMs);
  }
}

// ---------- Wide views: a grid of 250 nm tiles ----------
// The free networks answer at most 250 nm around a point, and adsb.fi refuses more than about one request a
// second. So a zoomed-out view is covered by a grid of overlapping 250 nm circles, asked one at a time,
// nearest the centre first, then refreshed oldest first. adsb.fi is used because it isn't metered.
const TILE_DEG = 5.5;      // rows 5.5° apart: 250 nm circles on this grid overlap with no gaps
const TILE_GAP_MS = 1250;
const MAX_TILES = 60;
const tileAge = new Map(); // tile key -> when it was last fetched
let tileTimer = null;
let tileSweepMs = 0;

// Every adsb.fi request from this page (map tiles and saved-item checks) waits its turn here.
let fiNext = 0;
let fiChain = Promise.resolve();
function fiTurn() {
  fiChain = fiChain.then(() => new Promise((resolve) => {
    setTimeout(() => { fiNext = Date.now() + TILE_GAP_MS; resolve(); }, Math.max(0, fiNext - Date.now()));
  }));
  return fiChain;
}

function startTiles() {
  clearTimeout(tileTimer);
  tileTimer = setTimeout(tileLoop, 200);
}

function viewTiles() {
  const b = map.getBounds();
  const c = map.getCenter();
  const s = Math.max(-84, b.getSouth()), n = Math.min(84, b.getNorth());
  let w = b.getWest(), e = b.getEast();
  if (e - w >= 360) { w = -180; e = 180; }
  const tiles = [];
  for (let r = Math.floor(s / TILE_DEG); r * TILE_DEG < n; r++) {
    const lat = (r + 0.5) * TILE_DEG;
    const step = TILE_DEG / Math.max(0.12, Math.cos((lat * Math.PI) / 180));
    for (let k = Math.floor(w / step); k * step < e; k++) {
      let lon = (k + 0.5) * step;
      const key = `${r}:${k}`;
      lon = ((lon + 540) % 360) - 180;
      tiles.push({ key, lat: +lat.toFixed(2), lon: +lon.toFixed(2), d: distanceNm(c.lat, c.lng, lat, lon) });
    }
  }
  tiles.sort((x, y) => x.d - y.d);
  return tiles.slice(0, MAX_TILES);
}

async function tileLoop() {
  if (!wide || !state.sources.has('adsbfi')) { wide = false; return; }
  if (document.hidden) { tileTimer = setTimeout(tileLoop, 3000); return; }
  const tiles = viewTiles();
  tileSweepMs = tiles.length * TILE_GAP_MS;
  // Never-fetched tiles first (nearest first), then the one refreshed longest ago.
  let next = null;
  for (const t of tiles) {
    const at = tileAge.get(t.key) || 0;
    if (!next || at < next.at) next = { ...t, at };
  }
  let wait = 0;
  await fiTurn();
  try {
    const r = state.relay
      ? await fromRelay(next.lat, next.lon, MAX_DIST_NM, ['adsbfi'])
      : await fetchAll({ lat: next.lat, lon: next.lon, dist: MAX_DIST_NM, ids: ['adsbfi'], only: ['readsb'], timeout: 4000 });
    const st = r.sources && r.sources.adsbfi;
    if (st && !st.ok) { wait = 5000; fiNext = Date.now() + 5000; } // refused or paused: back off, then carry on
    else tileAge.set(next.key, Date.now());
    if (st) { state.status.adsbfi = { ...st, count: state.shown }; renderStatus(); }
    ingest(r.aircraft || []);
  } catch (e) {
    console.warn('tile failed', e);
    wait = 5000;
  }
  // fiTurn() spaces the requests, so the next tile can queue straight away.
  tileTimer = setTimeout(tileLoop, wait || 30);
}

async function fromRelay(lat, lon, dist, ids) {
  const r = await fetch(`${state.relay}/api/aircraft?lat=${lat}&lon=${lon}&dist=${dist}&sources=${ids.join(',')}`);
  if (!r.ok) throw new Error(`Relay HTTP ${r.status}`);
  return r.json();
}

// In direct mode the browser can only reach sources that allow cross-site requests.
function markDirect(r, ids) {
  for (const id of ids) {
    const s = SOURCES.find((x) => x.id === id);
    if (s && s.kind !== 'readsb') r.sources[id] = { name: s.name, ok: false, count: 0, error: 'Needs the relay' };
  }
  return r;
}

async function fromReceiver() {
  const base = state.receiver.replace(/\/+$/, '');
  const t0 = Date.now();
  try {
    const r = await fetch(`${base}/data/aircraft.json`, { cache: 'no-store' });
    if (!r.ok) throw new Error(`HTTP ${r.status}`);
    const j = await r.json();
    const now = (Number(j.now) || Date.now() / 1000) * 1000;
    const list = (j.aircraft || j.ac || []).map((a) => fromReadsb(a, now, 'receiver')).filter(Boolean);
    return { aircraft: list, sources: { receiver: { name: 'Your receiver', ok: true, count: list.length, ms: Date.now() - t0 } } };
  } catch (e) {
    const mixed = location.protocol === 'https:' && base.startsWith('http:');
    return { aircraft: [], sources: { receiver: { name: 'Your receiver', ok: false, count: 0, error: mixed ? 'Browser blocks http:// from this https page' : String(e.message || e) } } };
  }
}

function ingest(list) {
  const now = Date.now();
  for (const a of list) {
    const prev = state.aircraft.get(a.hex);
    if (!prev) {
      state.aircraft.set(a.hex, { ...a, trail: [[a.lon, a.lat, a.alt ?? 0, a.ts]] });
      continue;
    }
    if (a.ts < prev.ts) continue;
    const trail = prev.trail;
    const last = trail[trail.length - 1];
    if (Math.abs(last[0] - a.lon) + Math.abs(last[1] - a.lat) > 0.002) {
      trail.push([a.lon, a.lat, a.alt ?? last[2], a.ts]);
      if (trail.length > 3000) trail.splice(0, trail.length - 3000);
    }
    state.aircraft.set(a.hex, { ...prev, ...a, trail });
  }
  for (const [hex, a] of state.aircraft) {
    // In a wide view a tile is refreshed once a sweep, so its aircraft are kept until the next pass.
    const limit = hex === state.selected ? 5 * 60000 : wide ? Math.max(CONFIG.staleMs, tileSweepMs + 30000) : CONFIG.staleMs;
    if (now - a.ts > limit) state.aircraft.delete(hex);
  }
  if (state.selected) updateCard();
  render(true);
}

// ---------- Rendering ----------
let lastRender = 0;
const tagMarkers = new Map();

function render(force = false) {
  const now = Date.now();
  if (!force && now - lastRender < 140) return;
  lastRender = now;
  const src = map.getSource('ac');
  if (!src) return;
  const keep = filterFn();
  const feats = [];
  const trails = [];
  const tags = [];
  const zoom = map.getZoom();
  const bounds = map.getBounds();
  let shown = 0;
  for (const a of state.aircraft.values()) {
    const sel = a.hex === state.selected;
    const emg = isEmergency(a);
    if (!sel && !keep(a)) continue;
    const [lon, lat] = predict(a, now);
    a._pos = [lon, lat];
    if (a._shapeKey !== `${a.type}|${a.category}|${a.military}`) {
      a._shapeKey = `${a.type}|${a.category}|${a.military}`;
      a._shape = shapeName(a);
    }
    const shape = a._shape;
    const cc = a._cc === undefined ? (a._cc = countryOf(a.hex)) : a._cc;
    shown++;
    feats.push({ type: 'Feature', geometry: { type: 'Point', coordinates: [lon, lat] },
      properties: { hex: a.hex, icon: `ac-${shape}`, ext: SHAPE_EXTENT[shape] || 0.8, mil: !!a.military, ...(cc ? { cc } : {}), track: a.track ?? 0, alt: a.ground ? 0 : a.alt ?? 0, sel, emg, z: sel ? 3 : emg ? 2 : (a.alt ?? 0) / 100000 } });
    if ((sel || state.allTrails) && a.trail.length) {
      const pts = unwrapLine([...a.trail, [lon, lat, a.alt ?? 0]]);
      if (sel) a._trailStart = pts[0];
      // One line per run of similar altitude (coloured by that altitude) instead of one per segment:
      // a full track becomes a handful of features, so many tracks stay smooth.
      const band = sel ? 1000 : 2500;
      let run = [pts[0].slice(0, 2)];
      let runBand = Math.floor((pts[1] ? pts[1][2] ?? 0 : 0) / band);
      for (let i = 1; i < pts.length; i++) {
        const b = Math.floor((pts[i][2] ?? 0) / band);
        if (b !== runBand && run.length > 1) {
          trails.push({ type: 'Feature', geometry: { type: 'LineString', coordinates: run }, properties: { alt: runBand * band + band / 2, sel } });
          run = [run[run.length - 1]];
          runBand = b;
        }
        run.push(pts[i].slice(0, 2));
      }
      if (run.length > 1) trails.push({ type: 'Feature', geometry: { type: 'LineString', coordinates: run }, properties: { alt: runBand * band + band / 2, sel } });
    }
    if (sel || emg || (state.labels && zoom >= 7 && bounds.contains([lon, lat]))) tags.push({ a, sel, emg, lon, lat });
  }
  src.setData({ type: 'FeatureCollection', features: feats });
  map.getSource('trails').setData({ type: 'FeatureCollection', features: trails });
  renderRouteLine();
  renderTags(tags.slice(0, 150));
  state.shown = shown;
  if (state.follow && state.selected) {
    const a = state.aircraft.get(state.selected);
    if (a && a._pos) map.easeTo({ center: a._pos, duration: 160, easing: (t) => t });
  }
}

function renderTags(tags) {
  const seen = new Set();
  for (const { a, sel, emg, lon, lat } of tags) {
    seen.add(a.hex);
    let m = tagMarkers.get(a.hex);
    const cls = `tag mono ${sel ? 'sel' : emg ? 'emg' : 'sel'}${a.military ? ' mil' : ''}`;
    const text = emg && !sel ? (a.squawk || 'SOS') : a.flight || a.reg || fmt.hex(a);
    if (!m) {
      const box = document.createElement('div');
      box.appendChild(document.createElement('span'));
      m = new maplibregl.Marker({ element: box, anchor: 'left' }).setLngLat([lon, lat]).addTo(map);
      tagMarkers.set(a.hex, m);
    }
    const el = m.getElement().firstChild;
    if (el.className !== cls) el.className = cls;
    if (el.textContent !== text) el.textContent = text;
    el.style.opacity = !sel && !emg ? '0.8' : '1';
    m.setLngLat([lon, lat]);
  }
  for (const [hex, m] of tagMarkers) if (!seen.has(hex)) { m.remove(); tagMarkers.delete(hex); }
}

function frame() {
  render();
  requestAnimationFrame(frame);
}
requestAnimationFrame(frame);

function renderStatus() {
  const vals = Object.values(state.status);
  const ok = vals.filter((s) => s.ok).length;
  const dot = $('status-dot');
  dot.className = `dot ${ok === 0 ? 'bad' : ok < vals.length ? 'warn' : 'ok'}`;
  $('status-text').innerHTML = `${fmt.count(state.shown ?? state.aircraft.size)} aircraft<span class="long"> · ${ok} source${ok === 1 ? '' : 's'}</span>`;
  if (!$('sources-panel').hidden) renderSources();
}

// ---------- Selection & flight card ----------
function select(hex, fly = false) {
  state.selected = hex;
  if (!hex) setFollow(false);
  writeHash();
  const card = $('card');
  if (!hex) {
    card.hidden = true;
    render(true);
    return;
  }
  const a = state.aircraft.get(hex);
  if (!a) return;
  buildCard(a);
  card.hidden = false;
  if (fly) map.flyTo({ center: [a.lon, a.lat], zoom: Math.max(map.getZoom(), 8), duration: 900 });
  render(true);
  loadRoute(a);
  loadPhoto(a);
  loadTrace(a);
}

function countryLine(a) {
  const cc = countryOf(a.hex);
  return cc ? `<p class="c-country">${flagHtml(cc)}Registered in ${esc(COUNTRY_NAMES[cc] || cc)}</p>` : '';
}

function buildCard(a) {
  const airline = airlineFor(a.flight);
  const sub = [airline || a.owner, a.desc || a.type, a.reg].filter(Boolean).map(esc).join(' · ') || 'Unknown aircraft';
  $('card').innerHTML = `
    <div class="c-head">
      <div><h2 id="c-flight">${esc(a.flight || a.reg || fmt.hex(a))}</h2><p>${sub}</p>${countryLine(a)}</div>
      <div style="display:flex;gap:6px;align-items:center">
        <span id="c-badge"></span>
        <button class="ib" id="c-close" aria-label="Close flight details"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M6 6l12 12M18 6L6 18"/></svg></button>
      </div>
    </div>
    <div class="photo" id="c-photo">Loading photo…</div>
    <div class="route" id="c-route"></div>
    <div class="profile" id="c-prof" aria-hidden="true"></div>
    <div class="stats">
      <div class="stat"><span>Altitude</span><b id="c-alt"></b></div>
      <div class="stat"><span>Speed</span><b id="c-gs"></b></div>
      <div class="stat"><span>Climb</span><b id="c-vr"></b></div>
      <div class="stat"><span>Heading</span><b id="c-trk"></b></div>
      <div class="stat"><span>Squawk</span><b id="c-sq"></b></div>
      <div class="stat"><span>Hex</span><b id="c-hex"></b></div>
    </div>
    <div class="src-line" id="c-src"></div>
    <div class="actions">
      <button class="btn primary" id="c-follow" aria-pressed="false">Follow</button>
      <button class="btn" id="c-save">Save</button>
      <button class="btn" id="c-share">Share</button>
    </div>`;
  $('c-close').onclick = () => select(null);
  $('c-follow').onclick = () => setFollow(!state.follow);
  $('c-save').onclick = () => offerSave(a);
  renderSaveButton(a);
  $('c-share').onclick = () => share(a);
  updateCard();
  renderRoute(a);
}

// Altitude over time for the current flight, from its track (the real one once loaded).
let profileKey = '';
function renderProfile(a) {
  const el = $('c-prof');
  if (!el) return;
  const pts = a.trail.filter((p) => p[3] && p[2] != null);
  if (pts.length < 3 || pts[pts.length - 1][3] - pts[0][3] < 120000) {
    el.hidden = true;
    return;
  }
  const key = `${a.hex}:${pts.length}:${pts[pts.length - 1][3]}`;
  if (key === profileKey && !el.hidden) return;
  profileKey = key;
  el.hidden = false;
  const W = 300, H = 56;
  const t0 = pts[0][3], t1 = pts[pts.length - 1][3];
  const top = Math.max(10000, ...pts.map((p) => p[2])) * 1.08;
  const xy = pts.map((p) => [((p[3] - t0) / (t1 - t0)) * W, H - (p[2] / top) * H]);
  const line = xy.map(([x, y], i) => `${i ? 'L' : 'M'}${x.toFixed(1)},${y.toFixed(1)}`).join('');
  const stops = ALT_STOPS.filter(([v]) => v <= top).map(([v, c]) => `<stop offset="${(1 - v / top).toFixed(3)}" stop-color="${c}"/>`).reverse().join('');
  const mins = Math.round((t1 - t0) / 60000);
  const dur = mins >= 60 ? `${Math.floor(mins / 60)} h ${mins % 60} min` : `${mins} min`;
  const peak = Math.max(...pts.map((p) => p[2]));
  el.innerHTML = `<svg viewBox="0 0 ${W} ${H}" preserveAspectRatio="none">
      <defs><linearGradient id="pg" x1="0" y1="0" x2="0" y2="1">${stops}</linearGradient>
      <linearGradient id="pf" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#4CC9F0" stop-opacity=".28"/><stop offset="1" stop-color="#4CC9F0" stop-opacity="0"/></linearGradient></defs>
      <path d="${line}L${W},${H}L0,${H}Z" fill="url(#pf)"/>
      <path d="${line}" fill="none" stroke="url(#pg)" stroke-width="2" vector-effect="non-scaling-stroke" style="filter:drop-shadow(0 0 4px rgba(76,201,240,.6))"/>
    </svg>
    <span class="lbl top">${fmt.count(peak)} ft peak</span><span class="lbl bot">${dur} of track</span>`;
}

function updateCard() {
  const a = state.aircraft.get(state.selected);
  if (!a || !$('c-alt')) return;
  const emg = isEmergency(a);
  $('card').classList.toggle('emergency', emg);
  $('c-badge').innerHTML = emg
    ? `<span class="badge emg">${esc(EMERGENCY_TEXT[a.emergency] || `${a.squawk} · Emergency`)}</span>`
    : a.military ? '<span class="badge mil">MILITARY</span>' : '<span class="badge live">LIVE</span>';
  renderProfile(a);
  const altEl = $('c-alt');
  altEl.textContent = fmt.alt(a);
  const color = a.ground ? '#B4C2D9' : rampColor(a.alt);
  altEl.style.color = color;
  altEl.style.textShadow = `0 0 10px ${color}99`;
  $('c-gs').textContent = fmt.gs(a);
  $('c-vr').textContent = fmt.vrate(a);
  $('c-trk').textContent = fmt.track(a);
  $('c-sq').textContent = fmt.squawk(a);
  $('c-hex').textContent = fmt.hex(a);
  const names = (a.src || []).map((id) => (SOURCES.find((s) => s.id === id) || { name: id === 'receiver' ? 'your receiver' : id }).name);
  $('c-src').innerHTML = `From <b>${esc(names[0] || 'unknown')}</b> · ${fmt.kind(a.kind)} · ${fmt.age(Date.now() - a.ts)}${names.length > 1 ? ` · seen by ${names.length} sources` : ''}`;
  renderRoute(a);
}

function rampColor(alt) {
  let c = ALT_STOPS[0][1];
  for (const [v, col] of ALT_STOPS) if ((alt ?? 0) >= v) c = col;
  return c;
}

async function loadRoute(a) {
  if (!a.flight || state.routes.has(a.flight)) return;
  state.routes.set(a.flight, null);
  try {
    // adsbdb.com answers browsers directly, so this works with or without the relay.
    const r = await lookupRoute(a.flight);
    if (r) r.plausible = routePlausible(r, a.lat, a.lon);
    state.routes.set(a.flight, r);
    checkRouteAgainstTrack(state.aircraft.get(a.hex) || a);
  } catch {
    state.routes.set(a.flight, null);
  }
  const cur = state.aircraft.get(state.selected);
  if (cur && cur.flight === a.flight) renderRoute(cur);
}

// The real track flown so far, from adsb.lol's stored traces through the relay (adsb.lol does not let other
// sites read it directly). If it can't be had, the part before Contrail first saw the plane is drawn as an
// estimate: the great circle from the origin airport to where our trail begins.
// Route databases go by flight number and can be out of date. When the real track starts with a take-off
// far from the listed origin, the listed route is wrong for this flight.
function checkRouteAgainstTrack(a) {
  const r = a && a.flight && state.routes.get(a.flight);
  if (!r || !r.airports || state.traces.get(a.hex) !== 'done' || !a.trail.length) return;
  const [lon, lat, alt] = a.trail[0];
  const o = r.airports[0];
  if (alt === 0 && o.lat != null && distanceNm(lat, lon, o.lat, o.lon) > 25) r.plausible = false;
  if (state.selected === a.hex) renderRoute(a);
}

let tracesPausedUntil = 0;

async function loadTrace(a) {
  if (!state.relay || !/^[0-9a-f]{6}$/.test(a.hex) || state.traces.has(a.hex)) return;
  state.traces.set(a.hex, 'loading');
  let pts = [];
  try {
    const r = await fetch(`${state.relay}/api/trace?hex=${a.hex}`);
    if (r.status === 429) {
      // adsb.lol's daily quota is used up: stop asking for a while, and allow a retry for this plane later.
      tracesPausedUntil = Date.now() + (Number(r.headers.get('retry-after')) || 600) * 1000;
      traceQueue.length = 0;
      state.traces.delete(a.hex);
      return;
    }
    if (r.ok) pts = (await r.json()).points || [];
    else throw new Error(`HTTP ${r.status}`);
  } catch {
    // Network or upstream error: draw the estimate for now and allow another try in a minute.
    state.traces.set(a.hex, 'none');
    setTimeout(() => { if (state.traces.get(a.hex) === 'none') state.traces.delete(a.hex); }, 60000);
    return;
  }
  const cur = state.aircraft.get(a.hex);
  if (!cur || !pts.length) {
    state.traces.set(a.hex, 'none');
    return;
  }
  const lastTs = pts[pts.length - 1][3];
  const newer = cur.trail.filter((p) => p[3] && p[3] > lastTs);
  cur.trail = [...pts, ...newer];
  state.traces.set(a.hex, 'done');
  checkRouteAgainstTrack(cur);
  render(true);
}

// With "Trails for all aircraft" on, load real tracks for the planes in view too. adsb.lol meters every track,
// so this only runs when zoomed in, nearest planes first, a few at a time, and once per plane.
const TRACE_MIN_ZOOM = 7;
const TRACE_BATCH = 25;
const traceQueue = [];
let traceWorkers = 0;

let traceView = '';

// One batch per map position: moving or zooming the map loads the next nearest planes.
function queueVisibleTraces() {
  if (!state.allTrails || !state.relay || Date.now() < tracesPausedUntil || map.getZoom() < TRACE_MIN_ZOOM) return;
  const cc = map.getCenter();
  const view = `${cc.lat.toFixed(2)},${cc.lng.toFixed(2)},${Math.floor(map.getZoom() * 2)}`;
  if (view === traceView) return;
  traceView = view;
  const b = map.getBounds();
  const c = map.getCenter();
  const want = [];
  for (const a of state.aircraft.values()) {
    if (state.traces.has(a.hex) || traceQueue.includes(a.hex) || !/^[0-9a-f]{6}$/.test(a.hex) || a.ground) continue;
    const pos = a._pos || [a.lon, a.lat];
    if (!b.contains(pos)) continue;
    want.push([distanceNm(c.lat, c.lng, pos[1], pos[0]), a.hex]);
  }
  want.sort((x, y) => x[0] - y[0]);
  traceQueue.length = 0;
  traceQueue.push(...want.slice(0, TRACE_BATCH).map((w) => w[1]));
  while (traceWorkers < 3 && traceQueue.length) runTraceWorker();
}

async function runTraceWorker() {
  traceWorkers++;
  try {
    while (traceQueue.length && Date.now() >= tracesPausedUntil) {
      const a = state.aircraft.get(traceQueue.shift());
      if (a) await loadTrace(a);
    }
  } finally {
    traceWorkers--;
  }
}

let airportMarkers = [];
let routeKey = '';

function renderRouteLine() {
  const src = map.getSource('route');
  if (!src) return;
  const a = state.selected && state.aircraft.get(state.selected);
  const r = a && a.flight && state.routes.get(a.flight);
  const ok = r && r.airports && r.plausible !== false;
  const o = ok && r.airports[0];
  const d = ok && r.airports[r.airports.length - 1];
  const feats = [];
  if (a && a._pos && o && d && o.lat != null && d.lat != null) {
    const pos = a._pos;
    const first = a._trailStart || pos;
    // Origin to the start of our track, if the track does not already begin near the origin.
    // Only where the real track does not start with the take-off (no track, or take-off out of receiver range).
    const fromTakeoff = state.traces.get(a.hex) === 'done' && first[2] === 0;
    if (!fromTakeoff && distanceNm(o.lat, o.lon, first[1], first[0]) > 8) {
      feats.push({ type: 'Feature', properties: { part: 'flown' }, geometry: { type: 'LineString', coordinates: unwrapTo(greatCircle([o.lon, o.lat], [first[0], first[1]]), first[0], true) } });
    }
    if (!a.ground && distanceNm(pos[1], pos[0], d.lat, d.lon) > 2) {
      feats.push({ type: 'Feature', properties: { part: 'ahead' }, geometry: { type: 'LineString', coordinates: unwrapTo(greatCircle(pos, [d.lon, d.lat]), pos[0], false) } });
    }
  }
  src.setData({ type: 'FeatureCollection', features: feats });
  // Airport pins, rebuilt only when the selected route changes.
  const key = feats.length || (a && o && d) ? `${a.hex}:${o.iata || o.icao}-${d.iata || d.icao}` : '';
  if (key === routeKey) return;
  routeKey = key;
  airportMarkers.forEach((m) => m.remove());
  airportMarkers = [];
  if (!key) return;
  for (const [ap, role] of [[o, 'from'], [d, 'to']]) {
    if (ap.lat == null) continue;
    const el = document.createElement('div');
    el.className = `apt ${role}`;
    el.innerHTML = `<i></i><span class="mono">${esc(ap.iata || ap.icao || '')}</span>`;
    airportMarkers.push(new maplibregl.Marker({ element: el, anchor: 'center' }).setLngLat([ap.lon, ap.lat]).addTo(map));
  }
}

// Keep a track's longitudes continuous across ±180° (working back from its newest point, which is the plane),
// so a flight crossing the date line is drawn the short way instead of around the world.
function unwrapLine(pts) {
  const out = pts.map((p) => p.slice());
  for (let i = out.length - 2; i >= 0; i--) {
    while (out[i][0] - out[i + 1][0] > 180) out[i][0] -= 360;
    while (out[i + 1][0] - out[i][0] > 180) out[i][0] += 360;
  }
  return out;
}

// Shift a line by whole turns of 360° so it meets the plane's track (which uses the map's longitudes).
function unwrapTo(coords, lon, endAtLon) {
  const ref = endAtLon ? coords[coords.length - 1][0] : coords[0][0];
  const k = Math.round((lon - ref) / 360) * 360;
  return k ? coords.map(([x, y]) => [x + k, y]) : coords;
}

function renderRoute(a) {
  const el = $('c-route');
  if (!el) return;
  const r = a.flight && state.routes.get(a.flight);
  if (!r || !r.airports) {
    el.innerHTML = a.flight && !state.routes.has(a.flight) ? '' : '<div class="fine" style="margin:0">Route not known for this flight.</div>';
    return;
  }
  const o = r.airports[0];
  const d = r.airports[r.airports.length - 1];
  if (r.plausible === false) {
    el.innerHTML = `<div class="fine" style="margin:0">Route on file is ${esc(o.iata || o.icao)} → ${esc(d.iata || d.icao)}, but this aircraft isn't on it, so it may be out of date.</div>`;
    return;
  }
  let pct = 0;
  let left = '';
  if (o.lat != null && d.lat != null) {
    const done = distanceNm(o.lat, o.lon, a.lat, a.lon);
    const togo = distanceNm(a.lat, a.lon, d.lat, d.lon);
    pct = Math.max(2, Math.min(100, (done / (done + togo)) * 100));
    if (a.gs > 80 && !a.ground) {
      const mins = Math.round((togo / a.gs) * 60);
      left = mins >= 60 ? `${Math.floor(mins / 60)} h ${mins % 60} m left` : `${mins} min left`;
    } else left = `${fmt.count(Math.round(togo))} nm to go`;
  }
  el.innerHTML = `
    <div class="ends">
      <div><b>${esc(o.iata || o.icao)}</b><small>${esc(o.city || o.name || '')}</small></div>
      <span class="mono">${esc(left)}</span>
      <div><b>${esc(d.iata || d.icao)}</b><small>${esc(d.city || d.name || '')}</small></div>
    </div>
    <div class="bar"><i style="width:${pct.toFixed(1)}%"></i></div>`;
}

async function loadPhoto(a) {
  const el = $('c-photo');
  const show = (p) => {
    const box = $('c-photo');
    if (!box || state.selected !== a.hex) return;
    box.innerHTML = p && p.src
      ? `<img src="${esc(p.src)}" alt="Photo of ${esc(a.reg || a.flight || 'this aircraft')}"><a class="credit" href="${esc(p.link)}" target="_blank" rel="noopener">© ${esc(p.photographer || 'Planespotters.net')}</a>`
      : 'No photo yet';
  };
  if (!/^[0-9a-f]{6}$/.test(a.hex)) return show(null);
  if (state.photos.has(a.hex)) return show(state.photos.get(a.hex));
  if (el) el.textContent = 'Loading photo…';
  try {
    // Straight from Planespotters first (it sometimes refuses Vercel's servers), then through the relay.
    let p = null;
    try {
      const r = await fetch(`https://api.planespotters.net/pub/photos/hex/${a.hex}`);
      if (!r.ok) throw new Error(`HTTP ${r.status}`);
      const x = ((await r.json()).photos || [])[0];
      p = x ? { src: (x.thumbnail_large || x.thumbnail || {}).src, link: x.link, photographer: x.photographer } : null;
    } catch (e) {
      if (!state.relay) throw e;
      p = (await (await fetch(`${state.relay}/api/photo?hex=${a.hex}`)).json()).photo;
    }
    state.photos.set(a.hex, p);
    show(p);
  } catch {
    show(null);
  }
}

function setFollow(on) {
  state.follow = on;
  const b = $('c-follow');
  if (b) {
    b.setAttribute('aria-pressed', String(on));
    b.textContent = on ? 'Following' : 'Follow';
  }
}

async function share(a) {
  writeHash();
  const url = location.href;
  const title = `${a.flight || a.reg || fmt.hex(a)} on Contrail`;
  try {
    if (navigator.share) await navigator.share({ title, url });
    else {
      await navigator.clipboard.writeText(url);
      toast('Link copied.');
    }
  } catch { /* cancelled */ }
}

function writeHash() {
  const c = map.getCenter();
  const h = new URLSearchParams({ lat: c.lat.toFixed(4), lon: c.lng.toFixed(4), z: map.getZoom().toFixed(2) });
  if (state.selected) h.set('hex', state.selected);
  history.replaceState(null, '', `#${h}`);
}

// ---------- Search ----------
const q = $('q');
const results = $('results');
let resultItems = [];

function localMatches(text) {
  const s = text.trim().toUpperCase();
  if (s.length < 2) return [];
  const out = [];
  for (const a of state.aircraft.values()) {
    if ((a.flight || '').toUpperCase().startsWith(s) || (a.reg || '').toUpperCase().replace('-', '').startsWith(s.replace('-', '')) || a.hex.toUpperCase().startsWith(s)) out.push(a);
    if (out.length >= 8) break;
  }
  return out;
}

function showResults(list, note) {
  resultItems = list;
  if (!list.length && !note) { results.hidden = true; return; }
  results.innerHTML = list.map((a, i) => `<li><button type="button" data-i="${i}"><span class="mono">${flagHtml(countryOf(a.hex))}${esc(a.flight || a.reg || fmt.hex(a))}</span><small>${esc([a.reg, a.type, fmt.alt(a)].filter(Boolean).join(' · '))}</small></button></li>`).join('')
    + (note ? `<li class="fine" style="padding:8px 10px">${esc(note)}</li>` : '');
  results.hidden = false;
}

q.addEventListener('input', () => showResults(localMatches(q.value)));
results.addEventListener('click', (e) => {
  const b = e.target.closest('button[data-i]');
  if (b) pick(resultItems[+b.dataset.i]);
});
$('search').addEventListener('submit', async (e) => {
  e.preventDefault();
  const local = localMatches(q.value);
  if (local.length) return pick(local[0]);
  if (q.value.trim().length < 2) return;
  showResults([], 'Searching worldwide…');
  try {
    let list;
    if (state.relay) list = (await (await fetch(`${state.relay}/api/find?q=${encodeURIComponent(q.value.trim())}`)).json()).aircraft || [];
    else list = await findAircraft(q.value);
    if (!list.length) return showResults([], 'No live aircraft matches that.');
    showResults(list);
  } catch {
    showResults([], 'Search failed. Try again.');
  }
});

function pick(a) {
  if (!a) return;
  if (!state.aircraft.has(a.hex)) state.aircraft.set(a.hex, { ...a, trail: [[a.lon, a.lat, a.alt ?? 0]] });
  results.hidden = true;
  q.value = '';
  q.blur();
  select(a.hex, true);
}

// ---------- Emergency alerts ----------
// Aircraft worldwide squawking 7700 / 7600 / 7500, via the relay (adsb.fi open data, shared 45 s cache).
const SQUAWK_TEXT = { '7700': 'General emergency', '7600': 'Radio failure', '7500': 'Hijack' };
const alerts = { list: [], seen: new Set(), first: true, notify: store.get('notify', false) && 'Notification' in window && Notification.permission === 'granted' };

async function pollEmergencies() {
  if (!state.relay) return;
  try {
    const r = await fetch(`${state.relay}/api/emergencies`);
    if (!r.ok) throw new Error(`HTTP ${r.status}`);
    const list = ((await r.json()).aircraft || []).sort((x, y) => (x.squawk === '7500' ? -1 : 0) - (y.squawk === '7500' ? -1 : 0));
    const fresh = list.filter((a) => !alerts.seen.has(`${a.hex}:${a.squawk}`));
    list.forEach((a) => alerts.seen.add(`${a.hex}:${a.squawk}`));
    alerts.list = list;
    if (fresh.length) announce(fresh, alerts.first);
    alerts.first = false;
    renderAlertsBadge();
    if (!$('alerts-panel').hidden) renderAlerts();
  } catch (e) {
    console.warn('emergencies failed', e);
  }
}

function alertTitle(a) {
  return `${a.flight || a.reg || fmt.hex(a)} · ${a.squawk} ${SQUAWK_TEXT[a.squawk] || 'Emergency'}`;
}

function alertDetail(a) {
  return [airlineFor(a.flight) || a.owner, a.desc || a.type, a.ground ? 'on the ground' : a.alt != null ? `${fmt.count(a.alt)} ft` : null].filter(Boolean).join(' · ');
}

function announce(fresh, first) {
  // On first load, one summary instead of a burst of alerts for emergencies already in progress.
  if (first) {
    toast(fresh.length === 1 ? `Emergency now: ${alertTitle(fresh[0])}` : `${fresh.length} aircraft are squawking emergency codes. Open the bell to see them.`);
    return;
  }
  for (const a of fresh.slice(0, 3)) {
    toast(`New emergency: ${alertTitle(a)}`);
    if (alerts.notify && document.visibilityState !== 'visible') {
      try {
        const n = new Notification(alertTitle(a), { body: alertDetail(a) || 'Tap to show it on the map', icon: 'icon.svg', tag: `contrail-${a.hex}-${a.squawk}` });
        n.onclick = () => { window.focus(); pick(a); n.close(); };
      } catch { /* notifications unavailable */ }
    }
  }
}

function renderAlertsBadge() {
  const n = alerts.list.length;
  const c = $('alerts-count');
  c.hidden = !n;
  c.textContent = n > 9 ? '9+' : String(n);
  $('btn-alerts').classList.toggle('on', n > 0);
  $('btn-alerts').setAttribute('aria-label', n ? `Emergency alerts, ${n} active` : 'Emergency alerts');
}

function renderAlerts() {
  const el = $('alerts-list');
  if (!state.relay) {
    el.innerHTML = '<div class="alerts-empty">Emergency alerts need the relay (Data sources → Relay).</div>';
    return;
  }
  el.innerHTML = alerts.list.length
    ? alerts.list.map((a, i) => `<button class="alert-row" data-i="${i}"><span class="sq">${esc(a.squawk)}</span><span><b>${flagHtml(countryOf(a.hex))}${esc(a.flight || a.reg || fmt.hex(a))}</b><small>${esc(SQUAWK_TEXT[a.squawk] || 'Emergency')}${alertDetail(a) ? ' · ' + esc(alertDetail(a)) : ''}</small></span><span class="meta">${a.lat != null ? `${Math.round(distanceNm(map.getCenter().lat, map.getCenter().lng, a.lat, a.lon)).toLocaleString()} nm` : ''}</span></button>`).join('')
    : '<div class="alerts-empty">No aircraft are squawking an emergency code right now.</div>';
  el.querySelectorAll('.alert-row').forEach((b) => (b.onclick = () => { openPanel(null); pick(alerts.list[+b.dataset.i]); }));
  $('ov-notify').checked = alerts.notify;
}

$('ov-notify').addEventListener('change', async (e) => {
  if (!e.target.checked) {
    alerts.notify = false;
    store.set('notify', false);
    return;
  }
  if (!('Notification' in window)) {
    e.target.checked = false;
    toast('This browser does not support notifications.');
    return;
  }
  const perm = Notification.permission === 'granted' ? 'granted' : await Notification.requestPermission();
  alerts.notify = perm === 'granted';
  e.target.checked = alerts.notify;
  store.set('notify', alerts.notify);
  toast(alerts.notify ? 'You will be notified about new emergencies while Contrail is open in a tab.' : 'Notifications are blocked for this site in your browser settings.');
});

pollEmergencies();
setInterval(pollEmergencies, 60000);

// ---------- Saved aircraft & flights ----------
// Each item is checked about once a minute anywhere in the world: from the map's own data when it is in view,
// otherwise with one adsb.fi lookup through the relay. Take-offs and landings raise an alert.
const watch = {
  list: store.get('watch', []),
  notify: store.get('watchNotify', false) && 'Notification' in window && Notification.permission === 'granted',
  candidates: [],
  running: false,
};

function saveWatch() {
  store.set('watch', watch.list);
  renderSavedBadge();
  if (!$('saved-panel').hidden) renderWatch();
  if (state.selected) { const a = state.aircraft.get(state.selected); if (a) renderSaveButton(a); }
}

function isSaved(a) {
  return watch.list.some((e) => (e.kind === 'aircraft' && e.hex === a.hex) || (e.kind === 'flight' && a.flight && e.callsign === a.flight.toUpperCase()));
}

function renderSaveButton(a) {
  const b = $('c-save');
  if (!b) return;
  const on = isSaved(a);
  b.textContent = on ? '★ Saved' : 'Save';
  b.classList.toggle('on', on);
}

async function liveLookup(kind, value) {
  if (!state.relay) return [];
  await fiTurn();
  const r = await fetch(`${state.relay}/api/lookup?${kind}=${encodeURIComponent(value)}`);
  if (r.status === 429) { fiNext = Date.now() + 10000; throw Object.assign(new Error('busy'), { status: 429 }); }
  if (!r.ok) throw new Error(`lookup HTTP ${r.status}`);
  return (await r.json()).aircraft || [];
}

/** From the flight card: offer to save this aircraft and, if it has one, its flight number. */
function offerSave(a) {
  const route = a.flight ? state.routes.get(a.flight) : null;
  watch.candidates = [aircraftEntry({ hex: a.hex, reg: a.reg, type: a.type, desc: a.desc, owner: a.owner })];
  if (a.flight && /^[A-Z0-9]{2,8}$/.test(a.flight)) watch.candidates.push(flightEntry(a.flight, route && route.route && route.plausible !== false ? route : null));
  watch.candidates = watch.candidates.filter((c) => !watch.list.some((e) => e.id === c.id));
  setWatchMsg(watch.candidates.length ? 'Choose what to save:' : 'Already saved.');
  openPanel('saved-panel', true);
}

function setWatchMsg(text, err = false) {
  const m = $('watch-msg');
  m.textContent = text || '';
  m.classList.toggle('err', err);
}

$('watch-form').addEventListener('submit', async (e) => {
  e.preventDefault();
  const text = $('watch-q').value;
  $('watch-add').disabled = true;
  setWatchMsg('Checking…');
  watch.candidates = [];
  renderWatch();
  try {
    const r = await validate(text, { live: liveLookup });
    if (r.error) return setWatchMsg(r.error, true);
    const fresh = r.candidates.filter((c) => !watch.list.some((x) => x.id === c.id));
    if (!fresh.length) return setWatchMsg('Already saved.');
    if (fresh.length === 1) {
      addWatch(fresh[0]);
      $('watch-q').value = '';
      return;
    }
    watch.candidates = fresh;
    setWatchMsg(`${text.toUpperCase().trim()} matches more than one thing. Choose:`);
  } finally {
    $('watch-add').disabled = false;
    renderWatch();
  }
});

function addWatch(entry) {
  watch.list.unshift(entry);
  watch.candidates = watch.candidates.filter((c) => c.id !== entry.id);
  setWatchMsg(`Saved ${entry.label}.${watch.notify ? '' : ' Turn on notifications below to hear when it takes off or lands.'}`);
  saveWatch();
  checkOne(entry).then(saveWatch);
}

function entrySub(e) {
  if (e.kind === 'flight') return ['Flight', e.iata && e.iata !== e.callsign ? e.iata : null, e.airline, e.route].filter(Boolean).join(' · ');
  return [e.desc || e.type, e.owner, e.reg ? e.hex.toUpperCase() : null].filter(Boolean).join(' · ');
}

function ago(ms) {
  const m = Math.round(ms / 60000);
  if (m < 1) return 'just now';
  if (m < 60) return `${m} min ago`;
  const h = Math.round(m / 60);
  return h < 48 ? `${h} h ago` : `${Math.round(h / 24)} days ago`;
}

function entryStatus(e) {
  const st = e.st || {};
  const late = st.seen && Date.now() - st.seen > 90000 ? ` · ${ago(Date.now() - st.seen)}` : '';
  if (st.phase === 'air') return `Flying · ${st.alt != null ? `${fmt.count(st.alt)} ft` : 'altitude unknown'}${st.flight && e.kind === 'aircraft' ? ` · ${st.flight}` : ''}${late}`;
  if (st.phase === 'ground') return `On the ground${late}`;
  if (st.phase === 'offline') return st.seen ? `Not tracked · last seen ${ago(Date.now() - st.seen)}` : 'Not flying right now';
  return 'Checking…';
}

const BELL = '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M6 16V11a6 6 0 0 1 12 0v5l1.5 2h-15z"/><path d="M10 20.5a2 2 0 0 0 4 0"/></svg>';
const CROSS = '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M6 6l12 12M18 6L6 18"/></svg>';

function renderWatch() {
  const cands = watch.candidates.map((c, i) => `<button class="cand" data-c="${i}"><span><b>${esc(c.label)}</b><small>${esc(entrySub(c) || (c.kind === 'flight' ? 'Flight' : 'Aircraft'))}</small></span><span class="plus">+ Save</span></button>`).join('');
  const rows = watch.list.map((e, i) => `<div class="w-row"><span class="w-dot ${esc(e.st?.phase || '')}"></span>
    <button class="w-main" data-i="${i}" title="Show on the map"><b>${flagHtml(countryOf(e.hex || e.st?.hex))}${esc(e.label)}</b><small>${esc(entryStatus(e))}</small><small>${esc(entrySub(e))}</small></button>
    <button class="ib" data-bell="${i}" aria-pressed="${e.alerts !== false}" aria-label="Alerts for ${esc(e.label)}">${BELL}</button>
    <button class="ib" data-del="${i}" aria-label="Remove ${esc(e.label)}">${CROSS}</button></div>`).join('');
  $('watch-list').innerHTML = cands + (rows || (cands ? '' : '<div class="alerts-empty">Nothing saved yet. Add a registration, flight number or hex code above, or tap Save on any flight.</div>'));
  $('watch-list').querySelectorAll('.cand').forEach((b) => (b.onclick = () => { addWatch(watch.candidates[+b.dataset.c]); renderWatch(); }));
  $('watch-list').querySelectorAll('[data-i]').forEach((b) => (b.onclick = () => showEntry(watch.list[+b.dataset.i])));
  $('watch-list').querySelectorAll('[data-bell]').forEach((b) => (b.onclick = () => { const e = watch.list[+b.dataset.bell]; e.alerts = e.alerts === false; saveWatch(); }));
  $('watch-list').querySelectorAll('[data-del]').forEach((b) => (b.onclick = () => { watch.list.splice(+b.dataset.del, 1); saveWatch(); }));
  $('watch-notify').checked = watch.notify;
}

function renderSavedBadge() {
  const flying = watch.list.filter((e) => e.st?.phase === 'air').length;
  const c = $('saved-count');
  c.hidden = !flying;
  c.textContent = String(flying);
  $('btn-saved').classList.toggle('on', watch.list.length > 0);
  $('btn-saved').setAttribute('aria-label', `Saved aircraft and flights${flying ? `, ${flying} flying` : ''}`);
}

function showEntry(e) {
  const live = matchFor(e, [...state.aircraft.values()]);
  if (live) { openPanel(null); return pick(live); }
  const st = e.st || {};
  if (st.phase !== 'offline' && st.lat != null && st.hex) {
    openPanel(null);
    return pick({ hex: st.hex, lat: st.lat, lon: st.lon, alt: st.alt, ground: st.phase === 'ground', flight: st.flight, ts: st.seen, src: ['adsbfi'] });
  }
  toast(`${e.label} isn't being tracked right now${st.seen ? ` (last seen ${ago(Date.now() - st.seen)})` : ''}.`);
}

/** Check one saved item and raise an alert on take-off or landing. */
async function checkOne(e) {
  const now = Date.now();
  let a = matchFor(e, [...state.aircraft.values()]);
  if (a && now - a.ts > 30000) a = null;
  if (!a) {
    try {
      const list = await liveLookup(e.kind === 'aircraft' ? 'hex' : 'callsign', e.kind === 'aircraft' ? e.hex : e.callsign);
      a = matchFor(e, list) || null;
      if (a) ingest([a]); // show it on the map too
    } catch (err) {
      return err.status === 429 ? 'busy' : 'error'; // leave its state alone and try next round
    }
  }
  const r = observe(e.st, a, now);
  e.st = r.st;
  if (r.event && e.alerts !== false) watchAlert(e, r.event);
  return 'ok';
}

async function checkAll() {
  if (watch.running || !watch.list.length) return;
  watch.running = true;
  try {
    for (const e of [...watch.list]) {
      if (document.hidden && !watch.notify) break; // nothing to tell anyone; catch up when the tab is back
      if (!watch.list.includes(e)) continue;
      if ((await checkOne(e)) === 'busy') break;
    }
    saveWatch();
  } finally {
    watch.running = false;
  }
}

function airportNear(e, lat, lon, i) {
  const ap = e.airports && e.airports[i];
  return ap && ap.lat != null && lat != null && distanceNm(lat, lon, ap.lat, ap.lon) < 20 ? ap.iata || ap.icao : null;
}

function watchAlert(e, ev) {
  const a = ev.a;
  const st = e.st;
  let title, body;
  if (ev.type === 'takeoff') {
    const from = airportNear(e, st.lat, st.lon, 0);
    title = ev.probable ? `${e.label} is airborne` : `${e.label} took off${from ? ` from ${from}` : ''}`;
    body = [e.kind === 'aircraft' && a?.flight ? `As ${a.flight}` : null, e.route, a?.alt != null ? `climbing through ${fmt.count(a.alt)} ft` : null].filter(Boolean).join(' · ');
  } else {
    const at = airportNear(e, st.lat, st.lon, e.airports ? e.airports.length - 1 : 0);
    title = ev.probable ? `${e.label} has probably landed${at ? ` at ${at}` : ''}` : `${e.label} landed${at ? ` at ${at}` : ''}`;
    body = ev.probable ? `Tracking stopped at ${st.alt != null ? `${fmt.count(st.alt)} ft` : 'low altitude'} while descending` : [e.route, 'On the ground now'].filter(Boolean).join(' · ');
  }
  toast(`${title}${body ? ` · ${body}` : ''}`);
  if (watch.notify && document.visibilityState !== 'visible') {
    try {
      const n = new Notification(title, { body: body || 'Tap to open Contrail', icon: 'icon.svg', tag: `contrail-watch-${e.id}-${ev.type}` });
      n.onclick = () => { window.focus(); showEntry(e); n.close(); };
    } catch { /* notifications unavailable */ }
  }
}

$('watch-notify').addEventListener('change', async (e) => {
  if (!e.target.checked) { watch.notify = false; store.set('watchNotify', false); return; }
  if (!('Notification' in window)) { e.target.checked = false; return toast('This browser does not support notifications.'); }
  const perm = Notification.permission === 'granted' ? 'granted' : await Notification.requestPermission();
  watch.notify = perm === 'granted';
  e.target.checked = watch.notify;
  store.set('watchNotify', watch.notify);
  toast(watch.notify ? 'You will be notified when saved aircraft take off or land, while Contrail is open in a tab.' : 'Notifications are blocked for this site in your browser settings.');
});

renderSavedBadge();
setTimeout(checkAll, 2500);
setInterval(checkAll, 60000);

// ---------- Panels ----------
const panels = [['btn-filter', 'filter-menu'], ['btn-layers', 'layers-panel'], ['btn-sources', 'sources-panel'], ['btn-alerts', 'alerts-panel'], ['btn-saved', 'saved-panel']];

function openPanel(id, keep = false) {
  for (const [btn, panel] of panels) {
    const open = panel === id && ($(panel).hidden || keep);
    $(panel).hidden = !open;
    $(btn).setAttribute('aria-expanded', String(open));
    if (open && panel === 'sources-panel') renderSources();
    if (open && panel === 'alerts-panel') renderAlerts();
    if (open && panel === 'saved-panel') renderWatch();
  }
}
for (const [btn, panel] of panels) $(btn).addEventListener('click', (e) => { e.stopPropagation(); openPanel(panel); });
document.addEventListener('click', (e) => {
  // A button redrawn by its own click is no longer in the page: that isn't a click outside the panel.
  const inside = !document.contains(e.target) || e.target.closest('.popover, .topbar, .controls, .card');
  if (!inside) openPanel(null);
  if (!e.target.closest('#search')) results.hidden = true;
});
document.addEventListener('keydown', (e) => {
  if (e.key !== 'Escape') return;
  if (panels.some(([, p]) => !$(p).hidden)) openPanel(null);
  else if (!results.hidden) results.hidden = true;
  else if (state.selected) select(null);
});
document.addEventListener('visibilitychange', () => { if (!document.hidden) schedulePoll(0); });

function renderFilters() {
  $('filters').innerHTML = FILTERS.map(([id, label]) => `<button class="opt" role="radio" aria-checked="${state.filter === id}" data-f="${id}">${label}</button>`).join('');
  $('btn-filter').classList.toggle('on', state.filter !== 'all');
}
$('filters').addEventListener('click', (e) => {
  const b = e.target.closest('[data-f]');
  if (!b) return;
  state.filter = b.dataset.f;
  store.set('filter', state.filter);
  renderFilters();
  render(true);
  renderStatus();
});

function renderBasemaps() {
  $('basemaps').innerHTML = BASEMAPS.map((b) => `<button class="bm" aria-pressed="${state.basemap === b.id}" data-b="${b.id}"><i style="background:${b.swatch}"></i>${esc(b.name)}${b.group !== 'Map' ? `<small>${esc(b.group)}</small>` : ''}</button>`).join('');
}
$('basemaps').addEventListener('click', (e) => {
  const b = e.target.closest('[data-b]');
  if (!b || b.dataset.b === state.basemap) return;
  state.basemap = b.dataset.b;
  store.set('basemap', state.basemap);
  renderBasemaps();
  map.setStyle(styleFor(state.basemap), { diff: false });
  if (basemapById(state.basemap).group !== 'Map') toast('FAA charts cover the US only and are not for navigation.');
});

function setWeather(on) {
  state.weather = on;
  store.set('weather', on);
  $('ov-weather').checked = on;
  $('btn-weather').setAttribute('aria-pressed', String(on));
  if (on) addWeather(); else removeWeather();
}
$('ov-weather').addEventListener('change', (e) => setWeather(e.target.checked));
$('btn-weather').addEventListener('click', () => setWeather(!state.weather));
$('ov-trails').addEventListener('change', (e) => { state.allTrails = e.target.checked; store.set('allTrails', state.allTrails); render(true); traceView = ''; queueVisibleTraces(); });
$('ov-labels').addEventListener('change', (e) => { state.labels = e.target.checked; store.set('labels', state.labels); render(true); });

function renderSources() {
  const rows = [...SOURCES.map((s) => ({ id: s.id, name: s.name, about: s.about })), { id: 'receiver', name: 'Your receiver', about: state.receiver ? state.receiver : 'Add its address below' }];
  $('sources-list').innerHTML = rows.map((s) => {
    const on = state.sources.has(s.id);
    const st = state.status[s.id];
    const line = !on ? 'Off' : st ? (st.ok ? `${fmt.count(st.count)} aircraft · ${st.ms} ms` : st.error || 'Not reachable') : s.about;
    const dot = !on ? 'dot' : st ? (st.ok ? 'dot ok' : 'dot bad') : 'dot warn';
    return `<label class="src-row"><span class="${dot}"></span><span class="meta"><b>${esc(s.name)}</b><span title="${esc(s.about)}">${esc(line)}</span></span><input type="checkbox" data-s="${s.id}" ${on ? 'checked' : ''}><span class="switch" aria-hidden="true"></span></label>`;
  }).join('');
  $('relay-note').textContent = state.relay
    ? 'Connected to your relay: all sources, routes and photos come through it.'
    : 'No relay set, so the browser calls the community networks directly. OpenSky and gliders need the relay.';
}
$('sources-list').addEventListener('change', (e) => {
  const id = e.target.dataset.s;
  if (!id) return;
  if (e.target.checked) state.sources.add(id); else state.sources.delete(id);
  store.set('sources', [...state.sources]);
  renderSources();
  schedulePoll(0);
});
$('relay-url').value = state.relay;
$('relay-url').addEventListener('change', (e) => {
  state.relay = e.target.value.trim().replace(/\/+$/, '');
  store.set('relay', state.relay);
  renderSources();
  schedulePoll(0);
});
$('rx-url').value = state.receiver;
$('rx-url').addEventListener('change', (e) => {
  state.receiver = e.target.value.trim();
  store.set('receiver', state.receiver);
  if (state.receiver) state.sources.add('receiver');
  store.set('sources', [...state.sources]);
  renderSources();
  schedulePoll(0);
});

// ---------- Controls ----------
$('btn-zin').onclick = () => map.zoomIn();
$('btn-zout').onclick = () => map.zoomOut();
let meMarker = null;
$('btn-locate').onclick = () => {
  if (!navigator.geolocation) return toast('Location is not available in this browser.');
  navigator.geolocation.getCurrentPosition(
    (p) => {
      const ll = [p.coords.longitude, p.coords.latitude];
      if (!meMarker) {
        const el = document.createElement('div');
        el.className = 'me';
        meMarker = new maplibregl.Marker({ element: el }).setLngLat(ll).addTo(map);
      } else meMarker.setLngLat(ll);
      map.flyTo({ center: ll, zoom: Math.max(map.getZoom(), 9) });
    },
    () => toast('Location permission was denied.'),
    { enableHighAccuracy: false, timeout: 8000 },
  );
};

let toastTimer = null;
function toast(text) {
  const t = $('toast');
  t.textContent = text;
  t.hidden = false;
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => (t.hidden = true), 4200);
}

// ---------- Start ----------
$('ov-weather').checked = state.weather;
$('btn-weather').setAttribute('aria-pressed', String(state.weather));
$('ov-trails').checked = state.allTrails;
$('ov-labels').checked = state.labels;
renderFilters();
renderBasemaps();
// Ask for aircraft straight away; the map draws them as soon as its style is ready.
(async () => {
  await poll();
  if (state.selected) {
    if (state.aircraft.has(state.selected)) select(state.selected);
    else {
      const [hit] = state.relay
        ? ((await (await fetch(`${state.relay}/api/find?q=${state.selected}`).catch(() => null))?.json().catch(() => null)) || {}).aircraft || []
        : await findAircraft(state.selected).catch(() => []);
      if (hit) pick(hit); else state.selected = null;
    }
  }
})();

// For debugging in the browser console.
window.contrail = { map, state, select };
