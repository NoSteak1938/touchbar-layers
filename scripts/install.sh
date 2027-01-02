#!/bin/bash
# Installs Touch Bar AI Sidekick. Safe to run again: it updates the files and keeps your settings.
#
# What gets installed (all of it only in the user's home folder):
#   ~/Library/Application Support/touch-bar-ai-sidekick/   app, working copy of the collector, settings, backup of the Touch Bar settings
#   ~/Library/LaunchAgents/com.touchbaraisidekick.*.plist   start at login: app, collector, Claude check
#   ~/.local/bin/claude                                 command for the Claude Code inside the Claude app
#   ~/.claude/settings.json → statusLine                Claude Code status line (remaining limits)
# To undo: ./scripts/uninstall.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SUPPORT="$HOME/Library/Application Support/touch-bar-ai-sidekick"
RUNTIME="$SUPPORT/runtime"
APP="$SUPPORT/TouchBarAISidekick.app"
AGENTS="$HOME/Library/LaunchAgents"
# Node.js: SIDEKICK_NODE, then the usual install locations, then PATH.
NODE="${SIDEKICK_NODE:-}"
if [ -z "$NODE" ]; then
  for c in "$HOME/.local/node/bin/node" /opt/homebrew/bin/node /usr/local/bin/node; do [ -x "$c" ] && { NODE="$c"; break; }; done
fi
[ -n "$NODE" ] || NODE="$(command -v node || true)"
# A ready-made app from a release (prebuilt/) is installed without building; otherwise build from source.
PREBUILT="$ROOT/prebuilt/TouchBarAISidekick.app"
# Use the ready-made app only if it has code for this Mac's chip (Apple Silicon or Intel); otherwise build it here.
. "$ROOT/scripts/arch.sh"
USE_PREBUILT=0
if [ -d "$PREBUILT" ] && app_runs_here "$PREBUILT"; then USE_PREBUILT=1; fi
UIDN="$(id -u)"
OLD="$HOME/Library/Application Support/touchbar-layers"
say() { printf '• %s\n' "$*"; }

[ -n "$NODE" ] && [ -x "$NODE" ] || { echo "Node.js 18+ not found. Install Node (for example, from nodejs.org) or set its path in SIDEKICK_NODE." >&2; exit 1; }
[ -x /usr/bin/python3 ] || { echo "/usr/bin/python3 not found (it comes with the Xcode Command Line Tools)." >&2; exit 1; }
[ "$USE_PREBUILT" = 1 ] || command -v swiftc >/dev/null || { echo "swiftc not found (Xcode or the Command Line Tools are required)." >&2; exit 1; }

mkdir -p "$SUPPORT/bin" "$SUPPORT/backup" "$SUPPORT/probe" "$AGENTS" "$HOME/Library/Logs"

# 1. Back up the original Touch Bar settings: once, before the first change.
# TouchBar Layers, this app's old name, already has the original ones, and the place and the choices.
if [ -d "$OLD" ] && [ ! -f "$SUPPORT/backup/touchbar.agent.plist" ]; then
  say "bringing your settings from TouchBar Layers"
  cp "$OLD/backup/touchbar.agent.plist" "$SUPPORT/backup/" 2>/dev/null || true
  cp "$OLD/location.json" "$SUPPORT/" 2>/dev/null || true
  if defaults read com.touchbarlayers.app >/dev/null 2>&1; then defaults export com.touchbarlayers.app - | defaults import com.touchbaraisidekick.app -; fi
fi
BK="$SUPPORT/backup/touchbar.agent.plist"
if [ ! -f "$BK" ]; then
  defaults export com.apple.touchbar.agent "$BK" 2>/dev/null || /usr/bin/python3 -I -c "import plistlib;plistlib.dump({},open('$BK','wb'))"
  say "original Touch Bar settings saved"
fi

# 2. The app.
if [ "$USE_PREBUILT" = 1 ]; then
  say "app: ready-made build from the release ($(host_arch))"
  rm -rf "$APP.new" && cp -R "$PREBUILT" "$APP.new"
