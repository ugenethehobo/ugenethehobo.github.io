// Base maps and overlays. Each base map becomes a MapLibre style.
// The iOS app uses the same tile addresses (see ios/Contrail/Map/Basemaps.swift).

const CARTO_ATTR = '© <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a> contributors © <a href="https://carto.com/attributions">CARTO</a>';
const ESRI_ATTR = 'Imagery © <a href="https://www.esri.com">Esri</a>, Maxar, Earthstar Geographics, and the GIS User Community';
const FAA_ATTR = 'Charts: <a href="https://www.faa.gov/air_traffic/flight_info/aeronav/">FAA Aeronautical Information Services</a>. Not for navigation.';
const FAA_TILES = (layer) => `https://tiles.arcgis.com/tiles/ssFJjBXIUyZDrSYZ/arcgis/rest/services/${layer}/MapServer/tile/{z}/{y}/{x}`;

export const BASEMAPS = [
  {
    id: 'dark', name: 'Dark', group: 'Map', swatch: 'linear-gradient(140deg,#1b2a4d,#070c18)',
    style: 'https://basemaps.cartocdn.com/gl/dark-matter-gl-style/style.json',
  },
  {
    id: 'streets', name: 'Streets', group: 'Map', swatch: 'linear-gradient(140deg,#f3efe6,#b9d3e8)',
    style: 'https://tiles.openfreemap.org/styles/liberty',
  },
  {
    id: 'light', name: 'Light', group: 'Map', swatch: 'linear-gradient(140deg,#ffffff,#d9dee6)',
    style: 'https://basemaps.cartocdn.com/gl/positron-gl-style/style.json',
  },
  {
    id: 'satellite', name: 'Satellite', group: 'Map', swatch: 'linear-gradient(140deg,#3d5a3a,#1b2b3e)',
    raster: [
      { tiles: ['https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}'], maxzoom: 19, attribution: ESRI_ATTR },
      { tiles: ['https://server.arcgisonline.com/ArcGIS/rest/services/Reference/World_Boundaries_and_Places/MapServer/tile/{z}/{y}/{x}'], maxzoom: 19 },
    ],
  },
  {
    id: 'vfr', name: 'VFR Sectional', group: 'Aviation · US', swatch: 'linear-gradient(140deg,#e9dfb8,#9cc3a4)',
    raster: [
      { tiles: ['https://basemaps.cartocdn.com/dark_all/{z}/{x}/{y}.png'], maxzoom: 19, attribution: CARTO_ATTR },
      { tiles: [FAA_TILES('VFR_Sectional')], maxzoom: 12, attribution: FAA_ATTR },
      { tiles: [FAA_TILES('VFR_Terminal')], minzoom: 10, maxzoom: 13 },
    ],
  },
  {
    id: 'ifrlow', name: 'IFR Low', group: 'Aviation · US', swatch: 'linear-gradient(140deg,#f4f4f0,#7fa7c9)',
    raster: [
      { tiles: ['https://basemaps.cartocdn.com/dark_all/{z}/{x}/{y}.png'], maxzoom: 19, attribution: CARTO_ATTR },
      { tiles: [FAA_TILES('IFR_AreaLow')], maxzoom: 12, attribution: FAA_ATTR },
    ],
  },
  {
    id: 'ifrhigh', name: 'IFR High', group: 'Aviation · US', swatch: 'linear-gradient(140deg,#f4f4f0,#c98fb4)',
    raster: [
      { tiles: ['https://basemaps.cartocdn.com/dark_all/{z}/{x}/{y}.png'], maxzoom: 19, attribution: CARTO_ATTR },
      { tiles: [FAA_TILES('IFR_High')], maxzoom: 10, attribution: FAA_ATTR },
    ],
  },
];

export function basemapById(id) {
  return BASEMAPS.find((b) => b.id === id) || BASEMAPS[0];
}

// A remote style URL for vector maps; a small inline style for raster stacks.
export function styleFor(id) {
  const b = basemapById(id);
  if (b.style) return b.style;
  const sources = {};
  const layers = [{ id: 'bg', type: 'background', paint: { 'background-color': '#060b17' } }];
  b.raster.forEach((r, i) => {
    sources[`base${i}`] = { type: 'raster', tiles: r.tiles, tileSize: 256, maxzoom: r.maxzoom ?? 19, minzoom: r.minzoom ?? 0, attribution: r.attribution };
    layers.push({ id: `base${i}`, type: 'raster', source: `base${i}`, ...(r.minzoom ? { minzoom: r.minzoom } : {}) });
  });
  return { version: 8, sources, layers };
}

// True when aircraft sit on a light map and need a dark outline to read.
export function isLight(id) {
  return ['streets', 'light', 'vfr', 'ifrlow', 'ifrhigh'].includes(id);
}

// RainViewer radar mosaic (free, no key). Returns a raster tile URL template or null.
export async function weatherTiles() {
  const r = await fetch('https://api.rainviewer.com/public/weather-maps.json');
  if (!r.ok) return null;
  const j = await r.json();
  const frames = (j.radar && j.radar.past) || [];
  const last = frames[frames.length - 1];
  if (!last) return null;
  return `${j.host}${last.path}/256/{z}/{x}/{y}/2/1_1.png`;
}
