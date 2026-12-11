// Prepares layer images off the main thread, so loading the next world never
// stalls the ride: fetch + decode, trim dark edge bands, mirror, motion-blur,
// feather the crossfade edge. Hands back ImageBitmaps (cheap to draw).
// Asset files are never modified; these are in-memory copies.

const cache = new Map(); // url -> decoded source ImageBitmap

async function load(url) {
  if (cache.has(url)) return cache.get(url);
  const r = await fetch(url).catch(() => null);
  if (!r || !r.ok) return null;
  const bmp = await createImageBitmap(await r.blob());
  cache.set(url, bmp);
  return bmp;
}

const canvas = (w, h) => new OffscreenCanvas(Math.max(1, Math.round(w)), Math.max(1, Math.round(h)));

function mirrored(img) {
  const c = canvas(img.width, img.height), g = c.getContext('2d');
  g.translate(img.width, 0);
  g.scale(-1, 1);
  g.drawImage(img, 0, 0);
  return c;
}

// horizontal motion blur, `frac` of the width long (wraps for mirror-tiled strips)
function blurred(img, frac, wrap) {
  const c = canvas(img.width, img.height), g = c.getContext('2d');
  const span = img.width * frac;
  const N = Math.max(3, Math.min(41, Math.ceil(span) | 1));
  g.globalCompositeOperation = 'lighter';
  g.globalAlpha = 1 / N;
  for (let j = 0; j < N; j++) {
    const dx = (j / (N - 1) - 0.5) * span;
    for (const w of wrap ? [-img.width, 0, img.width] : [0]) g.drawImage(img, dx + w, 0);
  }
  return c;
}

// left `frac` of the width fades in, for crossfading onto the previous piece
function feathered(img, frac) {
  const c = canvas(img.width, img.height), g = c.getContext('2d');
  g.drawImage(img, 0, 0);
  g.globalCompositeOperation = 'destination-in';
  const gr = g.createLinearGradient(0, 0, img.width * frac, 0);
  gr.addColorStop(0, 'rgba(0,0,0,0)');
  gr.addColorStop(1, 'rgba(0,0,0,1)');
  g.fillStyle = gr;
  g.fillRect(0, 0, img.width, img.height);
  return c;
}

// width (fraction) of the plain near-black band at one edge
function darkEdge(img, side) {
  const w = 240, h = Math.max(8, Math.round((w * img.height) / img.width));
  const c = canvas(w, h), g = c.getContext('2d', { willReadFrequently: true });
  g.drawImage(img, 0, 0, w, h);
  const d = g.getImageData(0, 0, w, h).data;
  const lum = (x) => {
    let t = 0;
    for (let y = 0; y < h; y++) { const i = (y * w + x) * 4; t += ((d[i] * 0.3 + d[i + 1] * 0.59 + d[i + 2] * 0.11) * d[i + 3]) / 255; }
    return t / h;
  };
  let n = 0;
  while (n < w * 0.45 && lum(side < 0 ? n : w - 1 - n) < 30) n++;
  return Math.max(0, n - 1) / w;
}

function inner(img, left, right) {
  const x0 = Math.round(img.width * left), x1 = Math.round(img.width * (1 - right));
  const c = canvas(x1 - x0, img.height);
  c.getContext('2d').drawImage(img, -x0, 0);
  return c;
}

function trim(img, how) {
  if (how === 'interior') return inner(img, darkEdge(img, -1), darkEdge(img, 1));
  if (how === 'in') return inner(img, 0, darkEdge(img, 1));
  if (how === 'out') return inner(img, darkEdge(img, -1), 0);
  return img;
}

const toBitmap = (c) => (c instanceof OffscreenCanvas ? c.transferToImageBitmap() : createImageBitmap(c));

async function makeChain({ urls, trim: how, overlap, fast, smear, hPx }) {
  let imgs = (await Promise.all(urls.map(load))).filter(Boolean);
  if (!imgs.length) return null;
  imgs = imgs.map((i) => trim(i, how));
  const mirror = imgs.length === 1 && overlap == null;
  const ov = mirror ? 0 : overlap ?? 0.12;
  const srcs = mirror ? [imgs[0], mirrored(imgs[0])] : imgs;
  const { width, height } = imgs[0];
  // smear = screen px travelled per frame; convert to a fraction of the image
  const frac = (smear * height) / hPx / width;
  const fin = (c) => (ov ? feathered(c, ov) : c);
  const panels = [];
  for (const img of srcs) {
    panels.push({
      sharp: await toBitmap(fin(img)),
      blur: fast ? await toBitmap(fin(blurred(img, frac, mirror))) : null,
    });
  }
  return { panels, width, height, mirror, overlap: ov };
}

self.onmessage = async ({ data }) => {
  if (data.op === 'drop') {
    for (const u of data.urls) { cache.get(u)?.close(); cache.delete(u); }
    return;
  }
  const chain = await makeChain(data).catch((e) => { console.error(e); return null; });
  const transfer = chain ? chain.panels.flatMap((p) => [p.sharp, p.blur].filter(Boolean)) : [];
  self.postMessage({ id: data.id, chain }, transfer);
};
