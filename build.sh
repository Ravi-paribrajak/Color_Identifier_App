#!/bin/bash
# Builds build/Soak.app from the Swift sources. Needs only Apple's Command Line Tools.
#   ./build.sh            build
#   ./build.sh --run      build and open
#   ./build.sh --install  build, copy to Applications and open
set -euo pipefail
cd "$(dirname "$0")"

MODE="${1:-}"
case "$MODE" in ""|--run|--install) ;; *) echo "Usage: ./build.sh [--run | --install]"; exit 1 ;; esac
if ! command -v swiftc >/dev/null 2>&1; then
  echo "swiftc not found. Install Apple's Command Line Tools first:  xcode-select --install"; exit 1
fi

# Build and sign in a temp folder: a synced Desktop folder tags files in a way codesign refuses.
STAGE="$(mktemp -d -t soak)"
trap 'rm -rf "$STAGE"' EXIT
APP="$STAGE/Soak.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Info.plist "$APP/Contents/"
cp Resources/*.ttf Resources/AppIcon.icns "$APP/Contents/Resources/"

echo "Building Soak..."
swiftc -O -swift-version 5 -target "$(uname -m)-apple-macos14.0" Sources/*.swift -o "$APP/Contents/MacOS/Soak"

xattr -cr "$APP" 2>/dev/null || true
IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null | grep -m1 'Apple Development' | awk '{print $2}' || true)"
codesign --force --sign "${IDENTITY:--}" "$APP"

mkdir -p build
rm -rf build/Soak.app
ditto "$APP" build/Soak.app
echo "Done: build/Soak.app"
[ -z "$MODE" ] && exit 0

pkill -x Soak 2>/dev/null && sleep 0.5 || true     # or macOS would bring the old copy to the front
if [ "$MODE" = "--install" ]; then
  DEST=/Applications; [ -w "$DEST" ] || { DEST="$HOME/Applications"; mkdir -p "$DEST"; }
  rm -rf "$DEST/Soak.app"
  ditto "$APP" "$DEST/Soak.app"
  echo "Installed: $DEST/Soak.app"
  open "$DEST/Soak.app"
else
  open build/Soak.app
fi
