#!/bin/bash
# Builds build/site: the website, the engine it runs, and the current signed art
# release, laid out the way the app fetches it. Deploy with scripts/deploy-site.sh.
#
#   /                         site/ (index.html, ride.html, media, ...)
#   /engine/                  src/*.js (the live ride on the page)
#   /art/@main/art-latest.json(.sig)          the signed pointer the app checks daily
#   /art/@art-vN/assets/...                   that release: manifest(.sig) + its files
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/build/site"
cd "$ROOT"
TAG="$(node -p "JSON.parse(require('fs').readFileSync('art-latest.json')).tag")"
node -e "const p=JSON.parse(require('fs').readFileSync('art-latest.json')), m=require('./assets/manifest.json'); if (p.tag!==m.tag||p.version!==m.version) { console.error('art-latest.json and assets/manifest.json disagree'); process.exit(1) }"

rm -rf "$OUT"; mkdir -p "$OUT/engine" "$OUT/art/@main" "$OUT/art/@$TAG/assets"
rsync -a --exclude functions "$ROOT/site/" "$OUT/"
cp "$ROOT"/src/*.js "$OUT/engine/"
cp art-latest.json art-latest.json.sig "$OUT/art/@main/"
cp assets/manifest.json assets/manifest.json.sig "$OUT/art/@$TAG/assets/"
node --input-type=module -e "
import { readFileSync, mkdirSync, copyFileSync } from 'node:fs';
import { dirname } from 'node:path';
const m = JSON.parse(readFileSync('assets/manifest.json'));
let n = 0, b = 0;
for (const f of [...m.shared, ...m.worlds.flatMap((w) => w.files)]) {
  const d = '$OUT/art/@$TAG/assets/' + f.path;
  mkdirSync(dirname(d), { recursive: true }); copyFileSync('assets/' + f.path, d); n++; b += f.size;
}
console.log('art $TAG: ' + n + ' files, ' + (b / 1e6).toFixed(0) + ' MB');
"
# the page: hosted mode (tickets go to /api/requests) and the art release to ride on
sed -i '' "s|<meta name=\"theme-color\"|<meta name=\"railpaper-server\" content=\"cloudflare\">\n<meta name=\"railpaper-art\" content=\"/art/@$TAG/assets\">\n<meta name=\"theme-color\"|" "$OUT/index.html"
grep -q 'railpaper-art' "$OUT/index.html" || { echo "couldn't mark index.html"; exit 1; }
# headers: a release's files never change; the pointer must always be fresh
cat > "$OUT/_headers" <<'H'
/*
  Content-Security-Policy: default-src 'self'; script-src 'self' 'sha256-__RIDE_HASH__'; style-src 'self' 'unsafe-inline' https://fonts.googleapis.com; font-src https://fonts.gstatic.com; img-src 'self' data: blob:; media-src 'self'; connect-src 'self'; worker-src 'self'; frame-src 'self'; frame-ancestors 'self'; base-uri 'none'; form-action 'self'; object-src 'none'
  Strict-Transport-Security: max-age=31536000; includeSubDomains
  Cross-Origin-Opener-Policy: same-origin
  X-Content-Type-Options: nosniff
  Referrer-Policy: strict-origin-when-cross-origin
  Permissions-Policy: camera=(), microphone=(), geolocation=()
/art/*
  Access-Control-Allow-Origin: *
/art/@main/*
  Cache-Control: no-cache
/art/@art-*
  Cache-Control: public, max-age=31536000, immutable
H
# the live ride's one inline script is allowed by its hash
RIDE_HASH="$(python3 -c "import re,hashlib,base64;s=open('$OUT/ride.html').read();print(base64.b64encode(hashlib.sha256(re.search(r'<script>(.*?)</script>',s,re.S).group(1).encode()).digest()).decode())")"
sed -i '' "s|__RIDE_HASH__|$RIDE_HASH|" "$OUT/_headers"
du -sh "$OUT" | awk '{print "site: " $1}'
