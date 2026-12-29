#!/bin/sh
echo "Start faster: nothing loads a second NVIDIA card's driver before the login screen"

# nvidia_drm names the card as well (seen with driver 620), so it was still loaded while
# the start waited, and brought nvidia with it. toren-boot-guard loads both by name.
set -eu

ROOT="${ROOT:-}"
[ ! -f "$ROOT/etc/toren-live" ] || exit 0
CONF="$ROOT/etc/modprobe.d/toren-second-gpu.conf"
[ -f "$CONF" ] || exit 0
grep -qx 'blacklist nvidia_drm' "$CONF" || echo 'blacklist nvidia_drm' >>"$CONF"
