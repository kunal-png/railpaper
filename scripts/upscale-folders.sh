#!/bin/bash
# Upscaling round trip.
#   scripts/upscale-folders.sh export   copies every image in use to upscale/generated/,
#                                       flat, named after its path ('/' -> '__')
#   (upscale upscale/generated/* into upscale/upscaled/, keeping the file names)
#   scripts/upscale-folders.sh import   puts the upscaled files back in assets/
#                                       (originals kept in upscale/originals/)
set -euo pipefail
cd "$(dirname "$0")/.."
WORLDS="amber-dunes alpine-meadows moonlit-pines spirit-meadow drowned-city lunar-line christmas-eve"

files() {
  for w in $WORLDS; do
    for f in assets/worlds/$w/{sky,far,mid-*,near-*,portal-in,portal-out}.png; do [ -f "$f" ] && echo "$f"; done
  done
  ls assets/tunnels/*/*.png
  for f in assets/{cabin,cabin-night,glass,glass-wear,condensation,condensation-heavy,tunnel,portal,bridge}.png \
           assets/station-*.png; do [ -f "$f" ] && echo "$f"; done
}

case "${1:-}" in
  export)
    rm -f upscale/generated/*.png
    n=0
    for f in $(files); do cp "$f" "upscale/generated/$(echo "${f#assets/}" | sed 's|/|__|g')"; n=$((n+1)); done
    echo "$n images in upscale/generated/" ;;
  import)
    mkdir -p upscale/originals
    n=0
    for u in upscale/upscaled/*; do
      # match the original name even if the upscaler added a suffix (foo_4x.png)
      name=$(basename "$u"); base=""
      for g in upscale/generated/*.png; do
        stem=$(basename "$g" .png)
        case "$name" in "$stem".*|"$stem"_*|"$stem"-*) [ ${#stem} -gt ${#base} ] && base="$stem";; esac
      done
      [ -n "$base" ] || { echo "skip (no match): $name"; continue; }
      base="$base.png"
      dest="assets/$(echo "$base" | sed 's|__|/|g')"
      [ -f "$dest" ] || { echo "skip (no match): $base"; continue; }
      [ -f "upscale/originals/$base" ] || cp "$dest" "upscale/originals/$base"
      cp "$u" "$dest"; n=$((n+1))
    done
    echo "$n images back in assets/ (originals in upscale/originals/)" ;;
  *) echo "usage: $0 export|import"; exit 1 ;;
esac
