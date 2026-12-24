#!/bin/sh
# toren-live-preload reads the whole image once, tells a damaged one from a good
# one, and stays out of the way when it cannot.
set -eu
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
fail() { echo "live_preload_test: $1" >&2; exit 1; }
run() { TOREN_LIVE_IMAGE="$T/image" TOREN_MEMINFO="$T/meminfo" TOREN_PRELOAD_STATE="$T/state" "$HERE/toren-live-preload" "$@"; }
result() { cat "$T/state/result" 2>/dev/null || echo none; }

echo "MemAvailable:   12000000 kB" >"$T/meminfo"
run --check || fail "stops an install without a live image"

# More than two reads of 256 MiB; the end differs from the rest.
truncate -s 600M "$T/image"
printf 'the end' >>"$T/image"
(cd "$T" && b2sum image >image.b2)
run || fail "fails on a good image"
[ "$(result)" = good ] || fail "a good image is $(result)"
run --check || fail "stops an install from a good image"

# Two at once: the installer starts while the live session still reads.
rm -r "$T/state"
run &
run --check || fail "stops an install while the image is read"
wait
[ "$(result)" = good ] || fail "two readers make it $(result)"

# One changed byte, in the last part
printf 'X' | dd of="$T/image" bs=1 seek=629145603 conv=notrunc 2>/dev/null
rm -r "$T/state"
if run --check; then fail "lets a damaged image be installed"; fi
echo "MemAvailable:   1500000 kB" >"$T/meminfo"
if run --check; then fail "forgets that the image is damaged"; fi

rm -r "$T/state"
run --check || fail "stops an install when there is little memory"
[ "$(result)" = none ] || fail "reads with little memory"

echo "MemAvailable:   12000000 kB" >"$T/meminfo"
rm "$T/image.b2"
run --check || fail "stops an install when there is no checksum"
[ "$(result)" = unknown ] || fail "no checksum makes it $(result)"
echo "live_preload_test: ok"
