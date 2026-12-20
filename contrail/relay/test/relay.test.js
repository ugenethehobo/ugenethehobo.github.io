import { test } from 'node:test';
import assert from 'node:assert/strict';
import { fromReadsb, fromOpenSky, fromOgn, mergeAircraft } from '../lib/normalize.js';
import { fetchAll, bbox, resetPauses, pauseFor } from '../lib/sources.js';
import { parseAdsbdb, routePlausible } from '../lib/routes.js';
import { parseTrace } from '../lib/trace.js';
import { fetchEmergencies } from '../lib/emergencies.js';
import aircraftHandler from '../api/aircraft.js';

const readsb = { hex: 'A3F2C1', flight: 'UAL837  ', r: 'N29981', t: 'B789', alt_baro: 14250, gs: 382, track: 64, baro_rate: 2400, squawk: '3346', category: 'A5', dbFlags: 0, lat: 37.7, lon: -122.3, seen_pos: 1.5, type: 'adsb_icao' };

test('readsb record normalizes', () => {
  const a = fromReadsb(readsb, 1_000_000, 'adsblol');
  assert.equal(a.hex, 'a3f2c1');
  assert.equal(a.flight, 'UAL837');
  assert.equal(a.alt, 14250);
  assert.equal(a.ts, 998_500);
  assert.equal(a.military, false);
  assert.deepEqual(a.src, ['adsblol']);
});

test('readsb ground, military and missing position', () => {
  const g = fromReadsb({ ...readsb, alt_baro: 'ground', dbFlags: 1 }, 0, 'x');
  assert.equal(g.ground, true);
  assert.equal(g.alt, 0);
  assert.equal(g.military, true);
  assert.equal(fromReadsb({ hex: 'abc123' }, 0, 'x'), null);
});

test('opensky row converts units and emergency squawk', () => {
  const row = ['a3f2c1', 'UAL837 ', 'United States', 1700000000, 1700000001, -122.3, 37.7, 4343.4, false, 196.5, 64, 12.19, null, 4400, '7700', false, 0, 6];
  const a = fromOpenSky(row, 'opensky');
  assert.equal(a.alt, 14250);
  assert.equal(a.gs, 382);
  assert.equal(a.emergency, 'general');
  assert.equal(a.category, 'A5');
  assert.equal(a.ts, 1700000000000);
});

test('ogn marker parses', () => {
  const a = fromOgn('47.1,8.3,XY,HB-1234,1500,12:00:00,4,180,95,1.2,1,LSZH,DD1234', 10_000, 'ogn');
  assert.equal(a.hex, 'ogn-dd1234');
  assert.equal(a.reg, 'HB-1234');
  assert.equal(a.alt, 4921);
  assert.equal(a.ts, 6000);
});

test('merge keeps newest position and fills gaps', () => {
  const older = fromReadsb({ ...readsb, seen_pos: 5 }, 10_000, 'adsbfi');
  const newer = { ...fromReadsb({ ...readsb, seen_pos: 0, r: undefined }, 10_000, 'adsblol'), lat: 38 };
  const [m, ...rest] = mergeAircraft([[older], [newer]]);
  assert.equal(rest.length, 0);
  assert.equal(m.lat, 38);
  assert.equal(m.reg, 'N29981');
  assert.deepEqual(m.src.sort(), ['adsbfi', 'adsblol']);
});

test('bbox is sane', () => {
  const b = bbox(0, 0, 60);
  assert.equal(b.latMax, 1);
  assert.ok(Math.abs(b.lonMax - 1) < 1e-9);
});

