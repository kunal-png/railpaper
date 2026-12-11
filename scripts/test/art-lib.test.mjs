import { test } from 'node:test';
import assert from 'node:assert/strict';
import { mkdtempSync, mkdirSync, writeFileSync, readFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import crypto from 'node:crypto';
import { buildManifest, signBytes, verifyBytes, publicKeyRaw, checkPath } from '../art-lib.mjs';

const PNG = Buffer.from('89504e470d0a1a0a0000000d49484452', 'hex');
function fixture() {
  const root = mkdtempSync(join(tmpdir(), 'art-'));
  mkdirSync(join(root, 'worlds/dunes'), { recursive: true });
  for (const f of ['sky', 'far', 'mid-1', 'near-1', 'near-2', 'plate']) writeFileSync(join(root, `worlds/dunes/${f}.png`), Buffer.concat([PNG, Buffer.from(f)]));
  mkdirSync(join(root, 'tunnels/ice'), { recursive: true });
  writeFileSync(join(root, 'tunnels/ice/1.png'), PNG);
  writeFileSync(join(root, 'cabin.png'), PNG);
  return root;
}
const specs = [{ slug: 'dunes', name: 'Dunes', theme: 'earth', ambient: [1, 2, 3], light: 0.8, scene: 'long prompt' }];

test('manifest lists v2 world files and shared files with sizes and hashes', () => {
  const root = fixture();
  const m = buildManifest({ root, specs, worlds: ['dunes'], shared: ['cabin.png', 'tunnels/ice/1.png'], tag: 'art-v1', version: 1 });
  assert.equal(m.version, 1);
  assert.equal(m.tag, 'art-v1');
  const w = m.worlds[0];
  assert.deepEqual(w.files.map((f) => f.path), ['worlds/dunes/far.png', 'worlds/dunes/mid-1.png', 'worlds/dunes/near-1.png', 'worlds/dunes/near-2.png', 'worlds/dunes/sky.png']);
  assert.deepEqual(w.spec, { slug: 'dunes', name: 'Dunes', theme: 'earth', ambient: [1, 2, 3], light: 0.8 });
  const sky = readFileSync(join(root, 'worlds/dunes/sky.png'));
  const f = w.files.find((x) => x.path.endsWith('sky.png'));
  assert.equal(f.size, sky.length);
  assert.equal(f.sha256, crypto.createHash('sha256').update(sky).digest('hex'));
  assert.deepEqual(m.shared.map((x) => x.path), ['cabin.png', 'tunnels/ice/1.png']);
});

test('signature verifies with the raw public key and fails when tampered', () => {
  const { privateKey } = crypto.generateKeyPairSync('ed25519');
  const data = Buffer.from('{"version":1}');
  const sig = signBytes(data, privateKey);
  const pub = publicKeyRaw(privateKey);
  assert.equal(pub.length, 32);
  assert.equal(Buffer.from(sig, 'base64').length, 64);
  assert.ok(verifyBytes(data, sig, pub));
  assert.ok(!verifyBytes(Buffer.from('{"version":2}'), sig, pub));
});

test('paths that could escape the art folder or are not PNG are refused', () => {
  for (const p of ['../x.png', 'worlds/../../x.png', '/abs.png', 'worlds/a/b.js', 'Worlds/A.png', 'a//b.png', 'a.png.exe']) assert.throws(() => checkPath(p), p);
  assert.doesNotThrow(() => checkPath('worlds/amber-dunes/near-1.png'));
  assert.doesNotThrow(() => checkPath('tunnels/ice/1.png'));
});

test('a world missing a required layer is refused', () => {
  const root = fixture();
  assert.throws(() => buildManifest({ root, specs: [{ slug: 'dunes' }, { slug: 'ghost' }], worlds: ['ghost'], shared: [], tag: 't', version: 1 }));
});
