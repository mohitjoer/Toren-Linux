#!/usr/bin/env bash
# Runnable check for the two things other lanes call: `toren-app terminal -- CMD`
# and `toren-app editor -- FILE` must run the command in the terminal / open the
# file in the editor, and `toren-cmd-screenrecord --info` must print one JSON
# object with backend and encoder, both empty when no recorder is installed.
# Every launched program is a stub that records its argv, so no window opens.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
scripts="$here/../../../../shell/scripts"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

bin="$tmp/bin"; mkdir -p "$bin"
for t in nvim notify-send; do
	cat >"$bin/$t" <<EOF
#!/bin/sh
echo "$t \$*" >>"$tmp/argv.log"
EOF
done
# Like the real one (1.1): the words after -e become one line for a shell.
cat >"$bin/ghostty" <<EOF
#!/bin/sh
echo "ghostty \$*" >>"$tmp/argv.log"
while [ \$# -gt 0 ] && [ "\$1" != -e ]; do shift; done
[ \$# -eq 0 ] && exit
shift
exec sh -c "\$*"
EOF
cat >"$bin/words" <<EOF
#!/bin/sh
printf '[%s]' "\$@" >"$tmp/words"
EOF
cat >"$bin/wf-recorder" <<EOF
#!/bin/sh
exit 0
EOF
chmod +x "$bin"/*

# A PATH of the stubs plus the coreutils the scripts need, with no real ghostty,
# nvim, wf-recorder or gpu-screen-recorder anywhere on it.
safe="$tmp/safe"; mkdir -p "$safe"
for t in sh bash env jq cat sed awk grep tr cut head tail date mkdir dirname readlink basename md5sum pgrep wc sort stat rm mktemp printf seq sleep base64; do
	p="$(command -v "$t" 2>/dev/null || true)"; [ -n "$p" ] && ln -s "$p" "$safe/$t"
done
export HOME="$tmp/home" XDG_CONFIG_HOME="$tmp/cfg" TOREN_STATE_PATH="$tmp/state"
mkdir -p "$HOME"
export PATH="$bin:$safe"

fail() { echo "FAIL: $1" >&2; exit 1; }
last() { tail -n1 "$tmp/argv.log"; }

: >"$tmp/argv.log"
"$scripts/toren-app" terminal -- sh -c 'echo hi'
case "$(last)" in "ghostty -e "*) ;; *) fail "terminal -- CMD: got '$(last)'" ;; esac

# what the terminal runs has the words it was given
"$scripts/toren-app" terminal -- sh -c "words a 'b  c' \"\$0\"; words2=1; printf %s \"\$words2\" >>$tmp/words" "it's; \$HOME"
[ "$(cat "$tmp/words")" = "[a][b  c][it's; \$HOME]1" ] || fail "terminal -- sh -c: got '$(cat "$tmp/words")'"
"$scripts/toren-app" terminal -- words '' b64:x $'line\n' '*'
[ "$(cat "$tmp/words"; printf .)" = $'[][b64:x][line\n][*].' ] || fail "odd words: got '$(cat "$tmp/words")'"

: >"$tmp/argv.log"
"$scripts/toren-app" editor -- /tmp/some/file.txt
[ "$(head -n1 "$tmp/argv.log")" = "ghostty -e nvim /tmp/some/file.txt" ] || fail "editor -- FILE: got '$(last)'"

: >"$tmp/argv.log"
"$scripts/toren-app" terminal
[ "$(last)" = "ghostty " ] || fail "bare terminal: got '$(last)'"

# a stored editor that carries its own terminal wrapper still gets the file last
mkdir -p "$XDG_CONFIG_HOME/toren"
echo '{"desktop":{"apps":{"editor":"ghostty --class=notes -e nvim"}}}' >"$XDG_CONFIG_HOME/toren/desktop.json"
: >"$tmp/argv.log"
"$scripts/toren-app" editor -- "a file.txt"
case "$(head -n1 "$tmp/argv.log")" in "ghostty --class=notes -e "*) ;; *) fail "stored editor: got '$(last)'" ;; esac
[ "$(last)" = "nvim a file.txt" ] || fail "stored editor -- FILE: got '$(last)'"

# --info: wf-recorder present
export TOREN_SCREENRECORD_RECORDER="$tmp/no-gsr" TOREN_SCREENRECORD_WF="$bin/wf-recorder"
info="$("$scripts/toren-cmd-screenrecord" --info)"
jq -e '.backend == "wf" and (.encoder | length > 0)' <<<"$info" >/dev/null || fail "--info with wf-recorder: $info"

# --info: nothing installed
export TOREN_SCREENRECORD_WF="$tmp/no-wf"
info="$("$scripts/toren-cmd-screenrecord" --info)"
jq -e '.backend == "" and .encoder == ""' <<<"$info" >/dev/null || fail "--info with no recorder: $info"
[ "$(wc -l <<<"$info")" -eq 1 ] || fail "--info is not a single line: $info"

echo "app-and-info: all checks passed"
