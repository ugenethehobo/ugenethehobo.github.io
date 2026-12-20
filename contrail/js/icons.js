// Aircraft silhouettes, drawn once into white masks that MapLibre tints by altitude.
// Paths are in a 24×24 box, nose pointing up (north); the map rotates them to the track.

export const SHAPES = {
  jet: 'M12 2c.8 0 1.3.9 1.3 2v5.2l7.7 4.3v2l-7.7-2.2v4.6l2.2 1.6V21L12 20l-3.5 1v-1.5l2.2-1.6v-4.6L3 15.5v-2l7.7-4.3V4c0-1.1.5-2 1.3-2z',
  heavy: 'M12 1.2c1 0 1.6 1.1 1.6 2.5v4.9l8.9 4.9v2.4l-8.9-2.5v4.4l2.8 1.9v1.8L12 20.6l-4.4.9v-1.8l2.8-1.9v-4.4l-8.9 2.5v-2.4l8.9-4.9V3.7c0-1.4.6-2.5 1.6-2.5z',
  light: 'M11.2 2.5h1.6l.4 5.3h8.3v2.4h-8.3l-.4 6.6 3 .7v1.9H8.2v-1.9l3-.7-.4-6.6H2.5V7.8h8.3z',
  heli: 'M12 5.2c1.8 0 3 1.7 3 3.9s-1.2 3.9-3 3.9-3-1.7-3-3.9 1.2-3.9 3-3.9zM11.3 12.6h1.4v6.2h2.6v1.4H8.7v-1.4h2.6zM3.5 4.2l.9-.9 15.3 15.3-.9.9zM19.6 3.3l.9.9L5.2 19.5l-.9-.9z',
  glider: 'M11.4 4h1.2l.2 6.6 10.2.9v1.2l-10.2.6v5.5l2.5.5v1.1H8.7v-1.1l2.5-.5v-5.5L1 12.7v-1.2l10.2-.9z',
  ground: 'M8.5 5h7a1 1 0 0 1 1 1v12a1 1 0 0 1-1 1h-7a1 1 0 0 1-1-1V6a1 1 0 0 1 1-1z',
};

const SIZE = 64;

export function addAircraftImages(map) {
  for (const [name, d] of Object.entries(SHAPES)) {
    const id = `ac-${name}`;
    if (map.hasImage(id)) continue;
    const canvas = document.createElement('canvas');
    canvas.width = SIZE;
    canvas.height = SIZE;
    const ctx = canvas.getContext('2d');
    ctx.scale(SIZE / 24, SIZE / 24);
    ctx.fillStyle = '#fff';
    ctx.fill(new Path2D(d), 'nonzero');
    map.addImage(id, ctx.getImageData(0, 0, SIZE, SIZE), { sdf: true, pixelRatio: 2 });
  }
}

const HELI_TYPES = /^(EC|AS|H1|H2|H6|R22|R44|R66|B06|B407|B412|B429|A109|A119|A139|A169|S76|S92|UH|AH|CH|MH|EH10|NH90|BK17|EXPL|MD52|MD60|AS50|AS65)/;
const HEAVY_TYPES = /^(A30|A31|A33|A34|A35|A38|B74|B76|B77|B78|IL96|MD11|DC10|C5|C17|A400|AN12|AN22|AN24|A124|K35R|KC10)/;

export function shapeFor(a) {
  const c = a.category || '';
  const t = (a.type || '').toUpperCase();
  if (c === 'A7' || HELI_TYPES.test(t)) return 'ac-heli';
  if (c === 'B1' || c === 'B4' || a.kind === 'flarm') return 'ac-glider';
  if (c.startsWith('C')) return 'ac-ground';
  if (c === 'A5' || HEAVY_TYPES.test(t)) return 'ac-heavy';
  if (c === 'A1' || /^(C1|C2|PA|SR2|DA4|DA2|BE3|BE2|M20|P28|P32|C82|C77|C72|C68)/.test(t)) return 'ac-light';
  return 'ac-jet';
}
