// Builds img/flags.png (a sprite of every country in js/countries.js) and img/flags.json from the
// flag-icons package (MIT, https://github.com/lipis/flag-icons). Each flag is drawn at 40x30 px
// (20x15 on screen at 2x) with rounded corners and a thin dark edge so it reads on any map.
// Usage: node contrail/tools/make_flags.cjs /path/to/flag-icons/flags/4x3
const fs = require('fs');
const path = require('path');
const { chromium } = require('playwright');

const dir = process.argv[2];
const root = path.resolve(__dirname, '..');
const codes = [...new Set([...fs.readFileSync(path.join(root, 'js/countries.js'), 'utf8').matchAll(/'([A-Z]{2})'\]/g)].map((m) => m[1]))].sort();
const W = 40, H = 30, COLS = 16;
const rows = Math.ceil(codes.length / COLS);
(async () => {
  const browser = await chromium.launch();
  const page = await browser.newPage({ viewport: { width: COLS * W, height: rows * H } });
  const svgs = codes.map((c) => 'data:image/svg+xml;base64,' + fs.readFileSync(path.join(dir, `${c.toLowerCase()}.svg`)).toString('base64'));
  await page.setContent('<canvas id="c"></canvas>');
  const png = await page.evaluate(async ({ svgs, W, H, COLS, rows }) => {
    const c = document.getElementById('c');
    c.width = COLS * W; c.height = rows * H;
    const ctx = c.getContext('2d');
    for (let i = 0; i < svgs.length; i++) {
      const img = new Image();
      img.src = svgs[i];
      await img.decode();
      const x = (i % COLS) * W, y = Math.floor(i / COLS) * H;
      ctx.save();
      ctx.beginPath();
      ctx.roundRect(x + 2, y + 2, W - 4, H - 4, 4);
      ctx.clip();
      ctx.drawImage(img, x + 2, y + 2, W - 4, H - 4);
      ctx.restore();
      ctx.strokeStyle = 'rgba(6,11,23,.75)';
      ctx.lineWidth = 1.5;
      ctx.beginPath();
      ctx.roundRect(x + 2, y + 2, W - 4, H - 4, 4);
      ctx.stroke();
    }
    return c.toDataURL('image/png');
  }, { svgs, W, H, COLS, rows });
  fs.writeFileSync(path.join(root, 'img/flags.png'), Buffer.from(png.split(',')[1], 'base64'));
  fs.writeFileSync(path.join(root, 'img/flags.json'), JSON.stringify({ w: W, h: H, cols: COLS, codes }));
  console.log('flags:', codes.length, 'sprite', COLS * W, 'x', rows * H);
  await browser.close();
})();
