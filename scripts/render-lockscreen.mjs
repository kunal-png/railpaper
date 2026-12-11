// Records a seamless looping video of the journey for the macOS lock screen
// (no carriage: the lock screen shows the world; unlocking reveals the seat).
//
//   node scripts/render-lockscreen.mjs [--world amber-dunes] [--worlds 2] [--cruise 35] [--w 1920 --h 1243 --dpr 2]
//
// Size defaults to this Mac's desktop (points, at 2x), so the film and the
// live wallpaper have the same geometry and can hand over seamlessly. Next to
// the film it writes <out>.json: the train's state for every frame, which the
// wallpaper app uses on unlock to carry on from the frame the lock screen
// stopped on.
//
// Frames are stepped exactly (60 fps, no dropped frames) in headless Chrome and
// piped to ffmpeg. The film starts and ends inside a tunnel, and its last
// 1.5 s is crossfaded into its first, so it loops without a visible jump.
// Needs the dev server on :5173 and ffmpeg. Output: .context/lockscreen.mov
import { chromium } from 'playwright-core';
import { spawn, execSync } from 'node:child_process';
import { mkdirSync, writeFileSync } from 'node:fs';

const arg = (k, d) => { const i = process.argv.indexOf(`--${k}`); return i > 0 ? process.argv[i + 1] : d; };
let desk = [1920, 1080];
try { desk = execSync(`osascript -e 'tell application "Finder" to get bounds of window of desktop'`).toString().split(',').map(Number).slice(2); } catch {}
const W = +arg('w', desk[0]), H = +arg('h', desk[1]), DPR = +arg('dpr', 2), FPS = 60, DT = 1 / FPS;
const WORLD = arg('world', 'amber-dunes'), LEGS = +arg('worlds', 2), CRUISE = +arg('cruise', 35);
const FADE = 1.5;
const OUT = arg('out', '.context/lockscreen.mov'), RAW = OUT.replace(/\.mov$/, '.raw.mov');
mkdirSync('.context', { recursive: true });

const browser = await chromium.launch({
  executablePath: '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
  headless: true, args: ['--use-angle=metal', '--enable-gpu'],
});
const page = await browser.newPage({ viewport: { width: W, height: H }, deviceScaleFactor: DPR });
page.on('pageerror', (e) => console.error('page:', e.message));
await page.goto(`http://localhost:5173/?wallpaper&render&world=${WORLD}`);
await page.waitForFunction(() => window.__ready, null, { timeout: 120000 });

const step = (n = 1) => page.evaluate((n) => { for (let i = 0; i < n; i++) window.__frame(1 / 60); }, n);
const inTunnel = () => page.evaluate(() => {
  const T = __train.S.spans.find((s) => s.kind === 'tunnel');
  if (!T) return null;
  const x0 = T.start - __train.S.off.near;
  return { x0, x1: x0 + T.len, swapped: __train.S.pending < 0 };
});
// advance (unrecorded or recorded) until the tunnel interior fills the view
// and the world has changed
async function untilDeepInTunnel(onFrame) {
  // the tunnel only starts once the next world has loaded: keep asking
  // (and only once the previous journey has finished)
  while (await page.evaluate(() => !!__train.S.seq)) { await step(); if (onFrame) await onFrame(); }
  const enter = () => page.evaluate(() => { if (!__train.S.seq) train.next('tunnel'); return !!__train.S.seq; });
  while (!(await enter())) await new Promise((r) => setTimeout(r, 100));
  for (let n = 0; ; n++) {
    if (n % 600 === 0) console.log("state", JSON.stringify(await inTunnel()), await page.evaluate(() => [!!__train.S.seq, __train.S.spans.map(s => s.kind)]));
    if (n > 60 * 60) throw new Error('no tunnel after 60 s');
    const t = await inTunnel();
    if (t && t.swapped && t.x0 < -W * 0.2 && t.x1 > W * 1.2) return;
    await step(); if (onFrame) await onFrame();
  }
}

