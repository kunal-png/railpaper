#!/bin/bash
# Builds Otherworldz.saver (plays .context/lockscreen.mov in a loop), installs it
# for this user (no password needed) and opens Screen Saver settings to pick it.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VIDEO="${VIDEO:-$ROOT/.context/lockscreen.mov}"
[ -f "$VIDEO" ] || { echo "no video; run: node scripts/render-lockscreen.mjs"; exit 1; }
B="$HOME/Library/Screen Savers/Otherworldz.saver"
rm -rf "$B"
mkdir -p "$B/Contents/MacOS" "$B/Contents/Resources"
swiftc -O -module-name OtherworldzSaver -emit-library -Xlinker -bundle \
  -framework ScreenSaver -framework AVFoundation \
  "$ROOT/wallpaper/saver/OtherworldzSaver.swift" -o "$B/Contents/MacOS/OtherworldzSaver"
cp "$VIDEO" "$B/Contents/Resources/lockscreen.mov"
cat > "$B/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>com.otherworldz.saver</string>
  <key>CFBundleName</key><string>Otherworldz</string>
  <key>CFBundleExecutable</key><string>OtherworldzSaver</string>
  <key>CFBundlePackageType</key><string>BNDL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>NSPrincipalClass</key><string>OtherworldzSaverView</string>
</dict></plist>
PLIST
codesign --force --sign - "$B" >/dev/null 2>&1 || true
killall legacyScreenSaver 2>/dev/null || true
echo "installed $B"
