// Generates every raster asset with Gemini (Nano Banana 3).
//
//   GEMINI_API_KEY=... node scripts/gen-assets.mjs            # everything missing
//   GEMINI_API_KEY=... node scripts/gen-assets.mjs alpine-meadows cabin --force
//
// Opaque assets only (Gemini has no alpha output): each world's master plate
// and sky, plus the tunnel wall. Transparent layers come from ChatGPT.
import { readFile, writeFile, mkdir, access } from 'node:fs/promises';
import { WORLDS, SHARED, STYLE, COMPOSITION } from '../src/worlds.js';

const KEY = process.env.GEMINI_API_KEY;
if (!KEY) { console.error('Set GEMINI_API_KEY'); process.exit(1); }
const MODEL = process.env.GEMINI_MODEL || 'gemini-nano-banana-3';
const SIZE = process.env.IMAGE_SIZE || '4K';
const args = process.argv.slice(2);
const FORCE = args.includes('--force');
const only = args.filter((a) => !a.startsWith('--'));
const want = (name) => !only.length || only.includes(name);
const exists = (p) => access(p).then(() => true, () => false);

// ------------------------------------------------------------------ API ----
async function gemini(prompt, { images = [], aspect = '21:9' } = {}) {
  const parts = [];
  for (const buf of images) parts.push({ inlineData: { mimeType: 'image/png', data: buf.toString('base64') } });
  parts.push({ text: prompt });
  const body = {
    contents: [{ parts }],
    generationConfig: { responseModalities: ['IMAGE'], imageConfig: { aspectRatio: aspect, imageSize: SIZE } },
  };
  for (let attempt = 1; attempt <= 4; attempt++) {
    const res = await fetch(`https://generativelanguage.googleapis.com/v1beta/models/${MODEL}:generateContent`, {
      method: 'POST',
      headers: { 'content-type': 'application/json', 'x-goog-api-key': KEY },
      body: JSON.stringify(body),
    });
    const json = await res.json().catch(() => ({}));
    const img = json.candidates?.[0]?.content?.parts?.find((p) => p.inlineData);
    if (img) return Buffer.from(img.inlineData.data, 'base64');
    const why = json.error?.message || json.candidates?.[0]?.finishReason || res.status;
    if (json.error?.code === 429 && /limit: 0/.test(json.error.message)) {
      throw new Error('This key has no image quota (free tier limit 0). Enable billing for the project in Google AI Studio.');
    }
    console.warn(`  retry ${attempt}: ${String(why).slice(0, 200)}`);
    await new Promise((r) => setTimeout(r, 4000 * attempt));
  }
  throw new Error('generation failed after retries');
}

// No local pixel processing: every edit/cut-out comes from the image model.
// Gemini cannot output alpha, so this script only produces OPAQUE assets
// (plates, skies, tunnel wall). Transparent layers are made with ChatGPT.
async function save(path, buf) {
  await writeFile(path, buf);
  console.log(`  wrote ${path}`);
}

// ----------------------------------------------------------- worlds ----
const SKY_PROMPT =
  'Edit this image. Remove all land, mountains, water, trees and objects so that only the sky remains, ' +
  'continuing the sky and its clouds naturally all the way down to the bottom edge, ending in a soft bright hazy horizon glow ' +
  'at about 55% height that continues to the bottom. Keep the same sky colours, light, clouds and celestial bodies. Same image size and framing.';

async function doWorld(w) {
  const dir = `assets/worlds/${w.slug}`;
  await mkdir(dir, { recursive: true });
  const platePath = `${dir}/plate.png`;
  let plate;
  if (!FORCE && (await exists(platePath))) plate = await readFile(platePath);
  else {
    console.log(`${w.slug}: plate`);
    plate = await gemini(`${w.scene}\n\n${COMPOSITION}\n\n${STYLE}`);
    await writeFile(platePath, plate);
  }
  const jobs = [];
  const skyPath = `${dir}/sky.png`;
  if (FORCE || !(await exists(skyPath))) {
    jobs.push((async () => {
      console.log(`${w.slug}: sky`);
      const img = await gemini(SKY_PROMPT, { images: [plate] });
      await save(skyPath, img);
    })());
  }
  await Promise.all(jobs);
}

async function doShared(name, spec) {
  if (spec.key) return; // needs transparency -> ChatGPT
  const path = `assets/${spec.file.replace(/\.jpg$/, '.png')}`;
  if (!FORCE && (await exists(path))) return;
  console.log(`shared: ${name}`);
  await save(path, await gemini(spec.prompt, { aspect: spec.aspect }));
}

// ------------------------------------------------------------- main ----
await mkdir('assets/worlds', { recursive: true });
const tasks = [
  ...Object.entries(SHARED).filter(([n]) => want(n)).map(([n, s]) => () => doShared(n, s)),
  ...WORLDS.filter((w) => want(w.slug)).map((w) => () => doWorld(w)),
];
const CONC = Number(process.env.CONCURRENCY || 3);
let failed = 0;
await Promise.all(Array.from({ length: CONC }, async () => {
  while (tasks.length) {
    try { await tasks.shift()(); } catch (e) {
      failed++;
      console.error('FAILED:', e.message);
      if (/no image quota/.test(e.message)) { tasks.length = 0; }
    }
  }
}));
process.exit(failed ? 1 : 0);
