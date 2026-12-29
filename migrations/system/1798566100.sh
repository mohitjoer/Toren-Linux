#!/bin/sh
echo "Keep the battery charge limit you chose after a restart"

# The image wrote 80 % to the battery from /etc/rc.local at every start, after
# udev had set the limit chosen in Settings. The udev rules set both the default
# and the chosen limit, so that line goes.
ROOT="${ROOT:-}"
RC="$ROOT/etc/rc.local"
LINE='for b in /sys/class/power_supply/BAT*/charge_control_end_threshold; do [ -f "$b" ] && echo 80 > "$b" 2>/dev/null || true; done'

[ -f "$RC" ] && grep -qxF "$LINE" "$RC" || exit 0
tmp=$(mktemp) || exit 1
grep -vxF "$LINE" "$RC" >"$tmp" || true
# Written into the file, which keeps its owner and mode
cat "$tmp" >"$RC"
rc=$?
rm -f "$tmp"
exit "$rc"
