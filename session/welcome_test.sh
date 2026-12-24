#!/bin/sh
# The welcome wrapper's first-run gate, against a stand-in for Quickshell:
# the marker is written after a clean close, never after a failed one, and
# --if-first-run does nothing once it exists.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WRAPPER="$ROOT/session/toren-welcome"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export XDG_STATE_HOME="$T/state" XDG_RUNTIME_DIR="$T/run"; mkdir -p "$XDG_RUNTIME_DIR"
printf '#!/bin/sh\necho ran >> "%s/ran"\nexit "${FAKE_EXIT:-0}"\n' "$T" > "$T/qs"; chmod +x "$T/qs"
export TOREN_QUICKSHELL="$T/qs"
M="$XDG_STATE_HOME/toren/welcome-done"
fail=0; ok() { [ "$1" = 0 ] || { echo "FAIL: $2"; fail=1; }; }

FAKE_EXIT=1 "$WRAPPER" --if-first-run 2>/dev/null; test ! -e "$M"; ok $? "a failed tour must not write the marker"
"$WRAPPER" --if-first-run; test -e "$M"; ok $? "a clean close writes the marker"
rm -f "$T/ran"; "$WRAPPER" --if-first-run; test ! -e "$T/ran"; ok $? "--if-first-run does nothing once the marker exists"
"$WRAPPER"; test -e "$T/ran"; ok $? "without the flag the tour opens regardless"

# The tour names real things: each shortcut is bound, each Settings page exists.
python3 - "$ROOT" <<'PY' || fail=1
import re, sys
root = sys.argv[1]
tour = open(root + "/shell-desktop/welcome.qml", encoding="utf-8").read()
binds = open(root + "/session/hyprland/binds.lua", encoding="utf-8").read()
hub = open(root + "/shell/hub/Hub.qml", encoding="utf-8").read()
bound = {c.lower() for c in re.findall(r'hl\.bind\("([^"]+)"', binds)}
keys = [" + ".join(re.findall(r'"([^"]+)"', k)) for k in re.findall(r"keys: \[([^\]]+)\]", tour)]
pages = re.findall(r'root\.settings\("([^"]+)"\)|"hub", "open", "([^"]+)"', tour)
bad = [f"{k} is not bound" for k in keys if k.lower() not in bound]
bad += [f"Settings has no page {p}" for p in ("".join(x) for x in pages) if f'key: "{p}"' not in hub]
manual = open(root + "/docs/manual/04-updates.md", encoding="utf-8").read()
commands = re.findall(r'run: "([^"]+)"', tour)
bad += [f"the manual does not know `{c}`" for c in commands if c not in manual]
if not commands:
    bad.append("the tour's commands were not found")
if len(keys) < 5 or len(pages) < 3:
    bad.append("the tour's shortcuts or pages were not found")
for b in bad:
    print("FAIL: the tour: " + b)
sys.exit(bool(bad))
PY
# The tour and Settings show the same code for the phone app's download page.
cmp -s "$ROOT/shell/assets/toren-connect-app.svg" "$ROOT/shell-desktop/assets/images/toren-connect-app.svg"; ok $? "the two download codes differ"

[ "$fail" = 0 ] && echo "welcome wrapper: PASS"; exit "$fail"
