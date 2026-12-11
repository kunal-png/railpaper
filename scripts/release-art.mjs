// Publish a new art release:
//   node scripts/release-art.mjs --version 2 [--worlds a,b,c]
// Writes and signs assets/manifest.json and art-latest.json (the pointer the
// app checks daily). Then commit, tag art-v<version>, and push yourself:
//   git add assets art-latest.json* && git commit -m "Art v2" && git tag art-v2 && git push --follow-tags
import { readFileSync, writeFileSync } from 'node:fs';
import { homedir } from 'node:os';
import { join } from 'node:path';
import crypto from 'node:crypto';
import { WORLDS } from '../src/worlds.js';
import { buildManifest, sharedFiles, signBytes } from './art-lib.mjs';

const arg = (k, d) => { const i = process.argv.indexOf(`--${k}`); return i > 0 ? process.argv[i + 1] : d; };
const version = +arg('version');
const worlds = arg('worlds', 'amber-dunes,alpine-meadows,moonlit-pines,spirit-meadow,drowned-city,lunar-line,christmas-eve').split(',');
const key = crypto.createPrivateKey(readFileSync(join(homedir(), '.railpaper/art-key.pem')));
const tag = `art-v${version}`;
const root = 'assets';

const ready = worlds.filter((slug) => {
  try { buildManifest({ root, specs: WORLDS, worlds: [slug], shared: [], tag, version }); return true; }
  catch (e) { console.warn(`skipping ${slug}: ${e.message}`); return false; }
});
const manifest = buildManifest({ root, specs: WORLDS, worlds: ready, shared: sharedFiles(root), tag, version });
const mBytes = Buffer.from(JSON.stringify(manifest, null, 1));
writeFileSync('assets/manifest.json', mBytes);
writeFileSync('assets/manifest.json.sig', signBytes(mBytes, key));
const pBytes = Buffer.from(JSON.stringify({ version, tag }));
writeFileSync('art-latest.json', pBytes);
writeFileSync('art-latest.json.sig', signBytes(pBytes, key));
const total = [...manifest.shared, ...manifest.worlds.flatMap((w) => w.files)].reduce((a, f) => a + f.size, 0);
console.log(`${tag}: ${ready.join(', ')}; ${(total / 1e6).toFixed(0)} MB`);
