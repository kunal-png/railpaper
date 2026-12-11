#!/bin/bash
# Builds build/Railpaper.app (universal): the Swift app, the engine, the
# built-in art and Sparkle. Signing and notarizing: scripts/release-app.sh.
#   scripts/build-app.sh [version] [build]
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="${1:-1.0.0}" BUILD="${2:-1}"
APP="$ROOT/build/Railpaper.app"
cd "$ROOT/app"
# one build per architecture (a single universal build needs Xcode), then lipo
for arch in arm64 x86_64; do
  swift build -c release --triple $arch-apple-macosx15.0 2>&1 | grep -E "error:|Build complete" | tail -3
done
ARM="$(swift build -c release --triple arm64-apple-macosx15.0 --show-bin-path)"
X86="$(swift build -c release --triple x86_64-apple-macosx15.0 --show-bin-path)"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Frameworks" "$APP/Contents/Resources/web/src" "$APP/Contents/Resources/art"
lipo -create "$ARM/Railpaper" "$X86/Railpaper" -output "$APP/Contents/MacOS/Railpaper"
ditto "$ARM/Sparkle.framework" "$APP/Contents/Frameworks/Sparkle.framework"
SPARKLE_KEY="$(cat "$ROOT/app/sparkle-public-key.txt" 2>/dev/null || echo "")"
sed -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD/" -e "s|__SPARKLE_KEY__|$SPARKLE_KEY|" "$ROOT/app/Info.plist" > "$APP/Contents/Info.plist"
cp "$ROOT/app/Resources/AppIcon.icns" "$APP/Contents/Resources/"

# the engine
cp "$ROOT/index.html" "$APP/Contents/Resources/web/"
cp "$ROOT"/src/*.js "$APP/Contents/Resources/web/src/"

# built-in art: the signed manifest plus just what the starter world needs;
# the rest is downloaded (and verified) after launch
node --input-type=module -e "
import { readFileSync, mkdirSync, copyFileSync } from 'node:fs';
import { dirname } from 'node:path';
const m = JSON.parse(readFileSync('$ROOT/assets/manifest.json'));
const keep = new Set(['cabin.png', 'cabin-night.png', 'glass-wear.png', 'condensation.png', 'portal.png', 'tunnel.png',
  'station-earth-back.png', 'station-earth-front.png', 'tunnels/graffiti/1.png', 'tunnels/graffiti/2.png']);
const files = [...m.shared.filter((f) => keep.has(f.path)), ...m.worlds.find((w) => w.slug === 'amber-dunes').files];
let n = 0;
for (const f of files) { const d = '$APP/Contents/Resources/art/' + f.path; mkdirSync(dirname(d), { recursive: true }); copyFileSync('$ROOT/assets/' + f.path, d); n += f.size; }
copyFileSync('$ROOT/assets/manifest.json', '$APP/Contents/Resources/art/manifest.json');
copyFileSync('$ROOT/assets/manifest.json.sig', '$APP/Contents/Resources/art/manifest.json.sig');
console.log('built-in art: ' + files.length + ' files, ' + (n / 1e6).toFixed(1) + ' MB');
"
du -sh "$APP" | awk '{print "app: " $1}'
