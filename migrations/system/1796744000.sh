#!/bin/sh
echo "Enable SDDM Wayland greeter and quit Plymouth on unencrypted installed systems"

ROOT="${ROOT:-}"

# Only touch installed Toren systems, never the live ISO or Void adoptions.
[ ! -f "$ROOT/etc/toren-live" ] || exit 0
if [ ! -f "$ROOT/etc/os-release" ] || ! grep -qx 'ID=toren' "$ROOT/etc/os-release"; then
	exit 0
fi

# Skip live ISO autologin environments.
if grep -q -- '--autologin toren' "$ROOT/etc/sv/agetty-tty1/conf" 2>/dev/null; then
	exit 0
fi

if [ -d "$ROOT/etc/sv/sddm" ] && ! grep -q 'plymouth --quit' "$ROOT/etc/sv/sddm/conf" 2>/dev/null; then
	cat >>"$ROOT/etc/sv/sddm/conf" <<'SDDMCONF'
if command -v plymouth >/dev/null 2>&1 && plymouth --ping 2>/dev/null; then
	plymouth deactivate 2>/dev/null || true
	plymouth --quit --wait 2>/dev/null || plymouth --quit 2>/dev/null || pkill -9 -x plymouthd 2>/dev/null || true
fi
SDDMCONF
fi

if [ -f "$ROOT/usr/share/toren/session/sddm/toren.conf" ] && \
   [ -x "$ROOT/usr/bin/sddm-greeter-qt6" ] && \
   [ -x "$ROOT/usr/bin/weston" ]; then
	mkdir -p "$ROOT/etc/sddm.conf.d"
	if [ ! -f "$ROOT/etc/sddm.conf.d/10-toren.conf" ]; then
		install -m 0644 "$ROOT/usr/share/toren/session/sddm/toren.conf" "$ROOT/etc/sddm.conf.d/10-toren.conf"
	fi
fi

# Leave LUKS autologin systems alone; only enable SDDM on non-autologin installs
# that do not already have another display manager enabled.
if grep -q -- '--autologin' "$ROOT/etc/sv/agetty-tty1/conf" 2>/dev/null; then
	exit 0
fi

if [ -d "$ROOT/etc" ] && ! grep -q 'plymouth --quit' "$ROOT/etc/rc.local" 2>/dev/null; then
	[ -f "$ROOT/etc/rc.local" ] || printf '#!/bin/sh\n' >"$ROOT/etc/rc.local"
	cat >>"$ROOT/etc/rc.local" <<'RCLOCAL'
if command -v plymouth >/dev/null 2>&1 && plymouth --ping 2>/dev/null; then
	plymouth deactivate 2>/dev/null || true
	plymouth --quit --wait 2>/dev/null || plymouth --quit 2>/dev/null || pkill -9 -x plymouthd 2>/dev/null || true
fi
if [ -w /dev/tty1 ]; then
	setterm -cursor on >/dev/tty1 2>/dev/null || true
	printf '\033[H\033[2J' >/dev/tty1 2>/dev/null || true
fi
RCLOCAL
	chmod 0755 "$ROOT/etc/rc.local" 2>/dev/null || true
fi

for dm in gdm lightdm lxdm emptty greetd; do
	if [ -e "$ROOT/etc/runit/runsvdir/default/$dm" ]; then
		exit 0
	fi
done

if [ -f "$ROOT/etc/sddm.conf.d/10-toren.conf" ] && [ -d "$ROOT/etc/sv/sddm" ] && [ ! -e "$ROOT/etc/runit/runsvdir/default/sddm" ]; then
	mkdir -p "$ROOT/etc/runit/runsvdir/default"
	ln -sf /etc/sv/sddm "$ROOT/etc/runit/runsvdir/default/sddm"
fi
exit 0
