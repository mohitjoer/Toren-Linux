#!/bin/sh
# toren-live-preload reads the whole image, and stays out of the way when it cannot.
set -eu
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
fail() { echo "live_preload_test: $1" >&2; exit 1; }
mkdir "$T/bin"
cat >"$T/bin/dd" <<DD
#!/bin/sh
echo "\$*" >>"$T/reads"
[ ! -f "$T/broken" ]
DD
chmod +x "$T/bin/dd"
run() { PATH="$T/bin:$PATH" TOREN_LIVE_IMAGE="$T/image" TOREN_MEMINFO="$T/meminfo" "$HERE/toren-live-preload" "$@"; }

echo "MemAvailable:   12000000 kB" >"$T/meminfo"
run || fail "fails without a live image"
[ ! -f "$T/reads" ] || fail "reads without a live image"

truncate -s 600M "$T/image"
run --progress || fail "fails on a good image"
# 600 MiB in blocks of 256 MiB: the last, partial one too
[ "$(wc -l <"$T/reads")" -eq 3 ] || fail "does not read the whole image"
grep -q 'skip=128 count=64' "$T/reads" || fail "skips the end of the image"

rm "$T/reads"
echo "MemAvailable:   1500000 kB" >"$T/meminfo"
run || fail "fails with little memory"
[ ! -f "$T/reads" ] || fail "reads with little memory"

echo "MemAvailable:   12000000 kB" >"$T/meminfo"
: >"$T/broken"
run --progress || fail "a read error must not stop an install"
echo "live_preload_test: ok"