test('fetchAll tolerates a failing source', async () => {
  const realFetch = globalThis.fetch;
  globalThis.fetch = async (url) => {
    if (String(url).includes('adsb.lol')) return new Response(JSON.stringify({ now: Date.now(), ac: [readsb] }), { status: 200 });
    return new Response('nope', { status: 503 });
  };
  try {
    const r = await fetchAll({ lat: 37.6, lon: -122.4, dist: 50, ids: ['adsblol', 'adsbfi', 'ogn'] });
    assert.equal(r.aircraft.length, 1);
    assert.equal(r.sources.adsblol.ok, true);
    assert.equal(r.sources.adsbfi.ok, false);
    assert.equal(r.sources.ogn.ok, false);
    // A failed source is skipped (paused) on the next call instead of being asked again.
    let calls = 0;
    globalThis.fetch = async () => { calls++; return new Response(JSON.stringify({ now: Date.now(), ac: [] }), { status: 200 }); };
    const r2 = await fetchAll({ lat: 37.6, lon: -122.4, dist: 50, ids: ['adsblol', 'adsbfi'] });
    assert.equal(r2.sources.adsbfi.paused, true);
    assert.equal(calls, 1);
  } finally {
    globalThis.fetch = realFetch;
    resetPauses();
  }
});

test('pause lengths', () => {
  assert.equal(pauseFor('HTTP 403'), 600000);
  assert.equal(pauseFor('The operation was aborted due to timeout'), 180000);
  assert.equal(pauseFor('HTTP 503'), 20000);
});

test('adsbdb route parses and plausibility check', () => {
  const r = parseAdsbdb({ response: { flightroute: { callsign: 'BAW172', airline: { name: 'British Airways' },
    origin: { iata_code: 'JFK', icao_code: 'KJFK', municipality: 'New York', latitude: 40.64, longitude: -73.78 },
    destination: { iata_code: 'LHR', icao_code: 'EGLL', municipality: 'London', latitude: 51.47, longitude: -0.46 } } } });
  assert.equal(r.route, 'JFK-LHR');
  assert.equal(r.airports[1].city, 'London');
  assert.equal(routePlausible(r, 52, -40), true); // over the Atlantic
  assert.equal(routePlausible(r, 29.9, -95.3), false); // Houston: stale route
  assert.equal(parseAdsbdb({ response: 'unknown callsign' }), null);
});

test('trace keeps only the current leg', () => {
  const t = {
    timestamp: 1000,
    trace: [
      [0, 50, 8, 30000, 400, 90, 0],
      [100, 50.1, 8.1, 'ground', 0, 0, 0],
      [4000, 50.1, 8.1, 'ground', 5, 0, 0],
      [4010, 50.1, 8.1, 'ground', 20, 0, 0],
      [4060, 50.12, 8.12, 1500, 160, 90, 0],
      [4300, 50.3, 8.6, 12000, 300, 90, 0],
    ],
  };
  const pts = parseTrace(t);
  assert.equal(pts.length, 3);
  assert.deepEqual(pts[0], [8.1, 50.1, 0, 5010000]);
  assert.equal(pts[2][2], 12000);
  assert.deepEqual(parseTrace({}), []);
});

test('trace keeps an oceanic gap inside one flight', () => {
  const t = { timestamp: 0, trace: [
    [0, 14.5, 121, 'ground', 0, 0, 0], [60, 14.6, 121.1, 1000, 160, 40, 0], [600, 20, 125, 33000, 480, 40, 0],
    [30000, 54, -135.7, 37000, 500, 80, 1], [31000, 50, -120, 37000, 500, 90, 0],
  ] };
  const pts = parseTrace(t);
  assert.equal(pts.length, 5);
  assert.equal(pts[0][2], 0);
});

test('trace splits at a turnaround hidden in a coverage gap', () => {
  const t = { timestamp: 0, trace: [
    [0, 43.68, -79.62, 'ground', 0, 0, 0], [60, 43.7, -79.6, 1000, 160, 180, 0], [3000, 25, -78, 30000, 450, 180, 0],
    [9000, 19.24, -78.4, 17000, 365, 180, 0], [15900, 19.85, -78.03, 24000, 420, 0, 1], [17000, 25, -78, 37000, 480, 0, 0],
  ] };
  const pts = parseTrace(t);
  assert.equal(pts.length, 2);
  assert.deepEqual(pts[0].slice(0, 2), [-78.03, 19.85]);
});

