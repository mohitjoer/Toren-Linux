#!/usr/bin/env bash
# Fixture test for toren-eq with stand-ins for PipeWire: the filter is started
# once, only that process is stopped, and one that never comes up is an error.
set -uo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
script="$here/../../../../shell/scripts/toren-eq"
command -v jq >/dev/null 2>&1 || { echo "SKIP: jq required" >&2; exit 0; }

work="$(mktemp -d)"
mkdir -p "$work/bin"
export HOME="$work/home" XDG_RUNTIME_DIR="$work/run" XDG_STATE_HOME="$work/state" \
  XDG_CONFIG_HOME="$work/config" WORK="$work" PATH="$work/bin:$PATH"
unset TOREN_STATE_PATH
mkdir -p "$HOME" "$XDG_RUNTIME_DIR"

cat >"$work/bin/pipewire" <<'EOF'
#!/bin/bash
[[ -e $WORK/broken ]] && exit 1
[[ $2 == */other.conf ]] || { echo "$$" >>"$WORK/started"; echo "$$" >"$WORK/node"; }
trap 'exit 0' TERM
while :; do read -rt 0.1 <> <(:); done
EOF
cat >"$work/bin/pw-dump" <<'EOF'
#!/bin/bash
[[ $1 == Node ]] || { echo '[]'; exit; }
if [[ -s $WORK/node ]] && kill -0 "$(cat "$WORK/node")" 2>/dev/null; then
  echo '[{"id":42,"info":{"props":{"node.name":"toren_equalizer"}}}]'
else
  echo '[]'
fi
EOF
printf '#!/bin/sh\necho test_sink\n' >"$work/bin/pactl"
for t in pw-cli pw-metadata; do printf '#!/bin/sh\nexit 0\n' >"$work/bin/$t"; done
printf '#!/bin/sh\necho called >>"$WORK/systemctl"\nexit 1\n' >"$work/bin/systemctl"
chmod +x "$work/bin/"*

# Another PipeWire of the same person's, which must come through untouched.
"$work/bin/pipewire" -c "$work/other.conf" & other=$!
trap '"$script" off >/dev/null 2>&1; kill "$other" 2>/dev/null; rm -rf "$work"' EXIT

fail=0
check() { if [[ $1 == "$2" ]]; then echo "  ok: $3"; else echo "FAIL: $3 (got '$1' want '$2')" >&2; fail=1; fi; }
filters() { pgrep -fc "pipewire -c $work/run/toren/eq/" || true; }
running() { "$script" get | jq -r .running; }

"$script" preset Bass; check "$?" 0 "a preset starts the filter"
check "$(running)" true "the filter is in the graph"
check "$(filters)" 1 "one process"
for b in 1 2 3 4 5; do "$script" set-band "$b" "$b" & jobs+=("$!"); done
wait "${jobs[@]}"
check "$("$script" get | jq -c '[.b1,.b2,.b3,.b4,.b5]')" "[1,2,3,4,5]" "changes at once all count"
"$script" off; check "$?" 0 "off succeeds"
check "$(filters)" 0 "off ends the process"
for b in 1 2 3; do "$script" set-band "$b" 3 & more+=("$!"); done
wait "${more[@]}"
check "$(wc -l <"$work/started")" 2 "changes at once start one filter"
"$script" off
kill -0 "$other" 2>/dev/null; check "$?" 0 "another PipeWire is left alone"
touch "$work/broken"
"$script" on 2>/dev/null; check "$?" 1 "a filter that does not come up is an error"
rm -f "$work/broken"
check "$([[ -e $work/systemctl ]] && echo yes)" "" "no service is asked for"

(( fail )) && { echo "eq: FAILED" >&2; exit 1; }
echo "eq: all checks passed"
