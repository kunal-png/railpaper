#!/bin/bash
# Installs the train as this Mac's desktop wallpaper:
#  - a login service that serves this folder on localhost:5173
#  - a login service that runs the wallpaper window (built from wallpaper/Wallpaper.swift)
# Remove with: scripts/install-wallpaper.sh --uninstall
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SUPPORT="$HOME/Library/Application Support/Otherworldz"
AGENTS="$HOME/Library/LaunchAgents"
SERVE=com.otherworldz.serve
WALL=com.otherworldz.wallpaper
UID_=$(id -u)

for a in $SERVE $WALL; do
  launchctl bootout "gui/$UID_/$a" 2>/dev/null || true
  rm -f "$AGENTS/$a.plist"
done
if [ "${1:-}" = "--uninstall" ]; then rm -rf "$SUPPORT"; echo "removed"; exit 0; fi

mkdir -p "$SUPPORT" "$AGENTS"
swiftc -O "$ROOT/wallpaper/Wallpaper.swift" -o "$SUPPORT/Wallpaper"

cat > "$AGENTS/$SERVE.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>$SERVE</string>
  <key>ProgramArguments</key><array>
    <string>/usr/bin/python3</string><string>$ROOT/scripts/serve.py</string><string>$ROOT</string>
  </array>
  <key>RunAtLoad</key><true/><key>KeepAlive</key><true/>
  <key>StandardErrorPath</key><string>/dev/null</string>
</dict></plist>
EOF

cat > "$AGENTS/$WALL.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>$WALL</string>
  <key>ProgramArguments</key><array>
    <string>$SUPPORT/Wallpaper</string><string>http://127.0.0.1:5173/?wallpaper</string>
  </array>
  <key>RunAtLoad</key><true/>
  <!-- restart after a crash, but not after "Quit wallpaper" in the menu bar -->
  <key>KeepAlive</key><dict><key>SuccessfulExit</key><false/></dict>
  <key>LimitLoadToSessionType</key><string>Aqua</string>
</dict></plist>
EOF

launchctl bootstrap "gui/$UID_" "$AGENTS/$SERVE.plist"
launchctl bootstrap "gui/$UID_" "$AGENTS/$WALL.plist"
echo "installed: serving $ROOT, wallpaper running"
