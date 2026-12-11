#!/bin/bash
# Puts the train on the macOS lock screen by replacing the video of the Aerial
# wallpaper you have selected. (macOS has no official way to add your own
# Aerials; this is the known workaround. A macOS update or a re-download of the
# Aerial can put Apple's video back; just run this again.)
#
#   1. System Settings > Wallpaper: pick any Aerial (landscape ones are fine)
#      and wait for it to finish downloading.
#   2. scripts/install-lockscreen.sh            (no password on macOS 26+)
#      scripts/install-lockscreen.sh --restore  puts Apple's video back
#
# The video comes from: node scripts/render-lockscreen.mjs  (.context/lockscreen.mov
# and .json). It's re-encoded the way Apple's Aerials are (HEVC Main10, BT.709,
# limited range) and the wallpaper app gets its own copy, the train's state per
# frame, and a thumbnail of every frame, so it can carry on from the frame the
# lock screen stopped on when you unlock.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VIDEO="${VIDEO:-$ROOT/.context/lockscreen.mov}"
# macOS 26 keeps downloaded Aerials per user (no password needed); older
# versions keep them in /Library (needs sudo)
USER_AERIALS="$HOME/Library/Application Support/com.apple.wallpaper/aerials/videos"
AERIALS="/Library/Application Support/com.apple.idleassetsd/Customer"
BACKUP="$HOME/Library/Application Support/Otherworldz/aerial-backup"
mkdir -p "$BACKUP"

if [ "${1:-}" = "--restore" ]; then
  for f in "$BACKUP"/*.mov; do
    [ -e "$f" ] || { echo "nothing to restore"; exit 0; }
    dest=$(cat "$f.path")
    { cp "$f" "$dest" 2>/dev/null || sudo cp "$f" "$dest"; } && echo "restored $(basename "$dest")"
  done
  killall WallpaperAgent 2>/dev/null || true
  exit 0
fi

[ -f "$VIDEO" ] || { echo "no video at $VIDEO; run: node scripts/render-lockscreen.mjs"; exit 1; }
LOG="${VIDEO%.mov}.json"
SUPPORT="$HOME/Library/Application Support/Otherworldz"
APPLE="$(mktemp -d)/aerial.mov"
trap 'rm -rf "$(dirname "$APPLE")"' EXIT
# Match Apple's own Aerials exactly, or the lock screen's slow-down on unlock
# fails ("VideoSampleReadingErrors 4") and the video stays frozen from then on:
# 3840x2160, 239.76 fps (frames repeated), B-frames, HEVC Main10, BT.709
# primaries/matrix, sRGB transfer, limited range. The player treats every video
# as 16:9 and crops it to the screen, so a film made at the screen's own shape
# is padded out to 16:9 (exactly the part that gets cropped away).
echo "encoding for the lock screen (a few minutes)…"
ffmpeg -loglevel error -y -i "$VIDEO" -an \
  -vf "pad=w='ceil(ih*16/9/2)*2':h=ih:x=(ow-iw)/2:y=0,scale=3840:2160:flags=lanczos,fps=240000/1001,scale=in_range=full:out_range=tv:out_color_matrix=bt709,format=p010le" \
  -c:v hevc_videotoolbox -profile:v main10 -bf 4 -b:v 15M -tag:v hvc1 -video_track_timescale 239760 "$APPLE.tmp.mov"
ffmpeg -loglevel error -y -i "$APPLE.tmp.mov" -c copy -movflags +write_colr -video_track_timescale 239760 \
  -bsf:v hevc_metadata=colour_primaries=1:transfer_characteristics=13:matrix_coefficients=1:video_full_range_flag=0 "$APPLE"
rm -f "$APPLE.tmp.mov"
if [ -f "$LOG" ]; then
  cp "$VIDEO" "$SUPPORT/ride.mov"
  cp "$LOG" "$SUPPORT/ride.json"
  # 32x18 greyscale of the centre 60% of every frame (matched on unlock)
  ffmpeg -loglevel error -y -i "$VIDEO" -vf "crop=iw*0.6:ih*0.6,scale=32:18:flags=area,format=gray" -f rawvideo "$SUPPORT/ride.thumbs"
  echo "wallpaper app: copied the film for unlocking (restart it: launchctl kickstart -k gui/$(id -u)/com.otherworldz.wallpaper)"
else
  echo "(no $LOG: unlocking will just fade the wallpaper in)"
fi

# the Aerial currently chosen as wallpaper, else the newest download
chosen=$(python3 -c "
import plistlib,os
d=plistlib.load(open(os.path.expanduser('~/Library/Application Support/com.apple.wallpaper/Store/Index.plist'),'rb'))
c=d['AllSpacesAndDisplays']['Desktop']['Content']['Choices'][0]
print(plistlib.loads(c['Configuration']).get('assetID','') if 'aerials' in c['Provider'] else '')" 2>/dev/null || true)
target=""
[ -n "$chosen" ] && [ -f "$USER_AERIALS/$chosen.mov" ] && target="$USER_AERIALS/$chosen.mov"
[ -n "$target" ] || target=$(find "$USER_AERIALS" "$AERIALS" -name '*.mov' -size +1M -print0 2>/dev/null | xargs -0 ls -t 2>/dev/null | head -1 || true)
if [ -z "$target" ]; then
  echo "No downloaded Aerial found."
  echo "Open System Settings > Wallpaper, choose an Aerial, wait for it to download, then run this again."
  exit 1
fi

name=$(basename "$target")
if [ ! -e "$BACKUP/$name" ]; then
  cp "$target" "$BACKUP/$name"
  echo "$target" > "$BACKUP/$name.path"
  echo "backed up Apple's $name"
fi
if [ -w "$target" ]; then cp "$APPLE" "$target"; else sudo cp "$APPLE" "$target"; sudo chmod 644 "$target"; fi
killall WallpaperAgent WallpaperAerialsExtension 2>/dev/null || true
echo "Lock screen now plays the train (replaced $name)."
echo "Lock your Mac to see it. If it still shows the old Aerial, pick another wallpaper and then this Aerial again."
