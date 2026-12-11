// One-time: make the Ed25519 key that signs Railpaper's art manifests.
// The private key stays at ~/.railpaper/art-key.pem (never in the repo); the
// printed public key is built into the app (app/Sources/Railpaper/Keys.swift).
import crypto from 'node:crypto';
import { mkdirSync, writeFileSync, existsSync, chmodSync } from 'node:fs';
import { homedir } from 'node:os';
import { join } from 'node:path';
import { publicKeyRaw } from './art-lib.mjs';

const dir = join(homedir(), '.railpaper'), file = join(dir, 'art-key.pem');
if (existsSync(file)) { console.error(`${file} already exists; not replacing it`); process.exit(1); }
const { privateKey } = crypto.generateKeyPairSync('ed25519');
mkdirSync(dir, { recursive: true, mode: 0o700 });
writeFileSync(file, privateKey.export({ type: 'pkcs8', format: 'pem' }), { mode: 0o600 });
chmodSync(file, 0o600);
console.log(publicKeyRaw(privateKey).toString('base64'));
