// One-time: make the Ed25519 key that signs Railpaper's art manifests and put it
// in the login keychain (service "railpaper-art-key"); it never touches a file or
// the repo. The printed public key is built into the app (app/Sources/Railpaper/Keys.swift).
//   node scripts/art-key.mjs            make a new key (refuses if one exists)
//   node scripts/art-key.mjs --import F move an existing PEM file F into the keychain
import crypto from 'node:crypto';
import { readFileSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import { publicKeyRaw } from './art-lib.mjs';

const SEC = '/usr/bin/security', SVC = ['-s', 'railpaper-art-key', '-a', 'ed25519'];
const exists = () => { try { execFileSync(SEC, ['find-generic-password', ...SVC], { stdio: 'ignore' }); return true; } catch { return false; } };
if (exists()) { console.error('the keychain already has railpaper-art-key; not replacing it'); process.exit(1); }
const i = process.argv.indexOf('--import');
const privateKey = i > 0 ? crypto.createPrivateKey(readFileSync(process.argv[i + 1])) : crypto.generateKeyPairSync('ed25519').privateKey;
const b64 = Buffer.from(privateKey.export({ type: 'pkcs8', format: 'pem' })).toString('base64');
// -T: only node may read it without asking; -U would update, but we refuse above
execFileSync(SEC, ['add-generic-password', ...SVC, '-l', 'Railpaper art signing key', '-w', b64, '-T', process.execPath]);
console.log(publicKeyRaw(privateKey).toString('base64'));