else
  say "building the app for $(host_arch)"
  "$ROOT/scripts/build-app.sh" >/dev/null
  rm -rf "$APP.new" && cp -R "$ROOT/build/TouchBarAISidekick.app" "$APP.new"
fi

# 3. Working copy of the collector and scripts (the project folder can be moved after installation).
say "copying files"
rm -rf "$RUNTIME.new" && mkdir -p "$RUNTIME.new"
cp -R "$ROOT/ai-quota.mjs" "$ROOT/lib" "$RUNTIME.new/"
cp "$ROOT/scripts/claude-statusline.mjs" "$SUPPORT/bin/"

# 4. Stop the old agents, replace the files, start again.
#    If something breaks later, the agents still come back up (trap), so the Touch Bar is not left without the app.
AGENT_LIST="quota app"
start_agents() {
  launchctl enable "gui/$UIDN/com.touchbaraisidekick.app" 2>/dev/null || true   # Autostart off: the app turns it off again by itself
  # Nothing of the new one yet (it failed halfway): the old one comes back.
  if [ ! -f "$AGENTS/com.touchbaraisidekick.app.plist" ]; then
    for a in $AGENT_LIST; do launchctl bootstrap "gui/$UIDN" "$AGENTS/com.touchbarlayers.$a.plist" 2>/dev/null || true; done
    return
  fi
  for a in $AGENT_LIST; do
    launchctl bootstrap "gui/$UIDN" "$AGENTS/com.touchbaraisidekick.$a.plist" 2>/dev/null || true
  done
}
# Check that the agents are really running; if not, report an error and exit with a non-zero code.
# Loaded does not mean running: the process may crash on every start (for example, the app was built
# for a different chip), and launchd then keeps it in "spawn scheduled". Wait up to 5 s for long-lived agents.
verify_agents() {
  local bad="" a i s st
  for a in $AGENT_LIST; do
    st=""
    for i in 1 2 3 4 5 6 7 8 9 10; do
      s="$(launchctl print "gui/$UIDN/com.touchbaraisidekick.$a" 2>/dev/null)" || break
      [[ "$s" =~ state\ =\ ([a-z\ ]+) ]] && st="${BASH_REMATCH[1]}"  # the first state line is the state of the job itself
      if [ "$st" = running ]; then break; fi
      sleep 0.5
    done
    if [ -z "$s" ]; then
      bad="$bad $a"
    elif [ "$st" != running ]; then
      bad="$bad $a"
      if [[ "$s" =~ last\ exit\ code\ =\ ([0-9]+(:\ [A-Z_]+)?) ]]; then bad="$bad (launchd: last exit code ${BASH_REMATCH[1]})"; fi
    fi
  done
  if [ -n "$bad" ]; then
    echo "Error: background processes did not start:$bad. Logs: ~/Library/Logs/touch-bar-ai-sidekick-*.log" >&2
    return 1
  fi
}
trap 'echo "Installation failed, starting the background processes again" >&2; start_agents' ERR
for a in app quota; do launchctl bootout "gui/$UIDN/com.touchbaraisidekick.$a" 2>/dev/null || true; done
for a in app quota claude-probe; do launchctl bootout "gui/$UIDN/com.touchbarlayers.$a" 2>/dev/null || true; done
rm -rf "$APP" "$RUNTIME"; mv "$APP.new" "$APP"; mv "$RUNTIME.new" "$RUNTIME"

render() { sed -e "s#__NODE__#$NODE#g" -e "s#__DIR__#$RUNTIME#g" -e "s#__APP__#$APP#g" -e "s#__HOME__#$HOME#g" "$1" > "$2"; }
for a in app quota; do render "$ROOT/com.touchbaraisidekick.$a.plist" "$AGENTS/com.touchbaraisidekick.$a.plist"; done

# 5. Older versions took over the Fn key: undo it.
"$ROOT/scripts/remove-fn-menu.sh"

