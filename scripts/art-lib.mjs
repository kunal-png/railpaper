// The art manifest: what Railpaper downloads, with each file's size and
// SHA-256, signed with an Ed25519 key that only the publisher has. The app
// refuses any manifest whose signature, version, sizes, hashes or paths
// don't check out.
import { readdirSync, readFileSync, statSync, existsSync } from 'node:fs';
import { join } from 'node:path';
import crypto from 'node:crypto';

// relative, lowercase, PNG only: nothing can point outside the art folder
export const PATH_RE = /^[a-z0-9-]+(\/[a-z0-9-]+)*\.png$/;
export function checkPath(p) {
  if (!PATH_RE.test(p)) throw new Error(`refusing path ${p}`);
  return p;
}

// the numbers the engine uses (no painting prompts)
const SPEC_KEYS = ['slug', 'name', 'cold', 'theme', 'ambient', 'light', 'lamp'];
const pickSpec = (s) => Object.fromEntries(SPEC_KEYS.filter((k) => s[k] !== undefined).map((k) => [k, s[k]]));

// v2 world layers: sky, far, mid-N, near-N, portal-in/out, fog-N, flyer
const WORLD_FILE = /^(sky|far|portal-in|portal-out|flyer|(mid|near|fog)-\d+)\.png$/;
const REQUIRED = ['sky.png', 'far.png', 'mid-1.png', 'near-1.png'];

function entry(root, path) {
  checkPath(path);
  const data = readFileSync(join(root, path));
  return { path, size: data.length, sha256: crypto.createHash('sha256').update(data).digest('hex') };
}

export function buildManifest({ root, specs, worlds, shared, tag, version }) {
  if (!Number.isInteger(version) || version < 1) throw new Error('version must be a positive integer');
  const out = { version, tag, worlds: [], shared: [] };
  for (const slug of worlds) {
    const spec = specs.find((s) => s.slug === slug);
    const dir = join(root, 'worlds', slug);
    if (!spec || !existsSync(dir)) throw new Error(`no world ${slug}`);
    const names = readdirSync(dir).filter((n) => WORLD_FILE.test(n)).sort();
    for (const r of REQUIRED) if (!names.includes(r)) throw new Error(`${slug} is missing ${r}`);
    out.worlds.push({ slug, spec: pickSpec(spec), files: names.map((n) => entry(root, `worlds/${slug}/${n}`)) });
  }
  for (const p of shared) out.shared.push(entry(root, p));
  return out;
}

export const signBytes = (data, privateKey) => crypto.sign(null, data, privateKey).toString('base64');
export function publicKeyRaw(key) {
  const der = crypto.createPublicKey(key).export({ type: 'spki', format: 'der' });
  return der.subarray(der.length - 32); // raw 32-byte Ed25519 key (what CryptoKit takes)
}
export function verifyBytes(data, sigB64, rawPub) {
  const spki = Buffer.concat([Buffer.from('302a300506032b6570032100', 'hex'), rawPub]);
  const key = crypto.createPublicKey({ key: spki, format: 'der', type: 'spki' });
  return crypto.verify(null, data, key, Buffer.from(sigB64, 'base64'));
}

// every shared file the engine can use, minus retired ones
export function sharedFiles(root) {
  const files = ['cabin.png', 'cabin-night.png', 'glass-wear.png', 'condensation.png', 'bridge.png', 'portal.png', 'tunnel.png'];
  for (const t of ['earth', 'fantasy', 'ruin', 'space']) files.push(`station-${t}-back.png`, `station-${t}-front.png`);
  const tdir = join(root, 'tunnels');
  if (existsSync(tdir)) for (const k of readdirSync(tdir).sort()) {
    if (!statSync(join(tdir, k)).isDirectory()) continue;
    for (const n of readdirSync(join(tdir, k)).sort()) if (/^\d+\.png$/.test(n)) files.push(`tunnels/${k}/${n}`);
  }
  return files.filter((f) => existsSync(join(root, f)));
}
