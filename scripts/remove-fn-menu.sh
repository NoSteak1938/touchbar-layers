#!/bin/bash
# Older versions took over the Fn key: a menu of layers made of quick actions. This gives the key back.
# Used by install.sh. Runs once: the list of our buttons is the sign that there is something to undo.
#
#   ./scripts/remove-fn-menu.sh [--dry-run]
set -uo pipefail

DRY=0; [ "${1:-}" = "--dry-run" ] && DRY=1
SUPPORT="$HOME/Library/Application Support/touchbar-layers"   # the folder of the versions that did it
[ -f "$SUPPORT/quick-actions.json" ] || exit 0
do_() { if [ $DRY = 1 ]; then printf '  [dry run] %s\n' "$*"; else eval "$@"; fi; }
say() { printf '• %s\n' "$*"; }

say "giving the Fn key back to macOS"
DRYFLAG=$DRY BK="$SUPPORT/backup/touchbar.agent.plist" /usr/bin/python3 -I - <<'PY2'
import os, plistlib, subprocess
bk = os.environ['BK']; key = 'PresentationModeFnModes'
old = plistlib.load(open(bk, 'rb')).get(key) if os.path.exists(bk) else None
cmds = [['defaults', 'delete', 'com.apple.touchbar.agent', key]]
if old: cmds.append(['defaults', 'write', 'com.apple.touchbar.agent', key, '-dict', *[x for kv in old.items() for x in kv]])
for c in cmds:
    print(('  [dry run] ' if os.environ['DRYFLAG'] == '1' else '  ') + ' '.join(c))
    if os.environ['DRYFLAG'] != '1': subprocess.run(c, stderr=subprocess.DEVNULL)
PY2

say "removing the Fn menu buttons"
TITLES=()
for wf in "$HOME/Library/Services"/*.workflow; do
  [ -e "$wf" ] || continue
  if grep -q "touchbar-layers/bin/tbl-switch.sh" "$wf/Contents/document.wflow" 2>/dev/null; then
    TITLES+=("$(/usr/bin/plutil -extract NSServices.0.NSMenuItem.default raw "$wf/Contents/Info.plist" 2>/dev/null)")
    do_ "rm -rf '$wf'"
  fi
done
# Button entries in the macOS services list: only the exact titles of our buttons (the ones just removed and those listed in quick-actions.json).
DRYFLAG=$DRY MANIFEST="$SUPPORT/quick-actions.json" /usr/bin/python3 -I - ${TITLES[@]+"${TITLES[@]}"} <<'PY'
import os, plistlib, subprocess, sys
import json
titles = set(t for t in sys.argv[1:] if t)
try: titles |= set(json.load(open(os.environ['MANIFEST'])).get('titles', []))
except Exception: pass
raw = subprocess.run(['defaults', 'export', 'pbs', '-'], capture_output=True).stdout
d = plistlib.loads(raw); st = d.get('NSServicesStatus', {})
mid = lambda k: k[len('(null) - '):-len(' - runWorkflowAsService')]
gone = [k for k in st if k.startswith('(null) - ') and k.endswith(' - runWorkflowAsService') and mid(k) in titles]
if os.environ.get('DRYFLAG') == '1':
    print('  [dry run] entries to remove from the services list:', len(gone))
else:
    for k in gone: del st[k]
    subprocess.run(['defaults', 'import', 'pbs', '-'], input=plistlib.dumps(d), check=True)
    print('  entries removed from the services list:', len(gone))
PY
do_ "/System/Library/CoreServices/pbs -flush"
do_ "rm -f '$SUPPORT/quick-actions.json'"
do_ "killall ControlStrip 2>/dev/null || true"
