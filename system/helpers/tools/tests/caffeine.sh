#!/usr/bin/env bash
# Fixture test for toren-cmd-caffeine with a stand-in elogind-inhibit: holding,
# letting go, and saying so when there is nothing to hold with. The stand-in
# only runs its command, so no real idle state changes.
set -uo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
script="$here/../../../../shell/scripts/toren-cmd-caffeine"

# The script finds its processes by command line, so a real one would be hit.
if pgrep -u "$UID" -f '^toren-caffeine-inhibit infinity' >/dev/null; then
  echo "SKIP: Keep Awake is on in this session" >&2; exit 0
fi

work="$(mktemp -d)"
mkdir -p "$work/bin" "$work/empty"
cat >"$work/bin/elogind-inhibit" <<'EOF'
#!/bin/bash
while [[ ${1:-} == --* ]]; do shift; done
"$@"
EOF
chmod +x "$work/bin/elogind-inhibit"
# Only what the script needs, so the machine's own inhibitor and service
# manager are out of reach.
for t in bash pgrep pkill sleep setsid flock grep mkdir dirname rm cat; do
  ln -s "$(command -v "$t")" "$work/bin/$t"
  ln -s "$(command -v "$t")" "$work/empty/$t"
done
export HOME="$work/home" XDG_RUNTIME_DIR="$work" TOREN_STATE_PATH="$work/state"
state="$work/state/caffeine.enabled"
run() { PATH="$work/bin" "$work/bin/bash" "$script" "$@"; }
trap 'run stop >/dev/null 2>&1; rm -rf "$work"' EXIT

fail=0
ok() { echo "  ok: $1"; }
bad() { echo "FAIL: $1" >&2; fail=1; }
yes() { local m="$1"; shift; if "$@" >/dev/null 2>&1; then ok "$m"; else bad "$m"; fi; }
no() { local m="$1"; shift; if "$@" >/dev/null 2>&1; then bad "$m"; else ok "$m"; fi; }
held() { pgrep -u "$UID" -f 'toren-caffeine-inhibit' >/dev/null; }
count() { pgrep -u "$UID" -fc '^toren-caffeine-inhibit infinity'; }

no "off at first" run status
yes "start succeeds" run start
yes "start holds" run status
yes "start is remembered" test -f "$state"
run start
[[ $(count) == 1 ]] && ok "a second start adds no second one" || bad "a second start: $(count) running"
yes "stop succeeds" run stop
no "stop leaves no process behind" held
no "stop forgets the request" test -f "$state"
yes "toggle turns it on" run toggle
yes "on after toggle" run status
yes "toggle turns it off" run
no "off after toggle" held
yes "hold works" run hold
no "hold is not a request" test -f "$state"
yes "release works" run release
no "release lets go" held

no "no inhibitor installed is a failure" env PATH="$work/empty" "$work/bin/bash" "$script" start
no "and is not remembered as on" test -f "$state"

(( fail )) && { echo "caffeine: FAILED" >&2; exit 1; }
echo "caffeine: all checks passed"
