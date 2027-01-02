#!/bin/bash
# Opens this folder's app on the Touch Bar in place of the installed one, which comes back when this one quits.
#   ./scripts/prototype.sh chatgpt   with a made-up ChatGPT next to Claude, for who does not have it
# To leave: hold the clock, gear, Quit (hold). Or press Control-C here.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/build/TouchBarAISidekick.app"
ID=com.touchbaraisidekick.app
# Still the version from before the new name: its files are in another folder.
if [ ! -f "$HOME/Library/LaunchAgents/$ID.plist" ] && [ -f "$HOME/Library/LaunchAgents/com.touchbarlayers.app.plist" ]; then
  ID=com.touchbarlayers.app; export SIDEKICK_FOLDER=touchbar-layers
fi
JOB="gui/$(id -u)/$ID"
PLIST="$HOME/Library/LaunchAgents/$ID.plist"
if pgrep -f "^$APP/Contents/MacOS/TouchBarAISidekick" >/dev/null; then echo "A prototype is already open. Leave it first: gear, Quit (hold)." >&2; exit 1; fi
ENVS=(--env SIDEKICK_PROTOTYPE=1)
[ -z "${SIDEKICK_FOLDER:-}" ] || ENVS+=(--env "SIDEKICK_FOLDER=$SIDEKICK_FOLDER")
NODE=""
if [ "${1:-}" = chatgpt ]; then
  ENVS+=(--env SIDEKICK_FAKE_CHATGPT=1)
  for c in "$HOME/.local/node/bin/node" /opt/homebrew/bin/node /usr/local/bin/node "$(command -v node || true)"; do [ -x "$c" ] && { NODE="$c"; break; }; done
fi
echo "Building..."
OUT="$(SIDEKICK_ID=com.touchbaraisidekick.next "$ROOT/scripts/build-app.sh" 2>&1)" || { echo "$OUT" >&2; echo "The build failed; the installed app was left alone." >&2; exit 1; }
back() {
  trap - EXIT INT TERM HUP
  [ -z "${FAKE:-}" ] || kill "$FAKE" 2>/dev/null || true
  pkill -f "^$APP/Contents/MacOS/TouchBarAISidekick" || true
  launchctl enable "$JOB"   # with Autostart off it would not start; the app turns it off again by itself
  # launchd needs a moment to let go of the old one.
  if [ -f "$PLIST" ]; then for _ in 1 2 3 4 5; do launchctl bootstrap "${JOB%/*}" "$PLIST" 2>/dev/null && break; sleep 1; done; fi
  launchctl print "$JOB" >/dev/null 2>&1 && echo "The installed app is back." || echo "The installed app did not come back. Run: launchctl bootstrap ${JOB%/*} \"$PLIST\"" >&2
}
trap back EXIT; trap 'exit 130' INT TERM HUP
launchctl bootout "$JOB" 2>/dev/null || true
echo "Prototype on the Touch Bar. To leave: hold the clock, gear, Quit (hold)."
if [ -n "$NODE" ]; then "$NODE" "$ROOT/scripts/demo.mjs" chatgpt & FAKE=$!; disown; fi
open -W -n "${ENVS[@]}" --stderr "$ROOT/build/prototype.log" "$APP"
