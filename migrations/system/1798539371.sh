#!/bin/sh
echo "Start faster: load a second NVIDIA card's own driver beside the login screen"

# The start waits until every driver found for the hardware has loaded. nouveau was
# already left to toren-boot-guard where another card drives the screen; NVIDIA's own
# driver is now too. `blacklist` only stops the automatic loading: a program that
# needs the card still gets it.
set -eu

ROOT="${ROOT:-}"
[ ! -f "$ROOT/etc/toren-live" ] || exit 0
CONF="$ROOT/etc/modprobe.d/toren-second-gpu.conf"
[ -f "$CONF" ] || exit 0
grep -qx 'blacklist nvidia' "$CONF" || echo 'blacklist nvidia' >>"$CONF"
