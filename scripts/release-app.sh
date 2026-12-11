#!/bin/bash
# Signs, notarizes and packages Railpaper for download, and writes the update
# feed. Needs (once):
#   - a "Developer ID Application" certificate in the login keychain
#   - notarization credentials saved as the keychain profile "railpaper":
#       xcrun notarytool store-credentials railpaper --apple-id <you> --team-id <TEAM>
#   - the Sparkle update key (made by Sparkle's generate_keys, in the keychain)
#
#   scripts/release-app.sh 1.0.0 1
# Output: build/Railpaper-<version>.dmg, build/Railpaper.dmg and build/appcast.xml. Upload all three to a
# GitHub Release of kunal-png/railpaper (the feed URL is .../releases/latest/download/appcast.xml).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="${1:?version}" BUILD="${2:?build number}"
APP="$ROOT/build/Railpaper.app" DMG="$ROOT/build/Railpaper-$VERSION.dmg"
SPARKLE="$ROOT/app/.build/artifacts/sparkle/Sparkle/bin"
ID="$(security find-identity -v -p codesigning | grep -o '"Developer ID Application: [^"]*"' | head -1 | tr -d '"')"
[ -n "$ID" ] || { echo "No Developer ID Application certificate in the keychain."; exit 1; }
echo "signing as: $ID"

"$ROOT/scripts/build-app.sh" "$VERSION" "$BUILD"
ENT="$ROOT/app/Railpaper.entitlements"
sign() { codesign --force --options runtime --timestamp --sign "$ID" "$@"; }
# inside out: Sparkle's helpers, the framework, then the app
FW="$APP/Contents/Frameworks/Sparkle.framework/Versions/B"
for x in "$FW/XPCServices/Installer.xpc" "$FW/XPCServices/Downloader.xpc" "$FW/Autoupdate" "$FW/Updater.app"; do [ -e "$x" ] && sign "$x"; done
sign "$APP/Contents/Frameworks/Sparkle.framework"
sign --entitlements "$ENT" "$APP"
codesign --verify --deep --strict --verbose=2 "$APP"

notarize() { xcrun notarytool submit "$1" --keychain-profile railpaper --wait; xcrun stapler staple "$2"; }
ditto -c -k --keepParent "$APP" "$ROOT/build/Railpaper.zip"
notarize "$ROOT/build/Railpaper.zip" "$APP"
rm -f "$ROOT/build/Railpaper.zip"

# the disk image: the app and a link to Applications
STAGE="$(mktemp -d)"; ditto "$APP" "$STAGE/Railpaper.app"; ln -s /Applications "$STAGE/Applications"
rm -f "$DMG"
hdiutil create -volname "Railpaper" -srcfolder "$STAGE" -fs APFS -format ULFO "$DMG" >/dev/null
rm -rf "$STAGE"
sign "$DMG"
notarize "$DMG" "$DMG"
spctl -a -vvv -t install "$DMG"

# the update feed (Sparkle verifies the download with its own EdDSA key too)
SIG="$("$SPARKLE/sign_update" "$DMG")"
cat > "$ROOT/build/appcast.xml" <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Railpaper</title>
    <item>
      <title>Railpaper $VERSION</title>
      <sparkle:version>$BUILD</sparkle:version>
      <sparkle:shortVersionString>$VERSION</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>26.0</sparkle:minimumSystemVersion>
      <pubDate>$(date -R)</pubDate>
      <enclosure url="https://github.com/kunal-png/railpaper/releases/download/v$VERSION/Railpaper-$VERSION.dmg" type="application/octet-stream" $SIG />
    </item>
  </channel>
</rss>
XML
cp "$DMG" "$ROOT/build/Railpaper.dmg"   # same file under a fixed name: releases/latest/download/Railpaper.dmg
echo "done: $DMG, build/Railpaper.dmg and build/appcast.xml"