test('emergencies merge the three squawk lists and drop stale codes', async () => {
  const realFetch = globalThis.fetch;
  const mk = (hex, squawk) => ({ hex, flight: 'TEST1', lat: 40, lon: -74, alt_baro: 9000, squawk, seen_pos: 1, type: 'adsb_icao' });
  globalThis.fetch = async (url) => {
    const sq = String(url).split('/').pop();
    const ac = sq === '7700' ? [mk('a00001', '7700'), mk('a00002', '1200')] : sq === '7600' ? [mk('a00003', '7600')] : [];
    return new Response(JSON.stringify({ now: Date.now(), ac }), { status: 200 });
  };
  try {
    const r = await fetchEmergencies({ spacingMs: 0 });
    assert.deepEqual(r.aircraft.map((a) => a.hex).sort(), ['a00001', 'a00003']);
  } finally {
    globalThis.fetch = realFetch;
  }
});

test('lookup keeps exact matches and rejects bad input', async () => {
  const { lookupLive, normalizeQuery } = await import('../lib/lookup.js');
  assert.equal(normalizeQuery('hex', 'A1B2C3'), 'a1b2c3');
  assert.equal(normalizeQuery('hex', 'xyz'), null);
  assert.equal(normalizeQuery('callsign', 'ual 837'), 'UAL837');
  const realFetch = globalThis.fetch;
  let url = '';
  globalThis.fetch = async (u) => { url = u; return new Response(JSON.stringify({ now: 1700000000000, ac: [
    { hex: 'a1b2c3', flight: 'UAL837  ', lat: 1, lon: 2, alt_baro: 30000 },
    { hex: 'a1b2c4', flight: 'UAL8370 ', lat: 1, lon: 2, alt_baro: 30000 },
  ] }), { status: 200 }); };
  try {
    const list = await lookupLive('callsign', 'UAL837');
    assert.match(url, /opendata\.adsb\.fi\/api\/v2\/callsign\/UAL837$/);
    assert.deepEqual(list.map((a) => a.hex), ['a1b2c3']);
    await assert.rejects(lookupLive('hex', 'nope'), /invalid/);
  } finally {
    globalThis.fetch = realFetch;
  }
});

test('saved item: take-off, landing and probable landing after lost signal', async () => {
  const { observe, kindsFor } = await import('../../js/watch.js');
  assert.deepEqual(kindsFor('N29981'), ['flight', 'reg']);
  assert.deepEqual(kindsFor('G-EUPT'), ['reg']);
  assert.ok(kindsFor('a31a73').includes('hex'));
  const t = 1e12;
  let r = observe(undefined, { hex: 'a', ground: true, alt: 0 }, t);
  assert.equal(r.event, null); // baseline only
  r = observe(r.st, { hex: 'a', ground: false, alt: 1200, vrate: 1500 }, t + 60e3);
  assert.equal(r.event.type, 'takeoff');
  r = observe(r.st, { hex: 'a', ground: false, alt: 35000 }, t + 1e6);
  r = observe(r.st, null, t + 1e6 + 60e3);
  assert.equal(r.st.phase, 'air'); // short gap: wait
  r = observe(r.st, null, t + 2e6);
  assert.equal(r.st.phase, 'offline');
  assert.equal(r.event, null); // lost at cruise: no landing claimed
  r = observe(r.st, { hex: 'a', alt: 1800, vrate: -900 }, t + 9e6);
  assert.equal(r.event, null); // appeared mid-descent: not a take-off
  r = observe(r.st, null, t + 9e6 + 6 * 60e3);
  assert.equal(r.event.type, 'landed');
  assert.equal(r.event.probable, true);
  r = observe(r.st, { hex: 'a', alt: 1500, vrate: 1200 }, t + 2e7);
  assert.equal(r.event.type, 'takeoff');
  assert.equal(r.event.probable, true);
  r = observe(r.st, { hex: 'a', ground: true, alt: 0 }, t + 3e7);
  assert.equal(r.event.type, 'landed');
  assert.equal(r.event.probable, false);
});
