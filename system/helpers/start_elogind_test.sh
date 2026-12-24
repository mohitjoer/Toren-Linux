#!/bin/sh
# toren-start-elogind leaves elogind to runit and starts it itself only when
# runit does not.
set -eu
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
fail() { echo "start_elogind_test: $*" >&2; exit 1; }
sed "s|^PATH=.*|PATH=$T/bin:\$PATH|" "$HERE/toren-start-elogind" >"$T/run"
mkdir "$T/bin" "$T/service"
printf '#!/bin/sh\n[ -e "%s/up" ]\n' "$T" >"$T/bin/pgrep"
printf '#!/bin/sh\necho "$*" >>"%s/sv"\n[ ! -e "%s/works" ] || touch "%s/up"\n' "$T" "$T" "$T" >"$T/bin/sv"
printf '#!/bin/sh\necho "$*" >"%s/daemon"\n' "$T" >"$T/elogind"
chmod +x "$T"/bin/* "$T/elogind"
run() { TOREN_ELOGIND_SERVICE="$T/service" TOREN_ELOGIND="$T/elogind" sh "$T/run"; }
touch "$T/works"
run
grep -q "^up $T/service$" "$T/sv" || fail "runit was not asked"
[ ! -e "$T/daemon" ] || fail "a second elogind was started"
rm -f "$T/works" "$T/up"
run
[ "$(cat "$T/daemon")" = --daemon ] || fail "nobody can log in when runit does not start it"
# The name runit's elogind has is found (the real pgrep, on a stand-in)
cp "$(command -v sleep)" "$T/bin/elogind" 2>/dev/null || true
rm -f "$T/daemon" "$T/bin/pgrep"
"$T/bin/elogind" 20 &
pid=$!
sleep 0.2
run
kill "$pid"
[ ! -e "$T/daemon" ] || fail "the elogind that runit started was not recognised"
echo "start_elogind_test: ok"
