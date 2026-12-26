#!/bin/sh
# Only needed when the art or fonts change. Needs both font files, Pillow, fonttools and brotli.
set -e
cd "$(dirname "$0")/.."
T=$(mktemp -d)
mkdir "$T/art"
python3 tools/scene.py "$T/art"
pyftsubset "$1" --unicodes=U+0020-007E --flavor=woff2 --output-file="$T/a.woff2"
pyftsubset "$2" --unicodes=U+0020-007E --flavor=woff2 --output-file="$T/b.woff2"
b() { base64 <"$1" | tr -d '\n'; }
{
  echo "/* Made by tools/make-assets.sh. Fonts: Press Start 2P and VT323, SIL Open Font License 1.1. */"
  echo "@font-face { font-family: Pixel; src: url(data:font/woff2;base64,$(b "$T/a.woff2")) format(\"woff2\"); }"
  echo "@font-face { font-family: Terminal; src: url(data:font/woff2;base64,$(b "$T/b.woff2")) format(\"woff2\"); }"
  for f in "$T"/art/*.png; do
    n=$(basename "$f" .png)
    s=.$n
    case "$n" in
      brick) s="body" ;;
      santa) s=".xmas .robot" ;;
      sky-day) s=".level" ;;
      sky-dusk) s=".level.dusk" ;;
      sky-night) s=".level.night" ;;
      clouds-day) s=".clouds" ;;
      clouds-dusk) s=".dusk .clouds" ;;
      clouds-night) s=".night .clouds" ;;
      hills-day) s=".hills" ;;
      hills-dusk) s=".dusk .hills" ;;
      hills-night) s=".night .hills" ;;
      drifts-day) s=".drifts" ;;
      drifts-dusk) s=".dusk .drifts" ;;
      drifts-night) s=".night .drifts" ;;
    esac
    echo "$s { background-image: url(data:image/png;base64,$(b "$f")); }"
  done
} >src/assets.css
