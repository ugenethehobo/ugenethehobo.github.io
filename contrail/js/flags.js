// Country flags from one sprite (img/flags.png, built by tools/make_flags.cjs from flag-icons, MIT).
// The map asks for a flag the first time it needs one, and it is cut out of the sprite then.
import { NAMES } from './countries.js';

let sprite = null;   // { w, h, cols, codes, index, canvas }
let loading = null;
const waiting = new Map(); // code -> map, for flags asked for before the sprite arrived

export function loadFlags() {
  if (!loading) {
    loading = (async () => {
      const meta = await (await fetch(new URL('../img/flags.json', import.meta.url))).json();
      const img = new Image();
      img.src = new URL('../img/flags.png', import.meta.url).href;
      await img.decode();
      const canvas = document.createElement('canvas');
      canvas.width = img.naturalWidth;
      canvas.height = img.naturalHeight;
      canvas.getContext('2d', { willReadFrequently: true }).drawImage(img, 0, 0);
      sprite = { ...meta, index: Object.fromEntries(meta.codes.map((c, i) => [c, i])), canvas };
      for (const [code, map] of waiting) addFlagImage(map, code);
      waiting.clear();
    })().catch((e) => console.warn('flags unavailable', e));
  }
  return loading;
}

export function addFlagImage(map, code) {
  const id = `flag-${code}`;
  if (map.hasImage(id)) return;
  if (!sprite) { waiting.set(code, map); return; }
  const i = sprite.index[code];
  if (i == null) return;
  const x = (i % sprite.cols) * sprite.w;
  const y = Math.floor(i / sprite.cols) * sprite.h;
  const data = sprite.canvas.getContext('2d').getImageData(x, y, sprite.w, sprite.h);
  map.addImage(id, data, { pixelRatio: 2 });
}

/** A flag for use in the page (cards, lists), with the country name for screen readers. */
export function flagHtml(code) {
  if (!code) return '';
  const meta = sprite;
  const i = meta ? meta.index[code] : null;
  const name = NAMES[code] || code;
  if (i == null) return `<span class="flag txt" title="${name}">${code}</span>`;
  const x = (i % meta.cols) * meta.w / 2, y = Math.floor(i / meta.cols) * meta.h / 2;
  const sw = meta.cols * meta.w / 2, sh = Math.ceil(meta.codes.length / meta.cols) * meta.h / 2;
  return `<span class="flag" role="img" aria-label="${name}" title="${name}" style="background-position:-${x}px -${y}px;background-size:${sw}px ${sh}px"></span>`;
}
