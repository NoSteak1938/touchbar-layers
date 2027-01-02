#!/bin/bash
# Builds TouchBarAISidekick.app into build/. Only swiftc from Xcode, no dependencies.
#
# The app is built for this Mac's chip, detected automatically:
#   Apple Silicon → arm64, Intel → x86_64
# SIDEKICK_ARCH overrides it: arm64 | x86_64 | universal (both, for release downloads).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/build/TouchBarAISidekick.app"
MIN_OS=15.0
. "$ROOT/scripts/arch.sh"

ARCH="${SIDEKICK_ARCH:-$(host_arch)}"
case "$ARCH" in
  arm64|x86_64) ARCHS="$ARCH" ;;
  universal) ARCHS="arm64 x86_64" ;;
  *) echo "Unknown SIDEKICK_ARCH '$ARCH' (use arm64, x86_64 or universal)" >&2; exit 2 ;;
esac

# Made apart and put in place at the end: two builds at once, or one that fails, leave a whole app.
DONE="$APP"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
APP="$TMP/TouchBarAISidekick.app"
mkdir -p "$APP/Contents/MacOS" "$ROOT/build"
cp "$ROOT/app/Info.plist" "$APP/Contents/Info.plist"
# The prototype has an id of its own, so its settings stay apart from the installed app's.
[ -z "${SIDEKICK_ID:-}" ] || plutil -replace CFBundleIdentifier -string "$SIDEKICK_ID" "$APP/Contents/Info.plist"

SLICES=()
for a in $ARCHS; do
  swiftc -O -target "$a-apple-macos$MIN_OS" "$ROOT"/app/Sources/*.swift -o "$TMP/TouchBarAISidekick-$a"
  SLICES+=("$TMP/TouchBarAISidekick-$a")
done
if [ "${#SLICES[@]}" -gt 1 ]; then
  lipo -create "${SLICES[@]}" -output "$APP/Contents/MacOS/TouchBarAISidekick"
else
  cp "${SLICES[0]}" "$APP/Contents/MacOS/TouchBarAISidekick"
fi

codesign --force --sign - "$APP" >/dev/null
rm -rf "$DONE"
mv "$APP" "$DONE"
echo "$DONE"
