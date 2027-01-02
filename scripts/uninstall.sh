#!/bin/bash
# Removes Touch Bar AI Sidekick completely. Restores the original Touch Bar settings and removes everything install.sh added.
#
#   ./scripts/uninstall.sh --dry-run   only show what would be done
#   ./scripts/uninstall.sh             do it
#
# Leaves alone: Node.js (~/.local/node), the Claude Code sign-in, the location permission in System Settings
# (you can remove it by hand: Privacy & Security → Location Services), the project folder.
set -uo pipefail

DRY=0; [ "${1:-}" = "--dry-run" ] && DRY=1
SUPPORT="$HOME/Library/Application Support/touchbar-layers"
UIDN="$(id -u)"
do_() { if [ $DRY = 1 ]; then printf '  [dry run] %s\n' "$*"; else eval "$@"; fi; }
say() { printf '• %s\n' "$*"; }

say "stopping the background processes"
for a in app claude-probe quota; do
  do_ "launchctl bootout gui/$UIDN/com.touchbarlayers.$a 2>/dev/null || true"
  do_ "rm -f '$HOME/Library/LaunchAgents/com.touchbarlayers.$a.plist'"
done

"$(dirname "$0")/remove-fn-menu.sh" "$@"

say "restoring the original Touch Bar mode"
BK="$SUPPORT/backup/touchbar.agent.plist"
DRYFLAG=$DRY BK="$BK" /usr/bin/python3 -I - <<'PY'
# Restore exactly what was there before installation: if the key existed, write it; if not, delete it.
import os, plistlib, subprocess
dry = os.environ['DRYFLAG'] == '1'; bk = os.environ['BK']
if os.path.exists(bk):
    d = plistlib.load(open(bk, 'rb'))
else:  # no backup: remove the key so macOS uses its default. Writing 'app' would hide the Control Strip.
    d = {}
def run(*cmd):
    print(('  [dry run] ' if dry else '  ') + ' '.join(cmd))
    if not dry: subprocess.run(cmd, stderr=subprocess.DEVNULL)
for key in ('PresentationModeGlobal',):
    if key not in d:
        run('defaults', 'delete', 'com.apple.touchbar.agent', key)
    else:
        run('defaults', 'write', 'com.apple.touchbar.agent', key, str(d[key]))
PY

do_ "killall ControlStrip 2>/dev/null || true"

say "Claude Code status line and the claude command"
do_ "/usr/bin/python3 -I -c \"import json,os;p=os.path.expanduser('~/.claude/settings.json');d=json.load(open(p)) if os.path.exists(p) else {};c=(d.get('statusLine') or {}).get('command','');(d.pop('statusLine',None),json.dump(d,open(p,'w'),indent=2)) if 'touchbar-layers' in c else None\""
CL="$HOME/.local/bin/claude"
# The Russian text is a legacy marker: the claude command from older installs contains it.
grep -q "touchbar-layers\|Claude Code, который уже лежит" "$CL" 2>/dev/null && do_ "rm -f '$CL'"

say "Claude Code and Codex hooks (activity and approval buttons)"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
NODE=""
for c in "$HOME/.local/node/bin/node" /opt/homebrew/bin/node /usr/local/bin/node "$(command -v node || true)"; do [ -x "$c" ] && { NODE="$c"; break; }; done
if [ -n "$NODE" ]; then
  do_ "'$NODE' '$ROOT/scripts/approvals.mjs' off"
else
  say "Node.js not found: remove the lines with approve-hook.mjs from ~/.claude/settings.json and ~/.codex/hooks.json by hand"
fi

say "removing the app, settings, cache and logs"
do_ "rm -rf '$SUPPORT' '$HOME/Library/Caches/touchbar-layers'"
do_ "rm -f '$HOME'/Library/Logs/touchbar-layers-*.log"

[ $DRY = 1 ] && say "this was a dry run, nothing was changed" || say "done: Touch Bar AI Sidekick is removed, the Touch Bar works as before"