// ffmpeg reads JPEG frames from stdin
const ff = spawn('ffmpeg', ['-loglevel', 'error', '-y', '-f', 'image2pipe', '-framerate', String(FPS), '-i', '-',
  '-c:v', 'hevc_videotoolbox', '-b:v', '30M', '-tag:v', 'hvc1', '-pix_fmt', 'yuv420p', RAW], { stdio: ['pipe', 'inherit', 'inherit'] });
let frames = 0;
const log = [];
const grab = async () => {
  const [b64, st] = await page.evaluate(() => {
    const S = __train.S, A = __train.A, W = innerWidth, r = (v) => Math.round(v * 1e4) / 1e4;
    return [document.getElementById('view').toDataURL('image/jpeg', 0.92).split(',')[1], {
      w: A.worlds[S.world].spec.slug, a: r(S.adapt), f: r(S.fogged), sw: S.pending < 0,
      v: r(S.speed), c: r(S.acc), u: r(S.susp), uv: r(S.suspV), time: r(S.time),
      s: S.spans.map((sp) => [sp.kind, r((sp.start - S.off.near) / W), r(sp.len / W), sp.interiorKind || null, sp.from?.spec.slug || null, sp.to?.spec.slug || null]),
    }];
  });
  log.push(st);
  if (!ff.stdin.write(Buffer.from(b64, 'base64'))) await new Promise((r) => ff.stdin.once('drain', r));
  if (++frames % 300 === 0) console.log(`${frames} frames (${(frames / FPS).toFixed(0)} s)`);
};

// warm up: let the first world settle, then go into the opening tunnel
await step(FPS * 2);
await untilDeepInTunnel();
console.log('recording…');
await grab();
for (let leg = 0; leg < LEGS; leg++) {
  for (let i = 0; i < CRUISE * FPS; i++) { await step(); await grab(); }
  await untilDeepInTunnel(grab);
}
// a little more tunnel to crossfade over
for (let i = 0; i < FADE * FPS; i++) { await step(); await grab(); }
ff.stdin.end();
await new Promise((r) => ff.on('close', r));
await browser.close();

// loop it: the tail crossfades into the head, and the head is dropped
const L = frames / FPS;
await new Promise((res, rej) => {
  const p = spawn('ffmpeg', ['-loglevel', 'error', '-y', '-i', RAW, '-filter_complex',
    `[0]trim=${FADE}:${L - FADE},setpts=PTS-STARTPTS[main];` +
    `[0]trim=${L - FADE}:${L},setpts=PTS-STARTPTS[tail];` +
    `[0]trim=0:${FADE},setpts=PTS-STARTPTS[head];` +
    `[tail][head]xfade=transition=fade:duration=${FADE}:offset=0[join];` +
    `[main][join]concat=n=2:v=1[v]`,
    '-map', '[v]', '-c:v', 'hevc_videotoolbox', '-b:v', '30M', '-tag:v', 'hvc1', '-pix_fmt', 'yuv420p', OUT], { stdio: 'inherit' });
  p.on('close', (c) => (c ? rej(new Error('ffmpeg ' + c)) : res()));
});
// the state log, indexed like the final film: frame j is raw frame j + F,
// and the last F frames are the tail crossfading into the head (no takeover
// there)
const F = Math.round(FADE * FPS), R = log.length, worlds = [...new Set(log.map((s) => s.w))];
const out = [];
for (let j = 0; j < R - F; j++) {
  const main = j < R - 2 * F, i = j - (R - 2 * F);
  const st = main ? log[j + F] : log[i < F / 2 ? R - F + i : i];
  const { w, sw, ...rest } = st;
  out.push({ ...rest, w: worlds.indexOf(w), h: main && sw });
}
writeFileSync(OUT.replace(/\.mov$/, '.json'), JSON.stringify({ fps: FPS, w: W, h: H, worlds, frames: out }));
console.log(`done: ${OUT} (${(L - FADE).toFixed(1)} s loop), ${W}x${H}@${DPR}x`);
