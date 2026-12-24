#!/bin/sh
# toren-live-restart restarts when the stick is gone, and some time after it was
# asked to, not before; and it uses nothing outside its own folder.
set -eu
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
T=$(mktemp -d)
trap 'touch "$T/a/ask" "$T/b/ask" 2>/dev/null || true; rm -rf "$T"' EXIT
fail() { echo "live_restart_test: $*" >&2; exit 1; }
start() { # NAME DISK
	mkdir -p "$T/$1/block/sdz"
	TOREN_RESTART_DIR="$T/$1/dir" TOREN_SYSBLOCK="$T/$1/block" TOREN_SYSRQ="$T/$1/keys" \
		TOREN_RESTART_PATIENCE=4 TOREN_LIVE_DISK="$2" "$HERE/toren-live-restart" "$T/$1/ask"
}
start a sdz
start b sdz
start c ''
sleep 1.5
for n in a b c; do [ ! -e "$T/$n/keys" ] || fail "$n restarted by itself"; done
rmdir "$T/a/block/sdz" "$T/c/block/sdz"
touch "$T/b/ask"
sleep 1
[ ! -e "$T/b/keys" ] || fail "the usual restart got no time"
sleep 5
[ "$(tr -d '\n' <"$T/a/keys")" = sub ] || fail "no restart after the stick was taken out"
[ "$(tr -d '\n' <"$T/b/keys")" = sub ] || fail "no restart after it was asked for"
[ ! -e "$T/c/keys" ] || fail "a live system that runs from memory was restarted"
touch "$T/c/ask"
sleep 5
[ "$(tr -d '\n' <"$T/c/keys")" = sub ] || fail "no restart from memory after it was asked for"
sed -n '/^wait_and_restart()/,/^}/p' "$HERE/toren-live-restart" | grep -nE '\b(sleep|cat|grep|sync|reboot|sudo|tr)\b *[^,]*$' | grep -v '#' && fail "the waiting part runs a program"
echo "live_restart_test: ok"
