#!/bin/bash
# Redraws the pictures in docs/ from the app itself. Needs ffmpeg. Run ./build.sh first.
set -euo pipefail
cd "$(dirname "$0")/.."
S=build/Soak.app/Contents/MacOS/Soak; T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
gif() {
  "$S" --render "$T/$1" --width 720 --fps 15 --from "$3" --to "$4" --objects "$2" ${5:+--keys "$5"} >/dev/null
  ffmpeg -v error -y -framerate 15 -i "$T/$1/f%05d.jpg" -vf "scale=480:-1:flags=lanczos,split[a][b];[a]palettegen=max_colors=160[p];[b][p]paletteuse=dither=bayer:bayer_scale=4" "docs/$1.gif"
}
still() { "$S" --render "$T/$1" --width 1512 --fps 10 --from "$3" --to "$3.15" --objects "$2" --keys "$4" >/dev/null; cp "$T/$1/f00000.jpg" "docs/$1.jpg"; }
gif orange F77F33 2.4 10 & gif ruby 9B111E 2.4 10 & gif teal 0F8F86 2.4 10 & wait
gif match F77F33,E9572B 14 23 m@19.5 & still library F77F33,0F6B4F,9B111E,E8D3A9,1F3FD1,FFC40C,673147,A9D4EE 100 l@99 & still help F77F33 12 ?@11 & wait
cp docs/library.jpg "$T/x.jpg"; ls -la docs
