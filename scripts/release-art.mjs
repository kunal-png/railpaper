// Publish a new art release:
//   node scripts/release-art.mjs --version 2 [--worlds a,b,c]
// Writes and signs assets/manifest.json and art-latest.json (the pointer the
// app checks daily). Then publish with scripts/deploy-site.sh.
// The signing key lives in the login keychain (service "railpaper-art-key"),
// never in a file: scripts/art-key.mjs puts it there.
import { readFileSync, writeFileSync, existsSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import { homedir } from 'node:os';
import { join } from 'node:path';
import crypto from 'node:crypto';
import { WORLDS } from '../src/worlds.js';
import { buildManifest, sharedFiles, signBytes } from './art-lib.mjs';

const arg = (k, d) => { const i = process.argv.indexOf(`--${k}`); return i > 0 ? process.argv[i + 1] : d; };
const version = +arg('version');
const worlds = arg('worlds', 'amber-dunes,alpine-meadows,moonlit-pines,spirit-meadow,drowned-city,lunar-line,christmas-eve').split(',');
const legacy = join(homedir(), '.railpaper/art-key.pem');
const pem = existsSync(legacy) ? readFileSync(legacy, 'utf8')
  : Buffer.from(execFileSync('/usr/bin/security', ['find-generic-password', '-s', 'railpaper-art-key', '-a', 'ed25519', '-w'], { encoding: 'utf8' }).trim(), 'base64').toString('utf8');
const key = crypto.createPrivateKey(pem);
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