# 6. The claude command and the Claude Code status line.
CL="$HOME/.local/bin/claude"
# The Russian text is a legacy marker: the claude command from older installs contains it.
if [ ! -e "$CL" ] || grep -q "touch-bar-ai-sidekick\|touchbar-layers\|Claude Code, который уже лежит" "$CL" 2>/dev/null; then
  mkdir -p "$HOME/.local/bin"; cp "$ROOT/scripts/claude-cli.sh" "$CL"; chmod +x "$CL"
fi
# Optional step: if the Claude Code settings are damaged or the status line belongs to something else, leave it alone:
# the Claude limits still come from `claude -p /usage`.
CLAUDE_RC=0
/usr/bin/python3 -I - "$NODE" "$SUPPORT/bin/claude-statusline.mjs" <<'PY' || CLAUDE_RC=$?   # "||" keeps the ERR trap quiet; "set +e" does not
import json, os, sys, shutil
p = os.path.expanduser('~/.claude/settings.json')
d = json.load(open(p)) if os.path.exists(p) else {}
cmd = f'"{sys.argv[1]}" "{sys.argv[2]}"'
cur = (d.get('statusLine') or {}).get('command', '')
if cur and 'touch-bar-ai-sidekick' not in cur and 'touchbar-layers' not in cur:
    print('• the Claude Code status line is already used by another command: leaving it alone, the Claude tile will be empty')
    sys.exit(3)
elif cur != cmd:
    if os.path.exists(p) and not os.path.exists(p + '.sidekick-backup'): shutil.copy(p, p + '.sidekick-backup')
    os.makedirs(os.path.dirname(p), exist_ok=True)
    d['statusLine'] = {'type': 'command', 'command': cmd}
    json.dump(d, open(p, 'w'), indent=2)
    print('• Claude Code status line connected')
PY
case $CLAUDE_RC in
  0|3) ;;
  *) say "could not connect the Claude Code status line (check ~/.claude/settings.json); everything else is installed" ;;
esac

# 7. Start.
trap - ERR
start_agents
if ! verify_agents; then
  if [ -f "$AGENTS/com.touchbarlayers.app.plist" ]; then
    for a in $AGENT_LIST; do launchctl bootout "gui/$UIDN/com.touchbaraisidekick.$a" 2>/dev/null || true; rm -f "$AGENTS/com.touchbaraisidekick.$a.plist"; done
    start_agents
    echo "The version you had is back." >&2
  fi
  exit 1
fi

# 8. The new one works: take TouchBar Layers away. Only what its installer put there; anything else in its folder stays.
if [ -f "$AGENTS/com.touchbarlayers.app.plist" ]; then
  for f in "$HOME/.claude/settings.json" "$HOME/.codex/hooks.json"; do
    if grep -q "touchbar-layers/bin/approve-hook.mjs" "$f" 2>/dev/null; then
      case "$f" in *codex*) a=codex ;; *) a=claude ;; esac
      "$NODE" "$ROOT/scripts/approvals.mjs" on $a || say "could not move the $a buttons: run node scripts/approvals.mjs on $a"
    fi
  done
  rm -f "$AGENTS"/com.touchbarlayers.{app,quota,claude-probe}.plist "$HOME"/Library/Logs/touchbar-layers-*.log
  rm -rf "$HOME/Library/Caches/touchbar-layers"
  (cd "$OLD" && rm -rf TouchBarLayers.app runtime backup/touchbar.agent.plist bin/approve-hook.mjs bin/claude-statusline.mjs bin/tbl-switch.sh location.json activity approve.sock settings.json state.json)
  rmdir "$OLD/bin" "$OLD/backup" "$OLD/probe" "$OLD" 2>/dev/null || true
  [ ! -d "$OLD" ] || say "kept, because it has other files: $OLD"
  say "TouchBar Layers was replaced. macOS will ask for its permissions again, now with the new name"
fi
say "done"
