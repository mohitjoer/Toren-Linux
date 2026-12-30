#!/bin/sh
echo "Let only the person at the computer change the brightness"

# Laptop profiles used to make the brightness of the screen and the keyboard
# lights writable for every program and account. 99-toren-backlight.rules gives it
# to the video group now; the old rule files stay, without that part, because the
# record of the applied profile names them.
set -eu

ROOT="${ROOT:-}"

for f in "$ROOT"/etc/udev/rules.d/90-*backlight.rules "$ROOT"/etc/udev/rules.d/90-thinkpad-leds.rules; do
	[ -f "$f" ] && [ ! -L "$f" ] || continue
	grep -q 'chmod a+w /sys/class/\(leds\|backlight\)/' "$f" || continue
	sed -i 's#chmod a+w /sys/class/\(leds\|backlight\)/#chmod g+w /sys/class/\1/#' "$f"
	echo "  corrected ${f##*/}"
done

# Now, without a restart
[ -z "$ROOT" ] || exit 0
command -v udevadm >/dev/null 2>&1 || exit 0
udevadm control --reload-rules 2>/dev/null || true
udevadm trigger --action=add --subsystem-match=backlight --subsystem-match=leds 2>/dev/null || true
